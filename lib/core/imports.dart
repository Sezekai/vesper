import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'csvx.dart';
import 'lookup.dart';
import 'net.dart';
import 'settings.dart';

/// One title on another site's list, before it's matched and added.
class ImportItem {
  ImportItem({required this.name, this.media, this.year, this.list = '', this.found, this.cover, this.ref, this.group, this.season, this.status, this.start, this.end, this.rating});
  final String name;

  /// From a log of what you've watched or read ("[W] Dune. S:01/02/25. F:03/02/25. 8/10"):
  /// watch, read or play (to narrow the search), the season, the tab, dates and rating.
  final String? group;
  int? season;
  String? status;
  String? start;
  String? end;
  int? rating;
  bool get logged => status != null;

  /// The type, when the site says (null: guess).
  String? media;
  final int? year;

  /// Which of the site's lists it was on ("Plan to Watch", "to-read").
  final String list;

  /// Already known exactly (AniList entries come with everything).
  Found? found;
  final String? cover;

  /// An id the site gave that a source can look up: 'anilist:123',
  /// 'mal-anime:5114', 'tmdb:movie:550', 'imdb:tt0137523', 'igdb:1942', 'steam:620', 'isbn:978…'.
  final String? ref;

  bool picked = false;
}

/// What a file or account held: its items and where they came from.
class ImportBatch {
  ImportBatch(this.site, this.items, {this.note});
  final String site;
  final List<ImportItem> items;
  final String? note;
  List<String> get lists => {for (final i in items) i.list}.where((l) => l.isNotEmpty).toList();
}

// ---------------------------------------------------------------- AniList (username)

Future<ImportBatch> importAniListUser(String user) async {
  const q = r'''
    query($u: String, $t: MediaType) { MediaListCollection(userName: $u, type: $t) { lists { name isCustomList entries { status media {
      id idMal type format status countryOfOrigin isAdult siteUrl title { romaji english native } synonyms
      startDate { year month day } episodes duration chapters volumes coverImage { extraLarge large } bannerImage genres averageScore
      description(asHtml: false) studios(isMain: true) { nodes { name } } nextAiringEpisode { airingAt episode }
    } } } } }''';
  final items = <ImportItem>[];
  for (final type in ['ANIME', 'MANGA']) {
    Object? r;
    try {
      r = await Net.I.postJson(Uri.parse('https://graphql.anilist.co'), {'query': q, 'variables': {'u': user.trim(), 't': type}});
    } on NetError catch (e) {
      if (e.status == 404) throw NetError('AniList has no user called "${user.trim()}".');
      rethrow;
    }
    final data = (r as Map?)?['data'] as Map?;
    if (data == null || data['MediaListCollection'] == null) {
      final err = (r?['errors'] as List?)?.firstOrNull;
      if (err != null && '${(err as Map)['message']}'.toLowerCase().contains('private')) {
        throw const NetError('That AniList profile is private, so its lists can\'t be read.');
      }
      if (items.isEmpty && type == 'MANGA') throw NetError('AniList has no user called "$user".');
      continue;
    }
    for (final l in ((data['MediaListCollection'] as Map)['lists'] as List? ?? const [])) {
      final listName = '${(l as Map)['name']}';
      for (final e in (l['entries'] as List? ?? const [])) {
        final m = (e as Map)['media'] as Map;
        final f = AniList.parse(m);
        items.add(ImportItem(name: f.name, media: f.media, year: f.year, list: '${type == 'ANIME' ? 'Anime' : 'Manga'}: $listName', found: f, cover: f.cover));
      }
    }
  }
  return ImportBatch('AniList', items);
}

// ---------------------------------------------------------------- files

/// Reads an export file from MyAnimeList, Trakt, Letterboxd, IMDb, Goodreads,
/// or any CSV / text list of names.
Future<ImportBatch> importFile(String path) async {
  final ext = p.extension(path).toLowerCase();
  var bytes = await File(path).readAsBytes();
  if (ext == '.gz') bytes = Uint8List.fromList(gzip.decode(bytes));
  final text = utf8.decode(bytes, allowMalformed: true);
  final name = p.basename(path).toLowerCase();
  if (text.trimLeft().startsWith('<') && text.contains('<myanimelist>')) return _mal(text);
  if (ext == '.json' || text.trimLeft().startsWith('[')) return _trakt(text);
  if (ext == '.csv') {
    final rows = parseCsv(text);
    if (rows.isEmpty) return ImportBatch('File', []);
    final h = [for (final c in rows.first) c.trim().toLowerCase()];
    if (h.contains('letterboxd uri')) return _letterboxd(rows, name);
    if (h.contains('const') && h.contains('title type')) return _imdb(rows);
    if (h.contains('book id') && h.contains('exclusive shelf')) return _goodreads(rows);
    return _genericCsv(rows);
  }
  return textList(text);
}

/// One title per line (bulk add). "Title (2015)" and "Title, 2015" keep the year.
/// A log of what you've finished ("[W] Title. S:21/12/24. F:14/02/25. 8/10")
/// keeps the dates and rating too.
ImportBatch textList(String text) {
  final items = <ImportItem>[];
  var logged = 0;
  for (var line in const LineSplitter().convert(text)) {
    line = line.trim().replaceFirst(RegExp(r'^([-*•·]|\d+[.)])\s*'), '');
    if (line.isEmpty || line.startsWith('#')) continue;
    final log = parseLogLine(line);
    if (log != null) {
      items.add(log);
      if (log.logged || log.group != null) logged++;
      continue;
    }
    final (n, y) = splitYear(line);
    items.add(ImportItem(name: n, year: y));
  }
  // A log: lines that aren't entries (a heading like "Media Consumed") go.
  if (logged > 0 && logged >= items.length / 2) {
    items.removeWhere((i) => !i.logged && i.group == null);
    return ImportBatch('your log', items);
  }
  return ImportBatch('List', items);
}

/// "[W] Beast Games. S:21/12/24. F:14/02/25. 8/10" → the title, watched,
/// started and finished on those days, rated 8. Only a start: in progress.
/// Only a finish: finished (and started) that day. Null when the line has no
/// dates or rating.
ImportItem? parseLogLine(String line) {
  var s = line.trim();
  String? group;
  final tag = RegExp(r'^[\[(]([A-Za-z]{1,2})[\])]\s*').firstMatch(s);
  if (tag != null) {
    group = switch (tag.group(1)!.toUpperCase()) {
      'W' || 'TV' || 'M' || 'A' => 'watch',
      'R' || 'B' || 'LN' || 'WN' => 'read',
      'P' || 'G' => 'play',
      _ => null,
    };
    s = s.substring(tag.end);
  }
  const date = r'(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})';
  String? day(RegExpMatch? m) {
    if (m == null) return null;
    final d = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
    var y = int.parse(m.group(3)!);
    if (y < 100) y += 2000;
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return '$y-${'$mo'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';
  }

  final sm = RegExp(r'\b(?:S|Started|Start)\s*[:=]\s*' + date, caseSensitive: false).firstMatch(s);
  final fm = RegExp(r'\b(?:F|E|Finished|Finish|End|Ended)\s*[:=]\s*' + date, caseSensitive: false).firstMatch(s);
  final rm = RegExp(r'(?:^|[\s.,;])(\d{1,2}(?:\.\d)?)\s*/\s*10\b').allMatches(s).lastOrNull;
  if (sm == null && fm == null && rm == null) {
    // "[W] Something." with nothing else: still from the log, just not finished.
    if (group == null) return null;
    final (n, y) = splitYear(s.replaceFirst(RegExp(r'[\s.,;:–-]+$'), ''));
    return n.isEmpty ? null : ImportItem(name: n, year: y, group: group);
  }
  // The title is what comes before the first date or rating.
  final cut = [sm?.start, fm?.start, rm?.start].whereType<int>().fold<int>(s.length, (a, b) => b < a ? b : a);
  var name = s.substring(0, cut).trim().replaceFirst(RegExp(r'[\s.,;:–-]+$'), '').trim();
  int? season;
  final se = RegExp(r'\s*[:,-]?\s*\b(?:Season|Series)\s*(\d{1,3})\s*$', caseSensitive: false).firstMatch(name);
  if (se != null && se.start > 0) {
    season = int.parse(se.group(1)!);
    name = name.substring(0, se.start).trim();
  }
  if (name.isEmpty) return null;
  final start = day(sm), end = day(fm);
  final rating = rm == null ? null : double.parse(rm.group(1)!).round().clamp(1, 10);
  final (n, y) = splitYear(name);
  return ImportItem(
    name: n,
    year: y,
    group: group,
    season: season,
    status: end == null && start != null ? 'progress' : 'completed',
    start: start ?? end,
    end: end,
    rating: rating,
  );
}

/// "Dune (2021)" → ("Dune", 2021).
(String, int?) splitYear(String s) {
  final m = RegExp(r'^(.*?)[\s,]*[\[(]?((?:19|20)\d\d)[\])]?\s*$').firstMatch(s.trim());
  if (m != null && m.group(1)!.trim().isNotEmpty) return (m.group(1)!.trim(), int.parse(m.group(2)!));
  return (s.trim(), null);
}

ImportBatch _mal(String xml) {
  final items = <ImportItem>[];
  String? tag(String block, String t) {
    final m = RegExp('<$t>(?:<!\\[CDATA\\[)?(.*?)(?:\\]\\]>)?</$t>', dotAll: true).firstMatch(block);
    return m?.group(1)?.trim();
  }

  for (final m in RegExp(r'<anime>(.*?)</anime>', dotAll: true).allMatches(xml)) {
    final b = m.group(1)!;
    final id = tag(b, 'series_animedb_id');
    items.add(ImportItem(name: tag(b, 'series_title') ?? '', media: 'anime', list: 'Anime: ${tag(b, 'my_status') ?? ''}', ref: id == null ? null : 'mal-anime:$id'));
  }
  for (final m in RegExp(r'<manga>(.*?)</manga>', dotAll: true).allMatches(xml)) {
    final b = m.group(1)!;
    final id = tag(b, 'manga_mangadb_id');
    items.add(ImportItem(name: tag(b, 'manga_title') ?? '', media: 'manga', list: 'Manga: ${tag(b, 'my_status') ?? ''}', ref: id == null ? null : 'mal-manga:$id'));
  }
  return ImportBatch('MyAnimeList', items);
}

ImportBatch _trakt(String text) {
  final j = jsonDecode(text);
  final items = <ImportItem>[];
  for (final e in (j is List ? j : (j is Map ? (j['items'] ?? j['watchlist'] ?? const []) as List : const []))) {
    if (e is! Map) continue;
    final type = '${e['type'] ?? ''}';
    final m = (e[type] ?? e['movie'] ?? e['show']) as Map?;
    if (m == null) continue;
    final ids = (m['ids'] as Map?) ?? const {};
    final isMovie = type == 'movie' || e['movie'] != null;
    final tmdb = ids['tmdb'];
    items.add(ImportItem(
      name: '${m['title'] ?? ''}',
      media: isMovie ? 'movie' : 'tv',
      year: (m['year'] as num?)?.toInt(),
      list: 'Watchlist',
      ref: tmdb != null ? 'tmdb:${isMovie ? 'movie' : 'tv'}:$tmdb' : (ids['imdb'] != null ? 'imdb:${ids['imdb']}' : null),
    ));
  }
  return ImportBatch('Trakt', items);
}

ImportBatch _letterboxd(List<List<String>> rows, String fileName) {
  final h = [for (final c in rows.first) c.trim().toLowerCase()];
  final ni = h.indexOf('name'), yi = h.indexOf('year');
  final list = fileName.contains('watchlist') ? 'Watchlist' : fileName.contains('watched') ? 'Watched' : p.basenameWithoutExtension(fileName);
  return ImportBatch('Letterboxd', [
    for (final r in rows.skip(1))
      if (ni >= 0 && ni < r.length && r[ni].trim().isNotEmpty)
        ImportItem(name: r[ni].trim(), media: 'movie', year: yi >= 0 && yi < r.length ? int.tryParse(r[yi]) : null, list: list),
  ]);
}

ImportBatch _imdb(List<List<String>> rows) {
  final h = [for (final c in rows.first) c.trim().toLowerCase()];
  int col(String n) => h.indexOf(n);
  final ci = col('const'), ti = col('title'), tt = col('title type'), yi = col('year');
  String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';
  return ImportBatch('IMDb', [
    for (final r in rows.skip(1))
      if (at(r, ti).isNotEmpty)
        ImportItem(
          name: at(r, ti),
          media: switch (at(r, tt).toLowerCase()) {
            'tv series' || 'tvseries' || 'tv mini series' || 'tvminiseries' || 'tv mini-series' => 'tv',
            'video game' || 'videogame' => 'game',
            _ => 'movie',
          },
          year: int.tryParse(at(r, yi)),
          list: 'Watchlist',
          ref: at(r, ci).startsWith('tt') ? 'imdb:${at(r, ci)}' : null,
        ),
  ]);
}

ImportBatch _goodreads(List<List<String>> rows) {
  final h = [for (final c in rows.first) c.trim().toLowerCase()];
  int col(String n) => h.indexOf(n);
  final ti = col('title'), ai = col('author'), si = col('exclusive shelf'), isbn = col('isbn13'), yi = col('original publication year');
  String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';
  return ImportBatch('Goodreads', [
    for (final r in rows.skip(1))
      if (at(r, ti).isNotEmpty)
        ImportItem(
          name: at(r, ai).isEmpty ? at(r, ti) : '${at(r, ti)} — ${at(r, ai)}',
          media: 'book',
          year: int.tryParse(at(r, yi)),
          list: at(r, si),
          ref: at(r, isbn).replaceAll(RegExp(r'[^0-9X]'), '').length >= 10 ? 'isbn:${at(r, isbn).replaceAll(RegExp(r'[^0-9X]'), '')}' : null,
        ),
  ]);
}

ImportBatch _genericCsv(List<List<String>> rows) {
  final h = [for (final c in rows.first) c.trim().toLowerCase()];
  var ti = h.indexWhere((c) => c == 'title' || c == 'name');
  final hasHeader = ti >= 0;
  if (ti < 0) ti = 0;
  final yi = h.indexWhere((c) => c == 'year' || c == 'release year');
  final mi = h.indexWhere((c) => c == 'type' || c == 'media');
  final li = h.indexWhere((c) => c == 'list' || c == 'shelf' || c == 'status');
  String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';
  return ImportBatch('Spreadsheet', [
    for (final r in rows.skip(hasHeader ? 1 : 0))
      if (at(r, ti).isNotEmpty)
        ImportItem(
          name: splitYear(at(r, ti)).$1,
          year: int.tryParse(at(r, yi)) ?? splitYear(at(r, ti)).$2,
          media: guessMedia(at(r, mi)),
          list: at(r, li),
        ),
  ]);
}

/// "Film", "anime", "Light Novel" → a media id.
String? guessMedia(String s) {
  final l = s.toLowerCase().trim();
  if (l.isEmpty) return null;
  if (l.contains('web')) return 'webnovel';
  if (l.contains('light') || l == 'ln' || l.contains('novel')) return 'lightnovel';
  if (l.contains('anime')) return 'anime';
  if (l.contains('manga') || l.contains('manhwa') || l.contains('manhua')) return 'manga';
  if (l.contains('comic')) return 'comic';
  if (l.contains('game')) return 'game';
  if (l.contains('book')) return 'book';
  if (l.contains('tv') || l.contains('show') || l.contains('series')) return 'tv';
  if (l.contains('film') || l.contains('movie')) return 'movie';
  return null;
}

// ---------------------------------------------------------------- Steam wishlist

/// A Steam profile link (or SteamID) → the games on its wishlist.
Future<ImportBatch> importSteamWishlist(String profile) async {
  var id = profile.trim();
  final m = RegExp(r'steamcommunity\.com/(id|profiles)/([^/?#]+)').firstMatch(id);
  String? vanity;
  if (m != null) {
    if (m.group(1) == 'profiles') {
      id = m.group(2)!;
    } else {
      vanity = m.group(2)!;
    }
  } else if (!RegExp(r'^\d{17}$').hasMatch(id)) {
    vanity = id;
  }
  if (vanity != null) {
    final b = await Net.I.bytes(Uri.parse('https://steamcommunity.com/id/$vanity/?xml=1'));
    final x = utf8.decode(b, allowMalformed: true);
    final sid = RegExp(r'<steamID64>(\d+)</steamID64>').firstMatch(x)?.group(1);
    if (sid == null) throw NetError('Steam has no profile called "$vanity".');
    id = sid;
  }
  final r = await Net.I.getJson(Uri.https('api.steampowered.com', '/IWishlistService/GetWishlist/v1/', {'steamid': id}));
  final apps = [for (final x in ((((r as Map?)?['response'] as Map?)?['items']) as List? ?? const [])) '${(x as Map)['appid']}'];
  if (apps.isEmpty) {
    return ImportBatch('Steam', [], note: 'The wishlist is empty, or private. In Steam, set Game details to Public under Privacy Settings, then try again.');
  }
  final items = <ImportItem>[];
  // Names: IGDB knows Steam's ids (fast); otherwise Steam's store, one by one.
  final names = <String, String>{};
  if (Lookup.I.igdb.ready) {
    try {
      names.addAll(await Lookup.I.igdb.steamNames(apps));
    } catch (_) {}
  }
  for (final a in apps) {
    items.add(ImportItem(name: names[a] ?? '', media: 'game', list: 'Wishlist', ref: 'steam:$a'));
  }
  return ImportBatch('Steam', items);
}

/// A Steam game's name from the store (when IGDB can't say).
Future<String?> steamName(String appId) async {
  final r = await Net.I.getJson(Uri.https('store.steampowered.com', '/api/appdetails', {'appids': appId, 'filters': 'basic'}));
  final d = ((r as Map?)?[appId] as Map?)?['data'] as Map?;
  return d?['name'] as String?;
}

// ---------------------------------------------------------------- matching

/// How alike two titles are, 0–1 (bigrams of the cleaned-up names).
double similarity(String a, String b) {
  String norm(String s) => s.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z0-9À-￿]+'), '');
  final x = norm(a), y = norm(b);
  if (x.isEmpty || y.isEmpty) return 0;
  if (x == y) return 1;
  Set<String> grams(String s) => {for (var i = 0; i < s.length - 1; i++) s.substring(i, i + 2)};
  final ga = grams(x), gb = grams(y);
  if (ga.isEmpty || gb.isEmpty) return 0;
  final inter = ga.intersection(gb).length;
  return 2 * inter / (ga.length + gb.length);
}

/// The best result for a name (and year), with how sure the match is (0–1).
(Found?, double) bestMatch(String name, List<Found> results, {int? year}) {
  Found? best;
  var bestScore = -1.0;
  for (var i = 0; i < results.length; i++) {
    final f = results[i];
    var s = [f.name, ...f.altNames].map((n) => similarity(name, n)).fold<double>(0, (a, b) => a > b ? a : b);
    if (year != null && f.year != null) {
      final gap = (f.year! - year).abs();
      s += gap == 0 ? 0.15 : gap == 1 ? 0.05 : -0.2;
    }
    s -= i * 0.01; // the source's own order counts a little
    if (s > bestScore) {
      bestScore = s;
      best = f;
    }
  }
  return (best, bestScore.clamp(0.0, 1.0));
}

/// Finds the exact title for an item with an id (MAL, IMDb, Steam, ISBN…),
/// or null to fall back to searching by name.
Future<Found?> resolveRef(ImportItem it) async {
  final ref = it.ref;
  if (ref == null) return null;
  final i = ref.indexOf(':');
  final kind = ref.substring(0, i), id = ref.substring(i + 1);
  final lk = Lookup.I;
  switch (kind) {
    case 'anilist':
      return lk.anilist.details(Found(source: 'anilist', sourceId: id, name: it.name, media: it.media ?? 'anime'));
    case 'mal-anime':
    case 'mal-manga':
      return lk.anilist.byMal(int.parse(id), kind == 'mal-anime' ? 'ANIME' : 'MANGA');
    case 'tmdb':
      if (!lk.tmdb.ready) return null;
      if (id.startsWith('tv:')) {
        // The season it says, else a show's first (the others are linked to it).
        return lk.tmdb.season(id.substring(3), it.season ?? 1);
      }
      return lk.tmdb.details(Found(source: 'tmdb', sourceId: id, name: it.name, media: 'movie'));
    case 'imdb':
      if (!lk.tmdb.ready) return null;
      return lk.tmdb.byImdb(id);
    case 'igdb':
      if (!lk.igdb.ready) return null;
      return lk.igdb.details(Found(source: 'igdb', sourceId: id, name: it.name, media: 'game'));
    case 'steam':
      if (!lk.igdb.ready) return null;
      return lk.igdb.bySteam(id);
    case 'isbn':
      return lk.openLibrary.byIsbn(id);
  }
  return null;
}

/// The key a lookup needs for this import, if it isn't set ('' when ready).
String keyNeeded(String? media) {
  final s = Settings.I;
  if ((media == 'movie' || media == 'tv') && s.tmdbKey.trim().isEmpty) return 'TMDB';
  if (media == 'game' && (s.igdbId.trim().isEmpty || s.igdbSecret.trim().isEmpty)) return 'IGDB';
  if (media == 'comic' && s.comicVineKey.trim().isEmpty) return 'Comic Vine';
  return '';
}
