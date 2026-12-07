import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'log.dart';

/// A plain-English error from a lookup or download.
class NetError implements Exception {
  const NetError(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Small HTTP helper: JSON in and out, timeouts, and polite retries when a
/// site says "too many requests".
class Net {
  Net._();
  static final Net I = Net._();

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Vesper/1.0 (personal media tracker; github.com/Sezekai/vesper)';

  /// For tests: answers instead of the network. Return null to fall through.
  Future<Object?> Function(String method, Uri uri, Object? body)? fake;

  Future<Object?> getJson(Uri uri, {Map<String, String> headers = const {}}) => _json('GET', uri, headers: headers);

  Future<Object?> postJson(Uri uri, Object? body, {Map<String, String> headers = const {}}) => _json('POST', uri, body: body, headers: headers);

  /// A POST with a plain-text body (IGDB's query language).
  Future<Object?> postText(Uri uri, String body, {Map<String, String> headers = const {}}) => _json('POST', uri, text: body, headers: headers);

  /// A form POST (sign-in tokens).
  Future<Object?> postForm(Uri uri, Map<String, String> fields) =>
      _json('POST', uri, text: Uri(queryParameters: fields).query, headers: {'content-type': 'application/x-www-form-urlencoded'});

  Future<Object?> _json(String method, Uri uri, {Object? body, String? text, Map<String, String> headers = const {}}) async {
    final f = fake;
    if (f != null) {
      final r = await f(method, uri, body ?? text);
      if (r != null) return r;
    }
    for (var attempt = 0;; attempt++) {
      try {
        final req = await _http.openUrl(method, uri).timeout(const Duration(seconds: 25));
        req.headers.set('accept', 'application/json');
        headers.forEach(req.headers.set);
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode(body)));
        } else if (text != null) {
          if (!headers.containsKey('content-type')) req.headers.contentType = ContentType.text;
          req.add(utf8.encode(text));
        }
        final res = await req.close().timeout(const Duration(seconds: 40));
        final s = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 60));
        if (res.statusCode == 429 && attempt < 3) {
          final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? (2 << attempt);
          AppLog.I.fileOnly('${uri.host} asked to slow down; waiting $wait s');
          await Future<void>.delayed(Duration(seconds: wait.clamp(1, 30)));
          continue;
        }
        if (res.statusCode >= 500 && attempt < 2) {
          await Future<void>.delayed(Duration(seconds: 1 + attempt * 2));
          continue;
        }
        if (res.statusCode == 401 || res.statusCode == 403) {
          throw NetError('${_site(uri)} refused the request. Check its key in Settings → Lookup.', status: res.statusCode);
        }
        if (res.statusCode == 404) throw NetError('${_site(uri)} doesn\'t have that.', status: 404);
        if (res.statusCode >= 400) {
          throw NetError('${_site(uri)} answered with an error (${res.statusCode}). ${s.length > 200 ? s.substring(0, 200) : s}', status: res.statusCode);
        }
        if (s.trim().isEmpty) return null;
        return jsonDecode(s);
      } on NetError {
        rethrow;
      } on TimeoutException {
        if (attempt < 1) continue;
        throw NetError('${_site(uri)} took too long to answer.');
      } on SocketException catch (e) {
        if (attempt < 1) continue;
        throw NetError('Couldn\'t reach ${_site(uri)}. Is the internet connected? (${e.message})');
      } on FormatException {
        throw NetError('${_site(uri)} sent something Vesper couldn\'t read.');
      }
    }
  }

  /// Downloads a file's bytes (covers).
  Future<Uint8List> bytes(Uri uri, {Map<String, String> headers = const {}}) async {
    final req = await _http.getUrl(uri).timeout(const Duration(seconds: 25));
    headers.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 40));
    if (res.statusCode >= 400) throw NetError('${_site(uri)} answered with an error (${res.statusCode}).', status: res.statusCode);
    final b = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 60))) {
      b.add(chunk);
    }
    return b.takeBytes();
  }

  static String _site(Uri u) => switch (u.host) {
        'graphql.anilist.co' => 'AniList',
        'api.themoviedb.org' => 'TMDB',
        'api.igdb.com' || 'id.twitch.tv' => 'IGDB',
        'openlibrary.org' => 'Open Library',
        'www.googleapis.com' => 'Google Books',
        'comicvine.gamespot.com' => 'Comic Vine',
        'api.mangaupdates.com' => 'MangaUpdates',
        _ => u.host,
      };
}
