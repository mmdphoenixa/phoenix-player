import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/services/settings_service.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _folder = r'C:\Music';
const _songPath = r'C:\Music\Artist - Song.mp3';
const _otherPath = r'C:\Music\Artist - Other.mp3';

ScannedSong scanned(String filePath) {
  final title = filePath.split(r'\').last.replaceAll('.mp3', '');
  return ScannedSong(
    id: filePath,
    title: title,
    artist: 'Local Artist',
    album: 'Local Album',
    duration: const Duration(minutes: 3),
    filePath: filePath,
    fileSize: 1024,
    modifiedTime: DateTime(2026, 1, 1),
  );
}

Future<List<ScannedSong>> fakeScan(List<String> folders) async => [
  scanned(_songPath),
  scanned(_otherPath),
];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'music_folders': [_folder],
      'auto_scan': false,
      'liked_song_ids': [_songPath],
      'user_playlists_json': SettingsService.encodeUserPlaylists([
        (
          id: 'seed-1',
          title: 'Seeded Mix',
          description: 'Created by you',
          songIds: [_songPath],
        ),
      ]),
    });
    await SettingsService.instance.init();
  });

  test('playlists and likes are restored from persisted settings', () async {
    final controller = PhoenixController(scanFn: fakeScan);
    addTearDown(controller.dispose);

    await controller.addMusicFolder(_folder);

    final playlist = controller.userPlaylists
        .where((p) => p.id == 'seed-1')
        .toList();
    expect(playlist, hasLength(1));
    expect(playlist.single.songs.map((s) => s.id), contains(_songPath));

    final song = controller.allSongs.firstWhere((s) => s.id == _songPath);
    expect(controller.isLiked(song), isTrue);
    expect(controller.likedIds, contains(_songPath));
  });

  test('like toggles and playlist edits are written to the store', () async {
    final controller = PhoenixController(scanFn: fakeScan);
    addTearDown(controller.dispose);
    await controller.addMusicFolder(_folder);

    final other = controller.allSongs.firstWhere((s) => s.id == _otherPath);
    final song = controller.allSongs.firstWhere((s) => s.id == _songPath);
    controller.toggleLike(other);

    final created = controller.createUserPlaylist('Trip');
    controller.addSongToPlaylist(created.id, song);

    // Writes are fire-and-forget async; give them a chance to land.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('liked_song_ids'), contains(_otherPath));

    final defs = SettingsService.decodeUserPlaylists(
      prefs.getString('user_playlists_json'),
    );
    final trip = defs.where((d) => d.title == 'Trip').toList();
    expect(trip, hasLength(1));
    expect(trip.single.songIds, contains(_songPath));

    // A fresh controller (app restart) sees both.
    final restarted = PhoenixController(scanFn: fakeScan);
    addTearDown(restarted.dispose);
    await restarted.addMusicFolder(_folder);
    expect(restarted.isLiked(other), isTrue);
    final restoredTrip = restarted.userPlaylists
        .where((p) => p.title == 'Trip')
        .toList();
    expect(restoredTrip, hasLength(1));
    expect(restoredTrip.single.songs.map((s) => s.id), contains(_songPath));
  });
}
