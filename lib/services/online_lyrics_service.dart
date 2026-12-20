import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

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

  static final _lyricExtension = RegExp(r'\.(lrc|lrk)$', caseSensitive: false);

  static List<String> _tokensOf(String value) =>
      _normalize(value).split(' ').where((t) => t.isNotEmpty).toList();

  /// Whether [path]'s file name contains every meaningful word from
  /// [title]/[artist] (case/punctuation-insensitive). Both `.lrc` and
  /// `.lrk` files are accepted (some lyric sources ship `.lrk`).
  @visibleForTesting
  static bool matchesQuery(String path, String title, String artist) {
    final lower = path.toLowerCase();
    if (!lower.endsWith('.lrc') && !lower.endsWith('.lrk')) return false;
    final fileName = path.split('/').last;
    final norm = _normalize(fileName.replaceAll(_lyricExtension, ''));
    final query = {..._tokensOf(artist), ..._tokensOf(title)};
    if (query.isEmpty) return false;
    return query.every(norm.contains);
  }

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

      final artistTokens = _tokensOf(artist);
      final titleTokens = _tokensOf(title);
      if (artistTokens.isEmpty && titleTokens.isEmpty) return const [];

      final scored = <(int, OnlineLyricMatch)>[];
      for (final entry in tree) {
        final map = entry as Map;
        final path = (map['path'] as String?) ?? '';
        if (!matchesQuery(path, title, artist)) continue;
        final norm = _normalize(
          path.split('/').last.replaceAll(_lyricExtension, ''),
        );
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
