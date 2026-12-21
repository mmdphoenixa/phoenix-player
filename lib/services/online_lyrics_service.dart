import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../theme/phoenix_theme.dart';

/// One lyrics record returned by the LRCLIB search API.
class LrcLibMatch {
  const LrcLibMatch({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    required this.durationSeconds,
    required this.syncedLyrics,
    required this.plainLyrics,
  });

  /// Stable LRCLIB record ID.
  final int id;
  final String trackName;
  final String artistName;
  final String albumName;

  /// Track duration in seconds (0 when the record carries none).
  final int durationSeconds;

  /// LRC-formatted synced lyrics, when the record has them.
  final String? syncedLyrics;

  /// Plain unsynced lyrics, when available.
  final String? plainLyrics;

  /// Whether this record carries line-timed lyrics.
  bool get hasSyncedLyrics =>
      syncedLyrics != null && syncedLyrics!.trim().isNotEmpty;

  /// Text to install as the song's `.lrc` sidecar: the synced lyrics
  /// when present, otherwise the plain ones. Null when neither exists
  /// (such records are filtered out during parsing).
  String? get installText {
    if (hasSyncedLyrics) return syncedLyrics;
    final plain = plainLyrics;
    if (plain != null && plain.trim().isNotEmpty) return plain;
    return null;
  }
}

/// Searches the public [LRCLIB](https://lrclib.net/docs) lyrics
/// database (`GET /api/search`) for synced/plain lyrics by track
/// title, artist and album. Read-only and key-free; requests are
/// identified with a descriptive User-Agent per LRCLIB's client
/// requirements, with timeouts, a body-size cap and Retry-After
/// honor on 429. Results keep the server's relevance order;
/// instrumental and lyric-less records are filtered out because
/// there is nothing installable to show for them.
class OnlineLyricsService {
  const OnlineLyricsService._();

  /// Connection/response-header timeout: a hung request must fail into
  /// the caller's error path instead of leaving the search UI waiting
  /// forever. Body reads get the same budget via the join timeout.
  static const _requestTimeout = Duration(seconds: 20);

  /// Upper bound for the search response body (20 records including
  /// lyric texts are well below this).
  static const _maxSearchBytes = 8 * 1024 * 1024;

  static const _searchBaseUrl = 'https://lrclib.net/api/search';

  /// LRCLIB asks every client to identify itself with the app name,
  /// version and a homepage/contact link (identified clients get a
  /// higher rate allowance than generic ones).
  static String get _userAgent =>
      'PhoenixPlayer/$kAppVersion '
      '(https://github.com/mmdphoenixa/phoenix-player)';

  /// Builds the LRCLIB search URI from the (user-editable) title,
  /// artist and album fields: empty fields are omitted entirely
  /// rather than sent blank. LRCLIB requires at least `track_name`
  /// or `q`, so when the title is empty but artist/album are present
  /// they fall back to a single keyword query.
  @visibleForTesting
  static Uri buildSearchUri({
    required String title,
    required String artist,
    required String album,
  }) {
    final t = title.trim();
    final a = artist.trim();
    final al = album.trim();
    final params = <String, String>{};
    if (t.isNotEmpty) params['track_name'] = t;
    if (a.isNotEmpty) params['artist_name'] = a;
    if (al.isNotEmpty) params['album_name'] = al;
    if (t.isEmpty && (a.isNotEmpty || al.isNotEmpty)) {
      params['q'] = [a, al].where((s) => s.isNotEmpty).join(' ');
    }
    return Uri.parse(_searchBaseUrl)
        .replace(queryParameters: params.isEmpty ? null : params);
  }

  /// Parses an LRCLIB `/api/search` response body, preserving the
  /// server's relevance order. Instrumental records and records
  /// without any installable lyric text are skipped.
  @visibleForTesting
  static List<LrcLibMatch> parseSearchResults(String body) {
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      return const [];
    }
    if (decoded is! List) return const [];
    final results = <LrcLibMatch>[];
    for (final entry in decoded) {
      if (entry is! Map) continue;
      if (entry['instrumental'] == true) continue;
      final synced = entry['syncedLyrics'];
      final plain = entry['plainLyrics'];
      final hasSynced = synced is String && synced.trim().isNotEmpty;
      final hasPlain = plain is String && plain.trim().isNotEmpty;
      if (!hasSynced && !hasPlain) continue;
      results.add(
        LrcLibMatch(
          id: (entry['id'] as num?)?.toInt() ?? 0,
          trackName: (entry['trackName'] as String?)?.trim() ?? '',
          artistName: (entry['artistName'] as String?)?.trim() ?? '',
          albumName: (entry['albumName'] as String?)?.trim() ?? '',
          durationSeconds: ((entry['duration'] as num?) ?? 0).round(),
          syncedLyrics: hasSynced ? synced : null,
          plainLyrics: hasPlain ? plain : null,
        ),
      );
    }
    return results;
  }

  /// Searches LRCLIB by title/artist/album (empty fields omitted).
  /// Throws [HttpException] on network/HTTP errors — including a
  /// friendly rate-limit message honoring `Retry-After` on 429 — and
  /// [TimeoutException] on stalls; callers surface both as a failed
  /// search instead of hanging.
  static Future<List<LrcLibMatch>> search({
    required String title,
    required String artist,
    String album = '',
  }) async {
    final uri = buildSearchUri(title: title, artist: artist, album: album);
    if (uri.queryParameters.isEmpty) return const [];
    final body = await _getText(uri);
    return parseSearchResults(body);
  }

  /// GETs [url] as text with timeouts and a body-size cap.
  static Future<String> _getText(Uri url) async {
    final client = HttpClient()..userAgent = _userAgent;
    try {
      final request = await client.getUrl(url).timeout(_requestTimeout);
      request.headers.set('Accept', 'application/json');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode == 429) {
        // LRCLIB requires honoring Retry-After; surface it as a
        // friendly message instead of hammering the API.
        final retryAfter = response.headers.value('retry-after');
        throw HttpException(
          retryAfter != null && retryAfter.isNotEmpty
              ? 'LRCLIB rate limit reached — try again in ${retryAfter}s.'
              : 'LRCLIB rate limit reached — try again shortly.',
        );
      }
      if (response.statusCode != 200) {
        throw HttpException(
          'LRCLIB search failed (HTTP ${response.statusCode})',
        );
      }
      if (response.contentLength > _maxSearchBytes) {
        throw const HttpException('LRCLIB search failed (response too large)');
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);
    } finally {
      client.close(force: true);
    }
  }
}
