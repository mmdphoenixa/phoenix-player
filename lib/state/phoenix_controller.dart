import 'dart:async';
import 'dart:collection' show UnmodifiableListView, UnmodifiableSetView;
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';

import '../data/library.dart';
import '../theme/phoenix_theme.dart';
import '../services/settings_service.dart';
import '../services/audio_service.dart';
import '../services/library_scanner.dart';

enum PhoenixRepeatMode { off, all, one }

/// Scans [folders] for audio files. Injectable for tests.
typedef LibraryScanFn = Future<List<ScannedSong>> Function(
  List<String> folders,
);

/// Watches one folder for audio-file changes. Injectable for tests.
typedef LibraryWatchFn = Stream<String> Function(String folder);

/// Single source of truth for the library and playback: queue, seek,
/// shuffle, repeat, favourites, equalizer and sleep timer. The library is
/// populated exclusively from the user's scanned music folders; until a
/// folder is added the queue is empty and [current] is null.
class PhoenixController extends ChangeNotifier {
  PhoenixController({
    LibraryScanFn? scanFn,
    LibraryWatchFn? watchFn,
    // 1.5s debounce: bursts of filesystem events (downloads, OneDrive,
    // antivirus touching files) would otherwise trigger repeated full
    // rescans + shell rebuilds while the user is interacting.
    this.libraryWatchDebounce = const Duration(milliseconds: 1500),
  }) : _scanFn = scanFn ?? LibraryScanner.scanFolders,
       _watchFn = watchFn ?? LibraryScanner.watchFolder {
    // The periodic tick timer starts lazily (see _syncTickTimer) only while
    // playing or a sleep deadline is pending — no 2Hz wakeups while idle.
    // Engine completion is bound lazily via [bindAudioService] so tests can
    // construct PhoenixController before WidgetsFlutterBinding is initialized.
    // Restore equalizer state from settings so it survives restarts.
    _restoreAppearance();
    _restoreEqFromSettings();
    _restoreSearchHistory();
    _restoreLiked();
    _restoreRecentlyPlayed();
    _restoreSessionPending();
    _restoreUserPlaylists();
  }

  /// Connects the audio engine's track-completed callback to queue
  /// advancement. Must be called after `WidgetsFlutterBinding.ensureInitialized`
  /// (i.e. from main.dart), because it touches [AudioService.instance].
  bool _audioBound = false;

  void bindAudioService() {
    if (_audioBound) return;
    _audioBound = true;
    AudioService.instance.onTrackCompleted = (completedSong) {
      if (completedSong == null || completedSong.id != current?.id) return;
      next(automatic: true);
    };
    // Adopt the engine's reported duration as soon as it arrives —
    // including while paused (session restore loads the track paused),
    // where the periodic _tick does not run. See the duration getter.
    AudioService.instance.addListener(_onAudioServiceChange);
  }

  void _onAudioServiceChange() {
    if (_disposed) return;
    final audio = AudioService.instance;
    final cur = current;
    if (cur == null || audio.usingFallback) return;
    if (audio.currentSong?.id != cur.id) return;
    final engineDuration = audio.duration;
    if (engineDuration > Duration.zero && engineDuration != _engineDuration) {
      _engineDuration = engineDuration;
      _engineDurationSongId = cur.id;
      notifyListeners();
    }
  }

  void _restoreEqFromSettings() {
    final s = SettingsService.instance;
    eqEnabled = s.eqEnabled;
    eqBands = List<double>.from(s.eqBands);
    eqBass = s.eqBass;
    bassBoost = s.bassBoost;
    virtualizer = s.virtualizer;
    eqPreset = s.eqPreset;
  }

  /// Restores accent + light/dark mode synchronously at construction so
  /// the very first frame (including mini mode, which skips the splash)
  /// already uses the persisted appearance instead of flashing the
  /// defaults until _initializeServices runs.
  void _restoreAppearance() {
    final s = SettingsService.instance;
    if (!s.initialized) return;
    _accent = s.accent;
    _themeMode = s.themeMode;
  }

  void _restoreSearchHistory() {
    searchHistory
      ..clear()
      ..addAll(SettingsService.instance.searchHistory);
  }

  /// Whether favourites were actually restored from settings. Guards
  /// [_persistLiked] against wiping the stored list with an empty
  /// in-memory set when this controller was created before settings
  /// finished initializing (possible in tests/hosts that pump the
  /// widget tree without awaiting SettingsService.init first).
  bool _likedLoaded = false;

  void _restoreLiked() {
    if (!SettingsService.instance.initialized) return;
    _likedLoaded = true;
    _liked
      ..clear()
      ..addAll(SettingsService.instance.likedSongIds);
  }

  void _persistLiked() {
    if (!_likedLoaded && _liked.isEmpty) return;
    _likedLoaded = true;
    SettingsService.instance.setLikedSongIds(_liked.toList());
  }

  void _restoreRecentlyPlayed() {
    if (!SettingsService.instance.initialized) return;
    _recentlyPlayedLoaded = true;
    _recentlyPlayedIds = SettingsService.instance.recentlyPlayedIds
        .take(maxRecentPlayed)
        .toList();
  }

  void _persistRecentlyPlayed() {
    if (!_recentlyPlayedLoaded && _recentlyPlayedIds.isEmpty) return;
    _recentlyPlayedLoaded = true;
    SettingsService.instance.setRecentlyPlayedIds(_recentlyPlayedIds);
  }

  void _restoreSessionPending() {
    if (!SettingsService.instance.initialized) return;
    _sessionLoaded = true;
    _pendingQueueIds = SettingsService.instance.lastQueueIds;
    _pendingSongId = SettingsService.instance.lastSongId;
    _pendingPositionMs = SettingsService.instance.lastPositionMs;
  }

  void _persistSession({bool throttled = false}) {
    if (throttled) {
      final now = DateTime.now();
      if (_lastSessionSaveAt != null &&
          now.difference(_lastSessionSaveAt!) < const Duration(seconds: 5)) {
        return;
      }
      _lastSessionSaveAt = now;
    }
    if (!_sessionLoaded && _queue.isEmpty && current == null) return;
    _sessionLoaded = true;
    SettingsService.instance.setPlaybackSession(
      queueIds: [for (final s in queue) s.id],
      songId: current?.id,
      positionMs: _position.inMilliseconds,
    );
  }

  /// Restores the persisted session (paused at the saved position) once
  /// the library makes the saved songs resolvable. No-op when playback
  /// already started or nothing was saved.
  void _maybeRestoreSession() {
    if (_sessionRestored) return;
    // Library not scanned yet (e.g. no folders at startup): retry after
    // a later scan instead of consuming the restore.
    if (allSongs.isEmpty && _pendingSongId != null) return;
    _sessionRestored = true;
    if (_queue.isNotEmpty || _pendingSongId == null || _playing) return;
    final byId = {for (final s in allSongs) s.id: s};
    final restoredQueue = [
      for (final id in _pendingQueueIds)
        if (byId[id] != null) byId[id]!,
    ];
    final idx = restoredQueue.indexWhere((s) => s.id == _pendingSongId);
    if (idx < 0) return;
    final song = restoredQueue[idx];
    _queue = restoredQueue;
    _setPlaybackOrderIdentity();
    _index = idx;
    _invalidateQueueView();
    final saved = Duration(milliseconds: _pendingPositionMs);
    _position = saved < song.duration ? saved : Duration.zero;
    _playing = false;
    _lastSleepLabel = null;
    _queueDurationCache = null;
    AudioService.instance.restoreAt(song, _position);
    _syncUpNext();
  }

  /// How long to wait after the last filesystem event before rescanning.
  final Duration libraryWatchDebounce;

  bool _disposed = false;

  // ---------------------------------------------------------------------------
  // Appearance
  // ---------------------------------------------------------------------------

  PhoenixAccent _accent = PhoenixAccent.green;
  ThemeMode _themeMode = ThemeMode.dark;

  PhoenixAccent get accent => _accent;
  ThemeMode get themeMode => _themeMode;

  set accent(PhoenixAccent value) {
    if (_accent == value) return;
    _accent = value;
    SettingsService.instance.setAccent(value);
    notifyListeners();
  }

  set themeMode(ThemeMode value) {
    if (_themeMode == value) return;
    _themeMode = value;
    SettingsService.instance.setThemeMode(value);
    notifyListeners();
  }

  void toggleThemeMode() {
    _themeMode = _themeMode == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    SettingsService.instance.setThemeMode(_themeMode);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Navigation & overlays
  // ---------------------------------------------------------------------------

  int navIndex = 0;
  bool fullPlayerOpen = false;
  bool searchOpen = false;
  int playerTab = 0;

  static const navItems = ['Home', 'Music', 'Playlists', 'Settings'];

  void goTo(int index) {
    if (navIndex == index) return;
    navIndex = index;
    notifyListeners();
  }

  void openPlayer({int tab = 0}) {
    if (current == null) return; // nothing to play yet
    if (fullPlayerOpen && playerTab == tab) return;
    playerTab = tab;
    fullPlayerOpen = true;
    notifyListeners();
  }

  void closePlayer() {
    if (!fullPlayerOpen) return;
    fullPlayerOpen = false;
    notifyListeners();
  }

  void openSearch() {
    if (searchOpen) return;
    searchOpen = true;
    notifyListeners();
  }

  void closeSearch() {
    if (!searchOpen) return;
    searchOpen = false;
    notifyListeners();
  }

  /// Playlist currently opened in the Playlists detail view (shared so
  /// search results can open it too).
  String? openedPlaylistId;

  void openPlaylist(String id) {
    if (openedPlaylistId == id) return;
    openedPlaylistId = id;
    notifyListeners();
  }

  void closeOpenedPlaylist() {
    if (openedPlaylistId == null) return;
    openedPlaylistId = null;
    notifyListeners();
  }

  /// Collection (album/artist/folder) currently opened in the Music
  /// detail view. [kind] is 'album' | 'artist' | 'folder'; [key] is
  /// 'artist\tAlbum' for albums, the artist name for artists, and the
  /// folder path for folders. Shared so Home/Search can open it too.
  ({String kind, String key})? openedCollection;

  void openCollection(String kind, String key) {
    openedCollection = (kind: kind, key: key);
    notifyListeners();
  }

  void closeCollection() {
    if (openedCollection == null) return;
    openedCollection = null;
    notifyListeners();
  }

  /// Recent searches, newest first (persisted in SettingsService).
  final List<String> searchHistory = [];

  void rememberSearch(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    searchHistory.removeWhere(
      (item) => item.toLowerCase() == query.toLowerCase(),
    );
    searchHistory.insert(0, query);
    if (searchHistory.length > 5) searchHistory.removeLast();
    SettingsService.instance.setSearchHistory(List.of(searchHistory));
  }

  void clearSearchHistory() {
    if (searchHistory.isEmpty) return;
    searchHistory.clear();
    SettingsService.instance.setSearchHistory(const []);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  List<Song> _queue = [];
  int _index = 0;
  bool _playing = false;
  Duration _position = Duration.zero;
  double _volume = 0.72;
  bool _muted = false;
  bool _shuffle = false;
  PhoenixRepeatMode _repeat = PhoenixRepeatMode.off;
  double _previousVolume = 0.72;

  /// Last playback failure reported by the audio engine (e.g. unsupported
  /// codec on Windows), shown in the mini/full player instead of silence.
  String? _playbackError;
  String? get playbackError => _playbackError;

  void setPlaybackError(String? message) {
    if (_playbackError == message) return;
    _playbackError = message;
    notifyListeners();
  }

  /// Recently-played memory: song ids, newest first, capped at
  /// [maxRecentPlayed]. Persisted across restarts (ids are file paths);
  /// [recentlyPlayed] resolves them against the current library.
  static const int maxRecentPlayed = 20;
  List<String> _recentlyPlayedIds = [];
  bool _recentlyPlayedLoaded = false;
  List<Song>? _recentlyPlayedResolvedCache;

  // --- Playback session (resume after restart) ---
  List<String> _pendingQueueIds = [];
  String? _pendingSongId;
  int _pendingPositionMs = 0;
  bool _sessionLoaded = false;
  bool _sessionRestored = false;
  DateTime? _lastSessionSaveAt;
  final Set<String> _liked = {};
  final Random _random = Random();

  /// Per-song play counts (Dopamine's PlayCount column). Keyed by song id
  /// because [Song.plays] is immutable scan-time data that never changes;
  /// [_remember] increments this every time a track (re)starts.
  final Map<String, int> _playCounts = {};

  Timer? _timer;
  DateTime? sleepEndsAt;
  bool sleepAtTrackEnd = false;
  static const Duration sleepFade = Duration(seconds: 5);

  // Last sleep-label text actually emitted to the UI. The label is derived
  // live from the wall clock, so without this the countdown text never
  // rebuilds between notifyListeners calls (position ticks deliberately
  // don't notify the whole shell). _tick compares against this cache and
  // only flags a rebuild when the displayed text changes.
  String? _lastSleepLabel;

  /// Playback order as indices into [_queue] (Dopamine's Queue model):
  /// shuffle permutes only this array, never the track list, so next and
  /// previous are always ±1 in playback order — no repeated songs while
  /// shuffling, Previous returns to the song actually heard before, and
  /// unshuffling restores the original order around the current track.
  /// Identity order while shuffle is off. [_index] is a position in this
  /// playback order (i.e. in the displayed [queue]).
  List<int> _playbackOrder = [];
  List<Song>? _queueViewCache;

  void _invalidateQueueView() => _queueViewCache = null;

  void _setPlaybackOrderIdentity() {
    _playbackOrder = List.generate(_queue.length, (i) => i);
  }

  /// Fisher–Yates shuffle of the playback-order indices.
  void _shufflePlaybackOrder() {
    _playbackOrder = List.generate(_queue.length, (i) => i);
    for (var i = _playbackOrder.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = _playbackOrder[i];
      _playbackOrder[i] = _playbackOrder[j];
      _playbackOrder[j] = tmp;
    }
  }

  /// Rebuilds [_playbackOrder] so the displayed queue follows [displayedIds]
  /// (consuming duplicate ids in order), falling back to identity if the
  /// ids cannot be mapped onto the current [_queue].
  void _rebuildPlaybackOrder(List<String> displayedIds) {
    final pool = <String, List<int>>{};
    for (var i = 0; i < _queue.length; i++) {
      pool.putIfAbsent(_queue[i].id, () => []).add(i);
    }
    final order = <int>[];
    for (final id in displayedIds) {
      final available = pool[id];
      if (available != null && available.isNotEmpty) {
        order.add(available.removeAt(0));
      }
    }
    if (order.length != _queue.length) {
      _setPlaybackOrderIdentity();
      return;
    }
    _playbackOrder = order;
  }

  /// Position in playback order of the first occurrence of [songId].
  int _orderPositionOf(String? songId) {
    if (songId == null || _playbackOrder.length != _queue.length) return 0;
    final pos = _playbackOrder.indexWhere(
      (original) => _queue[original].id == songId,
    );
    return pos < 0 ? 0 : pos;
  }

  bool get _hasPlaybackOrder => _playbackOrder.length == _queue.length;

  /// The queue in playback order (shuffled order while shuffle is on).
  List<Song> get queue {
    if (!_hasPlaybackOrder || _playbackOrder.isEmpty) {
      return UnmodifiableListView(_queue);
    }
    final cached = _queueViewCache;
    if (cached != null) return UnmodifiableListView(cached);
    final view = [for (final original in _playbackOrder) _queue[original]];
    _queueViewCache = view;
    return UnmodifiableListView(view);
  }

  int get index => _index;

  /// The track at the head of the queue, or null when the library is empty.
  Song? get current {
    if (_queue.isEmpty) return null;
    final clamped = _index.clamp(0, _queue.length - 1);
    if (_playbackOrder.length == _queue.length && _playbackOrder.isNotEmpty) {
      return _queue[_playbackOrder[clamped]];
    }
    return _queue[clamped];
  }

  bool get isPlaying => _playing;
  Duration get position => _position;

  /// Engine-reported duration for the current track, adopted in [_tick]
  /// once the engine has loaded it. Scanned metadata durations are
  /// estimates for some files (VBR MP3s without Xing frame counts,
  /// misnamed containers), and a wrong estimate makes the timeline
  /// disagree with real playback (e.g. showing double length while
  /// the engine correctly ends the track at its true midpoint).
  String? _engineDurationSongId;
  Duration _engineDuration = Duration.zero;

  Duration get duration {
    final song = current;
    if (song == null) return Duration.zero;
    if (_engineDurationSongId == song.id && _engineDuration > Duration.zero) {
      return _engineDuration;
    }
    return song.duration;
  }

  double get progress => duration.inMilliseconds == 0
      ? 0
      : (_position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  double get volume => _muted ? 0 : _volume;
  bool get isMuted => _muted;
  bool get shuffle => _shuffle;
  set shuffle(bool value) {
    if (_shuffle == value) return;
    _shuffle = value;
    SettingsService.instance.setShuffle(value);
    // Permute only the playback order; the currently playing song keeps
    // playing (its order position is recomputed below).
    final currentId = current?.id;
    if (_queue.isEmpty) {
      _playbackOrder = [];
    } else if (value) {
      _shufflePlaybackOrder();
    } else {
      _setPlaybackOrderIdentity();
    }
    _index = _orderPositionOf(currentId);
    _invalidateQueueView();
    _syncUpNext();
    _persistSession();
    notifyListeners();
  }

  PhoenixRepeatMode get repeat => _repeat;
  set repeat(PhoenixRepeatMode value) {
    if (_repeat == value) return;
    _repeat = value;
    SettingsService.instance.setRepeat(value);
    _syncUpNext();
    notifyListeners();
  }

  /// The last [maxRecentPlayed] played songs, newest first, resolved
  /// against the current library (ids whose files vanished are skipped).
  List<Song> get recentlyPlayed {
    final cached = _recentlyPlayedResolvedCache;
    if (cached != null) return UnmodifiableListView(cached);
    final byId = {for (final song in allSongs) song.id: song};
    final resolved = [
      for (final id in _recentlyPlayedIds)
        if (byId[id] != null) byId[id]!,
    ];
    return UnmodifiableListView(_recentlyPlayedResolvedCache = resolved);
  }

  Set<String> get likedIds => UnmodifiableSetView(_liked);

  bool isCurrent(Song song) => current?.id == song.id;
  bool isLiked(Song song) => _liked.contains(song.id);

  void playSong(Song song, {List<Song>? queue}) {
    _playbackError = null;
    // "Sleep at end of track" applies to the song playing when it was set;
    // manually choosing another song disarms it (see next()).
    sleepAtTrackEnd = false;
    _lastSleepLabel = null;
    if (queue != null && queue.isNotEmpty) {
      _queue = List.of(queue);
      _index = _queue.indexWhere((item) => item.id == song.id);
      if (_index < 0) {
        _queue.add(song);
        _index = _queue.length - 1;
      }
    } else {
      final existing = _queue.indexWhere((item) => item.id == song.id);
      if (existing >= 0) {
        _index = existing;
      } else {
        _queue.add(song);
        _index = _queue.length - 1;
      }
    }
    if (_shuffle) {
      _shufflePlaybackOrder();
    } else {
      _setPlaybackOrderIdentity();
    }
    _index = _orderPositionOf(song.id);
    _invalidateQueueView();
    _position = Duration.zero;
    _playing = true;
    _remember(song);
    _restoreEngineVolume();
    AudioService.instance.playSong(current!);
    _queueDurationCache = null;
    _syncTickTimer();
    notifyListeners();
  }

  void playPlaylist(Playlist playlist, {bool shuffled = false}) {
    if (playlist.songs.isEmpty) return;
    _playbackError = null;
    sleepAtTrackEnd = false;
    _lastSleepLabel = null;
    _queue = List.of(playlist.songs);
    _shuffle = shuffled;
    // Shuffled playback starts at the head of the shuffled playback order
    // (a uniformly random track, without repeats later in the queue).
    if (shuffled) {
      _shufflePlaybackOrder();
    } else {
      _setPlaybackOrderIdentity();
    }
    _invalidateQueueView();
    _index = 0;
    _position = Duration.zero;
    _playing = true;
    _remember(current!);
    _restoreEngineVolume();
    AudioService.instance.playSong(current!);
    _queueDurationCache = null;
    _syncTickTimer();
    notifyListeners();
  }

  void enqueue(Song song, {bool next = false}) {
    _queueDurationCache = null;
    final currentId = current?.id;
    final displayedIds = [for (final queued in queue) queued.id];
    if (_queue.isEmpty) {
      _queue.add(song);
      displayedIds.add(song.id);
      _index = 0;
    } else if (next) {
      // Insert after the current track in the underlying list and right
      // after it in playback order.
      final currentOriginal = _playbackOrder.length == _queue.length
          ? _playbackOrder[_index.clamp(0, _queue.length - 1)]
          : _index;
      _queue.insert(currentOriginal + 1, song);
      displayedIds.insert(_index + 1, song.id);
    } else {
      _queue.add(song);
      displayedIds.add(song.id);
    }
    _rebuildPlaybackOrder(displayedIds);
    _index = _orderPositionOf(currentId);
    _invalidateQueueView();
    _syncUpNext();
    _persistSession();
    notifyListeners();
  }

  /// Removes the track at [index] in playback order (the displayed queue).
  void removeFromQueue(int index) {
    if (_queue.length <= 1) return;
    if (index < 0 || index >= _queue.length) return;
    final wasCurrent = index == _index;
    final currentId = current?.id;
    final displayedIds = [for (final queued in queue) queued.id];
    final originalIndex = _playbackOrder.length == _queue.length
        ? _playbackOrder[index]
        : index;
    _queue.removeAt(originalIndex);
    displayedIds.removeAt(index);
    _rebuildPlaybackOrder(displayedIds);
    _invalidateQueueView();
    _queueDurationCache = null;
    if (wasCurrent) {
      _index = _index.clamp(0, _queue.length - 1);
      _position = Duration.zero;
      _playing = false;
    } else {
      _index = _orderPositionOf(currentId);
    }
    _persistSession();
    _syncTickTimer();
    notifyListeners();
  }

  void togglePlay() {
    if (current == null) return;
    _playbackError = null;
    if (_playing) {
      _playing = false;
      AudioService.instance.pause();
      _persistSession();
    } else {
      if (_position >= duration) _position = Duration.zero;
      _playing = true;
      _remember(current!);
      _restoreEngineVolume();
      AudioService.instance.resume();
    }
    _syncTickTimer();
    notifyListeners();
  }

  void next({bool automatic = false}) {
    if (_queue.isEmpty) return;
    _playbackError = null;
    // Sleep-at-track-end is checked before repeat-one: repeat-one must not
    // silently swallow the sleep request and loop forever.
    if (automatic && sleepAtTrackEnd) {
      _playing = false;
      sleepAtTrackEnd = false;
      _lastSleepLabel = null;
      _position = duration;
      _syncTickTimer();
      notifyListeners();
      return;
    }
    if (automatic && _repeat == PhoenixRepeatMode.one) {
      _position = Duration.zero;
      // The engine sits in its completed state here; resetting only the
      // controller clock left it silent while the UI claimed to play.
      // restart() seeks the engine to zero and plays (or restarts the
      // simulated fallback clock when no real file is loaded).
      _restoreEngineVolume();
      AudioService.instance.restart();
      _syncTickTimer();
      notifyListeners();
      return;
    }
    if (!automatic) {
      // A manual skip disarms "sleep at end of track" — it was promised
      // for the song playing when it was set, not for whatever follows.
      sleepAtTrackEnd = false;
      _lastSleepLabel = null;
    }
    if (!automatic && _queue.length == 1) {
      _position = Duration.zero;
      AudioService.instance.seek(Duration.zero);
      _notifyPositionListeners();
      notifyListeners();
      return;
    }
    if (automatic &&
        _repeat == PhoenixRepeatMode.off &&
        _index == _queue.length - 1) {
      _playing = false;
      _position = duration;
      _syncTickTimer();
      notifyListeners();
      return;
    }
    // Playback order already encodes shuffle (see _playbackOrder), so
    // next is always the following entry — no random jumps, no repeats.
    _index = (_index + 1) % _queue.length;
    _position = Duration.zero;
    _playing = true;
    _remember(current!);
    _restoreEngineVolume();
    AudioService.instance.playSong(current!);
    _syncTickTimer();
    notifyListeners();
  }

  void previous() {
    if (_queue.isEmpty) return;
    _playbackError = null;
    if (_position.inSeconds > 4) {
      // Restart the current song in the engine too — previously only the
      // controller clock reset, so audio kept playing from >4s while the
      // progress bar showed zero (and the fake clock hit the end early).
      _position = Duration.zero;
      AudioService.instance.seek(Duration.zero);
      _persistSession();
      _notifyPositionListeners();
      notifyListeners();
      return;
    }
    // Moving to another track disarms "sleep at end of track" (see next()).
    sleepAtTrackEnd = false;
    _lastSleepLabel = null;
    _index = (_index - 1 + _queue.length) % _queue.length;
    _position = Duration.zero;
    _playing = true;
    _restoreEngineVolume();
    AudioService.instance.playSong(current!);
    _persistSession();
    _syncTickTimer();
    notifyListeners();
  }

  void seek(Duration value) {
    if (current == null) return;
    final millis = value.inMilliseconds.clamp(0, duration.inMilliseconds);
    if (millis == _position.inMilliseconds) return;
    _position = Duration(milliseconds: millis);
    AudioService.instance.seek(_position);
    // Position-only update: notify position listeners, not the whole app.
    // Scrubbing fires this continuously, so a main notifyListeners() here
    // would rebuild the entire shell on every drag tick.
    _notifyPositionListeners();
    // Persist the new position: immediately when paused (deliberate
    // seeks), throttled while playing (scrubbing fires continuously).
    if (_playing) {
      _persistSession(throttled: true);
    } else {
      _persistSession();
    }
  }

  void seekFraction(double fraction) {
    seek(
      Duration(
        milliseconds: (duration.inMilliseconds * fraction.clamp(0.0, 1.0))
            .round(),
      ),
    );
  }

  void toggleShuffle() {
    shuffle = !_shuffle;
  }

  void cycleRepeat() {
    _repeat = switch (_repeat) {
      PhoenixRepeatMode.off => PhoenixRepeatMode.all,
      PhoenixRepeatMode.all => PhoenixRepeatMode.one,
      PhoenixRepeatMode.one => PhoenixRepeatMode.off,
    };
    SettingsService.instance.setRepeat(_repeat);
    notifyListeners();
  }

  void toggleLike(Song song) {
    if (!_liked.remove(song.id)) _liked.add(song.id);
    // Favourites must survive restarts (previously _liked was in-memory
    // only, so every like silently vanished on the next launch).
    _persistLiked();
    _favoritesCache = null;
    _favoritesPlaylistCache = null;
    _smartPlaylistsCache = null;
    notifyListeners();
  }

  void setVolume(double value) {
    final clamped = value.clamp(0.0, 1.0);
    if (clamped == _volume && (clamped == 0) == _muted) return;
    _volume = clamped;
    _muted = _volume == 0;
    AudioService.instance.setVolume(_volume);
    // Volume drags fire continuously; only volume widgets need to rebuild,
    // and persistence is deferred to persistVolume() on drag end.
    _notifyVolumeListeners();
  }

  /// Persists the current volume (call on slider drag end, not per tick).
  void persistVolume() {
    SettingsService.instance.setVolume(_volume);
  }

  void toggleMute() {
    if (_muted) {
      _volume = _previousVolume == 0 ? 0.6 : _previousVolume;
      _muted = false;
    } else {
      _previousVolume = _volume;
      _muted = true;
    }
    SettingsService.instance.setMuted(_muted);
    AudioService.instance.setVolume(_muted ? 0 : _volume);
    _notifyVolumeListeners();
  }

  void _remember(Song song) {
    _playCounts[song.id] = (_playCounts[song.id] ?? 0) + 1;
    _recentlyPlayedIds.remove(song.id);
    _recentlyPlayedIds.insert(0, song.id);
    if (_recentlyPlayedIds.length > maxRecentPlayed) {
      _recentlyPlayedIds.removeLast();
    }
    _persistRecentlyPlayed();
    _recentlyPlayedResolvedCache = null;
    _recentlyPlayedAlbumsCache = null;
    _recentlyPlayedPlaylistCache = null;
    _mostPlayedCache = null;
    _mostPlayedPlaylistCache = null;
    _smartPlaylistsCache = null;
    _persistSession();
  }

  // 200ms engine-poll cadence. The old 500ms (Dopamine's interval)
  // added up to ~500ms of latency to lyric-line highlights: a line
  // whose timestamp had passed only lit up on the next poll. 200ms
  // keeps that delay imperceptible while the poll itself (position
  // read + throttled session persist) stays trivially cheap.
  static const _tickInterval = Duration(milliseconds: 200);

  /// The song automatic advancement would play next, mirroring [next]'s
  /// repeat/sleep/end-of-queue rules without advancing. Null when
  /// playback would stop instead (sleep-at-track-end, repeat-off at the
  /// end of the queue).
  Song? _peekNextSong() {
    if (_queue.isEmpty) return null;
    if (sleepAtTrackEnd) return null;
    if (_repeat == PhoenixRepeatMode.one) return current;
    if (_repeat == PhoenixRepeatMode.off && _index >= _queue.length - 1) {
      return null;
    }
    final displayed = queue;
    return displayed[(_index + 1) % displayed.length];
  }

  /// Keeps the audio engine's gapless/crossfade preload target in sync
  /// with the queue. Called from [_syncTickTimer] (i.e. after every
  /// playback mutation) and from order-affecting setters; the engine
  /// treats repeated calls with the same song as a no-op.
  void _syncUpNext() {
    // Legacy mode needs no engine preload state. Skipping the service
    // entirely also keeps plain unit tests (no widgets binding, hence no
    // AudioPlayer construction) off the audio singleton.
    if (SettingsService.instance.playbackEngine == PlaybackEngine.legacy) {
      return;
    }
    AudioService.instance.setUpNextSong(_peekNextSong());
  }

  /// Restores the engine to the user volume after a sleep fade (the fade
  /// only scales the engine-side value; [_volume] itself never changes).
  void _restoreEngineVolume() {
    AudioService.instance.setVolume(volume);
  }

  void _syncTickTimer() {
    _syncUpNext();
    final needed = _playing || sleepEndsAt != null;
    if (needed && _timer == null) {
      _timer = Timer.periodic(_tickInterval, _tick);
    } else if (!needed && _timer != null) {
      _timer!.cancel();
      _timer = null;
    }
  }

  void _tick(Timer timer) {
    var stateChanged = false;
    var positionDirty = false;

    // Sleep deadline/label first, so expiry is evaluated even on the tick
    // where the (polled) position reaches the end of the track.
    if (sleepEndsAt != null) {
      if (DateTime.now().isAfter(sleepEndsAt!)) {
        sleepEndsAt = null;
        _lastSleepLabel = null;
        _playing = false;
        AudioService.instance.pause();
        stateChanged = true; // Real state change: song ended due to sleep timer
      } else {
        // The countdown label is derived live from the wall clock; rebuild
        // its consumers only when the displayed text actually changes
        // (once per minute, once per second in the final minute).
        final label = sleepLabel;
        if (label != _lastSleepLabel) {
          _lastSleepLabel = label;
          stateChanged = true;
        }
        // Fade the engine volume out over the final seconds (_tick cadence
        // gives ~10 steps). The base [_volume] field is untouched, so
        // cancel/restart paths restore full volume via
        // _restoreEngineVolume().
        final remaining = sleepRemaining;
        if (_playing &&
            remaining != null &&
            remaining <= sleepFade &&
            sleepFade > Duration.zero) {
          final ratio = (remaining.inMilliseconds / sleepFade.inMilliseconds)
              .clamp(0.0, 1.0);
          AudioService.instance.setVolume(volume * ratio);
        }
      }
    }

    if (_playing && _queue.isNotEmpty) {
      // Dopamine-style single clock: pull progress from the engine instead
      // of simulating a second, drifting clock here. The simulated advance
      // remains only for the fallback path (no real file / no plugin),
      // where the engine has no position of its own.
      final audio = AudioService.instance;
      // Adopt the engine's duration for the current track (Media
      // Foundation measures the real stream; scanned metadata is an
      // estimate for some containers). See the duration getter.
      final currentSong = current;
      if (!audio.usingFallback &&
          currentSong != null &&
          audio.currentSong?.id == currentSong.id &&
          audio.duration > Duration.zero &&
          audio.duration != _engineDuration) {
        _engineDuration = audio.duration;
        _engineDurationSongId = currentSong.id;
      }
      final listenedDuration = duration;
      if (!audio.usingFallback &&
          listenedDuration > Duration.zero &&
          audio.duration > Duration.zero &&
          audio.currentSong?.id == current?.id) {
        final enginePosition = audio.position;
        _position = enginePosition < Duration.zero
            ? Duration.zero
            : (enginePosition > listenedDuration
                  ? listenedDuration
                  : enginePosition);
      } else {
        _position += _tickInterval;
      }
      if (listenedDuration > Duration.zero && _position >= listenedDuration) {
        // Reached the end on our clock. Queue advancement remains owned
        // solely by the engine's completion callback ([bindAudioService]
        // → next(automatic)) — firing next() here too would double-skip.
        // Keep the timer syncing so sleep expiry/labels keep evaluating
        // until that callback lands.
        _timer?.cancel();
        _timer = null;
        _notifyPositionListeners();
        notifyListeners();
        _syncTickTimer();
        return;
      }
      positionDirty = true;
      _persistSession(throttled: true);
      // Position updates go ONLY through position listeners, NOT notifyListeners
    }

    // Notify position listeners on every tick, ONLY via position
    // listeners. (This used to be throttled to ~30fps by wall-clock
    // DateTime diffs; with the 200ms tick cadence every tick is
    // already past that interval in real time, and the wall-clock
    // check suppressed all but the first notify inside a single
    // event-loop burst — visible in tests as a stuck lyric line.)
    if (positionDirty) {
      _notifyPositionListeners();
    }

    // ONLY notify main listeners on REAL state changes (not position updates)
    if (stateChanged) {
      notifyListeners();
    }
    _syncTickTimer();
  }

  // Separate notifier for position updates (mini player, progress bars)
  final List<VoidCallback> _positionListeners = [];
  void addPositionListener(VoidCallback listener) {
    // Dedupe: tear-offs of the same method compare equal, so re-subscribing
    // the same widget can never accumulate duplicate callbacks.
    if (!_positionListeners.contains(listener)) {
      _positionListeners.add(listener);
    }
  }

  void removePositionListener(VoidCallback listener) =>
      _positionListeners.remove(listener);
  void _notifyPositionListeners() {
    for (final listener in _positionListeners) {
      listener();
    }
  }

  // Separate notifier for volume changes (volume sliders/icons only), so
  // dragging volume doesn't rebuild the whole shell on every tick.
  final List<VoidCallback> _volumeListeners = [];
  void addVolumeListener(VoidCallback listener) {
    if (!_volumeListeners.contains(listener)) {
      _volumeListeners.add(listener);
    }
  }

  void removeVolumeListener(VoidCallback listener) =>
      _volumeListeners.remove(listener);
  void _notifyVolumeListeners() {
    for (final listener in _volumeListeners) {
      listener();
    }
  }

  // ---------------------------------------------------------------------------
  // Sleep timer
  // ---------------------------------------------------------------------------

  bool get sleepActive => sleepEndsAt != null || sleepAtTrackEnd;

  Duration? get sleepRemaining {
    if (sleepEndsAt == null) return null;
    final remaining = sleepEndsAt!.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  String? get sleepLabel {
    if (sleepAtTrackEnd) return 'End of track';
    final remaining = sleepRemaining;
    if (remaining == null) return null;
    final minutes = remaining.inSeconds ~/ 60;
    final seconds = remaining.inSeconds % 60;
    if (minutes >= 60) {
      return '${remaining.inHours} hr ${minutes % 60} min';
    }
    if (minutes < 1) return '${seconds}s';
    return '$minutes min';
  }

  void startSleepTimer(Duration duration) {
    sleepAtTrackEnd = false;
    sleepEndsAt = DateTime.now().add(duration);
    _lastSleepLabel = sleepLabel;
    _restoreEngineVolume();
    _syncTickTimer();
    notifyListeners();
  }

  void sleepAtEndOfTrack() {
    sleepEndsAt = null;
    sleepAtTrackEnd = true;
    _lastSleepLabel = null;
    _restoreEngineVolume();
    _syncTickTimer();
    notifyListeners();
  }

  void cancelSleepTimer() {
    sleepEndsAt = null;
    sleepAtTrackEnd = false;
    _lastSleepLabel = null;
    _restoreEngineVolume();
    _syncTickTimer();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Equalizer
  // ---------------------------------------------------------------------------

  bool eqEnabled = true;
  bool bassBoost = false;
  bool virtualizer = true;
  double eqBass = 0.55;
  List<double> eqBands = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
  String eqPreset = 'Normal';

  static const eqLabels = ['60', '150', '400', '1K', '2.4K', '15K'];

  static const Map<String, List<double>> eqPresets = {
    'Normal': [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
    'Pop': [0.55, 0.7, 0.45, 0.6, 0.65, 0.55],
    'Rock': [0.68, 0.56, 0.42, 0.55, 0.7, 0.62],
    'Jazz': [0.6, 0.5, 0.56, 0.6, 0.54, 0.5],
    'Classical': [0.6, 0.55, 0.5, 0.56, 0.6, 0.56],
    'Bass': [0.82, 0.72, 0.55, 0.44, 0.38, 0.34],
  };

  // EQ-only notifier: band/bass sliders fire continuously while dragging,
  // so they must not rebuild the whole shell per tick (same pattern as
  // volume). The EQ dialog listens to this; persistence happens on drag end.
  final ValueNotifier<int> _eqVersion = ValueNotifier<int>(0);
  ValueListenable<int> get eqListenable => _eqVersion;
  void _notifyEq() => _eqVersion.value++;

  /// Persists EQ state and applies it to the engine (call on drag end).
  void persistEq() {
    SettingsService.instance.setEqBands(eqBands);
    SettingsService.instance.setEqPreset(eqPreset);
    SettingsService.instance.setEqBass(eqBass);
    AudioService.instance.applyEqualizer(
      enabled: eqEnabled,
      bands: eqBands,
      bass: eqBass,
      bassBoost: bassBoost,
      virtualizer: virtualizer,
    );
  }

  void applyEqPreset(String name) {
    eqPreset = name;
    final preset = eqPresets[name];
    if (preset != null) eqBands = List.of(preset);
    SettingsService.instance.setEqPreset(name);
    SettingsService.instance.setEqBands(eqBands);
    AudioService.instance.applyEqualizer(
      enabled: eqEnabled,
      bands: eqBands,
      bass: eqBass,
      bassBoost: bassBoost,
      virtualizer: virtualizer,
    );
    _notifyEq();
    notifyListeners();
  }

  void setEqBand(int index, double value) {
    eqBands[index] = value.clamp(0.0, 1.0);
    eqPreset = 'Custom';
    _notifyEq();
  }

  void setEqBass(double value) {
    eqBass = value.clamp(0.0, 1.0);
    _notifyEq();
  }

  void setEqEnabled(bool value) {
    eqEnabled = value;
    SettingsService.instance.setEqEnabled(value);
    AudioService.instance.applyEqualizer(
      enabled: eqEnabled,
      bands: eqBands,
      bass: eqBass,
      bassBoost: bassBoost,
      virtualizer: virtualizer,
    );
    _notifyEq();
    notifyListeners();
  }

  void setBassBoost(bool value) {
    bassBoost = value;
    SettingsService.instance.setBassBoost(value);
    AudioService.instance.applyEqualizer(
      enabled: eqEnabled,
      bands: eqBands,
      bass: eqBass,
      bassBoost: bassBoost,
      virtualizer: virtualizer,
    );
    _notifyEq();
    notifyListeners();
  }

  void setVirtualizer(bool value) {
    virtualizer = value;
    SettingsService.instance.setVirtualizer(value);
    AudioService.instance.applyEqualizer(
      enabled: eqEnabled,
      bands: eqBands,
      bass: eqBass,
      bassBoost: bassBoost,
      virtualizer: virtualizer,
    );
    _notifyEq();
    notifyListeners();
  }

  void resetEqualizer() {
    applyEqPreset('Normal');
    eqBass = 0.55;
    bassBoost = false;
    virtualizer = true;
    eqEnabled = true;
    SettingsService.instance.setEqEnabled(true);
    SettingsService.instance.setBassBoost(false);
    SettingsService.instance.setVirtualizer(true);
    persistEq();
    _notifyEq();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Library settings
  // ---------------------------------------------------------------------------

  bool autoScan = true;
  bool miniMode = false;
  List<String> get musicFolders => SettingsService.instance.musicFolders;
  bool crossfade = false;
  bool normalizeVolume = true;

  // --- Local library (scanned folders) -------------------------------------
  // There is no built-in catalogue: [allSongs] contains only tracks found in
  // the user's configured music folders.

  final LibraryScanFn _scanFn;
  final LibraryWatchFn _watchFn;
  List<Song> _localSongs = const [];
  bool _isScanningLibrary = false;
  int _scanGeneration = 0;

  // Live folder watching (active while autoScan is on): filesystem events
  // are batched through a debounce timer into a single rescan, so copying
  // a whole folder doesn't trigger hundreds of scans. Subscriptions are
  // kept per folder and reconciled whenever folders/settings change.
  final Map<String, StreamSubscription<String>> _watchSubs = {};
  Timer? _watchDebounce;

  bool get isWatchingLibrary => _watchSubs.isNotEmpty;

  void _syncLibraryWatcher() {
    if (_disposed) return;
    final folders = musicFolders;
    final shouldWatch = autoScan && !kIsWeb && folders.isNotEmpty;

    for (final folder in _watchSubs.keys.toList()) {
      if (!shouldWatch || !folders.contains(folder)) {
        unawaited(_watchSubs.remove(folder)?.cancel());
      }
    }
    if (!shouldWatch) return;
    for (final folder in folders) {
      if (_watchSubs.containsKey(folder)) continue;
      try {
        _watchSubs[folder] = _watchFn(folder).listen(
          (_) => _onFolderChanged(),
          onError: (_) {},
          cancelOnError: false,
        );
      } catch (_) {
        // Folder unavailable (e.g. fake path in tests): stay unwatched.
      }
    }
  }

  void _onFolderChanged() {
    if (_disposed || !autoScan) return;
    _watchDebounce?.cancel();
    _watchDebounce = Timer(libraryWatchDebounce, () {
      if (!_disposed && autoScan) unawaited(scanLibraryFolders());
    });
  }

  /// Starts (or reconciles) live watching of the configured folders.
  /// Safe to call repeatedly; a no-op while auto-scan is off or on web.
  void startLibraryWatcher() => _syncLibraryWatcher();

  void _stopLibraryWatcher() {
    _watchDebounce?.cancel();
    _watchDebounce = null;
    for (final sub in _watchSubs.values) {
      unawaited(sub.cancel());
    }
    _watchSubs.clear();
  }

  // Derived-collection caches. These getters used to re-scan/sort/group the
  // whole library on every access (and screens access them many times per
  // build), which is the main source of lag with large folders. They are
  // computed once and invalidated only when the library actually changes.
  List<Song>? _allSongsCache;
  List<Album>? _allAlbumsCache;
  List<Artist>? _allArtistsCache;
  List<Song>? _recentlyAddedCache;
  List<Song>? _mostPlayedCache;
  List<Song>? _favoritesCache;
  List<Album>? _recentlyPlayedAlbumsCache;
  final Map<String, Album> _albumByKey = {};
  Playlist? _recentlyPlayedPlaylistCache;
  Playlist? _mostPlayedPlaylistCache;
  Playlist? _favoritesPlaylistCache;
  List<Playlist>? _smartPlaylistsCache;
  Playlist? _dailyMixCache;
  String? _dailyMixDay;
  Duration? _libraryTotalCache;
  Duration? _queueDurationCache;
  final Map<String, List<Song>> _songsInFolderCache = {};

  // Search indexes: lowercased fields computed once per library
  // generation instead of on every keystroke/build.
  List<({Song song, String title, String artist, String album})>?
  _songSearchIndex;
  List<({Album album, String title, String artist})>? _albumSearchIndex;
  List<({Artist artist, String name})>? _artistSearchIndex;

  // User-created playlists. Definitions persist as JSON (song ids are
  // scanned file paths); [userPlaylists] resolves them against the
  // current library on each library generation.
  List<({String id, String title, String description, List<String> songIds})>
  _userPlaylistDefs = [];
  List<Playlist>? _userPlaylistsCache;

  /// Same guard as [_likedLoaded]: never overwrite the stored playlists
  /// with an empty list just because this controller happened to be
  /// constructed before settings were loaded.
  bool _userPlaylistsLoaded = false;

  void _restoreUserPlaylists() {
    if (!SettingsService.instance.initialized) return;
    _userPlaylistsLoaded = true;
    _userPlaylistDefs = SettingsService.decodeUserPlaylists(
      SettingsService.instance.userPlaylistsJson,
    );
  }

  void _persistUserPlaylists() {
    if (!_userPlaylistsLoaded && _userPlaylistDefs.isEmpty) return;
    _userPlaylistsLoaded = true;
    SettingsService.instance.setUserPlaylistsJson(
      SettingsService.encodeUserPlaylists(_userPlaylistDefs),
    );
  }

  /// User-created playlists with tracks resolved against the library.
  List<Playlist> get userPlaylists {
    final cached = _userPlaylistsCache;
    if (cached != null) return cached;
    final byId = {for (final song in allSongs) song.id: song};
    return _userPlaylistsCache = List.unmodifiable([
      for (final def in _userPlaylistDefs)
        Playlist(
          id: def.id,
          title: def.title,
          description: def.description,
          songs: [
            for (final songId in def.songIds)
              if (byId[songId] != null) byId[songId]!,
          ],
        ),
    ]);
  }

  Playlist createUserPlaylist(String name) {
    final trimmed = name.trim();
    // Millisecond timestamp alone collided for rapid successive creates.
    final id =
        'user-${DateTime.now().millisecondsSinceEpoch}-${_random.nextInt(1 << 32).toRadixString(16)}';
    _userPlaylistDefs = [
      (
        id: id,
        title: trimmed.isEmpty ? 'Untitled playlist' : trimmed,
        description: 'Created by you',
        songIds: <String>[],
      ),
      ..._userPlaylistDefs,
    ];
    _userPlaylistsCache = null;
    _persistUserPlaylists();
    notifyListeners();
    return userPlaylists.firstWhere((p) => p.id == id);
  }

  bool isSongInUserPlaylist(String playlistId, String songId) {
    for (final def in _userPlaylistDefs) {
      if (def.id == playlistId) return def.songIds.contains(songId);
    }
    return false;
  }

  void addSongToPlaylist(String playlistId, Song song) {
    final index = _userPlaylistDefs.indexWhere((d) => d.id == playlistId);
    if (index < 0) return;
    final def = _userPlaylistDefs[index];
    if (def.songIds.contains(song.id)) return;
    _userPlaylistDefs = [
      ..._userPlaylistDefs.take(index),
      (
        id: def.id,
        title: def.title,
        description: def.description,
        songIds: [...def.songIds, song.id],
      ),
      ..._userPlaylistDefs.skip(index + 1),
    ];
    _userPlaylistsCache = null;
    _persistUserPlaylists();
    notifyListeners();
  }

  void removeSongFromPlaylist(String playlistId, String songId) {
    final index = _userPlaylistDefs.indexWhere((d) => d.id == playlistId);
    if (index < 0) return;
    final def = _userPlaylistDefs[index];
    if (!def.songIds.contains(songId)) return;
    _userPlaylistDefs = [
      ..._userPlaylistDefs.take(index),
      (
        id: def.id,
        title: def.title,
        description: def.description,
        songIds: [
          for (final id in def.songIds)
            if (id != songId) id,
        ],
      ),
      ..._userPlaylistDefs.skip(index + 1),
    ];
    _userPlaylistsCache = null;
    _persistUserPlaylists();
    notifyListeners();
  }

  void deleteUserPlaylist(String playlistId) {
    final before = _userPlaylistDefs.length;
    _userPlaylistDefs = [
      for (final def in _userPlaylistDefs)
        if (def.id != playlistId) def,
    ];
    if (_userPlaylistDefs.length == before) return;
    if (openedPlaylistId == playlistId) openedPlaylistId = null;
    _userPlaylistsCache = null;
    _persistUserPlaylists();
    notifyListeners();
  }

  /// Tracks matching [query] (case-insensitive) over title/artist/album,
  /// using the cached lowercase index. Empty query returns no results.
  List<Song> searchSongs(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final index = _songSearchIndex ??= [
      for (final song in allSongs)
        (
          song: song,
          title: song.title.toLowerCase(),
          artist: song.artist.toLowerCase(),
          album: song.album.toLowerCase(),
        ),
    ];
    return [
      for (final entry in index)
        if (entry.title.contains(q) ||
            entry.artist.contains(q) ||
            entry.album.contains(q))
          entry.song,
    ];
  }

  List<Album> searchAlbums(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final index = _albumSearchIndex ??= [
      for (final album in allAlbums)
        (
          album: album,
          title: album.title.toLowerCase(),
          artist: album.artist.toLowerCase(),
        ),
    ];
    return [
      for (final entry in index)
        if (entry.title.contains(q) || entry.artist.contains(q)) entry.album,
    ];
  }

  List<Artist> searchArtists(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final index = _artistSearchIndex ??= [
      for (final artist in allArtists)
        (artist: artist, name: artist.name.toLowerCase()),
    ];
    return [
      for (final entry in index)
        if (entry.name.contains(q)) entry.artist,
    ];
  }

  void _invalidateLibraryCaches() {
    _allSongsCache = null;
    _allAlbumsCache = null;
    _allArtistsCache = null;
    _recentlyAddedCache = null;
    _mostPlayedCache = null;
    _favoritesCache = null;
    _recentlyPlayedAlbumsCache = null;
    _recentlyPlayedResolvedCache = null;
    _albumByKey.clear();
    _recentlyPlayedPlaylistCache = null;
    _mostPlayedPlaylistCache = null;
    _favoritesPlaylistCache = null;
    _smartPlaylistsCache = null;
    _dailyMixCache = null;
    _libraryTotalCache = null;
    _songsInFolderCache.clear();
    _songSearchIndex = null;
    _albumSearchIndex = null;
    _artistSearchIndex = null;
    _userPlaylistsCache = null;
  }

  bool get isScanningLibrary => _isScanningLibrary;
  List<Song> get localSongs => UnmodifiableListView(_localSongs);
  int get localSongCount => _localSongs.length;

  /// All scanned local tracks, de-duplicated by id (cached).
  List<Song> get allSongs {
    final cached = _allSongsCache;
    if (cached != null) return cached;
    final seen = <String>{};
    return _allSongsCache = List.unmodifiable([
      for (final song in _localSongs)
        if (seen.add(song.id)) song,
    ]);
  }

  bool get isLibraryEmpty => _localSongs.isEmpty;

  /// Scanned songs whose file lives under [folder] (case-insensitive, cached).
  List<Song> localSongsInFolder(String folder) {
    final key = folder.toLowerCase();
    return _songsInFolderCache.putIfAbsent(
      key,
      () => List.unmodifiable([
        for (final song in _localSongs)
          if (song.filePath != null &&
              _isPathUnderFolder(song.filePath!, folder))
            song,
      ]),
    );
  }

  static bool _isPathUnderFolder(String filePath, String folder) {
    var dir = folder.toLowerCase().replaceAll('/', r'\');
    final path = filePath.toLowerCase().replaceAll('/', r'\');
    if (!dir.endsWith(r'\')) dir = '$dir\\';
    return path.startsWith(dir);
  }

  /// (Re)scans every configured music folder and replaces the local library.
  /// Keeps the current queue intact: tracks still in the library stay in
  /// place, newly discovered tracks are appended. Returns the local songs.
  Future<List<Song>> scanLibraryFolders() async {
    if (_disposed) return _localSongs;
    final folders = musicFolders;
    if (folders.isEmpty || kIsWeb) {
      _syncLibraryWatcher();
      return _localSongs;
    }

    final generation = ++_scanGeneration;
    _isScanningLibrary = true;
    notifyListeners();

    List<ScannedSong> scanned;
    try {
      scanned = await _scanFn(List.of(folders));
    } catch (_) {
      scanned = const [];
    }
    if (generation != _scanGeneration) return _localSongs;

    final seen = <String>{};
    final converted = [
      for (final song in scanned)
        if (seen.add(song.filePath)) song.toSong(_artForScanned(song)),
    ];

    // Dopamine-style album artwork: one embedded cover per album is shared
    // by every track in the album instead of retaining (and decoding) a
    // separate copy of the same image per file. The first track carrying
    // embedded art in each artist+album group provides the shared spec;
    // other tracks drop their duplicate byte reference.
    final albumArt = <String, ArtSpec>{};
    for (final song in converted) {
      final bytes = song.art.imageBytes;
      if (bytes != null && bytes.isNotEmpty) {
        albumArt.putIfAbsent('${song.artist}\t${song.album}', () => song.art);
      }
    }
    if (albumArt.isNotEmpty) {
      for (var i = 0; i < converted.length; i++) {
        final song = converted[i];
        final shared = albumArt['${song.artist}\t${song.album}'];
        if (shared != null && !identical(shared, song.art)) {
          converted[i] = _songWithArt(song, shared);
        }
      }
    }

    // Decorate-sort-undecorate: lowercase keys are computed once per song
    // instead of on every comparison (O(n log n) allocations before).
    final decorated =
        [
          for (final song in converted)
            (
              song: song,
              artist: song.artist.toLowerCase(),
              album: song.album.toLowerCase(),
              title: song.title.toLowerCase(),
              // Known track numbers come first, in order; unknown (0) last.
              track: song.trackNo == 0 ? 1 << 30 : song.trackNo,
            ),
        ]..sort((a, b) {
          final byArtist = a.artist.compareTo(b.artist);
          if (byArtist != 0) return byArtist;
          final byAlbum = a.album.compareTo(b.album);
          if (byAlbum != 0) return byAlbum;
          if (a.track != b.track) return a.track.compareTo(b.track);
          return a.title.compareTo(b.title);
        });
    _localSongs = [for (final entry in decorated) entry.song];
    _invalidateLibraryCaches();
    _maybeRestoreSession();
    _syncQueueWithLibrary();
    _isScanningLibrary = false;
    _syncLibraryWatcher();
    notifyListeners();
    return _localSongs;
  }

  /// Adds [path] to the persisted folders, scans it, and returns how many
  /// new local tracks were indexed.
  Future<int> addMusicFolder(String path) async {
    if (path.trim().isEmpty) return 0;
    await SettingsService.instance.addMusicFolder(path);
    notifyListeners();
    final before = _localSongs.map((s) => s.id).toSet();
    await scanLibraryFolders();
    return _localSongs.where((s) => !before.contains(s.id)).length;
  }

  Future<void> removeMusicFolder(String path) async {
    await SettingsService.instance.removeMusicFolder(path);
    LibraryScanner.pruneFolderCache(path);
    _localSongs = [
      for (final song in _localSongs)
        if (song.filePath == null || !_isPathUnderFolder(song.filePath!, path))
          song,
    ];
    _invalidateLibraryCaches();
    _syncQueueWithLibrary();
    _syncLibraryWatcher();
    notifyListeners();
  }

  /// Reconciles [_queue] with the current library after a scan/removal:
  /// surviving tracks keep their queue order and the current track/index
  /// mapping is preserved; newly added local tracks go to the end.
  void _syncQueueWithLibrary() {
    _queueDurationCache = null;
    _invalidateQueueView();
    if (_queue.isEmpty) {
      _queue = List.of(allSongs);
      _setPlaybackOrderIdentity();
      _index = _queue.isEmpty ? 0 : _index.clamp(0, _queue.length - 1);
      return;
    }
    final currentId = current?.id;
    final displayedIds = [for (final queued in queue) queued.id];
    final libraryIds = allSongs.map((s) => s.id).toSet();
    final retained = [
      for (final song in _queue)
        if (libraryIds.contains(song.id)) song,
    ];
    final retainedIds = retained.map((s) => s.id).toSet();
    final newQueue = [
      ...retained,
      for (final song in _localSongs)
        if (!retainedIds.contains(song.id)) song,
    ];
    if (newQueue.isEmpty) {
      _queue = List.of(allSongs);
      _setPlaybackOrderIdentity();
      _index = 0;
      _position = Duration.zero;
      _playing = false;
      _syncTickTimer();
      return;
    }
    _queue = newQueue;
    _invalidateQueueView();
    // Preserve the previous playback order for surviving tracks (including
    // an active shuffle); newly discovered tracks join at the end.
    final remaining = <String, int>{};
    for (final song in newQueue) {
      remaining[song.id] = (remaining[song.id] ?? 0) + 1;
    }
    final nextDisplayed = <String>[];
    for (final id in displayedIds) {
      final count = remaining[id] ?? 0;
      if (count > 0) {
        nextDisplayed.add(id);
        remaining[id] = count - 1;
      }
    }
    for (final song in newQueue) {
      final count = remaining[song.id] ?? 0;
      if (count > 0) {
        nextDisplayed.add(song.id);
        remaining[song.id] = count - 1;
      }
    }
    _rebuildPlaybackOrder(nextDisplayed);
    _invalidateQueueView();
    final currentIndex = _orderPositionOf(currentId);
    if (currentId != null && newQueue.any((s) => s.id == currentId)) {
      _index = currentIndex;
    } else {
      // The playing track left the library (e.g. its folder was removed).
      _index = 0;
      _position = Duration.zero;
      _playing = false;
    }
    _syncTickTimer();
  }

  static const _scannedArtPalettes = [
    artNightBloom,
    artGoldenHour,
    artSlowMotion,
    artNeonGarden,
    artPaperPlanes,
    artAfterHours,
    artTidal,
    artEchoChamber,
    artLateNight,
    artSunday,
    artFocus,
    artRoadTrip,
  ];

  /// Picks a generated cover for a scanned track, stable per file path.
  /// Embedded picture bytes (when the file carries cover art) take
  /// precedence; the palette still provides the ambient glow colors.
  static ArtSpec _artForScanned(ScannedSong song) {
    var hash = 0;
    for (final unit in song.filePath.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final palette = _scannedArtPalettes[hash % _scannedArtPalettes.length];
    final picture = song.pictureBytes;
    if (picture != null && picture.isNotEmpty) {
      return ArtSpec(
        colors: palette.colors,
        motif: palette.motif,
        seed: hash,
        imageBytes: picture,
      );
    }
    return palette;
  }

  /// Copies [song] with a different [art] (used to share one album cover
  /// across an album's tracks; see scanLibraryFolders). Cover bytes live
  /// only on the shared art spec, so no per-song byte copy is retained.
  static Song _songWithArt(Song song, ArtSpec art) {
    return Song(
      id: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration,
      art: art,
      trackNo: song.trackNo,
      plays: song.plays,
      filePath: song.filePath,
      addedAt: song.addedAt,
      year: song.year,
    );
  }

  void setAutoScan(bool value) {
    if (autoScan == value) return;
    autoScan = value;
    SettingsService.instance.setAutoScan(value);
    if (!value) _stopLibraryWatcher();
    notifyListeners();
    if (value) unawaited(scanLibraryFolders());
  }

  void setMiniMode(bool value) {
    if (miniMode == value) return;
    miniMode = value;
    SettingsService.instance.setMiniMode(value);
    notifyListeners();
  }

  // --- Switch player (playback engine) ---
  // Backed directly by SettingsService (like musicFolders); the legacy
  // [crossfade] field is kept in sync for any existing readers.

  PlaybackEngine get playbackEngine => SettingsService.instance.playbackEngine;

  void setPlaybackEngine(PlaybackEngine value) {
    if (playbackEngine == value) return;
    crossfade = value == PlaybackEngine.crossfade;
    SettingsService.instance.setPlaybackEngine(value);
    _syncUpNext();
    notifyListeners();
  }

  void setCrossfade(bool value) {
    // Legacy toggle kept working: on = crossfade engine, off = legacy.
    if (value) {
      setPlaybackEngine(PlaybackEngine.crossfade);
    } else if (playbackEngine == PlaybackEngine.crossfade) {
      setPlaybackEngine(PlaybackEngine.legacy);
    }
  }

  double get crossfadeSeconds => SettingsService.instance.crossfadeSeconds;

  void setCrossfadeSeconds(double value) {
    if (crossfadeSeconds == value) return;
    SettingsService.instance.setCrossfadeSeconds(value);
    notifyListeners();
  }

  // --- Player background (gradient + corner spotlight image) ---

  PlayerBackgroundMode get playerBackgroundMode =>
      SettingsService.instance.playerBackgroundMode;

  void setPlayerBackgroundMode(PlayerBackgroundMode value) {
    if (playerBackgroundMode == value) return;
    SettingsService.instance.setPlayerBackgroundMode(value);
    notifyListeners();
  }

  int get backgroundGradientPreset =>
      SettingsService.instance.backgroundGradientPreset;

  void setBackgroundGradientPreset(int value) {
    if (backgroundGradientPreset == value) return;
    SettingsService.instance.setBackgroundGradientPreset(value);
    notifyListeners();
  }

  void setNormalize(bool value) {
    if (normalizeVolume == value) return;
    normalizeVolume = value;
    SettingsService.instance.setNormalizeVolume(value);
    notifyListeners();
  }

  // --- Performance mode (full-player visual simplifications) ---

  bool get performanceMode => SettingsService.instance.performanceMode;

  void setPerformanceMode(bool value) {
    if (performanceMode == value) return;
    SettingsService.instance.setPerformanceMode(value);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Derived collections
  // ---------------------------------------------------------------------------

  /// Scanned tracks grouped into albums by artist+album, in library order.
  List<Album> get allAlbums => _allAlbumsCache ??= _buildAllAlbums();

  List<Album> _buildAllAlbums() {
    final byKey = <String, List<Song>>{};
    final order = <String>[];
    for (final song in allSongs) {
      final key = '${song.artist}\t${song.album}';
      if (!byKey.containsKey(key)) {
        byKey[key] = [];
        order.add(key);
      }
      byKey[key]!.add(song);
    }
    final albums = [
      for (final key in order)
        Album(
          title: byKey[key]!.first.album,
          artist: byKey[key]!.first.artist,
          art: byKey[key]!.first.art,
          songs: List.of(byKey[key]!),
          year:
              byKey[key]!.first.year ??
              byKey[key]!.first.addedAt?.year ??
              DateTime.now().year,
        ),
    ];
    _albumByKey
      ..clear()
      ..addEntries(albums.map((a) => MapEntry('${a.artist}\t${a.title}', a)));
    return List.unmodifiable(albums);
  }

  List<Artist> get allArtists =>
      _allArtistsCache ??= List.unmodifiable(buildArtists(allSongs));

  Playlist get recentlyPlayedPlaylist =>
      _recentlyPlayedPlaylistCache ??= Playlist(
        id: 'smart_recent',
        title: 'Recently played',
        description: 'Pick up where you left off.',
        // Snapshot copy: the live unmodifiable view would mutate under
        // consumers when _remember() next updates the backing list.
        songs: List.unmodifiable(List.of(recentlyPlayed)),
        isSmart: true,
      );

  Playlist get mostPlayedPlaylist {
    return _mostPlayedPlaylistCache ??= Playlist(
      id: 'smart_most',
      title: 'Most played',
      description: 'Your heavy rotation, all in one place.',
      songs: _mostPlayedCache ??= List.unmodifiable(
        (List.of(allSongs)..sort((a, b) {
              final byPlays = (_playCounts[b.id] ?? b.plays).compareTo(
                _playCounts[a.id] ?? a.plays,
              );
              return byPlays != 0
                  ? byPlays
                  : a.title.toLowerCase().compareTo(b.title.toLowerCase());
            }))
            .take(10)
            .toList(),
      ),
      isSmart: true,
    );
  }

  Playlist get favoritesPlaylist {
    return _favoritesPlaylistCache ??= Playlist(
      id: 'smart_favorites',
      title: 'Favorites',
      description: 'Every song you have loved.',
      songs: _favoritesCache ??= List.unmodifiable([
        for (final song in allSongs)
          if (_liked.contains(song.id)) song,
      ]),
      isSmart: true,
    );
  }

  List<Playlist> get smartPlaylists {
    return _smartPlaylistsCache ??= List.unmodifiable([
      recentlyPlayedPlaylist,
      mostPlayedPlaylist,
      favoritesPlaylist,
    ]);
  }

  /// A deterministic daily shuffle: the same mix all day (seeded by the
  /// calendar date), a fresh one tomorrow — no timers needed.
  Playlist get dailyMix {
    final now = DateTime.now();
    final dayKey = '${now.year}-${now.month}-${now.day}';
    final cached = _dailyMixCache;
    if (cached != null && _dailyMixDay == dayKey) return cached;
    _dailyMixDay = dayKey;
    final songs = List.of(allSongs);
    if (songs.isNotEmpty) {
      final random = Random(dayKey.hashCode ^ songs.length);
      for (var i = songs.length - 1; i > 0; i--) {
        final j = random.nextInt(i + 1);
        final tmp = songs[i];
        songs[i] = songs[j];
        songs[j] = tmp;
      }
    }
    return _dailyMixCache = Playlist(
      id: 'daily',
      title: 'Daily Mix',
      description: 'A fresh shuffle from your library, picked for today.',
      songs: songs.take(15).toList(),
      isSmart: true,
    );
  }

  List<Album> get recentlyPlayedAlbums {
    final cached = _recentlyPlayedAlbumsCache;
    if (cached != null) return cached;
    allAlbums; // populates _albumByKey
    final seen = <String>{};
    final albums = <Album>[];
    for (final song in recentlyPlayed) {
      if (albums.length >= 8) break;
      final key = '${song.artist}\t${song.album}';
      if (!seen.add(key)) continue;
      final album =
          _albumByKey[key] ??
          Album(
            title: song.album,
            artist: song.artist,
            art: song.art,
            songs: [
              for (final s in allSongs)
                if (s.album == song.album && s.artist == song.artist) s,
            ],
            year: song.year ?? song.addedAt?.year ?? DateTime.now().year,
          );
      albums.add(album);
    }
    return _recentlyPlayedAlbumsCache = List.unmodifiable(albums);
  }

  /// Newest scanned files first (by modified time) — this is what the
  /// home "Recently added" shelf shows.
  List<Song> get recentlyAdded {
    return _recentlyAddedCache ??= List.unmodifiable(
      (List.of(_localSongs)..sort((a, b) {
            final byDate = (b.addedAt ?? DateTime(0)).compareTo(
              a.addedAt ?? DateTime(0),
            );
            if (byDate != 0) return byDate;
            // Stable tie-break for batch-copied files sharing a timestamp
            // (List.sort is not stable, so equal keys could flip on rescan).
            final byTitle = a.title.toLowerCase().compareTo(
              b.title.toLowerCase(),
            );
            if (byTitle != 0) return byTitle;
            return (a.filePath ?? a.id).compareTo(b.filePath ?? b.id);
          }))
          .take(6)
          .toList(),
    );
  }

  /// Total duration of the whole library (cached; was re-folded per build).
  Duration get libraryTotalDuration {
    final cached = _libraryTotalCache;
    if (cached != null) return cached;
    return _libraryTotalCache = allSongs.fold<Duration>(
      Duration.zero,
      (sum, song) => sum + song.duration,
    );
  }

  /// Total duration of the current queue (cached until the queue changes).
  Duration get queueDuration {
    final cached = _queueDurationCache;
    if (cached != null) return cached;
    return _queueDurationCache = _queue.fold<Duration>(
      Duration.zero,
      (sum, song) => sum + song.duration,
    );
  }

  /// A playlist cover made of the first four songs of the playlist.
  List<ArtSpec> coversFor(Playlist playlist) {
    if (playlist.songs.isEmpty) return [artNightBloom];
    return [for (final song in playlist.songs.take(4)) song.art];
  }

  @override
  void dispose() {
    _disposed = true;
    // Last flush of user data: playlist/like writes are fire-and-forget
    // async, so re-issue them during shutdown instead of relying on
    // microtasks that may not run before the process exits. The setters
    // update their in-memory fields synchronously and skip no-op writes.
    _persistUserPlaylists();
    _persistLiked();
    _persistRecentlyPlayed();
    _persistSession();
    _stopLibraryWatcher();
    _timer?.cancel();
    if (_audioBound) {
      AudioService.instance.removeListener(_onAudioServiceChange);
    }
    _eqVersion.dispose();
    super.dispose();
  }
}
