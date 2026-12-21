import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'csvx.dart';
import 'dates.dart';
import 'imports.dart';
import 'lookup.dart';
import 'model.dart';
import 'net.dart';

/// The sites you can bring everything over from, once.
const importSites = {
  'imdb': 'IMDb',
  'letterboxd': 'Letterboxd',
  'serializd': 'Serializd',
  'backloggd': 'Backloggd',
  'anilist': 'AniList',
};

/// A date a title was finished (or started), and where it came from.
class DateChoice {
  const DateChoice(this.label, {this.start, this.end, this.rank = 5});
  final String label;
  final String? start;
  final String? end;

  /// Lower is better: a diary date beats a check-in, which beats the day it was rated.
  final int rank;
  @override
  bool operator ==(Object other) => other is DateChoice && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(start, end);
}

/// Everything one site knows about one title: its tab, dates, rating, rewatches.
class SiteEntry extends ImportItem {
  SiteEntry({
    required this.site,
    required this.key,
    required super.name,
    super.media,
    super.year,
    super.found,
    super.cover,
    super.ref,
    super.group,
    super.season,
    super.status,
    super.rating,
    super.list = '',
  });

  /// Which site, and the title's own id there (or its name and year).
  final String site;
  final String key;
  String get memoKey => '$site:$key';

  /// Dates it was finished or started (diary entries, check-ins, the day rated).
  final List<DateChoice> dates = [];

  /// Earlier watches or reads (rewatches), oldest first.
  final List<Run> runs = [];
  int? progress;
  String? note;
  String? platform;

  /// Where it was on the site ("Watchlist", "Ratings", "Diary"…).
  final Set<String> lists = {};
}

/// What a site's files (or account) held.
class SiteBatch {
  SiteBatch(this.site, this.entries, {this.note, this.files = const []});
  final String site;
  final List<SiteEntry> entries;
  final String? note;
  final List<String> files;
}

String _day(int y, int m, int d) => '$y-${'$m'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';

/// "2024-03-05", "2024-03-05T…", "05/03/2024", "Mar 5, 2024" → "2024-03-05".
String? anyDate(String? s) {
  if (s == null) return null;
  final t = s.trim();
  if (t.isEmpty) return null;
  var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(t);
  if (m != null) return _day(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  m = RegExp(r'^(\d{1,2})[/.](\d{1,2})[/.](\d{4})').firstMatch(t);
  if (m != null) return _day(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
  const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
  m = RegExp(r'([A-Za-z]{3})[a-z]*\.?\s+(\d{1,2}),?\s+(\d{4})').firstMatch(t);
  if (m != null) {
    final mo = months.indexOf(m.group(1)!.toLowerCase());
    if (mo >= 0) return _day(int.parse(m.group(3)!), mo + 1, int.parse(m.group(2)!));
  }
  m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\.?\s+(\d{4})').firstMatch(t);
  if (m != null) {
    final mo = months.indexOf(m.group(2)!.toLowerCase());
    if (mo >= 0) return _day(int.parse(m.group(3)!), mo + 1, int.parse(m.group(1)!));
  }
  final ms = int.tryParse(t);
  if (ms != null && ms > 100000000) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms > 100000000000 ? ms : ms * 1000);
    return _day(dt.year, dt.month, dt.day);
  }
  return null;
}

/// A rating out of 10 from "4.5" (of 5), "8", "8/10", "85" (of 100), "★★★½".
int? anyRating(String? s, {int outOf = 0}) {
  if (s == null) return null;
  final t = s.trim();
  if (t.isEmpty) return null;
  if (t.contains('★')) {
    final v = '★'.allMatches(t).length + (t.contains('½') ? 0.5 : 0);
    return (v * 2).round().clamp(1, 10);
  }
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(?:/\s*(\d+))?').firstMatch(t);
  if (m == null) return null;
  final v = double.parse(m.group(1)!);
  if (v <= 0) return null;
  final of = m.group(2) != null ? int.parse(m.group(2)!) : (outOf > 0 ? outOf : (v > 10 ? 100 : 10));
  return (v / of * 10).round().clamp(1, 10);
}

// ---------------------------------------------------------------- reading files

/// The files (and .zip exports) for a site → its entries, merged by title.
Future<SiteBatch> readSiteFiles(String site, List<String> paths) async {
  final files = <(String, String)>[]; // (name, text)
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    if (p.extension(path).toLowerCase() == '.zip') {
      final zip = ZipDecoder().decodeBytes(bytes);
      for (final f in zip.files) {
        if (!f.isFile) continue;
        final ext = p.extension(f.name).toLowerCase();
        if (ext == '.csv' || ext == '.json') files.add((f.name, utf8.decode(f.content, allowMalformed: true)));
      }
    } else {
      final b = p.extension(path).toLowerCase() == '.gz' ? Uint8List.fromList(gzip.decode(bytes)) : bytes;
      files.add((p.basename(path), utf8.decode(b, allowMalformed: true).replaceFirst('\uFEFF', '')));
    }
  }
  final out = <String, SiteEntry>{};
  for (final (name, text) in files) {
    // The Serializd exporter's untouched copy of what the site sent: kept for checking, not imported.
    if (RegExp(r'-raw\.json$', caseSensitive: false).hasMatch(name)) continue;
    final rows = name.toLowerCase().endsWith('.json') ? _jsonRows(text) : parseCsv(text);
    if (rows.length < 2) continue;
    switch (site) {
      case 'imdb':
        _imdbFile(name, rows, out);
      case 'letterboxd':
        _letterboxdFile(name, rows, out);
      default:
        _genericFile(site, name, rows, out);
    }
  }
  final entries = out.values.toList();
  for (final e in entries) {
    _settle(e);
  }
  return SiteBatch(site, entries, files: [for (final f in files) f.$1]);
}

/// JSON (a list of objects, or an object holding one) → rows with a header.
List<List<String>> _jsonRows(String text) {
  Object? j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    return const [];
  }
  List? list;
  if (j is List) {
    list = j;
  } else if (j is Map) {
    list = j.values.whereType<List>().fold<List?>(null, (a, b) => a == null || b.length > a.length ? b : a);
  }
  if (list == null || list.isEmpty) return const [];
  Map<String, String> flat(Object? o, [String pre = '']) {
    final m = <String, String>{};
    if (o is Map) {
      o.forEach((k, v) {
        final key = pre.isEmpty ? '$k' : '$pre.$k';
        if (v is Map) {
          m.addAll(flat(v, key));
        } else if (v is List) {
          m[key] = v.map((x) => x is Map ? (x['name'] ?? x['title'] ?? '') : x).join(', ');
        } else if (v != null) {
          m[key] = '$v';
        }
      });
    }
    return m;
  }

  final maps = [for (final o in list) flat(o)];
  final keys = <String>{for (final m in maps) ...m.keys}.toList();
  return [keys, for (final m in maps) [for (final k in keys) m[k] ?? '']];
}

/// Columns by name (case-insensitive), first match wins.
class _Cols {
  _Cols(List<String> header) : h = [for (final c in header) c.trim().toLowerCase()];
  final List<String> h;
  int of(List<String> names) {
    for (final n in names) {
      final i = h.indexOf(n);
      if (i >= 0) return i;
    }
    for (final n in names) {
      final i = h.indexWhere((c) => c.endsWith('.$n') || c.replaceAll('_', ' ') == n);
      if (i >= 0) return i;
    }
    return -1;
  }
}

String _at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';

SiteEntry _get(Map<String, SiteEntry> out, String site, String key, SiteEntry Function() make) => out.putIfAbsent(key, make);

// ---- IMDb: ratings.csv, watchlist.csv, check-ins and any other list export.
void _imdbFile(String file, List<List<String>> rows, Map<String, SiteEntry> out) {
  final c = _Cols(rows.first);
  final ci = c.of(['const']), ti = c.of(['title']), tt = c.of(['title type']), yi = c.of(['year']);
  final ri = c.of(['your rating', 'you rated']), dr = c.of(['date rated']), cr = c.of(['created']);
  final name = file.toLowerCase();
  final kind = ri >= 0 && name.contains('rating')
      ? 'Ratings'
      : name.contains('check')
          ? 'Check-ins'
          : name.contains('watchlist')
              ? 'Watchlist'
              : ri >= 0 && cr < 0
                  ? 'Ratings'
                  : p.basenameWithoutExtension(file);
  for (final r in rows.skip(1)) {
    final id = _at(r, ci);
    if (!id.startsWith('tt')) continue;
    final type = _at(r, tt).toLowerCase();
    final media = type.contains('game') ? 'game' : (type.contains('series') || type.contains('episode') ? 'tv' : 'movie');
    final e = _get(out, 'imdb', id, () => SiteEntry(site: 'imdb', key: id, name: _at(r, ti), media: media, year: int.tryParse(_at(r, yi)), ref: 'imdb:$id', group: 'watch'));
    e.lists.add(kind);
    final rating = int.tryParse(_at(r, ri));
    if (rating != null && rating > 0) e.rating ??= rating;
    if (kind == 'Ratings') {
      final d = anyDate(_at(r, dr));
      if (d != null) e.dates.add(DateChoice('the day you rated it on IMDb', end: d, rank: 8));
    } else if (kind == 'Check-ins') {
      final d = anyDate(_at(r, cr));
      if (d != null) e.dates.add(DateChoice('your IMDb check-in', end: d, rank: 4));
    }
  }
}

// ---- Letterboxd: the export .zip (diary, watched, ratings, watchlist, reviews).
void _letterboxdFile(String file, List<List<String>> rows, Map<String, SiteEntry> out) {
  final c = _Cols(rows.first);
  final ni = c.of(['name']), yi = c.of(['year']), ri = c.of(['rating']), di = c.of(['date']), wi = c.of(['watched date']), re = c.of(['rewatch']);
  final rv = c.of(['review']);
  if (ni < 0) return;
  final base = p.basenameWithoutExtension(file).toLowerCase();
  // Lists and likes don't say you watched them.
  if (file.contains('/') && !file.toLowerCase().startsWith('deleted')) {
    if (!RegExp(r'^(diary|watched|ratings|watchlist|reviews)\.csv$').hasMatch(p.basename(file).toLowerCase())) return;
  }
  final kind = switch (base) { 'diary' => 'Diary', 'watched' => 'Watched', 'ratings' => 'Ratings', 'watchlist' => 'Watchlist', 'reviews' => 'Reviews', _ => base };
  for (final r in rows.skip(1)) {
    final n = _at(r, ni);
    if (n.isEmpty) continue;
    final y = int.tryParse(_at(r, yi));
    final key = '${normTitle(n)}|${y ?? ''}';
    final e = _get(out, 'letterboxd', key, () => SiteEntry(site: 'letterboxd', key: key, name: n, media: 'movie', year: y, group: 'watch'));
    e.lists.add(kind);
    final rating = anyRating(_at(r, ri), outOf: 5);
    if (rating != null && (kind == 'Ratings' || e.rating == null)) e.rating = rating;
    final watched = anyDate(_at(r, wi));
    if (kind == 'Diary' && watched != null) {
      e.dates.add(DateChoice('your Letterboxd diary', end: watched, rank: 1));
      if (_at(r, re).toLowerCase() == 'yes') e.progress = (e.progress ?? 0) + 1; // counted below
    } else if (kind == 'Watched') {
      final d = anyDate(_at(r, di));
      if (d != null) e.dates.add(DateChoice('the day you marked it watched on Letterboxd', end: d, rank: 6));
    }
    if (rv >= 0 && _at(r, rv).isNotEmpty) e.note ??= _at(r, rv);
  }
}

// ---- Serializd, Backloggd and anything else: the columns are found by name.
void _genericFile(String site, String file, List<List<String>> rows, Map<String, SiteEntry> out) {
  final c = _Cols(rows.first);
  final ni = c.of(['title', 'name', 'show', 'show name', 'show title', 'game', 'game name', 'game title', 'series']);
  if (ni < 0) return;
  final yi = c.of(['year', 'release year', 'first air year', 'release date', 'released', 'first air date']);
  final si = c.of(['status', 'list', 'shelf', 'state', 'category', 'type']);
  final ri = c.of(['rating', 'your rating', 'score', 'stars', 'my rating', 'rating out of 10', 'rating out of 5']);
  final rw = c.of(['rewatches', 'rewatch count', 'replays', 'times rewatched']);
  final st0 = c.of(['started', 'start date', 'date started', 'started at', 'start', 'started on']);
  final en = c.of(['finished', 'finish date', 'date finished', 'completed', 'completed at', 'finished at', 'finished on', 'completed on', 'end date', 'watched date', 'date watched', 'watched at', 'watched on', 'played on', 'date']);
  final se = c.of(['season', 'season number', 'season_number']);
  final ti = c.of(['tmdb id', 'tmdb_id', 'tmdbid', 'show tmdb id', 'tmdb']);
  final gi = c.of(['igdb id', 'igdb_id', 'igdb']);
  final pi = c.of(['platform', 'platforms']);
  final rv = c.of(['review', 'notes', 'note', 'comment']);
  final pr = c.of(['progress', 'episodes watched', 'hours played', 'hours']);
  // Stars out of 5 (as Backloggd and Serializd show them) unless the file goes higher.
  final ratings = [for (final r in rows.skip(1)) double.tryParse(_at(r, ri))].whereType<double>();
  final named = ri >= 0 ? c.h[ri] : '';
  final ratingScale = named.contains('out of 10')
      ? 10
      : named.contains('out of 5') || (ratings.isNotEmpty && ratings.every((v) => v <= 5))
          ? 5
          : 0;
  final isGame = site == 'backloggd';
  for (final r in rows.skip(1)) {
    final n = _at(r, ni);
    if (n.isEmpty) continue;
    final y = int.tryParse(RegExp(r'\d{4}').firstMatch(_at(r, yi))?.group(0) ?? '');
    final season = int.tryParse(_at(r, se));
    final tmdb = _at(r, ti), igdb = _at(r, gi);
    final key = tmdb.isNotEmpty
        ? 'tmdb:$tmdb${season == null ? '' : ':s$season'}'
        : igdb.isNotEmpty
            ? 'igdb:$igdb'
            : '${normTitle(n)}|${y ?? ''}${season == null ? '' : '|s$season'}';
    final e = _get(
      out,
      site,
      key,
      () => SiteEntry(
        site: site,
        key: key,
        name: n,
        media: isGame ? 'game' : (site == 'serializd' ? 'tv' : null),
        year: y,
        group: isGame ? 'play' : (site == 'serializd' ? 'watch' : null),
        season: season,
        ref: tmdb.isNotEmpty ? 'tmdb:tv:$tmdb' : (igdb.isNotEmpty ? 'igdb:$igdb' : null),
      ),
    );
    final raw = _at(r, si);
    if (raw.isNotEmpty) e.lists.add(raw);
    final rating = anyRating(_at(r, ri), outOf: ratingScale);
    if (rating != null) e.rating = rating;
    final s = anyDate(_at(r, st0)), f = anyDate(_at(r, en));
    if (s != null || f != null) e.dates.add(DateChoice('your ${importSites[site] ?? site} log', start: s, end: f, rank: 1));
    if (rv >= 0 && _at(r, rv).isNotEmpty) e.note ??= _at(r, rv);
    final prog = int.tryParse(RegExp(r'\d+').firstMatch(_at(r, pr))?.group(0) ?? '');
    if (prog != null) e.progress = prog;
    if (pi >= 0 && _at(r, pi).isNotEmpty) e.platform = _at(r, pi);
    final again = int.tryParse(_at(r, rw)) ?? 0;
    for (var n = e.runs.length; n < again; n++) {
      e.runs.add(Run());
    }
  }
}

// Store.normName without importing the store (this file is used by tests too).
String normTitle(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9À-￿]+'), ' ').trim();

/// The tab a site's list name means.
String? statusFromList(String l) {
  final s = l.toLowerCase();
  if (s.isEmpty) return null;
  if (RegExp(r'watchlist|plan|want|wishlist|backlog|to.?(watch|read|play)|queued?').hasMatch(s)) return S.planned;
  if (RegExp(r'drop|abandon|retired|gave up').hasMatch(s)) return S.dropped;
  if (RegExp(r'hold|pause|shelved').hasMatch(s)) return S.hold;
  if (RegExp(r'current|watching|playing|reading|in progress|progress|repeating').hasMatch(s)) return S.progress;
  if (RegExp(r'complet|finish|watched|played|beaten|mastered|read|diary|ratings|reviews|check').hasMatch(s)) return S.completed;
  return null;
}

/// Works out the tab and the dates: diary dates first, then check-ins, then
/// the day it was rated; only one date means started and finished that day;
/// more finishes than one are rewatches.
void _settle(SiteEntry e) {
  if (e.status == null) {
    final from = [for (final l in e.lists) statusFromList(l)].whereType<String>().toSet();
    for (final s in [S.completed, S.progress, S.hold, S.dropped, S.planned]) {
      if (from.contains(s)) {
        e.status = s;
        break;
      }
    }
    if (e.status == null && (e.rating != null || e.dates.isNotEmpty)) e.status = S.completed;
    e.status ??= S.planned;
  }
  // The same day from two places is one choice.
  final seen = <String>{};
  e.dates.removeWhere((d) => !seen.add('${d.start}|${d.end}'));
  e.dates.sort((a, b) => a.rank != b.rank ? a.rank.compareTo(b.rank) : (b.end ?? b.start ?? '').compareTo(a.end ?? a.start ?? ''));
  // Letterboxd: every diary entry is a watch; the latest is this one, the rest rewatches.
  final diary = e.dates.where((d) => d.rank == 1 && e.site == 'letterboxd').toList()..sort((a, b) => (a.end ?? '').compareTo(b.end ?? ''));
  if (diary.length > 1) {
    for (final d in diary.take(diary.length - 1)) {
      e.runs.add(Run(start: Day.tryParse(d.end), end: Day.tryParse(d.end)));
    }
    e.dates.removeWhere((d) => diary.take(diary.length - 1).contains(d));
  }
  e.progress = e.site == 'letterboxd' ? null : e.progress;
  final best = e.dates.firstOrNull;
  if (best != null) {
    e.start = best.start ?? best.end;
    e.end = e.status == S.completed ? (best.end ?? best.start) : best.end;
  }
}

// ---------------------------------------------------------------- AniList (everything)

/// Your whole AniList: every entry with its status, score, progress, dates,
/// rewatches and notes.
Future<SiteBatch> readAniListUser(String user) async {
  const q = r'''
    query($u: String, $t: MediaType) { MediaListCollection(userName: $u, type: $t) { lists { name isCustomList entries {
      status score(format: POINT_10_DECIMAL) progress progressVolumes repeat notes
      startedAt { year month day } completedAt { year month day }
      media {
      id idMal type format status countryOfOrigin isAdult siteUrl title { romaji english native } synonyms
      startDate { year month day } episodes duration chapters volumes coverImage { extraLarge large } bannerImage genres averageScore
      description(asHtml: false) studios(isMain: true) { nodes { name } } nextAiringEpisode { airingAt episode }
    } } } } }''';
  final out = <String, SiteEntry>{};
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
      continue;
    }
    for (final l in ((data['MediaListCollection'] as Map)['lists'] as List? ?? const [])) {
      if ((l as Map)['isCustomList'] == true) continue; // the same entries again
      for (final e0 in (l['entries'] as List? ?? const [])) {
        final e = e0 as Map;
        final m = e['media'] as Map;
        final f = AniList.parse(m);
        final key = '${m['id']}';
        if (out.containsKey(key)) continue;
        String? d(Object? x) {
          final dm = x as Map?;
          if (dm == null || dm['year'] == null) return null;
          return _day(dm['year'] as int, (dm['month'] as int?) ?? 1, (dm['day'] as int?) ?? 1);
        }

        final status = switch ('${e['status']}') {
          'CURRENT' || 'REPEATING' => S.progress,
          'COMPLETED' => S.completed,
          'PAUSED' => S.hold,
          'DROPPED' => S.dropped,
          _ => S.planned,
        };
        final score = (e['score'] as num?)?.toDouble() ?? 0;
        final it = SiteEntry(
          site: 'anilist',
          key: key,
          name: f.name,
          media: f.media,
          year: f.year,
          found: f,
          cover: f.cover,
          status: status,
          rating: score > 0 ? score.round().clamp(1, 10) : null,
          list: '${l['name']}',
        );
        final s = d(e['startedAt']), c = d(e['completedAt']);
        if (s != null || c != null) it.dates.add(DateChoice('your AniList dates', start: s, end: c, rank: 1));
        it.progress = (e['progress'] as num?)?.toInt();
        final repeat = (e['repeat'] as num?)?.toInt() ?? 0;
        for (var i = 0; i < repeat; i++) {
          it.runs.add(Run());
        }
        final notes = '${e['notes'] ?? ''}'.trim();
        if (notes.isNotEmpty) it.note = notes;
        it.lists.add('${l['name']}');
        _settle(it);
        out[key] = it;
      }
    }
  }
  if (out.isEmpty) throw NetError('AniList has no user called "${user.trim()}", or their lists are empty.');
  return SiteBatch('anilist', out.values.toList());
}
