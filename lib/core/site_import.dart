import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'csvx.dart';
import 'dates.dart';
import 'goodreads.dart';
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
  'goodreads': 'Goodreads',
  'anilist': 'AniList',
};

/// A date a title was finished (or started), and where it came from.
class DateChoice {
  const DateChoice(this.label, {this.start, this.end, this.rank = 5, this.auto = true});
  final String label;
  final String? start;
  final String? end;

  /// Lower is better: a diary date beats a check-in, which beats the day it was rated.
  final int rank;

  /// Filled in by itself; the others (the day it was added to a list…) are only offered.
  final bool auto;
  String get day => (end ?? start)!;
  @override
  bool operator ==(Object other) => other is DateChoice && other.start == start && other.end == end && (auto && other.auto || other.label == label);
  @override
  int get hashCode => Object.hash(start, end);
}

/// Dates best first, each once.
List<DateChoice> mergeDates(Iterable<DateChoice> all) => (all.toList()..sort((a, b) => a.rank.compareTo(b.rank))).toSet().toList();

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

  /// TMDB's id for the season, when the file has that but not its number.
  int? seasonId;

  /// The first season not watched yet (a site that only says "watching this show").
  bool nextSeason = false;

  /// Your rating for the whole show, apart from its seasons'.
  int? showRating;
  bool showFavourite = false;

  /// Its season couldn't be worked out: don't guess, let the person search.
  String? unresolved;
  String? note;
  String? platform;

  /// What Goodreads' file says about a book.
  BookInfo? book;

  /// Marked as liked or a favourite on the site.
  bool favourite = false;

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

/// "2024-03-05", "2024-03-05T…", "2024/03/05", "05/03/2024", "Mar 5, 2024" → "2024-03-05".
String? anyDate(String? s) {
  if (s == null) return null;
  final t = s.trim();
  if (t.isEmpty) return null;
  var m = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(t);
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
  // Backloggd's .json before its .csv: the .json says more, the .csv fills gaps.
  if (site == 'backloggd') files.sort((a, b) => (a.$1.toLowerCase().endsWith('.json') ? 0 : 1).compareTo(b.$1.toLowerCase().endsWith('.json') ? 0 : 1));
  for (final (name, text) in files) {
    // The Serializd exporter's untouched copy of what the site sent: kept for checking, not imported.
    if (RegExp(r'-raw\.json$', caseSensitive: false).hasMatch(name)) continue;
    final rows = name.toLowerCase().endsWith('.json') ? _jsonRows(text) : parseCsv(text);
    if (site == 'backloggd' && _backloggdFile(name, text, rows, out)) continue;
    if (rows.length < 2) continue;
    switch (site) {
      case 'imdb':
        _imdbFile(name, rows, out);
      case 'letterboxd':
        _letterboxdFile(name, rows, out);
      case 'goodreads':
        goodreadsFile(rows, out);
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
  final sid = c.of(['tmdb season id']);
  final lk = c.of(['liked', 'favourite', 'favorite']);
  final ew = c.of(['earlier watches']);
  final ws = c.of(['whole show rating']);
  final wl = c.of(['whole show liked']);
  // Other dates the file has: offered in the review, never filled in by themselves.
  final more = [
    for (final (col, label, rank) in const [
      ('review date', 'the date on your review', 20),
      ('date rated', 'the day you rated it', 21),
      ('whole show rated on', 'the day you rated the whole show', 22),
      ('date updated', 'the day you last changed it', 22),
      ('added to watched', 'the day it was added to Watched', 23),
      ('added to currently watching', 'the day it was added to Currently watching', 24),
      ('added to paused', 'the day it was added to Paused', 25),
      ('added to dropped', 'the day it was added to Dropped', 26),
      ('added to watchlist', 'the day it was added to your Watchlist', 27),
    ])
      if (c.h.contains(col)) (c.h.indexOf(col), label, rank),
  ];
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
    final seasonId = sid < 0 ? null : int.tryParse(_at(r, sid));
    final next = _at(r, se).toLowerCase() == 'next';
    final key = tmdb.isNotEmpty
        ? 'tmdb:$tmdb${seasonId != null ? ':id$seasonId' : next ? ':next' : season == null ? '' : ':s$season'}'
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
    e.seasonId = seasonId;
    e.nextSeason = next;
    final raw = _at(r, si);
    if (raw.isNotEmpty) e.lists.add(raw);
    if (lk >= 0 && const {'yes', 'true', '1'}.contains(_at(r, lk).toLowerCase())) e.favourite = true;
    for (final (i, label, rank) in more) {
      final d = anyDate(_at(r, i));
      if (d != null) e.dates.add(DateChoice(label, end: d, rank: rank, auto: false));
    }
    if (ew >= 0) {
      for (final x in _at(r, ew).split(';')) {
        final d = Day.tryParse(anyDate(x) ?? '');
        if (d != null) e.runs.add(Run(start: d, end: d));
      }
    }
    final rating = anyRating(_at(r, ri), outOf: ratingScale);
    if (rating != null) e.rating = rating;
    final s = anyDate(_at(r, st0)), f = anyDate(_at(r, en));
    if (s != null || f != null) e.dates.add(DateChoice('your ${importSites[site] ?? site} log', start: s, end: f, rank: 1));
    if (rv >= 0 && _at(r, rv).isNotEmpty) e.note ??= _at(r, rv);
    e.showRating ??= anyRating(_at(r, ws), outOf: 10);
    if (wl >= 0 && _at(r, wl).toLowerCase() == 'yes') e.showFavourite = true;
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
  e.dates.sort((a, b) => a.rank.compareTo(b.rank));
  e.dates.removeWhere((d) => !seen.add('${d.start}|${d.end}|${d.auto ? '' : d.label}'));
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
  final best = e.dates.where((d) => d.auto).firstOrNull;
  if (best != null) {
    e.start = best.start ?? best.end;
    e.end = e.status == S.completed ? (best.end ?? best.start) : best.end;
  }
}

/// Gives TV entries their season number: from TMDB's season id, or the first
/// season that isn't watched. [seasonsOf] gives a show's season ids → numbers.
/// A "next" entry is dropped when every season is already watched.
Future<void> resolveSeasons(List<SiteEntry> entries, Future<Map<int, int>> Function(String show) seasonsOf, {Future<bool> Function(int i, int total, String name)? onShow}) async {
  final by = <String, List<SiteEntry>>{};
  for (final e in entries) {
    if (e.ref != null && e.ref!.startsWith('tmdb:tv:')) (by[e.ref!.substring(8)] ??= []).add(e);
  }
  by.removeWhere((_, es) => !es.any((e) => e.nextSeason || e.showRating != null || (e.seasonId != null && e.season == null)));
  var i = 0;
  for (final MapEntry(key: show, value: es) in by.entries) {
    if (onShow != null && !await onShow(i++, by.length, es.first.name)) return;
    Map<int, int> ids;
    try {
      ids = await seasonsOf(show);
    } catch (e) {
      for (final x in es.where((x) => x.season == null)) {
        x.unresolved = 'TMDB didn\'t answer, so its season isn\'t known. It isn\'t remembered: import again to retry.';
      }
      continue;
    }
    for (final x in es.where((x) => x.season == null && x.seasonId != null)) {
      x.season = ids[x.seasonId];
      if (x.season == null) x.unresolved = 'TMDB no longer has this season under that id.';
    }
    // A show with one season: its rating is the season's too.
    if (ids.values.where((n) => n > 0).length == 1) {
      for (final x in es.where((x) => x.season == ids.values.firstWhere((n) => n > 0) && x.status == S.completed)) {
        x.rating ??= x.showRating;
      }
    }
    final done = {for (final x in es) if (x.status == S.completed) ?x.season};
    final left = ids.values.where((n) => n > 0 && !done.contains(n)).toList()..sort();
    for (final x in es.where((x) => x.nextSeason && x.season == null)) {
      if (left.isEmpty) {
        entries.remove(x);
      } else {
        x.season = left.first;
      }
    }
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

// ---------------------------------------------------------------- Backloggd

/// IGDB's platform ids (Backloggd uses IGDB) → names.
const _igdbPlatforms = {
  3: 'Linux', 4: 'Nintendo 64', 5: 'Wii', 6: 'PC', 7: 'PlayStation', 8: 'PlayStation 2', 9: 'PlayStation 3',
  11: 'Xbox', 12: 'Xbox 360', 14: 'Mac', 18: 'NES', 19: 'SNES', 20: 'Nintendo DS', 21: 'GameCube', 22: 'Game Boy Color',
  24: 'Game Boy Advance', 33: 'Game Boy', 34: 'Android', 37: 'Nintendo 3DS', 38: 'PSP', 39: 'iOS', 41: 'Wii U',
  46: 'PlayStation Vita', 48: 'PlayStation 4', 49: 'Xbox One', 82: 'Web browser', 130: 'Nintendo Switch',
  167: 'PlayStation 5', 169: 'Xbox Series X|S', 508: 'Nintendo Switch 2',
};

/// Backloggd's own export, as the export extension saves it: the .json (every
/// playthrough with its dates, platform and review) and/or the .csv (one line
/// per game). Both use IGDB's game ids, so the two merge into one entry a game.
bool _backloggdFile(String name, String text, List<List<String>> rows, Map<String, SiteEntry> out) {
  SiteEntry entry(String id, String title) => out.putIfAbsent(
        'backloggd:$id',
        () => SiteEntry(site: 'backloggd', key: id, name: title, media: 'game', ref: 'igdb:$id'),
      );
  String? d(Object? v) => anyDate(v == null ? null : '$v');
  int? rate(Object? v) {
    final n = v is num ? v : num.tryParse('${v ?? ''}');
    return n == null || n <= 0 ? null : n.round().clamp(1, 10);
  }

  String? status({required bool play, required bool playing, required bool backlog, required bool wishlist, String? played}) {
    if (playing) return S.progress;
    if (play) {
      return switch (played) {
        'shelved' => S.hold,
        'abandoned' => S.dropped,
        _ => S.completed, // completed, mastered, retired, or just "played"
      };
    }
    if (backlog || wishlist) return S.planned;
    return null;
  }

  void notes(SiteEntry e, List<String> bits) {
    final b = bits.where((x) => x.trim().isNotEmpty).toList();
    if (b.isEmpty) return;
    final line = 'Backloggd: ${b.join(' · ')}';
    e.note = e.note == null || e.note!.contains(line) ? line : '${e.note}\n$line';
  }

  String hours(num h, num m) {
    final total = h * 60 + m;
    if (total <= 0) return '';
    return total < 60 ? '${total.round()} min played' : '${(total / 60).toStringAsFixed(total % 60 == 0 ? 0 : 1)} h played';
  }

  // The .json: a list of games, each with its game_log and playthroughs.
  if (name.toLowerCase().endsWith('.json')) {
    Object? j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      return false;
    }
    if (j is! List || j.isEmpty || j.first is! Map || !(j.first as Map).containsKey('game_log')) return false;
    for (final g in j.cast<Map>()) {
      final id = '${g['id']}';
      final log = (g['game_log'] as Map?) ?? const {};
      final e = entry(id, '${g['name'] ?? ''}');
      e.status = status(
        play: log['is_play'] == true,
        playing: log['is_playing'] == true,
        backlog: log['is_backlog'] == true,
        wishlist: log['is_wishlist'] == true,
        played: log['status'] as String?,
      );
      if (log['is_wishlist'] == true) e.lists.add('Wishlist');
      if (log['is_backlog'] == true) e.lists.add('Backlog');
      if (log['game_liked'] == true) e.favourite = true;
      final plays = ((g['playthroughs'] as Map?)?.values.cast<Map>().toList() ?? [])
        ..sort((a, b) => (d(a['start_date'] ?? a['finish_date']) ?? '').compareTo(d(b['start_date'] ?? b['finish_date']) ?? ''));
      e.rating = rate(log['rating']) ?? plays.reversed.map((p) => rate(p['rating'])).whereType<int>().firstOrNull;
      final bits = <String>[];
      for (var i = 0; i < plays.length; i++) {
        final p = plays[i];
        final dates = ((p['play_dates'] as List?) ?? const []).cast<Map>();
        final s = d(p['start_date']) ?? dates.map((x) => d(x['start_date'] ?? x['range_start_date'])).whereType<String>().fold<String?>(null, (a, b) => a == null || b.compareTo(a) < 0 ? b : a);
        final f = d(p['finish_date']) ?? dates.map((x) => d(x['finish_date'])).whereType<String>().fold<String?>(null, (a, b) => a == null || b.compareTo(a) > 0 ? b : a);
        final last = i == plays.length - 1;
        if (last) {
          if (s != null || f != null) e.dates.add(DateChoice('your Backloggd playthrough', start: s, end: f, rank: 1));
        } else if (s != null || f != null) {
          e.runs.add(Run(start: Day.tryParse(s ?? f!), end: Day.tryParse(f ?? s!), rating: rate(p['rating'])));
        }
        final plat = _igdbPlatforms[(p['played_platform'] ?? p['platform']) as int? ?? -1];
        final title = '${p['title'] ?? ''}'.trim();
        bits.addAll([
          if (plays.length > 1) 'playthrough ${i + 1}${title.isNotEmpty && title != 'Log' ? ' "$title"' : ''}${s != null ? ' from $s' : ''}${f != null ? ' to $f' : ''}',
          if (plays.length == 1 && title.isNotEmpty && title != 'Log') '"$title"',
          if (plat != null) 'on $plat',
          hours((p['hours_played'] as num?) ?? 0, (p['mins_played'] as num?) ?? 0),
          if (p['is_master'] == true) 'mastered',
          if (p['is_replay'] == true) 'replay',
          if ('${p['review'] ?? ''}'.trim().isNotEmpty) 'review: ${'${p['review']}'.trim()}',
        ]);
        if (plat != null) e.platform = plat;
      }
      if (plays.isEmpty) bits.add(hours((log['total_hours'] as num?) ?? 0, (log['total_minutes'] as num?) ?? 0));
      notes(e, bits);
    }
    return true;
  }

  // The .csv: one line per game.
  if (rows.isEmpty) return false;
  final c = _Cols(rows.first);
  final ni = c.of(['game name']), ii = c.of(['id']), bi = c.of(['in backlog']);
  if (ni < 0 || ii < 0 || bi < 0) return false;
  bool yes(List<String> r, String col) => _at(r, c.of([col])).toLowerCase() == 'true';
  for (final r in rows.skip(1)) {
    final id = _at(r, ii);
    if (id.isEmpty) continue;
    final e = entry(id, _at(r, ni));
    final fresh = e.status == null && e.dates.isEmpty;
    // The .json says more; the .csv only fills what it left empty.
    e.status ??= status(play: yes(r, 'played'), playing: yes(r, 'currently playing'), backlog: yes(r, 'in backlog'), wishlist: yes(r, 'in wishlist'));
    if (yes(r, 'in wishlist')) e.lists.add('Wishlist');
    if (yes(r, 'liked')) e.favourite = true;
    e.rating ??= rate(_at(r, c.of(['rating'])));
    if (fresh) {
      final s = d(_at(r, c.of(['start date']))), f = d(_at(r, c.of(['finish date'])));
      if (s != null || f != null) e.dates.add(DateChoice('your Backloggd playthrough', start: s, end: f, rank: 1));
      notes(e, [
        hours(num.tryParse(_at(r, c.of(['total hours']))) ?? 0, num.tryParse(_at(r, c.of(['total minutes']))) ?? 0),
        if (yes(r, 'mastered')) 'mastered',
        if (yes(r, 'replay')) 'replay',
        if (_at(r, c.of(['review'])).trim().isNotEmpty) 'review: ${_at(r, c.of(['review'])).trim()}',
      ]);
    }
  }
  return true;
}
