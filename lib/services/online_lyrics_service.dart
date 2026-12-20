import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../theme/phoenix_theme.dart';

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

  /// Connection/response-header timeout: a hung request must fail into
  /// the caller's error path instead of leaving the search UI waiting
  /// forever. Body reads get the same budget via the join timeout.
  static const _requestTimeout = Duration(seconds: 20);

  /// Upper bound for the repository-tree JSON (grows with the repo).
  static const _maxTreeBytes = 8 * 1024 * 1024;

  /// Upper bound for one downloaded lyric file (real files are KBs).
  static const _maxLyricsBytes = 2 * 1024 * 1024;

  static String get _treeUrl =>
      'https://api.github.com/repos/$_repo/git/trees/$_branch?recursive=1';

  /// GETs [url] as text with timeouts and a body-size cap. Throws
  /// [HttpException] on HTTP errors/oversized bodies and
  /// [TimeoutException] on stalls — callers surface both as a failed
  /// search/download instead of hanging.
  static Future<String> _getText(
    Uri url, {
    required int maxBytes,
    required String errorLabel,
  }) async {
    final client = HttpClient()..userAgent = 'PhoenixPlayer/$kAppVersion';
    try {
      final request = await client.getUrl(url).timeout(_requestTimeout);
      request.headers.set('Accept', 'application/vnd.github+json');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != 200) {
        throw HttpException('$errorLabel (HTTP ${response.statusCode})');
      }
      if (response.contentLength > maxBytes) {
        throw HttpException('$errorLabel (response too large)');
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);
    } finally {
      client.close(force: true);
    }
  }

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
    final body = await _getText(
      Uri.parse(_treeUrl),
      maxBytes: _maxTreeBytes,
      errorLabel: 'GitHub search failed',
    );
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
        OnlineLyricMatch(path: path, size: (map['size'] as num?)?.toInt() ?? 0),
      ));
    }
    scored.sort((a, b) {
      final byScore = b.$1.compareTo(a.$1);
      return byScore != 0 ? byScore : a.$2.path.compareTo(b.$2.path);
    });
    return [for (final s in scored) s.$2];
  }

  /// Downloads the raw `.lrc` contents for a repository [path].
  static Future<String> download(String path) => _getText(
    Uri.parse(_rawUrlFor(path)),
    maxBytes: _maxLyricsBytes,
    errorLabel: 'Download failed',
  );
}
