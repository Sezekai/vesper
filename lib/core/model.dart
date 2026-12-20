import 'dates.dart';

/// Every kind of record Vesper keeps.
abstract class T {
  static const title = 'title';
  static const category = 'category';
  static const list = 'list';
  static const note = 'note';
  static const preset = 'preset';

  /// A series: the shared page for a book series' books, a light novel's
  /// volumes or a show's seasons (each of those is its own title).
  static const series = 'series';

  /// What an import from another site did with each of its titles (added,
  /// updated, left out), so the next import skips them.
  static const imported = 'imported';
  static const all = [category, title, list, note, preset, series, imported];
}

/// One record. Its fields live in [f], so every change is recorded field by
/// field (history, undo and, in stage 2, sync).
class Rec {
  Rec(this.type, this.id, [Map<String, Object?>? f, Map<String, String>? clk])
      : f = f ?? {},
        clk = clk ?? {};
  final String type;
  final String id;
  final Map<String, Object?> f;

  /// When each field last changed (hybrid clock), for merging changes.
  final Map<String, String> clk;

  bool get deleted => f['deleted'] == true;
  int? get deletedAt => (f['deletedAt'] as num?)?.toInt();
  int get created => (f['created'] as num?)?.toInt() ?? 0;
  int get updated => (f['updated'] as num?)?.toInt() ?? created;
  double get order => (f['order'] as num?)?.toDouble() ?? 0;

  /// A readable name for the history and confirmations.
  String get title => (f['name'] ?? f['text'] ?? '') as String;

  String? s(String k) => f[k] as String?;
  bool b(String k) => f[k] == true;
  int? i(String k) => (f[k] as num?)?.toInt();
  double? d(String k) => (f[k] as num?)?.toDouble();
  List<String> strs(String k) => [for (final x in (f[k] as List? ?? const [])) '$x'];
}

// ---------------------------------------------------------------- kinds of media

/// The media types, with the words each one uses.
class MediaType {
  const MediaType(this.id, this.name, this.plural, this.icon, this.unit, this.units, this.verb, this.doing, this.group);
  final String id;
  final String name;
  final String plural;

  /// A Material icon code point (looked up in the UI).
  final String icon;

  /// What progress counts: "episode", "chapter", "page", "issue", "hour".
  final String unit;
  final String units;

  /// "Watch", "Read", "Play".
  final String verb;

  /// "Watching", "Reading", "Playing".
  final String doing;

  /// 'watch', 'read' or 'play' (for stats).
  final String group;

  bool get isMovie => id == 'movie';
  bool get isGame => id == 'game';
}

const mediaTypes = <MediaType>[
  MediaType('movie', 'Movie', 'Movies', 'movie', 'film', 'films', 'Watch', 'Watching', 'watch'),
  MediaType('tv', 'TV show', 'TV shows', 'tv', 'episode', 'episodes', 'Watch', 'Watching', 'watch'),
  MediaType('anime', 'Anime', 'Anime', 'anime', 'episode', 'episodes', 'Watch', 'Watching', 'watch'),
  MediaType('manga', 'Manga', 'Manga', 'manga', 'chapter', 'chapters', 'Read', 'Reading', 'read'),
  MediaType('lightnovel', 'Light novel', 'Light novels', 'lightnovel', 'chapter', 'chapters', 'Read', 'Reading', 'read'),
  MediaType('webnovel', 'Web novel', 'Web novels', 'webnovel', 'chapter', 'chapters', 'Read', 'Reading', 'read'),
  MediaType('book', 'Book', 'Books', 'book', 'page', 'pages', 'Read', 'Reading', 'read'),
  MediaType('comic', 'Comic', 'Comics', 'comic', 'issue', 'issues', 'Read', 'Reading', 'read'),
  MediaType('game', 'Game', 'Games', 'game', 'hour', 'hours', 'Play', 'Playing', 'play'),
];

final Map<String, MediaType> mediaById = {for (final m in mediaTypes) m.id: m};
MediaType mediaOf(String id) => mediaById[id] ?? mediaTypes.first;

// ---------------------------------------------------------------- statuses (the tabs)

abstract class S {
  static const progress = 'progress';
  static const planned = 'planned';
  static const hold = 'hold';
  static const completed = 'completed';
  static const dropped = 'dropped';
  static const all = [progress, planned, hold, completed, dropped];

  static String tabName(String s) => switch (s) {
        progress => 'In Progress',
        planned => 'Planned',
        hold => 'On Hold',
        completed => 'Completed',
        dropped => 'Dropped',
        _ => s,
      };

  /// The status in the type's own words: "Watching", "To Read", "Played".
  static String label(String s, MediaType m) => switch (s) {
        progress => m.doing,
        planned => 'To ${m.verb}',
        hold => 'On Hold',
        completed => switch (m.group) { 'watch' => 'Watched', 'read' => 'Read', _ => 'Played' },
        dropped => 'Dropped',
        _ => s,
      };
}

// ---------------------------------------------------------------- titles

/// One watch, read or play-through, with its own dates and rating.
class Run {
  Run({this.start, this.end, this.rating, this.progress});
  final Day? start;
  final Day? end;
  final int? rating;
  final int? progress;

  Map<String, Object?> toJson() => {
        if (start != null) 'start': start.toString(),
        if (end != null) 'end': end.toString(),
        if (rating != null) 'rating': rating,
        if (progress != null) 'progress': progress,
      };

  static Run fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return Run(
      start: Day.tryParse(m['start'] as String?),
      end: Day.tryParse(m['end'] as String?),
      rating: (m['rating'] as num?)?.toInt(),
      progress: (m['progress'] as num?)?.toInt(),
    );
  }
}

/// A link to a related title (sequel, other season, adaptation…).
class Relation {
  Relation({required this.kind, required this.name, this.source, this.sourceId, this.type, this.year, this.cover, this.local, this.manual = false});

  /// 'sequel', 'prequel', 'season', 'side', 'spinoff', 'adaptation', 'source',
  /// 'collection', 'alternative', 'other'.
  final String kind;
  final String name;
  final String? source;
  final String? sourceId;
  final String? type;
  final int? year;
  final String? cover;

  /// The title's id in your library, when it's there (manual links).
  final String? local;
  final bool manual;

  String get key => local ?? '$source:$sourceId';

  Map<String, Object?> toJson() => {
        'kind': kind,
        'name': name,
        if (source != null) 'source': source,
        if (sourceId != null) 'sourceId': sourceId,
        if (type != null) 'type': type,
        if (year != null) 'year': year,
        if (cover != null) 'cover': cover,
        if (local != null) 'local': local,
        if (manual) 'manual': true,
      };

  static Relation fromJson(Object? j) {
    final m = j is Map ? j : const {};
    return Relation(
      kind: m['kind'] as String? ?? 'other',
      name: m['name'] as String? ?? '',
      source: m['source'] as String?,
      sourceId: m['sourceId']?.toString(),
      type: m['type'] as String?,
      year: (m['year'] as num?)?.toInt(),
      cover: m['cover'] as String?,
      local: m['local'] as String?,
      manual: m['manual'] == true,
    );
  }

  static const kindNames = {
    'sequel': 'Sequel',
    'prequel': 'Prequel',
    'season': 'Other season',
    'side': 'Side story',
    'spinoff': 'Spin-off',
    'adaptation': 'Adaptation',
    'source': 'Original',
    'collection': 'Same series',
    'alternative': 'Alternative version',
    'dlc': 'DLC or expansion',
    'other': 'Related',
  };
}

class Title extends Rec {
  Title(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.title, id, f, clk);
  Title._typed(super.type, super.id, [super.f, super.clk]);

  /// The series this is part of, and its number there (volume, book, season).
  String? get seriesId => s('series');
  num? get seriesNo => f['seriesNo'] as num?;

  String get name => s('name') ?? '';
  @override
  String get title => name;
  String get media => s('media') ?? 'movie';
  MediaType get mt => mediaOf(media);
  List<String> get altNames => strs('altNames');

  /// Which tab: progress, planned, hold, completed, dropped.
  String get status => s('status') ?? S.planned;
  String? get category => s('category');

  String? get cover => s('cover');
  String? get banner => s('banner');

  /// A cover picked by hand (synced).
  String? get customCover => s('customCover');
  String get coverUrl => customCover ?? cover ?? '';
  String get description => s('description') ?? '';
  List<String> get genres => strs('genres');
  List<String> get tags => strs('tags');

  /// 'YYYY-MM-DD', 'YYYY-MM' or 'YYYY'.
  String? get release => s('release');
  int? get year => release == null ? null : int.tryParse(release!.split('-').first);
  Day? get releaseDay {
    final r = release;
    if (r == null) return null;
    final parts = r.split('-');
    final y = int.tryParse(parts[0]);
    if (y == null) return null;
    final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
    final d = parts.length > 2 ? int.tryParse(parts[2]) ?? 1 : 1;
    return Day(y, m, d);
  }

  /// The public score, 0–100.
  int? get score => i('score');

  /// 'releasing', 'finished', 'upcoming', 'cancelled', 'hiatus'.
  String? get releaseStatus => s('releaseStatus');

  /// How many episodes, chapters, pages, issues (or hours for a game) it has.
  int? get total => i('total');
  int? get volumes => i('volumes');

  /// Minutes: a film's runtime, or an episode's length.
  int? get runtime => i('runtime');

  /// The whole thing's length in minutes (a film, or a show's episodes together).
  int? get totalMinutes {
    final r = runtime;
    if (r == null) return null;
    if (mt.isMovie) return r;
    final t = total;
    return t == null ? null : r * t;
  }

  List<String> get creators => strs('creators');
  List<String> get studios => strs('studios');
  List<String> get platforms => strs('platforms');
  String? get myPlatform => s('myPlatform');
  String? get country => s('country');
  String? get language => s('language');

  /// The next episode, chapter or release: {date: 'YYYY-MM-DD', number, what}.
  Map? get next => f['next'] as Map?;

  /// Where it came from: {source: 'anilist', id: '123', url}.
  String? get source => s('source');
  String? get sourceId => s('sourceId');
  String? get sourceUrl => s('sourceUrl');
  List<Map> get links => [for (final x in (f['links'] as List? ?? const [])) x as Map];
  List<Relation> get relations => [for (final x in (f['relations'] as List? ?? const [])) Relation.fromJson(x)];

  // Your tracking.
  int get progress => i('progress') ?? 0;
  int? get rating => i('rating');
  bool get favourite => b('favourite');
  Day? get start => Day.tryParse(s('start'));
  Day? get end => Day.tryParse(s('end'));

  /// Earlier watches or reads, oldest first. The current one is start/end above.
  List<Run> get runs => [for (final x in (f['runs'] as List? ?? const [])) Run.fromJson(x)];

  /// How many times it's been finished (earlier runs, plus this one if finished).
  int get timesDone => runs.where((r) => r.end != null).length + (status == S.completed ? 1 : 0);

  /// Web novels and anything read online: the reading link and where you left off.
  String? get readUrl => s('readUrl');
  String? get readPlace => s('readPlace');

  int? get addedAt => i('created');
  int? get statusAt => i('statusAt');

  /// Minutes to get through all of it: a film's runtime, a show's episodes,
  /// a game's hours to finish, or an estimate for reading (a page about 1½
  /// minutes, a manga chapter 5, a novel chapter 12, a comic issue 10, a light
  /// novel volume about 5 hours).
  int? get estMinutes {
    final t = total;
    return switch (media) {
      'movie' => runtime,
      'tv' || 'anime' => totalMinutes,
      'game' => t == null ? null : t * 60,
      'book' => t == null ? null : (t * 1.5).round(),
      'manga' => t == null ? null : t * 5,
      'webnovel' => t == null ? null : t * 12,
      'lightnovel' => t != null ? t * 12 : (volumes == null ? null : volumes! * 300),
      'comic' => t == null ? null : t * 10,
      _ => null,
    };
  }

  /// Minutes still to go, from your progress.
  int? get leftMinutes {
    final e = estMinutes;
    if (e == null) return null;
    if (status == S.completed) return 0;
    if (mt.isMovie) return e;
    final t = total;
    if (t == null || t <= 0) return e;
    return (e * (t - progress).clamp(0, t) / t).round();
  }

  /// Whether the time is a guess (reading) rather than a known runtime.
  bool get timeIsEstimate => !(media == 'movie' || media == 'tv' || media == 'anime');

  /// "2 h 5 min", "10 episodes · 8 h", "617 pages · about 15 h".
  String lengthLabel() {
    final e = estMinutes;
    final t = total;
    final time = e == null ? '' : (timeIsEstimate ? 'about ${roughText(e)}' : minutesText(e));
    if (mt.isMovie) return time;
    if (media == 'game') return e == null ? '' : 'about ${roughText(e)} to finish';
    final count = t != null ? '$t ${t == 1 ? mt.unit : mt.units}' : (media == 'lightnovel' && volumes != null ? '$volumes volumes' : '');
    return [count, time].where((x) => x.isNotEmpty).join(' · ');
  }

  /// 0–1, when there's a total.
  double? get fraction {
    if (mt.isMovie) return status == S.completed ? 1 : 0;
    final t = total;
    if (t == null || t <= 0) return null;
    return (progress / t).clamp(0.0, 1.0);
  }

  int? get remaining {
    final t = total;
    if (t == null) return null;
    return (t - progress).clamp(0, t);
  }

  /// "Ep 5/12", "Ch 30", "120/350 pages".
  String progressText({bool short = true}) {
    final t = total;
    if (mt.isMovie) return status == S.completed ? 'Watched' : '';
    final unit = switch (media) {
      'tv' || 'anime' => 'Ep',
      'manga' || 'lightnovel' || 'webnovel' => 'Ch',
      'comic' => '#',
      'book' => 'p.',
      'game' => 'h',
      _ => '',
    };
    if (media == 'game') return t == null ? '${progress}h' : '$progress/${t}h';
    if (media == 'book') return t == null ? 'p. $progress' : '$progress/$t pages';
    return t == null ? '$unit $progress' : '$unit $progress/$t';
  }
}

class MediaCategory extends Rec {
  MediaCategory(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.category, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;

  /// The tab it belongs to.
  String get tab => s('tab') ?? S.planned;
  bool get collapsed => b('collapsed');

  /// The sort and filters this category remembers.
  Map get view => (f['view'] as Map?) ?? const {};
}

class MediaList extends Rec {
  MediaList(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.list, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;
  String get description => s('description') ?? '';
  bool get ranked => b('ranked');

  /// Title ids, in the list's order.
  List<String> get items => strs('items');
  String? get cover => s('cover');
  Map get view => (f['view'] as Map?) ?? const {};
}

class Note extends Rec {
  Note(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.note, id, f, clk);
  String get text => s('text') ?? '';
  @override
  String get title => text.length > 60 ? '${text.substring(0, 60)}…' : text;

  /// The title (or list) it belongs to.
  String? get owner => s('owner');
}

/// A saved mix of filters and sort.
class Preset extends Rec {
  Preset(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.preset, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;
  Map get view => (f['view'] as Map?) ?? const {};
}

/// A series' own page: the details its parts share. It has a title's fields
/// (name, cover, description…) but no status of its own.
class Series extends Title {
  Series(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super._typed(T.series, id, f, clk);
}

/// What one part of a series is called for a type: "Volume", "Book", "Season".
String partWord(String media) => switch (media) {
      'tv' || 'anime' => 'Season',
      'book' => 'Book',
      'game' || 'movie' => 'Part',
      _ => 'Volume',
    };

/// "Vol. 3", "Book 2", "Season 1", "Vol. 2.5".
String partLabel(String media, num n) {
  final num = n == n.roundToDouble() ? '${n.round()}' : '$n';
  return switch (partWord(media)) { 'Volume' => 'Vol. $num', final w => '$w $num' };
}

Rec makeRec(String type, String id, [Map<String, Object?>? f, Map<String, String>? clk]) => switch (type) {
      T.title => Title(id, f, clk),
      T.series => Series(id, f, clk),
      T.category => MediaCategory(id, f, clk),
      T.list => MediaList(id, f, clk),
      T.note => Note(id, f, clk),
      T.preset => Preset(id, f, clk),
      _ => Rec(type, id, f, clk),
    };

/// An estimate, rounded: 47 → "45 min", 288 → "5 h".
String roughText(int m) => m < 60 ? '${((m / 5).round() * 5).clamp(5, 55)} min' : '${(m / 60).round()} h';

/// 45 → "45 min", 125 → "2 h 5 min", 1500 → "25 h".
String minutesText(int m) {
  if (m < 60) return '$m min';
  final h = m ~/ 60, r = m % 60;
  if (h >= 10 || r == 0) return '${(m / 60).round()} h';
  return '$h h $r min';
}
