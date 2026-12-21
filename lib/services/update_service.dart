import 'dart:convert';
import 'dart:io';

import '../theme/phoenix_theme.dart';

/// A newer GitHub release found by [UpdateService.checkForUpdate].
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.notes,
    required this.downloadUrl,
    required this.fileName,
  });

  final String version;
  final String notes;
  final String downloadUrl;
  final String fileName;
}

/// Manual (user-triggered) update checks against the GitHub Releases
/// API. Installation runs the regular Inno Setup wizard over the
/// current install (same AppId, user data in %APPDATA% untouched), so
/// updating never loses playlists, likes or history.
class UpdateService {
  static const _latestReleaseUrl =
      'https://api.github.com/repos/mmdphoenixa/phoenix-player/releases/latest';

  /// Connection/response-header timeout for the release check, so a
  /// stalled network fails into the caller's error path instead of
  /// leaving the About screen waiting indefinitely. (The installer
  /// download itself is streamed without a total deadline — only its
  /// connect/header phase is bounded.)
  static const _requestTimeout = Duration(seconds: 20);

  /// Upper bound for the release JSON body.
  static const _maxReleaseJsonBytes = 2 * 1024 * 1024;

  /// Numeric semver-ish comparison ('v1.3.0' vs '1.2.1' → positive).
  static int compareVersions(String a, String b) {
    List<int> parse(String v) => v
        .replaceFirst(RegExp(r'^v'), '')
        .split('.')
        .map(
          (p) =>
              int.tryParse(RegExp(r'^\d+').firstMatch(p)?.group(0) ?? '0') ?? 0,
        )
        .toList();
    final pa = parse(a);
    final pb = parse(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  /// Returns release info when a newer version exists, null when the
  /// running version is current. Throws on network/HTTP errors.
  static Future<UpdateInfo?> checkForUpdate(String currentVersion) async {
    final client = HttpClient()..userAgent = 'PhoenixPlayer/$currentVersion';
    try {
      final request = await client
          .getUrl(Uri.parse(_latestReleaseUrl))
          .timeout(_requestTimeout);
      request.headers.set('Accept', 'application/vnd.github+json');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != 200) {
        throw HttpException('GitHub returned HTTP ${response.statusCode}');
      }
      if (response.contentLength > _maxReleaseJsonBytes) {
        throw const HttpException('GitHub returned an oversized response');
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);
      final json = jsonDecode(body) as Map<String, dynamic>;
      final version = ((json['tag_name'] as String?) ?? '').trim().replaceFirst(
        RegExp(r'^v'),
        '',
      );
      if (version.isEmpty || compareVersions(version, currentVersion) <= 0) {
        return null;
      }
      String? url;
      String? fileName;
      for (final asset in (json['assets'] as List? ?? const [])) {
        final map = asset as Map;
        final name = (map['name'] as String?) ?? '';
        if (name.contains('Setup') && name.toLowerCase().endsWith('.exe')) {
          url = map['browser_download_url'] as String?;
          fileName = name;
          break;
        }
      }
      if (url == null || fileName == null) {
        throw const HttpException(
          'No installer asset found in the latest release.',
        );
      }
      return UpdateInfo(
        version: version,
        notes: ((json['body'] as String?) ?? '').trim(),
        downloadUrl: url,
        fileName: fileName,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the Setup installer to the temp folder, reporting
  /// [onProgress] fractions in [0, 1].
  static Future<File> downloadUpdate(
    UpdateInfo info, {
    required void Function(double fraction) onProgress,
  }) async {
    final dir = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}phoenix_update',
    )..createSync(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}${info.fileName}');
    final client = HttpClient()..userAgent = 'PhoenixPlayer/$kAppVersion';
    IOSink? sink;
    try {
      final request = await client
          .getUrl(Uri.parse(info.downloadUrl))
          .timeout(_requestTimeout);
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != 200) {
        throw HttpException('Download failed (HTTP ${response.statusCode})');
      }
      sink = file.openWrite();
      var received = 0;
      final total = response.contentLength;
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress(received / total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return file;
    } catch (_) {
      // Ensure the sink never leaks on a failed transfer, and drop the
      // partial installer so it can't be mistaken for a complete one.
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Opens the downloaded Setup wizard (detached). The caller exits the
  /// app right after so the wizard can replace files freely (it also
  /// closes running instances itself via Restart Manager).
  static Future<void> startInstaller(File setup) async {
    await Process.start(setup.path, const [], mode: ProcessStartMode.detached);
  }
}
