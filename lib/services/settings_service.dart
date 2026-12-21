import 'dart:async';
import 'dart:collection' show UnmodifiableListView;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/phoenix_theme.dart';
import '../state/phoenix_controller.dart';

/// Playback engine implementation (Dopamine's AudioPlayerFactory switch):
/// legacy single player, gapless (next track preloaded), or crossfade
/// (next track faded in/out). Mutually exclusive, crossfade wins.
enum PlaybackEngine { legacy, gapless, crossfade }

/// Full-player background treatment.
enum PlayerBackgroundMode { standard, gradient, solid }

/// Persists user preferences across sessions.
class SettingsService extends ChangeNotifier {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  static const _kThemeMode = 'theme_mode';
  static const _kAccent = 'accent';
  static const _kAutoScan = 'auto_scan';
  static const _kCrossfade = 'crossfade';
  static const _kNormalizeVolume = 'normalize_volume';
  static const _kMusicFolders = 'music_folders';
  static const _kVolume = 'volume';
  static const _kMuted = 'muted';
  static const _kShuffle = 'shuffle';
  static const _kRepeat = 'repeat';
  static const _kEqEnabled = 'eq_enabled';
  static const _kBassBoost = 'bass_boost';
  static const _kVirtualizer = 'virtualizer';
  static const _kEqBands = 'eq_bands';
  static const _kEqPreset = 'eq_preset';
  static const _kEqBass = 'eq_bass';
  static const _kWindowWidth = 'window_width';
  static const _kWindowHeight = 'window_height';
  static const _kWindowX = 'window_x';
  static const _kWindowY = 'window_y';
  static const _kWindowMaximized = 'window_maximized';
  static const _kMiniMode = 'mini_mode';
  static const _kPlaybackEngine = 'playback_engine';
  static const _kCrossfadeSeconds = 'crossfade_seconds';
  static const _kPlayerBackgroundMode = 'player_background_mode';
  static const _kBackgroundGradientPreset = 'background_gradient_preset';
  static const _kUserPlaylistsJson = 'user_playlists_json';
  static const _kLikedSongIds = 'liked_song_ids';
  static const _kRecentlyPlayedIds = 'recently_played_ids';
  static const _kSectionSortsJson = 'section_sorts_json';
  static const _kLastQueueIds = 'last_queue_ids';
  static const _kLastSongId = 'last_song_id';
  static const _kLastPositionMs = 'last_position_ms';
  static const _kSearchHistory = 'search_history';
  static const _kPerformanceMode = 'performance_mode';

  SharedPreferences? _prefs;
  bool _initialized = false;

  // Defaults
  ThemeMode _themeMode = ThemeMode.dark;
  PhoenixAccent _accent = PhoenixAccent.green;
  bool _autoScan = true;
  bool _crossfade = false;
  bool _normalizeVolume = true;
  List<String> _musicFolders = [];
  double _volume = 0.72;
  bool _muted = false;
  bool _shuffle = false;
  PhoenixRepeatMode _repeat = PhoenixRepeatMode.off;
  bool _eqEnabled = true;
  bool _bassBoost = false;
  bool _virtualizer = true;
  List<double> _eqBands = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
  String _eqPreset = 'Normal';
  double _eqBass = 0.55;
  double _windowWidth = 1280;
  double _windowHeight = 720;
  double? _windowX;
  double? _windowY;
  bool _windowMaximized = false;
  bool _miniMode = false;
  bool _performanceMode = false;
  PlaybackEngine _playbackEngine = PlaybackEngine.legacy;
  double _crossfadeSeconds = 5;
  PlayerBackgroundMode _playerBackgroundMode = PlayerBackgroundMode.standard;
  int _backgroundGradientPreset = 0;
  String? _userPlaylistsJson;
  List<String> _likedSongIds = [];
  List<String> _recentlyPlayedIds = [];
  Map<String, int> _sectionSorts = {};
  List<String> _lastQueueIds = [];
  String? _lastSongId;
  int _lastPositionMs = 0;
  List<String> _searchHistory = [];

  // Getters
  ThemeMode get themeMode => _themeMode;
  PhoenixAccent get accent => _accent;
  bool get autoScan => _autoScan;
  bool get crossfade => _crossfade;
  bool get normalizeVolume => _normalizeVolume;
  List<String> get musicFolders => UnmodifiableListView(_musicFolders);
  double get volume => _volume;
  bool get muted => _muted;
  bool get shuffle => _shuffle;
  PhoenixRepeatMode get repeat => _repeat;
  bool get eqEnabled => _eqEnabled;
  bool get bassBoost => _bassBoost;
  bool get virtualizer => _virtualizer;
  List<double> get eqBands => List.unmodifiable(_eqBands);
  String get eqPreset => _eqPreset;
  double get eqBass => _eqBass;
  double get windowWidth => _windowWidth;
  double get windowHeight => _windowHeight;

  /// Last windowed-mode top-left position (physical pixels), if saved.
  double? get windowX => _windowX;
  double? get windowY => _windowY;
  bool get windowMaximized => _windowMaximized;
  bool get miniMode => _miniMode;
  bool get performanceMode => _performanceMode;
  PlaybackEngine get playbackEngine => _playbackEngine;
  double get crossfadeSeconds => _crossfadeSeconds;
  PlayerBackgroundMode get playerBackgroundMode => _playerBackgroundMode;
  int get backgroundGradientPreset => _backgroundGradientPreset;

  /// Persisted user playlists as one JSON string:
  /// `[{"id","title","description","songIds":[...]}]` (song ids are
  /// scanned file paths). Null when none were ever saved.
  String? get userPlaylistsJson => _userPlaylistsJson;

  /// Persisted favourite song ids (scanned file paths), in like order.
  List<String> get likedSongIds => List.unmodifiable(_likedSongIds);

  /// Last playback session for resume-after-restart: queue song ids in
  /// playback order, the current song id and the exact position.
  List<String> get lastQueueIds => List.unmodifiable(_lastQueueIds);
  String? get lastSongId => _lastSongId;
  int get lastPositionMs => _lastPositionMs;

  /// Persisted recently-played song ids, newest first (max 20).
  List<String> get recentlyPlayedIds => List.unmodifiable(_recentlyPlayedIds);
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  bool get initialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();

    _themeMode = ThemeMode.values[_prefs?.getInt(_kThemeMode) ?? 0];
    _accent = PhoenixAccent.values[_prefs?.getInt(_kAccent) ?? 0];
    _autoScan = _prefs?.getBool(_kAutoScan) ?? true;
    _crossfade = _prefs?.getBool(_kCrossfade) ?? false;
    _normalizeVolume = _prefs?.getBool(_kNormalizeVolume) ?? true;
    _musicFolders = _prefs?.getStringList(_kMusicFolders) ?? [];
    _volume = _prefs?.getDouble(_kVolume) ?? 0.72;
    _muted = _prefs?.getBool(_kMuted) ?? false;
    _shuffle = _prefs?.getBool(_kShuffle) ?? false;
    _repeat = PhoenixRepeatMode.values[_prefs?.getInt(_kRepeat) ?? 0];
    _eqEnabled = _prefs?.getBool(_kEqEnabled) ?? true;
    _bassBoost = _prefs?.getBool(_kBassBoost) ?? false;
    _virtualizer = _prefs?.getBool(_kVirtualizer) ?? true;
    _eqBands = (_prefs?.getStringList(_kEqBands) ?? [])
        .map((e) => double.tryParse(e) ?? 0.5)
        .toList();
    if (_eqBands.length != 6) _eqBands = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    _eqPreset = _prefs?.getString(_kEqPreset) ?? 'Normal';
    _eqBass = _prefs?.getDouble(_kEqBass) ?? 0.55;
    _windowWidth = _prefs?.getDouble(_kWindowWidth) ?? 1280;
    _windowHeight = _prefs?.getDouble(_kWindowHeight) ?? 720;
    _windowX = _prefs?.getDouble(_kWindowX);
    _windowY = _prefs?.getDouble(_kWindowY);
    _windowMaximized = _prefs?.getBool(_kWindowMaximized) ?? false;
    _miniMode = _prefs?.getBool(_kMiniMode) ?? false;
    _performanceMode = _prefs?.getBool(_kPerformanceMode) ?? false;
    // Playback engine: migrate the legacy crossfade bool when the new
    // key was never written.
    final engineIndex = _prefs?.getInt(_kPlaybackEngine);
    if (engineIndex != null) {
      _playbackEngine = PlaybackEngine
          .values[engineIndex.clamp(0, PlaybackEngine.values.length - 1)];
    } else {
      _playbackEngine = _crossfade
          ? PlaybackEngine.crossfade
          : PlaybackEngine.legacy;
    }
    _crossfade = _playbackEngine == PlaybackEngine.crossfade;
    _crossfadeSeconds = (_prefs?.getDouble(_kCrossfadeSeconds) ?? 5).clamp(
      1.0,
      20.0,
    );
    final bgModeIndex = _prefs?.getInt(_kPlayerBackgroundMode) ?? 0;
    _playerBackgroundMode = PlayerBackgroundMode
        .values[bgModeIndex.clamp(0, PlayerBackgroundMode.values.length - 1)];
    _backgroundGradientPreset = _prefs?.getInt(_kBackgroundGradientPreset) ?? 0;
    _userPlaylistsJson = _prefs?.getString(_kUserPlaylistsJson);
    _likedSongIds = _prefs?.getStringList(_kLikedSongIds) ?? [];
    _recentlyPlayedIds = _prefs?.getStringList(_kRecentlyPlayedIds) ?? [];
    _sectionSorts = _decodeSectionSorts(_prefs?.getString(_kSectionSortsJson));
    _lastQueueIds = _prefs?.getStringList(_kLastQueueIds) ?? [];
    _lastSongId = _prefs?.getString(_kLastSongId);
    _lastPositionMs = _prefs?.getInt(_kLastPositionMs) ?? 0;
    _searchHistory = _prefs?.getStringList(_kSearchHistory) ?? [];

    _initialized = true;
    notifyListeners();
  }

  // Theme
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    await _prefs?.setInt(_kThemeMode, mode.index);
    notifyListeners();
  }

  Future<void> setAccent(PhoenixAccent accent) async {
    if (_accent == accent) return;
    _accent = accent;
    await _prefs?.setInt(_kAccent, accent.index);
    notifyListeners();
  }

  // Playback settings
  Future<void> setAutoScan(bool value) async {
    if (_autoScan == value) return;
    _autoScan = value;
    await _prefs?.setBool(_kAutoScan, value);
    notifyListeners();
  }

  Future<void> setCrossfade(bool value) async {
    if (_crossfade == value) return;
    _crossfade = value;
    await _prefs?.setBool(_kCrossfade, value);
    notifyListeners();
  }

  /// Sets the playback engine (Dopamine's player switch). Keeps the
  /// legacy [_crossfade] bool in sync for any remaining readers.
  Future<void> setPlaybackEngine(PlaybackEngine value) async {
    if (_playbackEngine == value) return;
    _playbackEngine = value;
    await _prefs?.setInt(_kPlaybackEngine, value.index);
    _crossfade = value == PlaybackEngine.crossfade;
    await _prefs?.setBool(_kCrossfade, _crossfade);
    notifyListeners();
  }

  Future<void> setCrossfadeSeconds(double value) async {
    final clamped = value.clamp(1.0, 20.0);
    if (_crossfadeSeconds == clamped) return;
    _crossfadeSeconds = clamped;
    await _prefs?.setDouble(_kCrossfadeSeconds, clamped);
    notifyListeners();
  }

  Future<void> setNormalizeVolume(bool value) async {
    if (_normalizeVolume == value) return;
    _normalizeVolume = value;
    await _prefs?.setBool(_kNormalizeVolume, value);
    notifyListeners();
  }

  Future<void> setPerformanceMode(bool value) async {
    if (_performanceMode == value) return;
    _performanceMode = value;
    await _prefs?.setBool(_kPerformanceMode, value);
    notifyListeners();
  }

  // Music folders
  Future<void> addMusicFolder(String path) async {
    if (_musicFolders.contains(path)) return;
    _musicFolders = [..._musicFolders, path];
    await _prefs?.setStringList(_kMusicFolders, _musicFolders);
    notifyListeners();
  }

  Future<void> removeMusicFolder(String path) async {
    _musicFolders = _musicFolders.where((p) => p != path).toList();
    await _prefs?.setStringList(_kMusicFolders, _musicFolders);
    notifyListeners();
  }

  Future<void> setMusicFolders(List<String> folders) async {
    _musicFolders = folders;
    await _prefs?.setStringList(_kMusicFolders, folders);
    notifyListeners();
  }

  // Runtime playback state (not persisted across app restarts typically, but we save for session restore)
  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if (_volume == clamped) return;
    _volume = clamped;
    await _prefs?.setDouble(_kVolume, _volume);
    notifyListeners();
  }

  Future<void> setMuted(bool value) async {
    if (_muted == value) return;
    _muted = value;
    await _prefs?.setBool(_kMuted, value);
    notifyListeners();
  }

  Future<void> setShuffle(bool value) async {
    if (_shuffle == value) return;
    _shuffle = value;
    await _prefs?.setBool(_kShuffle, value);
    notifyListeners();
  }

  Future<void> setRepeat(PhoenixRepeatMode value) async {
    if (_repeat == value) return;
    _repeat = value;
    await _prefs?.setInt(_kRepeat, value.index);
    notifyListeners();
  }

  // Equalizer
  Future<void> setEqEnabled(bool value) async {
    if (_eqEnabled == value) return;
    _eqEnabled = value;
    await _prefs?.setBool(_kEqEnabled, value);
    notifyListeners();
  }

  Future<void> setBassBoost(bool value) async {
    if (_bassBoost == value) return;
    _bassBoost = value;
    await _prefs?.setBool(_kBassBoost, value);
    notifyListeners();
  }

  Future<void> setVirtualizer(bool value) async {
    if (_virtualizer == value) return;
    _virtualizer = value;
    await _prefs?.setBool(_kVirtualizer, value);
    notifyListeners();
  }

  Future<void> setEqBands(List<double> bands) async {
    _eqBands = bands.map((e) => e.clamp(0.0, 1.0)).toList();
    await _prefs?.setStringList(
      _kEqBands,
      _eqBands.map((e) => e.toString()).toList(),
    );
    // NOTE: do not force _eqPreset='Custom' here — callers that apply a
    // named preset call setEqPreset() around this, and the async
    // continuation used to overwrite the chosen preset after restart.
    // Manual band edits mark 'Custom' in the controller instead.
    notifyListeners();
  }

  Future<void> setEqPreset(String preset) async {
    if (_eqPreset == preset) return;
    _eqPreset = preset;
    await _prefs?.setString(_kEqPreset, preset);
    notifyListeners();
  }

  Future<void> setEqBass(double value) async {
    _eqBass = value.clamp(0.0, 1.0);
    await _prefs?.setDouble(_kEqBass, _eqBass);
    notifyListeners();
  }

  // Window state
  Future<void> setWindowSize(double width, double height) async {
    _windowWidth = width;
    _windowHeight = height;
    await _prefs?.setDouble(_kWindowWidth, width);
    await _prefs?.setDouble(_kWindowHeight, height);
    // Don't notify for window size changes to avoid rebuild storms
  }

  Future<void> setWindowPosition(double x, double y) async {
    if (_windowX == x && _windowY == y) return;
    _windowX = x;
    _windowY = y;
    await _prefs?.setDouble(_kWindowX, x);
    await _prefs?.setDouble(_kWindowY, y);
    // Don't notify (called from debounced move/resize saves).
  }

  Future<void> setWindowMaximized(bool maximized) async {
    if (_windowMaximized == maximized) return;
    _windowMaximized = maximized;
    await _prefs?.setBool(_kWindowMaximized, maximized);
    notifyListeners();
  }

  // Mini mode
  Future<void> setMiniMode(bool value) async {
    if (_miniMode == value) return;
    _miniMode = value;
    await _prefs?.setBool(_kMiniMode, value);
    notifyListeners();
  }

  // Player background
  Future<void> setPlayerBackgroundMode(PlayerBackgroundMode value) async {
    if (_playerBackgroundMode == value) return;
    _playerBackgroundMode = value;
    await _prefs?.setInt(_kPlayerBackgroundMode, value.index);
    notifyListeners();
  }

  Future<void> setBackgroundGradientPreset(int value) async {
    if (_backgroundGradientPreset == value) return;
    _backgroundGradientPreset = value;
    await _prefs?.setInt(_kBackgroundGradientPreset, value);
    notifyListeners();
  }

  // User playlists (JSON) & search history
  Future<void> setUserPlaylistsJson(String? value) async {
    if (_userPlaylistsJson == value) return;
    _userPlaylistsJson = value;
    if (value == null) {
      await _prefs?.remove(_kUserPlaylistsJson);
    } else {
      await _prefs?.setString(_kUserPlaylistsJson, value);
    }
    notifyListeners();
  }

  /// Encodes user-playlist definitions to the persisted JSON form.
  static String encodeUserPlaylists(
    List<({String id, String title, String description, List<String> songIds})>
    defs,
  ) {
    return jsonEncode([
      for (final d in defs)
        {
          'id': d.id,
          'title': d.title,
          'description': d.description,
          'songIds': d.songIds,
        },
    ]);
  }

  /// Decodes persisted user-playlist definitions; malformed entries are
  /// skipped so one corrupt record cannot wipe the whole library.
  static List<
    ({String id, String title, String description, List<String> songIds})
  >
  decodeUserPlaylists(String? json) {
    if (json == null || json.isEmpty) return [];
    try {
      final decoded = jsonDecode(json);
      if (decoded is! List) return [];
      final defs =
          <
            ({
              String id,
              String title,
              String description,
              List<String> songIds,
            })
          >[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final id = entry['id'];
        final title = entry['title'];
        if (id is! String || title is! String) continue;
        final rawIds = entry['songIds'];
        defs.add((
          id: id,
          title: title,
          description: entry['description'] is String
              ? entry['description'] as String
              : 'Created by you',
          songIds: rawIds is List
              ? [
                  for (final s in rawIds)
                    if (s is String) s,
                ]
              : <String>[],
        ));
      }
      return defs;
    } catch (_) {
      return [];
    }
  }

  /// Persists the favourite song ids (see [likedSongIds]).
  Future<void> setLikedSongIds(List<String> value) async {
    _likedSongIds = List.of(value);
    await _prefs?.setStringList(_kLikedSongIds, _likedSongIds);
    notifyListeners();
  }

  /// Persists the recently-played song ids (see [recentlyPlayedIds]).
  Future<void> setRecentlyPlayedIds(List<String> value) async {
    _recentlyPlayedIds = List.of(value);
    await _prefs?.setStringList(_kRecentlyPlayedIds, _recentlyPlayedIds);
    notifyListeners();
  }

  /// Per-section sort preferences (section key -> option index), e.g.
  /// 'songs', 'albums', 'artists', 'folders', 'album_detail',
  /// 'artist_detail', 'folder_detail', 'playlist_detail',
  /// 'playlists_page'. Persisted as one JSON string so adding sections
  /// never migrates old keys.
  int sortFor(String section) => _sectionSorts[section] ?? 0;

  Future<void> setSortFor(String section, int index) async {
    _sectionSorts[section] = index;
    await _prefs?.setString(_kSectionSortsJson, jsonEncode(_sectionSorts));
    notifyListeners();
  }

  static Map<String, int> _decodeSectionSorts(String? json) {
    if (json == null || json.isEmpty) return {};
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.key is String && e.value is num)
            e.key as String: (e.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  /// Persists the playback session snapshot (see [lastQueueIds]).
  /// Called frequently during playback; no listener notification.
  Future<void> setPlaybackSession({
    required List<String> queueIds,
    required String? songId,
    required int positionMs,
  }) async {
    _lastQueueIds = List.of(queueIds);
    _lastSongId = songId;
    _lastPositionMs = positionMs;
    await _prefs?.setStringList(_kLastQueueIds, _lastQueueIds);
    if (songId == null) {
      await _prefs?.remove(_kLastSongId);
    } else {
      await _prefs?.setString(_kLastSongId, songId);
    }
    await _prefs?.setInt(_kLastPositionMs, positionMs);
  }

  Future<void> setSearchHistory(List<String> value) async {
    _searchHistory = List.of(value);
    await _prefs?.setStringList(_kSearchHistory, _searchHistory);
    notifyListeners();
  }

  /// Reset all settings to defaults.
  Future<void> reset() async {
    await _prefs?.clear();
    _themeMode = ThemeMode.dark;
    _accent = PhoenixAccent.green;
    _autoScan = true;
    _crossfade = false;
    _normalizeVolume = true;
    _musicFolders = [];
    _volume = 0.72;
    _muted = false;
    _shuffle = false;
    _repeat = PhoenixRepeatMode.off;
    _eqEnabled = true;
    _bassBoost = false;
    _virtualizer = true;
    _eqBands = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    _eqPreset = 'Normal';
    _eqBass = 0.55;
    _windowWidth = 1280;
    _windowHeight = 720;
    _windowX = null;
    _windowY = null;
    _windowMaximized = false;
    _miniMode = false;
    _performanceMode = false;
    _playbackEngine = PlaybackEngine.legacy;
    _crossfadeSeconds = 5;
    _playerBackgroundMode = PlayerBackgroundMode.standard;
    _backgroundGradientPreset = 0;
    _userPlaylistsJson = null;
    _likedSongIds = [];
    _recentlyPlayedIds = [];
    _sectionSorts = {};
    _lastQueueIds = [];
    _lastSongId = null;
    _lastPositionMs = 0;
    _searchHistory = [];
    notifyListeners();
  }
}
