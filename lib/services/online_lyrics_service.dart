import 'dart:convert';
import 'dart:io';

import '../theme/lark_theme.dart';

/// One `.lrc` file found in the phoenix-lyrics repository.
class OnlineLyricMatch {
  const OnlineLyricMatch({required this.path, required this.size});

  /// Repository path, e.g. `Daft Punk - Get Lucky.lrc`.
  final String path;
  final int size;

  String get name => path.split('/').last;
}

/// Searches the public `mmdphoenixa/phoenix-lyrics` GitHub repository
/// for synced lyrics and downloads matches. Read-only and token-free
/// (public repo + raw downloads); results are matched by filename
/// tokens (artist/title words), best matches first.
class OnlineLyricsService {
  const OnlineLyricsService._();

  static const _repo = 'mmdphoenixa/phoenix-lyrics';
  static const _branch = 'main';

  static String get _treeUrl =>
      'https://api.github.com/repos/$_repo/git/trees/$_branch?recursive=1';

  static String _rawUrlFor(String path) =>
      'https://raw.githubusercontent.com/$_repo/$_branch/'
      '${path.split('/').map(Uri.encodeComponent).join('/')}';

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  /// Finds `.lrc` files whose names contain every meaningful word from
  /// [title] and [artist]. Throws on network/HTTP errors.
  static Future<List<OnlineLyricMatch>> search({
    required String title,
    required String artist,
  }) async {
    final client = HttpClient()..userAgent = 'PhoenixPlayer/$kAppVersion';
    try {
      final request = await client.getUrl(Uri.parse(_treeUrl));
      request.headers.set('Accept', 'application/vnd.github+json');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw HttpException('GitHub returned HTTP ${response.statusCode}');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tree = (json['tree'] as List?) ?? const [];

      List<String> tokensOf(String s) =>
          _normalize(s).split(' ').where((t) => t.isNotEmpty).toList();
      final artistTokens = tokensOf(artist);
      final titleTokens = tokensOf(title);
      final queryTokens = {...artistTokens, ...titleTokens}.toList();
      if (queryTokens.isEmpty) return const [];

      final scored = <(int, OnlineLyricMatch)>[];
      for (final entry in tree) {
        final map = entry as Map;
        final path = (map['path'] as String?) ?? '';
        if (!path.toLowerCase().endsWith('.lrc')) continue;
        final fileName = path.split('/').last;
        final norm = _normalize(
          fileName.replaceAll(RegExp(r'\.lrc$', caseSensitive: false), ''),
        );
        if (!queryTokens.every(norm.contains)) continue;
        var score = 0;
        if (artistTokens.isNotEmpty && artistTokens.every(norm.contains)) {
          score += 2;
        }
        if (titleTokens.isNotEmpty && titleTokens.every(norm.contains)) {
          score += 1;
        }
        scored.add((
          score,
          OnlineLyricMatch(
            path: path,
            size: (map['size'] as num?)?.toInt() ?? 0,
          ),
        ));
      }
      scored.sort((a, b) {
        final byScore = b.$1.compareTo(a.$1);
        return byScore != 0 ? byScore : a.$2.path.compareTo(b.$2.path);
      });
      return [for (final s in scored) s.$2];
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the raw `.lrc` contents for a repository [path].
  static Future<String> download(String path) async {
    final client = HttpClient()..userAgent = 'PhoenixPlayer/$kAppVersion';
    try {
      final request = await client.getUrl(Uri.parse(_rawUrlFor(path)));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw HttpException('Download failed (HTTP ${response.statusCode})');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }
}
