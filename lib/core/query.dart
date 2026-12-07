import 'dart:math' as math;

import 'dates.dart';
import 'model.dart';
import 'store.dart';

/// The ways a set of titles can be sorted. Each can be reversed.
const sortNames = <String, String>{
  'custom': 'Your order',
  'name': 'Title',
  'added': 'Date added',
  'start': 'Start date',
  'end': 'Finish date',
  'updated': 'Last updated',
  'release': 'Release date',
  'rating': 'Your rating',
  'score': 'Public rating',
  'length': 'Length',
  'runtime': 'Running time',
  'progress': 'Progress %',
  'remaining': 'Left to go',
  'times': 'Times watched / read',
  'type': 'Type',
  'random': 'Random',
};

/// Include / exclude sets, like Mihon's three-way filters.
class TriSet {
  TriSet([Set<String>? inc, Set<String>? exc])
      : inc = inc ?? {},
        exc = exc ?? {};
  final Set<String> inc;
  final Set<String> exc;
  bool get isEmpty => inc.isEmpty && exc.isEmpty;

  /// 0 = not used, 1 = included, 2 = excluded.
  int state(String v) => inc.contains(v) ? 1 : exc.contains(v) ? 2 : 0;
  void cycle(String v) {
    if (inc.remove(v)) {
      exc.add(v);
    } else if (!exc.remove(v)) {
      inc.add(v);
    }
  }

  /// Matches when it has every included value and none of the excluded ones.
  /// With [any], one included value is enough (types, platforms).
  bool matches(Iterable<String> values, {bool any = false}) {
    final vs = values.map((v) => v.toLowerCase()).toSet();
    if (exc.any((e) => vs.contains(e.toLowerCase()))) return false;
    if (inc.isEmpty) return true;
    return any ? inc.any((i) => vs.contains(i.toLowerCase())) : inc.every((i) => vs.contains(i.toLowerCase()));
  }

  Map<String, Object?> toJson() => {if (inc.isNotEmpty) 'inc': inc.toList(), if (exc.isNotEmpty) 'exc': exc.toList()};
  static TriSet fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return TriSet({for (final x in (m['inc'] as List? ?? const [])) '$x'}, {for (final x in (m['exc'] as List? ?? const [])) '$x'});
  }

  TriSet copy() => TriSet({...inc}, {...exc});
}

/// A number range; either end can be open.
class Range {
  Range([this.min, this.max]);
  num? min;
  num? max;
  bool get isEmpty => min == null && max == null;
  bool ok(num? v) {
    if (isEmpty) return true;
    if (v == null) return false;
    if (min != null && v < min!) return false;
    if (max != null && v > max!) return false;
    return true;
  }

  Map<String, Object?> toJson() => {if (min != null) 'min': min, if (max != null) 'max': max};
  static Range fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return Range(m['min'] as num?, m['max'] as num?);
  }

  Range copy() => Range(min, max);
}

/// A sort and a set of filters. Stored on categories, lists, presets and in
/// settings (per tab), as JSON.
class ViewSpec {
  ViewSpec({
    this.sort = 'custom',
    this.desc = false,
    TriSet? media,
    TriSet? genres,
    TriSet? tags,
    TriSet? platforms,
    TriSet? releaseStatus,
    TriSet? status,
    TriSet? country,
    Range? year,
    Range? minutes,
    Range? count,
    Range? rating,
    Range? score,
    Range? times,
    this.favourite,
    this.unwatched,
    this.rated,
    this.people = '',
    this.text = '',
    this.seed = 0,
  })  : media = media ?? TriSet(),
        genres = genres ?? TriSet(),
        tags = tags ?? TriSet(),
        platforms = platforms ?? TriSet(),
        releaseStatus = releaseStatus ?? TriSet(),
        status = status ?? TriSet(),
        country = country ?? TriSet(),
        year = year ?? Range(),
        minutes = minutes ?? Range(),
        count = count ?? Range(),
        rating = rating ?? Range(),
        score = score ?? Range(),
        times = times ?? Range();

  String sort;
  bool desc;
  TriSet media, genres, tags, platforms, releaseStatus, status;

  /// Country of origin (KR, JP, US…).
  TriSet country;

  /// Release year; whole length in minutes (a film's runtime, a show's
  /// episodes together); episodes/chapters/pages; your rating; public score
  /// (0–100); times finished.
  Range year, minutes, count, rating, score, times;

  /// Three-way: null = either, true = only, false = not.
  bool? favourite;

  /// Has episodes or chapters still to go.
  bool? unwatched;
  bool? rated;

  /// Author, studio, director, publisher or developer contains this.
  String people;

  /// Search text (not saved with presets).
  String text;

  /// For the random sort: a new seed shuffles again.
  int seed;

  bool get hasFilters =>
      !media.isEmpty || !genres.isEmpty || !tags.isEmpty || !platforms.isEmpty || !releaseStatus.isEmpty || !status.isEmpty || !country.isEmpty ||
      !year.isEmpty || !minutes.isEmpty || !count.isEmpty || !rating.isEmpty || !score.isEmpty || !times.isEmpty ||
      favourite != null || unwatched != null || rated != null || people.trim().isNotEmpty;

  int get filterCount => [
        !media.isEmpty, !genres.isEmpty, !tags.isEmpty, !platforms.isEmpty, !releaseStatus.isEmpty, !status.isEmpty, !country.isEmpty,
        !year.isEmpty, !minutes.isEmpty, !count.isEmpty, !rating.isEmpty, !score.isEmpty, !times.isEmpty,
        favourite != null, unwatched != null, rated != null, people.trim().isNotEmpty,
      ].where((x) => x).length;

  void clearFilters() {
    media = TriSet();
    genres = TriSet();
    tags = TriSet();
    platforms = TriSet();
    releaseStatus = TriSet();
    status = TriSet();
    country = TriSet();
    year = Range();
    minutes = Range();
    count = Range();
    rating = Range();
    score = Range();
    times = Range();
    favourite = null;
    unwatched = null;
    rated = null;
    people = '';
  }

  Map<String, Object?> toJson() => {
        'sort': sort,
        if (desc) 'desc': true,
        if (!media.isEmpty) 'media': media.toJson(),
        if (!genres.isEmpty) 'genres': genres.toJson(),
        if (!tags.isEmpty) 'tags': tags.toJson(),
        if (!platforms.isEmpty) 'platforms': platforms.toJson(),
        if (!releaseStatus.isEmpty) 'releaseStatus': releaseStatus.toJson(),
        if (!status.isEmpty) 'status': status.toJson(),
        if (!country.isEmpty) 'country': country.toJson(),
        if (!year.isEmpty) 'year': year.toJson(),
        if (!minutes.isEmpty) 'minutes': minutes.toJson(),
        if (!count.isEmpty) 'count': count.toJson(),
        if (!rating.isEmpty) 'rating': rating.toJson(),
        if (!score.isEmpty) 'score': score.toJson(),
        if (!times.isEmpty) 'times': times.toJson(),
        if (favourite != null) 'favourite': favourite,
        if (unwatched != null) 'unwatched': unwatched,
        if (rated != null) 'rated': rated,
        if (people.trim().isNotEmpty) 'people': people.trim(),
        if (seed != 0) 'seed': seed,
      };

  static ViewSpec fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return ViewSpec(
      sort: m['sort'] as String? ?? 'custom',
      desc: m['desc'] == true,
      media: TriSet.fromJson(m['media']),
      genres: TriSet.fromJson(m['genres']),
      tags: TriSet.fromJson(m['tags']),
      platforms: TriSet.fromJson(m['platforms']),
      releaseStatus: TriSet.fromJson(m['releaseStatus']),
      status: TriSet.fromJson(m['status']),
      country: TriSet.fromJson(m['country']),
      year: Range.fromJson(m['year']),
      minutes: Range.fromJson(m['minutes']),
      count: Range.fromJson(m['count']),
      rating: Range.fromJson(m['rating']),
      score: Range.fromJson(m['score']),
      times: Range.fromJson(m['times']),
      favourite: m['favourite'] as bool?,
      unwatched: m['unwatched'] as bool?,
      rated: m['rated'] as bool?,
      people: m['people'] as String? ?? '',
      seed: (m['seed'] as num?)?.toInt() ?? 0,
    );
  }

  ViewSpec copy() => fromJson(toJson())..text = text;

  bool matches(Title t) {
    if (text.trim().isNotEmpty) {
      final q = text.trim().toLowerCase();
      final hay = [t.name, ...t.altNames, ...t.creators, ...t.studios].join(' ').toLowerCase();
      if (!q.split(RegExp(r'\s+')).every(hay.contains)) return false;
    }
    if (!media.matches([t.media], any: true)) return false;
    if (!status.matches([t.status], any: true)) return false;
    if (!genres.matches(t.genres)) return false;
    if (!tags.matches(t.tags)) return false;
    if (!platforms.matches([...t.platforms, if (t.myPlatform != null) t.myPlatform!], any: true)) return false;
    if (!releaseStatus.matches([t.releaseStatus ?? ''], any: true)) return false;
    if (!country.matches([t.country ?? ''], any: true)) return false;
    if (!year.ok(t.year)) return false;
    if (!minutes.ok(t.totalMinutes)) return false;
    if (!count.ok(t.total)) return false;
    if (!rating.ok(t.rating)) return false;
    if (!score.ok(t.score)) return false;
    if (!times.ok(t.timesDone)) return false;
    if (favourite != null && t.favourite != favourite) return false;
    if (rated != null && (t.rating != null) != rated) return false;
    if (unwatched != null) {
      final left = t.mt.isMovie ? (t.status != S.completed) : ((t.remaining ?? 1) > 0);
      if (left != unwatched) return false;
    }
    if (people.trim().isNotEmpty) {
      final q = people.trim().toLowerCase();
      if (![...t.creators, ...t.studios].any((x) => x.toLowerCase().contains(q))) return false;
    }
    return true;
  }

  /// Filters and sorts. [customOrder] gives each title's place for "Your order"
  /// (in a list, its place in the list); otherwise the title's own order.
  List<Title> apply(Iterable<Title> input, {Map<String, int>? customOrder}) {
    final out = input.where(matches).toList();
    sortTitles(out, sort, desc, customOrder: customOrder, seed: seed);
    return out;
  }
}

/// Sorts in place. Titles without the value go last either way.
void sortTitles(List<Title> l, String sort, bool desc, {Map<String, int>? customOrder, int seed = 0}) {
  if (sort == 'random') {
    l.shuffle(math.Random(seed == 0 ? DateTime.now().millisecondsSinceEpoch : seed));
    return;
  }
  Comparable? key(Title t) => switch (sort) {
        'custom' => customOrder != null ? customOrder[t.id] ?? 1 << 30 : t.order,
        'name' => t.name.toLowerCase(),
        'added' => t.created,
        'start' => t.start?.toString(),
        'end' => t.end?.toString(),
        'updated' => t.updated,
        'release' => t.releaseDay?.toString(),
        'rating' => t.rating,
        'score' => t.score,
        'length' => t.mt.isMovie ? t.runtime : t.total,
        'runtime' => t.totalMinutes,
        'progress' => t.fraction,
        'remaining' => t.remaining,
        'times' => t.timesDone,
        'type' => mediaTypes.indexWhere((m) => m.id == t.media),
        _ => t.order,
      };
  final keys = {for (final t in l) t.id: key(t)};
  l.sort((a, b) {
    final ka = keys[a.id], kb = keys[b.id];
    if (ka == null && kb == null) return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (ka == null) return 1;
    if (kb == null) return -1;
    final c = ka.compareTo(kb);
    if (c != 0) return desc ? -c : c;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

/// Every value in use for a field, most used first (for the filter panel).
List<String> valuesInUse(Iterable<Title> titles, List<String> Function(Title) get) {
  final counts = <String, int>{};
  for (final t in titles) {
    for (final v in get(t)) {
      if (v.trim().isEmpty) continue;
      counts[v] = (counts[v] ?? 0) + 1;
    }
  }
  final l = counts.keys.toList()..sort((a, b) => (counts[b]!).compareTo(counts[a]!) != 0 ? counts[b]!.compareTo(counts[a]!) : a.compareTo(b));
  return l;
}

/// A random title from those shown.
Title? randomPick(List<Title> shown, {String? avoid}) {
  final pool = shown.where((t) => t.id != avoid).toList();
  if (pool.isEmpty) return shown.isEmpty ? null : shown.first;
  return pool[math.Random().nextInt(pool.length)];
}

/// Something coming up for a title you track.
class Upcoming {
  Upcoming(this.title, this.day, this.what, {this.changed = false});
  final Title title;
  final Day day;

  /// "Episode 5", "Released", "Chapter 120", "New: Season 2".
  final String what;
  final bool changed;
}

/// Everything coming up in the next [days] days (and anything from today).
List<Upcoming> upcomingFor(Store s, {int days = 90, Day? from}) {
  final today = from ?? Day.today();
  final until = today.add(days);
  final out = <Upcoming>[];
  for (final t in s.titles) {
    if (t.status == S.dropped) continue;
    final n = t.next;
    if (n != null) {
      final d = Day.tryParse(n['date'] as String?);
      if (d != null && !d.isBefore(today) && !d.isAfter(until)) {
        final number = (n['number'] as num?)?.toInt();
        final what = n['what'] as String? ??
            (number == null ? 'Next release' : switch (t.mt.unit) { 'episode' => 'Episode $number', 'chapter' => 'Chapter $number', 'issue' => 'Issue #$number', _ => 'Part $number' });
        out.add(Upcoming(t, d, what, changed: n['changed'] == true));
      }
    }
    final r = t.releaseDay;
    if (r != null && (t.release?.length ?? 0) >= 10 && !r.isBefore(today) && !r.isAfter(until) && (n == null || n['date'] != t.release)) {
      out.add(Upcoming(t, r, t.mt.isMovie || t.mt.isGame || t.media == 'book' ? 'Release' : 'Starts', changed: t.b('releaseChanged')));
    }
  }
  out.sort((a, b) {
    final c = a.day.compareTo(b.day);
    return c != 0 ? c : a.title.name.compareTo(b.title.name);
  });
  return out;
}

/// Country names for the codes the sources give.
const countryNames = <String, String>{
  'KR': 'Korea', 'JP': 'Japan', 'CN': 'China', 'TW': 'Taiwan', 'HK': 'Hong Kong', 'US': 'USA', 'GB': 'UK', 'FR': 'France',
  'DE': 'Germany', 'IT': 'Italy', 'ES': 'Spain', 'IN': 'India', 'CA': 'Canada', 'AU': 'Australia', 'MX': 'Mexico',
  'BR': 'Brazil', 'TH': 'Thailand', 'SE': 'Sweden', 'DK': 'Denmark', 'NO': 'Norway', 'IE': 'Ireland', 'NZ': 'New Zealand',
  'RU': 'Russia', 'PL': 'Poland', 'TR': 'Turkey', 'PH': 'Philippines', 'ID': 'Indonesia', 'BE': 'Belgium', 'NL': 'Netherlands',
};

String countryName(String code) => countryNames[code] ?? code;
