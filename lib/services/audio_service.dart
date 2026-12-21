import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException;
import 'package:just_audio/just_audio.dart';
import 'package:audio_session/audio_session.dart';

import '../data/library.dart';
import 'settings_service.dart';

/// Handles actual audio playback using just_audio.
class AudioService extends ChangeNotifier {
  AudioService._();
  static final AudioService instance = AudioService._();

  /// Creates an isolated instance for tests, without touching the shared
  /// [instance] singleton's state.
  @visibleForTesting
  factory AudioService.forTesting() => AudioService._();

  AudioPlayer _player = AudioPlayer();

  // --- Switch-player (Dopamine AudioPlayerFactory equivalents) ---
  // Legacy: single [_player]. Gapless: the next track is preloaded into
  // [_preloadPlayer] (after a 2s delay, like Dopamine) and swapped in
  // instantly on completion/manual next. Crossfade: the preloaded player
  // starts at the tail of the current track with a volume ramp
  // (Dopamine's 500ms preload delay + gain ramps). The controller tells
  // us the upcoming song via [setUpNextSong]; queue logic stays there.
  AudioPlayer? _preloadPlayer;
  Song? _preloadedSong;
  Song? _upNextSong;
  Timer? _preloadTimer;
  Timer? _crossfadeWatchTimer;
  Timer? _crossfadeRampTimer;
  bool _isCrossfading = false;
  Song? _crossfadeTarget;
  String? _alreadyPlayingSongId;
  double _volume = 1.0;

  PlaybackEngine get engineMode => SettingsService.instance.playbackEngine;

  Duration get _crossfadeDuration => Duration(
    milliseconds: (SettingsService.instance.crossfadeSeconds * 1000)
        .round()
        .clamp(1000, 20000),
  );

  AudioSession? _session;
  StreamSubscription<dynamic>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<ProcessingState>? _processingStateSub;

  bool _initialized = false;
  bool _disposed = false;
  bool _engineUnavailable = false;

  // Current playback state
  Song? _currentSong;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  ProcessingState _processingState = ProcessingState.idle;

  // Monotonic counter bumped by every new play/restart request. A request
  // whose generation is no longer current must not touch player state (or
  // report errors / start the fallback timer) once it resumes after an
  // await — this is what stops rapid next/play taps from letting an older
  // setFilePath win over the newest track.
  int _playGeneration = 0;

  // True while progress is being simulated by [_fallbackTimer] instead of
  // real file playback (no file, unsupported file, or no audio plugin).
  bool _usingFallback = false;

  /// Whether progress is simulated rather than read from the real engine.
  /// The controller uses this to decide whether to poll the engine position
  /// (real playback) or advance its own clock (fallback/tests).
  bool get usingFallback => _usingFallback;

  // Set once a completion for the currently loaded track has been reported,
  // so duplicate engine/fallback completion events cannot double-fire.
  // Reset whenever a track is (re)loaded or seeked away from the end.
  bool _completionReported = false;

  Future<void>? _initInFlight;

  // Getters
  bool get initialized => _initialized;
  Song? get currentSong => _currentSong;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get playing => _playing;
  ProcessingState get processingState => _processingState;
  double get progress => _duration.inMilliseconds > 0
      ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
      : 0.0;
  AudioPlayer get player => _player;

  /// Set by the app to surface playback failures in the UI instead of
  /// failing silently (progress moving with no sound).
  void Function(String message)? onPlaybackError;

  /// Set by the controller when constructed: invoked exactly once per track
  /// completion (engine `completed` state or fallback timer reaching the
  /// end) with the song that finished, so the controller can advance the
  /// queue. May be null before a controller exists.
  void Function(Song? completedSong)? onTrackCompleted;

  /// Simulates the engine reporting completion of the current track.
  @visibleForTesting
  void simulateTrackCompletedForTesting() => _onTrackCompleted();

  // Last equalizer state handed to [applyEqualizer] (see its docs for why
  // the Windows engine currently retains but cannot audibly apply it).
  ({
    bool enabled,
    List<double> bands,
    double bass,
    bool bassBoost,
    bool virtualizer,
  })?
  _lastAppliedEq;

  /// The most recent equalizer state passed to [applyEqualizer], or null if
  /// none was applied yet.
  ({
    bool enabled,
    List<double> bands,
    double bass,
    bool bassBoost,
    bool virtualizer,
  })?
  get lastAppliedEqualizer => _lastAppliedEq;

  void _reportError(String message) {
    debugPrint(message);
    onPlaybackError?.call(message);
  }

  /// Logs a player-stream error instead of letting it become an uncaught
  /// zone error (plugin streams can emit errors at any time).
  void _logStreamError(String source, Object error, StackTrace stack) {
    debugPrint('AudioService $source stream error: $error\n$stack');
  }

  /// Initialize the audio service. Concurrent callers share one in-flight
  /// initialization, so rapid play requests cannot stack duplicate stream
  /// subscriptions.
  Future<void> init() {
    if (_initialized) return Future<void>.value();
    final inFlight = _initInFlight ??= _initInternal();
    // Clear the memo when this attempt settles so a failed init can retry.
    return inFlight.whenComplete(() {
      if (identical(_initInFlight, inFlight)) _initInFlight = null;
    });
  }

  /// (Re)subscribes engine streams to the currently active [_player].
  /// Called at init and whenever gapless/crossfade swaps the active
  /// player, so position/completion events always come from the player
  /// that is actually audible.
  void _subscribeToActivePlayer() {
    _detachPlayerSubscriptions();
    _playerStateSub = _player.playerStateStream.listen(
      (state) {
        if (_disposed) return;
        // Engine streams re-emit unchanged values freely; notifying on
        // every emission walks listener lists for no state change.
        if (_playing == state.playing &&
            _processingState == state.processingState) {
          return;
        }
        _playing = state.playing;
        _processingState = state.processingState;
        notifyListeners();
      },
      onError: (Object error, StackTrace stack) =>
          _logStreamError('playerState', error, stack),
    );

    _positionSub = _player.positionStream.listen(
      (pos) {
        if (_disposed || pos == _position) return;
        _position = pos;
        // No notifyListeners here: position events arrive far more
        // often than any listener needs. The controller polls this
        // getter on its 200ms tick and republishes through its own
        // position listeners; AudioService listeners only care about
        // state/duration/completion changes (notified below).
      },
      onError: (Object error, StackTrace stack) =>
          _logStreamError('position', error, stack),
    );

    _durationSub = _player.durationStream.listen(
      (dur) {
        if (_disposed) return;
        final value = dur ?? Duration.zero;
        if (value == _duration) return;
        _duration = value;
        notifyListeners();
      },
      onError: (Object error, StackTrace stack) =>
          _logStreamError('duration', error, stack),
    );

    _processingStateSub = _player.processingStateStream.listen(
      (state) {
        if (_disposed) return;
        _processingState = state;
        if (state == ProcessingState.completed) {
          _onTrackCompleted();
        }
      },
      onError: (Object error, StackTrace stack) =>
          _logStreamError('processingState', error, stack),
    );
  }

  void _detachPlayerSubscriptions() {
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _processingStateSub?.cancel();
    _playerStateSub = null;
    _positionSub = null;
    _durationSub = null;
    _processingStateSub = null;
  }

  /// Fire-and-forget helper for best-effort engine calls (volume ramps,
  /// preload cleanup) whose failures must never surface as uncaught
  /// async errors.
  Future<void> _quiet(Future<dynamic> future) async {
    try {
      await future;
    } catch (_) {
      // Best-effort cleanup/ramp step; playback state stays consistent
      // because these calls only adjust volume or discard a preload.
    }
  }

  Future<void> _initInternal() async {
    // Probe for the just_audio platform implementation up front. When
    // it is absent (web/tests), just_audio's internal platform
    // activation spawns futures nobody awaits, surfacing as uncaught
    // async errors; detecting it here lets every entry point fall back
    // to simulated playback without touching the engine at all.
    // disposeAllPlayers is a no-op for a fresh service (no players
    // exist yet) and the init memo keeps this to a single probe.
    try {
      // NOTE: just_audio_windows needs a non-null arguments map —
      // calling with no arguments hits its NotImplemented branch,
      // which Dart surfaces as MissingPluginException (false alarm).
      await const MethodChannel('com.ryanheise.just_audio.methods')
          .invokeMethod<dynamic>('disposeAllPlayers', <String, dynamic>{});
    } on MissingPluginException {
      _engineUnavailable = true;
      _initialized = true;
      return;
    } catch (_) {
      // Unexpected probe failure: continue normally; engine calls
      // surface their own errors through the usual paths.
    }

    // Audio session configuration is platform-specific (and unavailable on
    // Windows/web); the player itself must still initialize without it.
    try {
      _session = await AudioSession.instance;
      await _session!.configure(
        const AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playback,
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.mixWithOthers,
          avAudioSessionMode: AVAudioSessionMode.defaultMode,
        ),
      );
    } catch (_) {
      _session = null;
    }

    // Listen to player state changes. If subscribing itself fails on this
    // platform (e.g. a stream getter throws), cancel any subscriptions
    // already made and leave _initialized false, so a retry starts clean
    // instead of stacking duplicate listeners. The error is rethrown as
    // before: callers (main/playSong) already handle a failed init.
    try {
      _subscribeToActivePlayer();
    } catch (e, stack) {
      debugPrint('AudioService stream subscription failed: $e\n$stack');
      try {
        await _playerStateSub?.cancel();
      } catch (_) {}
      try {
        await _positionSub?.cancel();
      } catch (_) {}
      try {
        await _durationSub?.cancel();
      } catch (_) {}
      try {
        await _processingStateSub?.cancel();
      } catch (_) {}
      _playerStateSub = null;
      _positionSub = null;
      _durationSub = null;
      _processingStateSub = null;
      _initialized = false;
      rethrow;
    }

    // Apply saved volume
    final settings = SettingsService.instance;
    _volume = settings.muted ? 0 : settings.volume;
    try {
      await _player.setVolume(_volume);
    } catch (_) {
      // Player platform unavailable yet; volume applies on first play.
    }

    _initialized = true;
  }

  /// Load and play a song. If a newer play/restart request supersedes this
  /// one while it is awaiting the engine, this call returns without
  /// touching player state.
  Future<void> playSong(Song song) async {
    final generation = ++_playGeneration;
    // A new request supersedes any simulated playback of the previous one.
    _fallbackTimer?.cancel();
    _completionReported = false;

    try {
      if (!_initialized) await init();
    } catch (e) {
      if (generation != _playGeneration) return;
      _reportError('Audio engine failed to start on this device.');
      debugPrint('Audio init failed: $e');
    }
    if (generation != _playGeneration) return;

    // Crossfade already swapped to this song and is playing it on the
    // (new) active player; the controller's completion callback routed
    // here. Just re-sync state instead of reloading the file.
    final acceptAlreadyPlaying = _alreadyPlayingSongId == song.id;
    _alreadyPlayingSongId = null;
    if (acceptAlreadyPlaying && _player.playing) {
      _currentSong = song;
      _usingFallback = false;
      _completionReported = false;
      _duration = song.duration;
      _position = Duration.zero;
      _playing = true;
      notifyListeners();
      _schedulePreloadForCurrent();
      return;
    }

    // Manual skip to the crossfade target mid-ramp: finish the swap now.
    if (_isCrossfading &&
        _crossfadeTarget?.id == song.id &&
        _preloadPlayer != null) {
      _crossfadeRampTimer?.cancel();
      _crossfadeRampTimer = null;
      _isCrossfading = false;
      _crossfadeTarget = null;
      _currentSong = song;
      try {
        final swapped = await _swapToPreloadPlayer(song, generation);
        if (!swapped) return;
        _usingFallback = false;
        _completionReported = false;
        _duration = song.duration;
        _position = Duration.zero;
        _playing = true;
        notifyListeners();
        _schedulePreloadForCurrent();
        return;
      } catch (e) {
        if (generation != _playGeneration) return;
        debugPrint('Crossfade swap failed, loading normally: $e');
      }
    }
    if (_isCrossfading) _abortCrossfade();

    _currentSong = song;

    // Gapless: this song is already loaded in the preload player — swap
    // players and play instead of loading from disk again.
    if (_preloadedSong?.id == song.id && _preloadPlayer != null) {
      try {
        final swapped = await _swapToPreloadPlayer(song, generation);
        if (!swapped) return;
        _usingFallback = false;
        _completionReported = false;
        _duration = song.duration;
        _position = Duration.zero;
        _playing = true;
        notifyListeners();
        _schedulePreloadForCurrent();
        return;
      } catch (e) {
        if (generation != _playGeneration) return;
        debugPrint('Preloaded swap failed, loading normally: $e');
        _preloadedSong = null;
      }
    }

    // Local files are played through just_audio; tracks without a readable
    // file fall back to a silent simulated playback that advances progress
    // on a timer (keeps the UI interactions working on web/no-device).
    final filePath = song.filePath;
    if (!_engineUnavailable && filePath != null && filePath.isNotEmpty) {
      Object? lastError;
      // One retry: switching tracks while the previous one is playing can
      // race the Windows MediaPlayer teardown, making the first load
      // throw (or resolve without actually starting). That previously
      // sent every second "next" into the silent fallback below — the
      // alternating play/no-play symptom. Quiescing with stop() first
      // and verifying real playback makes track switches reliable.
      for (var attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        if (generation != _playGeneration) return;
        try {
          final loaded = await _loadAndPlayFile(filePath, generation);
          if (!loaded) return; // superseded by a newer request
          _usingFallback = false;
          _completionReported = false;
          _duration = song.duration;
          _position = Duration.zero;
          _playing = true;
          notifyListeners();
          _schedulePreloadForCurrent();
          return;
        } catch (e) {
          // A superseded request must not report an error or start the
          // fallback over the track that replaced it.
          if (generation != _playGeneration) return;
          lastError = e;
        }
      }
      _reportError(
        'Could not play “${song.title}” — this file format may be unsupported on Windows.',
      );
      debugPrint('Error playing file $filePath: $lastError');
      // Fall through to the simulated fallback below. The failure is
      // reported (not swallowed); the fallback only keeps the UI/test
      // clock moving, and completion still routes through
      // [onTrackCompleted] like real playback.
    }

    if (generation != _playGeneration) return;
    try {
      _usingFallback = true;
      _duration = song.duration;
      _position = Duration.zero;
      _playing = true;
      notifyListeners();

      // Simulate playback progress for the fallback path.
      _startFallbackPlayback();
    } catch (e) {
      debugPrint('Error playing song: $e');
    }
  }

  // -------------------------------------------------------------------------
  // Switch-player: gapless preload & crossfade (Dopamine-style)
  // -------------------------------------------------------------------------

  /// Tells the engine which song is expected to play next (set by the
  /// controller whenever queue/order changes). In legacy mode this is a
  /// no-op besides bookkeeping. Idempotent for repeated calls with the
  /// same song (the controller re-syncs on every tick-timer sync).
  void setUpNextSong(Song? song) {
    if (engineMode == PlaybackEngine.legacy) {
      _upNextSong = song;
      _preloadTimer?.cancel();
      _preloadTimer = null;
      _crossfadeWatchTimer?.cancel();
      _crossfadeWatchTimer = null;
      if (_isCrossfading) _abortCrossfade();
      _clearPreload();
      return;
    }
    if (song?.id == _upNextSong?.id && song != null) {
      if (_preloadedSong?.id != song.id &&
          _preloadTimer == null &&
          !_isCrossfading) {
        _schedulePreload(song);
      }
      if (engineMode == PlaybackEngine.crossfade) _startCrossfadeWatch();
      return;
    }
    _upNextSong = song;
    _preloadTimer?.cancel();
    _preloadTimer = null;
    if (song == null || song.id == _currentSong?.id) {
      _clearPreload();
      _crossfadeWatchTimer?.cancel();
      _crossfadeWatchTimer = null;
      return;
    }
    _schedulePreload(song);
    if (engineMode == PlaybackEngine.crossfade) _startCrossfadeWatch();
  }

  void _schedulePreloadForCurrent() {
    _crossfadeWatchTimer?.cancel();
    _crossfadeWatchTimer = null;
    if (_engineUnavailable) return;
    if (engineMode == PlaybackEngine.legacy) return;
    final next = _upNextSong;
    if (next != null && next.id != _currentSong?.id) {
      _schedulePreload(next);
    }
    _startCrossfadeWatch();
  }

  void _schedulePreload(Song song) {
    _preloadTimer?.cancel();
    _preloadTimer = null;
    if (_preloadedSong?.id == song.id) return;
    // Dopamine preload delays: 2s gapless, 500ms crossfade.
    final delay = engineMode == PlaybackEngine.crossfade
        ? const Duration(milliseconds: 500)
        : const Duration(seconds: 2);
    _preloadTimer = Timer(delay, () {
      _preloadSong(song);
    });
  }

  Future<void> _preloadSong(Song song) async {
    if (_disposed || _usingFallback) return;
    final filePath = song.filePath;
    if (filePath == null || filePath.isEmpty) return;
    if (song.id != _upNextSong?.id) return;
    _preloadPlayer ??= AudioPlayer();
    try {
      // Uri.file percent-encodes non-ASCII path characters; the plugin's
      // setFilePath conversion mishandles some of them (e.g. fullwidth
      // '｜' in filenames) and the track then fails to load even though
      // Media Foundation plays the file fine.
      await _preloadPlayer!.setAudioSource(AudioSource.uri(Uri.file(filePath)));
      if (song.id != _upNextSong?.id || _disposed) return;
      _preloadedSong = song;
      await _preloadPlayer!.setVolume(
        engineMode == PlaybackEngine.crossfade ? 0 : _volume,
      );
    } catch (e) {
      debugPrint('Preload failed for ${song.title}: $e');
      _preloadedSong = null;
    }
  }

  void _clearPreload() {
    _preloadedSong = null;
    final player = _preloadPlayer;
    _preloadPlayer = null;
    if (player != null) _quiet(player.dispose());
  }

  /// Makes the preload player the active one and plays [song] from the
  /// start. Returns false when superseded mid-swap; throws on engine
  /// failure so callers can fall back to a normal load.
  Future<bool> _swapToPreloadPlayer(Song song, int generation) async {
    final preload = _preloadPlayer;
    if (preload == null) return false;
    final old = _player;
    _crossfadeWatchTimer?.cancel();
    _crossfadeWatchTimer = null;
    _detachPlayerSubscriptions();
    _player = preload;
    _preloadPlayer = null;
    _preloadedSong = null;
    _subscribeToActivePlayer();
    try {
      await old.dispose();
    } catch (_) {
      // Old player already released by the platform; continue the swap.
    }
    if (generation != _playGeneration) return false;
    await _player.setVolume(_volume);
    if (generation != _playGeneration) return false;
    await _player.seek(Duration.zero);
    if (generation != _playGeneration) return false;
    await _player.play();
    return generation == _playGeneration;
  }

  void _startCrossfadeWatch() {
    if (engineMode != PlaybackEngine.crossfade) return;
    _crossfadeWatchTimer?.cancel();
    _crossfadeWatchTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _crossfadeWatchTick(),
    );
  }

  void _crossfadeWatchTick() {
    if (_disposed || _isCrossfading || _usingFallback) return;
    if (engineMode != PlaybackEngine.crossfade) return;
    final next = _upNextSong;
    final current = _currentSong;
    if (next == null || current == null || next.id == current.id) return;
    if (_preloadedSong?.id != next.id) {
      _schedulePreload(next);
      return;
    }
    if (_duration <= Duration.zero) return;
    final remaining = _duration - _position;
    if (remaining > Duration.zero && remaining <= _crossfadeDuration) {
      _beginCrossfade();
    }
  }

  Future<void> _beginCrossfade() async {
    final preload = _preloadPlayer;
    final target = _preloadedSong;
    final next = _upNextSong;
    if (_isCrossfading ||
        preload == null ||
        target == null ||
        next == null ||
        target.id != next.id) {
      return;
    }
    _isCrossfading = true;
    _crossfadeTarget = target;
    final generation = _playGeneration;
    try {
      await preload.setVolume(0);
      await preload.play();
    } catch (e) {
      debugPrint('Crossfade start failed: $e');
      _isCrossfading = false;
      _crossfadeTarget = null;
      return;
    }
    if (generation != _playGeneration || !_isCrossfading) {
      // Superseded while starting (skip/pause): clear the crossfade
      // flags so the watch tick doesn't stay blocked forever, and
      // silence the preload we just started.
      _isCrossfading = false;
      _crossfadeTarget = null;
      _quiet(preload.setVolume(0));
      _quiet(preload.pause());
      return;
    }
    final fade = _crossfadeDuration;
    var elapsed = Duration.zero;
    _crossfadeRampTimer?.cancel();
    _crossfadeRampTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) async {
      // A newer play/pause request superseded this ramp: stop here
      // instead of touching volumes on players that may have been
      // swapped/disposed underneath us (the abort path in playSong
      // normally beats this callback, this is the backstop).
      if (generation != _playGeneration || _disposed || !_isCrossfading) {
        timer.cancel();
        if (identical(_crossfadeRampTimer, timer)) _crossfadeRampTimer = null;
        return;
      }
      elapsed += const Duration(milliseconds: 100);
      final ratio = (elapsed.inMilliseconds / fade.inMilliseconds).clamp(
        0.0,
        1.0,
      );
      try {
        await _player.setVolume((_volume * (1 - ratio)).clamp(0.0, 1.0));
        await preload.setVolume((_volume * ratio).clamp(0.0, 1.0));
      } catch (_) {
        // Ramp step raced a pause/swap; the abort/finish paths restore
        // volumes, so a failed step is harmless.
      }
      if (ratio >= 1) {
        timer.cancel();
        _crossfadeRampTimer = null;
        if (_isCrossfading) _finishCrossfade();
      }
    });
  }

  /// Completes a crossfade: the preload player becomes active (it is
  /// already playing), the old player is disposed, and the controller is
  /// notified through the normal completion path so queue advancement,
  /// repeat and sleep handling all stay in one place.
  Future<void> _finishCrossfade() async {
    if (!_isCrossfading) return;
    final target = _crossfadeTarget;
    _crossfadeRampTimer?.cancel();
    _crossfadeRampTimer = null;
    _crossfadeWatchTimer?.cancel();
    _crossfadeWatchTimer = null;
    _isCrossfading = false;
    _crossfadeTarget = null;
    if (target == null || _preloadPlayer == null) return;
    final generation = ++_playGeneration;
    _alreadyPlayingSongId = target.id;
    _currentSong = target;
    final old = _player;
    _detachPlayerSubscriptions();
    _player = _preloadPlayer!;
    _preloadPlayer = null;
    _preloadedSong = null;
    _subscribeToActivePlayer();
    try {
      await old.dispose();
    } catch (_) {
      // Old player already released; finish the swap regardless.
    }
    if (generation != _playGeneration) return;
    try {
      await _player.setVolume(_volume);
    } catch (_) {
      // Volume re-apply is best-effort; playback continues.
    }
    _usingFallback = false;
    _duration = target.duration;
    _position = Duration.zero;
    _playing = true;
    _completionReported = false;
    notifyListeners();
    _onTrackCompleted();
  }

  /// Cancels an in-progress crossfade ramp: restores the current
  /// player's volume and silences/rewinds the preload player.
  void _abortCrossfade() {
    _crossfadeRampTimer?.cancel();
    _crossfadeRampTimer = null;
    if (!_isCrossfading) return;
    _isCrossfading = false;
    _crossfadeTarget = null;
    _quiet(_player.setVolume(_volume));
    final preload = _preloadPlayer;
    if (preload != null) {
      _quiet(preload.setVolume(0));
      _quiet(preload.pause());
      _quiet(preload.seek(Duration.zero));
    }
  }

  /// Loads [filePath] on the active player and starts playback.
  /// Loads [song] paused at [position] for session restore after an app
  /// restart. Never starts audible playback; failures leave the
  /// controller's restored state intact (a later manual play reloads
  /// through the normal path).
  Future<void> restoreAt(Song song, Duration position) async {
    final generation = ++_playGeneration;
    _fallbackTimer?.cancel();
    _currentSong = song;
    _usingFallback = false;
    _completionReported = false;
    _duration = song.duration;
    _position = position;
    _playing = false;
    notifyListeners();
    try {
      if (!_initialized) await init();
      if (generation != _playGeneration) return;
      if (_engineUnavailable) return;
      final filePath = song.filePath;
      if (filePath == null || filePath.isEmpty) return;
      await _player.setAudioSource(AudioSource.uri(Uri.file(filePath)));
      if (generation != _playGeneration) return;
      if (position > Duration.zero) await _player.seek(position);
      await _player.pause();
      if (generation != _playGeneration) return;
      _schedulePreloadForCurrent();
    } catch (e) {
      debugPrint('restoreAt failed: $e');
    }
  }

  /// Returns false only when [generation] was superseded mid-load;
  /// throws when the engine fails to load/play the file.
  Future<bool> _loadAndPlayFile(String filePath, int generation) async {
    // Quiesce any previous source before loading the next one. Without
    // this, switching tracks mid-playback can fail inside
    // just_audio_windows while the previous MediaPlayer item is still
    // closing — and, once a load silently fell back, the following
    // switch (from idle) succeeded, producing the alternating
    // plays / doesn't-play pattern.
    try {
      await _player.stop();
    } catch (_) {
      // Nothing loaded yet (or no plugin): loading below surfaces the
      // real error if the engine is unavailable.
    }
    if (generation != _playGeneration) return false;
    // See the preload load above: Uri.file escapes non-ASCII path
    // characters that setFilePath's conversion breaks on Windows.
    await _player.setAudioSource(AudioSource.uri(Uri.file(filePath)));
    if (generation != _playGeneration) return false;
    await _player.play();
    if (generation != _playGeneration) return false;
    // play() can resolve while MediaPlayer remains in the completed
    // state left over from the previous source; seek back and play again
    // so the new track is actually audible.
    if (!_player.playing &&
        _player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
      if (generation != _playGeneration) return false;
      await _player.play();
      if (generation != _playGeneration) return false;
    }
    return true;
  }

  /// Silent progress simulation used only when no real file is playing.
  Timer? _fallbackTimer;
  void _startFallbackPlayback() {
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!_playing || _disposed) {
        timer.cancel();
        return;
      }
      _position += const Duration(milliseconds: 500);
      if (_position.inMilliseconds >= _duration.inMilliseconds) {
        _onTrackCompleted();
        timer.cancel();
      }
      // No notifyListeners: like the engine position stream above,
      // simulated position is poll-read by the controller tick;
      // completion above still notifies through _onTrackCompleted.
    });
  }

  void _onTrackCompleted() {
    // During a crossfade ramp the old track ending is the signal to
    // finish the swap, not a normal completion to report.
    if (_isCrossfading) {
      _finishCrossfade();
      return;
    }
    // Guard against duplicate completion events for the same load
    // (player-state stream, processing-state stream and the fallback
    // timer can all observe the end of a track).
    if (_completionReported) return;
    _completionReported = true;
    _playing = false;
    _position = _duration;
    final completed = _currentSong;
    notifyListeners();
    // The controller handles next-track logic (repeat/shuffle/queue end).
    onTrackCompleted?.call(completed);
  }

  bool get _isAtTrackEnd =>
      _processingState == ProcessingState.completed ||
      (_duration > Duration.zero && _position >= _duration);

  /// Restarts the current song in the engine: seek to zero, then play.
  /// Used for repeat-one, previous-restart, play-after-completion and
  /// manual next on a one-song queue. In fallback mode (no real source)
  /// this restarts the simulated progress instead.
  Future<void> restart() async {
    final generation = ++_playGeneration;
    _completionReported = false;
    _fallbackTimer?.cancel();
    if (_isCrossfading) _abortCrossfade();
    _position = Duration.zero;

    final song = _currentSong;
    if (song == null) {
      notifyListeners();
      return;
    }

    final hasRealFile =
        !_usingFallback && song.filePath != null && song.filePath!.isNotEmpty;
    var playedReal = false;
    if (hasRealFile) {
      try {
        await _player.seek(Duration.zero);
        if (generation != _playGeneration) return;
        await _player.play();
        if (generation != _playGeneration) return;
        playedReal = true;
      } catch (e) {
        debugPrint('Restart failed, using silent fallback: $e');
      }
    }

    if (generation != _playGeneration) return;
    _position = Duration.zero;
    if (playedReal) {
      _usingFallback = false;
    } else {
      _usingFallback = true;
      _duration = song.duration;
    }
    _playing = true;
    // The fallback timer must not run alongside real file playback.
    if (!playedReal) _startFallbackPlayback();
    if (playedReal) _schedulePreloadForCurrent();
    notifyListeners();
  }

  Future<void> pause() async {
    // Invalidate any in-flight playSong/restart: without this, a load
    // resolving after the user paused would resurrect playback
    // (_playing = true + fallback timer) over the pause. (This race
    // also left a periodic timer pending in media_keys_test under
    // parallel load — the CI "!timersPending" failure.)
    _playGeneration++;
    _fallbackTimer?.cancel();
    if (_isCrossfading) _abortCrossfade();
    _crossfadeWatchTimer?.cancel();
    _crossfadeWatchTimer = null;
    _playing = false;
    try {
      await _player.pause();
    } catch (e) {
      debugPrint('Pause failed: $e');
    }
    notifyListeners();
  }

  Future<void> resume() async {
    // In the engine-completed state a bare play() does not restart the
    // track; seek(0)+play (see [restart]) is required.
    if (_isAtTrackEnd) {
      await restart();
      return;
    }
    final song = _currentSong;
    if (song == null) return;
    _fallbackTimer?.cancel();
    if (!_usingFallback && song.filePath != null && song.filePath!.isNotEmpty) {
      try {
        await _player.play();
        _playing = true;
        notifyListeners();
        _schedulePreloadForCurrent();
        return;
      } catch (e) {
        _reportError('Playback failed — this file may be unsupported.');
        debugPrint('Resume failed: $e');
        _usingFallback = true;
      }
    }
    // No real source (before first play, null/unsupported file, or no
    // plugin): restart simulated progress so the UI clock keeps moving.
    // A real failure above has already been reported, not swallowed.
    _duration = song.duration;
    _playing = true;
    _startFallbackPlayback();
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (_playing) {
      await pause();
    } else {
      await resume();
    }
  }

  Future<void> seek(Duration position) async {
    // Scrubbing cancels any in-progress fade into the next track.
    if (_isCrossfading) _abortCrossfade();
    final newPos = position.inMilliseconds.clamp(0, _duration.inMilliseconds);
    _position = Duration(milliseconds: newPos);
    try {
      await _player.seek(_position);
    } catch (e) {
      // Scrubbing can fire repeatedly; don't spam the UI, just log it.
      debugPrint('Seek failed: $e');
    }
    notifyListeners();
  }

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    // During a crossfade ramp the ramp timer owns both players' volumes
    // (reading [_volume] each step); applying directly would fight it.
    if (_isCrossfading) {
      notifyListeners();
      return;
    }
    try {
      await _player.setVolume(_volume);
    } catch (e) {
      debugPrint('setVolume failed: $e');
    }
    notifyListeners();
  }

  Future<void> setSpeed(double speed) async {
    try {
      await _player.setSpeed(speed.clamp(0.5, 2.0));
    } catch (e) {
      debugPrint('setSpeed failed: $e');
    }
  }

  /// Apply equalizer settings (placeholder - just_audio doesn't support EQ on Windows yet).
  ///
  /// No-op when the requested state equals the last applied state, so rapid
  /// slider drags / repeated restore calls don't spam debug output.
  void applyEqualizer({
    required bool enabled,
    required List<double> bands,
    required double bass,
    required bool bassBoost,
    required bool virtualizer,
  }) {
    final current = (
      enabled: enabled,
      bands: List<double>.from(bands),
      bass: bass,
      bassBoost: bassBoost,
      virtualizer: virtualizer,
    );
    if (_lastAppliedEq != null &&
        _lastAppliedEq!.enabled == current.enabled &&
        _lastAppliedEq!.bass == current.bass &&
        _lastAppliedEq!.bassBoost == current.bassBoost &&
        _lastAppliedEq!.virtualizer == current.virtualizer &&
        _lastAppliedEq!.bands.length == current.bands.length &&
        _lastAppliedEq!.bands.asMap().entries.every(
          (e) => current.bands[e.key] == e.value,
        )) {
      return;
    }
    _lastAppliedEq = current;
    // On Windows, just_audio doesn't expose system equalizer.
    // For real EQ, you'd need to use media_kit with FFmpeg filters or a custom audio engine.
    // This is a placeholder for when real EQ support is added.
    debugPrint(
      'EQ Settings: enabled=$enabled, bands=$bands, bass=$bass, bassBoost=$bassBoost, virtualizer=$virtualizer',
    );
  }

  /// Load a playlist/queue of songs.
  Future<void> setQueue(List<Song> songs, {int initialIndex = 0}) async {
    // For just_audio, you'd use ConcatenatingAudioSource
    // This is a placeholder for real implementation
    if (songs.isEmpty) return;
    await playSong(songs[initialIndex]);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _fallbackTimer?.cancel();
    _preloadTimer?.cancel();
    _crossfadeWatchTimer?.cancel();
    _crossfadeRampTimer?.cancel();
    _detachPlayerSubscriptions();
    // Player dispose futures are fire-and-forget here (dispose() is
    // synchronous); route them through _quiet so a platform teardown
    // failure cannot surface as an uncaught async error during
    // shutdown.
    final preload = _preloadPlayer;
    _preloadPlayer = null;
    if (preload != null) _quiet(preload.dispose());
    _quiet(_player.dispose());
    super.dispose();
  }
}
