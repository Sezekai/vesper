import 'dart:convert';

import 'model.dart';
import 'net.dart';
import 'settings.dart';

/// What a lookup found about a title. [fields] become the title's fields.
class Found {
  Found({
    required this.source,
    required this.sourceId,
    required this.name,
    required this.media,
    this.altNames = const [],
    this.release,
    this.cover,
    this.banner,
    this.description = '',
    this.genres = const [],
    this.score,
    this.releaseStatus,
    this.total,
    this.volumes,
    this.runtime,
    this.creators = const [],
    this.studios = const [],
    this.platforms = const [],
    this.country,
    this.language,
    this.next,
    this.relations = const [],
    this.url,
    this.adult = false,
    this.format,
    this.seasons = const [],
    this.detailed = false,
  });

  final String source;
  final String sourceId;
  String name;
  String media;
  List<String> altNames;
  String? release;
  String? cover;
  String? banner;
  String description;
  List<String> genres;
  int? score;
  String? releaseStatus;
  int? total;
  int? volumes;
  int? runtime;
  List<String> creators;
  List<String> studios;
  List<String> platforms;
  String? country;
  String? language;
  Map<String, Object?>? next;
  List<Relation> relations;
  String? url;
  bool adult;

  /// The source's own word for it ("TV", "OVA", "Manhwa", "Novel"), shown in results.
  String? format;

  /// A TV show's seasons, to add separately: (number, name, episodes, year).
  List<(int, String, int?, int?)> seasons;

  /// Whether [details] has filled everything in.
  bool detailed;

  int? get year => release == null ? null : int.tryParse(release!.split('-').first);

  Map<String, Object?> toFields() => {
        'name': name,
        'media': media,
        if (altNames.isNotEmpty) 'altNames': altNames,
        'source': source,
        'sourceId': sourceId,
        if (url != null) 'sourceUrl': url,
        if (release != null) 'release': release,
        if (cover != null) 'cover': cover,
        if (banner != null) 'banner': banner,
        if (description.isNotEmpty) 'description': description,
        if (genres.isNotEmpty) 'genres': genres,
        if (score != null) 'score': score,
        if (releaseStatus != null) 'releaseStatus': releaseStatus,
        if (total != null) 'total': total,
        if (volumes != null) 'volumes': volumes,
        if (runtime != null) 'runtime': runtime,
        if (creators.isNotEmpty) 'creators': creators,
        if (studios.isNotEmpty) 'studios': studios,
        if (platforms.isNotEmpty) 'platforms': platforms,
        if (country != null) 'country': country,
        if (language != null) 'language': language,
        if (next != null) 'next': next,
        if (relations.isNotEmpty) 'relations': [for (final r in relations) r.toJson()],
        if (format != null) 'format': format,
        'lookedUp': DateTime.now().millisecondsSinceEpoch,
      };

  Map<String, Object?> toJson() => {...toFields(), 'detailed': detailed};
}

/// Somewhere titles can be looked up.
abstract class Source {
  String get id;
  String get name;

  /// The media types it covers.
  List<String> get media;

  /// False when it needs a key that hasn't been entered.
  bool get ready => true;
  String get needs => '';

  Future<List<Found>> search(String query, {String? media});

  /// Fills in everything (relations, totals, next release).
  Future<Found> details(Found f);
}

String _clean(String? html) {
  if (html == null) return '';
  return html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String? _date(int? y, [int? m, int? d]) {
  if (y == null || y == 0) return null;
  final ys = y.toString().padLeft(4, '0');
  if (m == null || m == 0) return ys;
  final ms = m.toString().padLeft(2, '0');
  if (d == null || d == 0) return '$ys-$ms';
  return '$ys-$ms-${d.toString().padLeft(2, '0')}';
}

String? _dayFromEpoch(int? secs) {
  if (secs == null || secs <= 0) return null;
  final t = DateTime.fromMillisecondsSinceEpoch(secs * 1000);
  return _date(t.year, t.month, t.day);
}

int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

// ---------------------------------------------------------------- AniList

class AniList extends Source {
  @override
  String get id => 'anilist';
  @override
  String get name => 'AniList';
  @override
  List<String> get media => const ['anime', 'manga', 'lightnovel', 'webnovel'];

  static final _api = Uri.parse('https://graphql.anilist.co');

  static const _fields = '''
    id idMal type format status countryOfOrigin isAdult siteUrl
    title { romaji english native } synonyms
    startDate { year month day } endDate { year month day }
    episodes duration chapters volumes
    coverImage { extraLarge large } bannerImage
    genres averageScore meanScore
    description(asHtml: false)
    studios(isMain: true) { nodes { name } }
    staff(perPage: 6, sort: RELEVANCE) { edges { role node { name { full } } } }
    nextAiringEpisode { airingAt episode }
  ''';

  static const _relations = '''
    relations { edges { relationType node { id type format title { romaji english } startDate { year } coverImage { medium } } } }
  ''';

  static (String, List<String>?) _typeFor(String? media) => switch (media) {
        'anime' => ('ANIME', null),
        'manga' => ('MANGA', ['MANGA', 'ONE_SHOT']),
        'lightnovel' || 'webnovel' => ('MANGA', ['NOVEL']),
        _ => ('', null),
      };

  Future<Map> _q(String query, Map<String, Object?> vars) async {
    final r = await Net.I.postJson(_api, {'query': query, 'variables': vars});
    if (r is! Map) throw const NetError('AniList sent something Vesper couldn\'t read.');
    final errs = r['errors'];
    if (errs is List && errs.isNotEmpty && r['data'] == null) throw NetError('AniList: ${(errs.first as Map)['message']}');
    return (r['data'] as Map?) ?? const {};
  }

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final (type, formats) = _typeFor(media);
    final adult = Settings.I.adultResults;
    final args = [r'$q: String', if (type.isNotEmpty) r'$type: MediaType', if (formats != null) r'$fmt: [MediaFormat]'].join(', ');
    final filt = ['search: \$q', if (type.isNotEmpty) 'type: \$type', if (formats != null) 'format_in: \$fmt', if (!adult) 'isAdult: false', 'sort: SEARCH_MATCH'].join(', ');
    final data = await _q('query($args) { Page(perPage: 20) { media($filt) { $_fields } } }', {
      'q': query,
      if (type.isNotEmpty) 'type': type,
      if (formats != null) 'fmt': formats,
    });
    final list = ((data['Page'] as Map?)?['media'] as List?) ?? const [];
    return [for (final m in list) parse(m as Map, wanted: media)];
  }

  @override
  Future<Found> details(Found f) async {
    final data = await _q('query(\$id: Int) { Media(id: \$id) { $_fields $_relations } }', {'id': int.parse(f.sourceId)});
    final m = data['Media'] as Map?;
    if (m == null) throw const NetError('AniList doesn\'t have that any more.');
    final out = parse(m, wanted: f.media);
    out.detailed = true;
    return out;
  }

  /// A MyAnimeList id → the same title on AniList.
  Future<Found?> byMal(int malId, String type) async {
    final data = await _q('query(\$id: Int, \$t: MediaType) { Media(idMal: \$id, type: \$t) { $_fields $_relations } }', {'id': malId, 't': type});
    final m = data['Media'] as Map?;
    if (m == null) return null;
    return parse(m)..detailed = true;
  }

  /// The next episode (or nothing) for titles already in the library, many at once.
  Future<Map<String, Map<String, Object?>?>> nextEpisodes(List<String> ids) async {
    final out = <String, Map<String, Object?>?>{};
    for (var i = 0; i < ids.length; i += 50) {
      final part = ids.sublist(i, (i + 50).clamp(0, ids.length)).map(int.parse).toList();
      final data = await _q(r'query($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids) { id status episodes chapters nextAiringEpisode { airingAt episode } } } }', {'ids': part});
      for (final m in ((data['Page'] as Map?)?['media'] as List? ?? const [])) {
        final mm = m as Map;
        final na = mm['nextAiringEpisode'] as Map?;
        out['${mm['id']}'] = na == null ? null : {'date': _dayFromEpoch(_int(na['airingAt'])), 'number': _int(na['episode'])};
      }
    }
    return out;
  }

  static String _status(String? s) => switch (s) {
        'FINISHED' => 'finished',
        'RELEASING' => 'releasing',
        'NOT_YET_RELEASED' => 'upcoming',
        'CANCELLED' => 'cancelled',
        'HIATUS' => 'hiatus',
        _ => 'unknown',
      };

  static String pickTitle(Map t, {List? synonyms}) {
    var english = t['english'] as String?;
    // No English title: an English-looking synonym ("The Three Most Beautiful
    // Girls in School…") beats the romaji.
    if (english == null && synonyms != null) {
      for (final s in synonyms) {
        if (s is String && looksEnglish(s)) {
          english = s;
          break;
        }
      }
    }
    final romaji = t['romaji'] as String?;
    final native = t['native'] as String?;
    return switch (Settings.I.titleLanguage) {
      'romaji' => romaji ?? english ?? native ?? '',
      'native' => native ?? romaji ?? english ?? '',
      _ => english ?? romaji ?? native ?? '',
    };
  }

  static Found parse(Map m, {String? wanted}) {
    final t = (m['title'] as Map?) ?? const {};
    final name = pickTitle(t, synonyms: m['synonyms'] as List?);
    final type = m['type'] as String?;
    final format = m['format'] as String?;
    String media;
    if (type == 'ANIME') {
      media = 'anime';
    } else if (format == 'NOVEL') {
      media = wanted == 'webnovel' ? 'webnovel' : 'lightnovel';
    } else {
      media = 'manga';
    }
    final alt = <String>{
      // Romaji first (it's shown under the title), then the native name.
      for (final v in [t['romaji'], t['english'], t['native']]) if (v is String && v.isNotEmpty && v != name) v,
      for (final s in (m['synonyms'] as List? ?? const [])) if (s is String && s.isNotEmpty && s != name && RegExp(r'[A-Za-z]').hasMatch(s)) s,
    }.take(8).toList();
    final sd = (m['startDate'] as Map?) ?? const {};
    final staff = <String>[];
    for (final e in (((m['staff'] as Map?)?['edges'] as List?) ?? const [])) {
      final role = ((e as Map)['role'] as String? ?? '').toLowerCase();
      final n = (((e['node'] as Map?)?['name'] as Map?)?['full']) as String?;
      if (n == null) continue;
      if (role.contains('story') || role.contains('art') || role.contains('original creator') || role.contains('director')) staff.add(n);
    }
    final na = m['nextAiringEpisode'] as Map?;
    final rels = <Relation>[];
    for (final e in ((((m['relations'] as Map?)?['edges']) as List?) ?? const [])) {
      final node = (e as Map)['node'] as Map? ?? const {};
      final rt = e['relationType'] as String? ?? 'OTHER';
      final kind = switch (rt) {
        'SEQUEL' => 'sequel',
        'PREQUEL' => 'prequel',
        'SIDE_STORY' => 'side',
        'SPIN_OFF' => 'spinoff',
        'ADAPTATION' => 'adaptation',
        'SOURCE' => 'source',
        'ALTERNATIVE' => 'alternative',
        'PARENT' => 'source',
        'SUMMARY' || 'COMPILATION' || 'CONTAINS' => 'other',
        'CHARACTER' => '',
        _ => 'other',
      };
      if (kind.isEmpty) continue;
      final nt = node['type'] as String?;
      final nf = node['format'] as String?;
      rels.add(Relation(
        kind: kind,
        name: pickTitle((node['title'] as Map?) ?? const {}),
        source: 'anilist',
        sourceId: '${node['id']}',
        type: nt == 'ANIME' ? 'anime' : (nf == 'NOVEL' ? 'lightnovel' : 'manga'),
        year: _int((node['startDate'] as Map?)?['year']),
        cover: ((node['coverImage'] as Map?)?['medium']) as String?,
      ));
    }
    final country = m['countryOfOrigin'] as String?;
    final fmtName = switch (format) {
      'TV' => 'TV',
      'TV_SHORT' => 'TV short',
      'MOVIE' => 'Film',
      'SPECIAL' => 'Special',
      'OVA' => 'OVA',
      'ONA' => 'ONA',
      'MUSIC' => 'Music video',
      'MANGA' => country == 'KR' ? 'Manhwa' : country == 'CN' ? 'Manhua' : 'Manga',
      'NOVEL' => 'Novel',
      'ONE_SHOT' => 'One-shot',
      _ => format,
    };
    return Found(
      source: 'anilist',
      sourceId: '${m['id']}',
      name: name,
      media: media,
      altNames: alt,
      release: _date(_int(sd['year']), _int(sd['month']), _int(sd['day'])),
      cover: ((m['coverImage'] as Map?)?['extraLarge'] ?? (m['coverImage'] as Map?)?['large']) as String?,
      banner: m['bannerImage'] as String?,
      description: _clean(m['description'] as String?),
      genres: [for (final g in (m['genres'] as List? ?? const [])) '$g'],
      score: _int(m['averageScore'] ?? m['meanScore']),
      releaseStatus: _status(m['status'] as String?),
      total: media == 'anime' ? _int(m['episodes']) : _int(m['chapters']),
      volumes: _int(m['volumes']),
      runtime: _int(m['duration']),
      creators: staff.toSet().toList(),
      studios: [for (final s in (((m['studios'] as Map?)?['nodes'] as List?) ?? const [])) '${(s as Map)['name']}'],
      country: country,
      next: na == null ? null : {'date': _dayFromEpoch(_int(na['airingAt'])), 'number': _int(na['episode'])},
      relations: rels,
      url: m['siteUrl'] as String?,
      adult: m['isAdult'] == true,
      format: fmtName,
    );
  }
}

// ---------------------------------------------------------------- TMDB

class Tmdb extends Source {
  @override
  String get id => 'tmdb';
  @override
  String get name => 'TMDB';
  @override
  List<String> get media => const ['movie', 'tv'];
  @override
  bool get ready => Settings.I.tmdbKey.trim().isNotEmpty;
  @override
  String get needs => 'a free TMDB key';

  static const img = 'https://image.tmdb.org/t/p/';

  Future<Object?> _get(String path, [Map<String, String> q = const {}]) {
    final key = Settings.I.tmdbKey.trim();
    // A long key is the "read access token"; a short one is the v3 "API key".
    final bearer = key.length > 50;
    final uri = Uri.https('api.themoviedb.org', '/3$path', {...q, if (!bearer) 'api_key': key, 'language': 'en-GB'});
    return Net.I.getJson(uri, headers: bearer ? {'authorization': 'Bearer $key'} : const {});
  }

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final kinds = media == 'movie' ? ['movie'] : media == 'tv' ? ['tv'] : ['movie', 'tv'];
    final out = <Found>[];
    for (final k in kinds) {
      final r = await _get('/search/$k', {'query': query, 'include_adult': Settings.I.adultResults ? 'true' : 'false'});
      for (final m in ((r as Map?)?['results'] as List? ?? const [])) {
        out.add(_parseBasic(m as Map, k));
      }
    }
    if (kinds.length > 1) out.sort((a, b) => (b.score ?? 0).compareTo(a.score ?? 0));
    return out.take(25).toList();
  }

  Found _parseBasic(Map m, String kind) => Found(
        source: 'tmdb',
        sourceId: '$kind:${m['id']}',
        name: (m['title'] ?? m['name'] ?? '') as String,
        media: kind == 'movie' ? 'movie' : 'tv',
        altNames: [
          if ((m['original_title'] ?? m['original_name']) is String && (m['original_title'] ?? m['original_name']) != (m['title'] ?? m['name']))
            (m['original_title'] ?? m['original_name']) as String
        ],
        release: _nz(m['release_date'] ?? m['first_air_date']),
        cover: m['poster_path'] == null ? null : '${img}w500${m['poster_path']}',
        banner: m['backdrop_path'] == null ? null : '${img}w1280${m['backdrop_path']}',
        description: (m['overview'] as String?) ?? '',
        score: m['vote_average'] is num && (m['vote_count'] as num? ?? 0) > 0 ? ((m['vote_average'] as num) * 10).round() : null,
        language: m['original_language'] as String?,
        adult: m['adult'] == true,
        format: kind == 'movie' ? 'Film' : 'TV',
        url: 'https://www.themoviedb.org/$kind/${m['id']}',
      );

  static String? _nz(Object? s) => s is String && s.isNotEmpty ? s : null;

  @override
  Future<Found> details(Found f) async {
    final parts = f.sourceId.split(':');
    if (parts.first == 'movie') return _movie(parts[1]);
    if (parts.length >= 3) return season(parts[1], int.parse(parts[2].substring(1)));
    return _show(parts[1]);
  }

  Future<Found> _movie(String id) async {
    final m = await _get('/movie/$id', {'append_to_response': 'credits'}) as Map;
    final f = _parseBasic(m, 'movie');
    f.genres = [for (final g in (m['genres'] as List? ?? const [])) '${(g as Map)['name']}'];
    f.runtime = _int(m['runtime']);
    f.releaseStatus = switch (m['status']) { 'Released' => 'finished', 'Canceled' => 'cancelled', _ => 'upcoming' };
    f.creators = [
      for (final c in (((m['credits'] as Map?)?['crew'] as List?) ?? const []))
        if ((c as Map)['job'] == 'Director') '${c['name']}'
    ];
    f.studios = [for (final c in (m['production_companies'] as List? ?? const []).take(3)) '${(c as Map)['name']}'];
    final pc = m['production_countries'] as List?;
    if (pc != null && pc.isNotEmpty) f.country = (pc.first as Map)['iso_3166_1'] as String?;
    final col = m['belongs_to_collection'] as Map?;
    if (col != null) {
      try {
        final c = await _get('/collection/${col['id']}') as Map;
        final films = [for (final p in (c['parts'] as List? ?? const [])) p as Map]
          ..sort((a, b) => '${a['release_date'] ?? '9999'}'.compareTo('${b['release_date'] ?? '9999'}'));
        f.relations = [
          for (final p in films)
            if ('${p['id']}' != id)
              Relation(
                kind: 'collection',
                name: '${p['title']}',
                source: 'tmdb',
                sourceId: 'movie:${p['id']}',
                type: 'movie',
                year: int.tryParse('${p['release_date'] ?? ''}'.split('-').first),
                cover: p['poster_path'] == null ? null : '${img}w185${p['poster_path']}',
              ),
        ];
      } catch (_) {}
    }
    f.detailed = true;
    return f;
  }

  /// The show itself, with its seasons listed so each can be added on its own.
  Future<Found> _show(String id) async {
    final m = await _showRaw(id);
    final f = _parseBasic(m, 'tv');
    _fillShow(f, m);
    f.seasons = [
      for (final s in (m['seasons'] as List? ?? const []))
        if (_int((s as Map)['season_number']) != 0)
          (_int(s['season_number'])!, '${s['name']}', _int(s['episode_count']), int.tryParse('${s['air_date'] ?? ''}'.split('-').first)),
    ];
    f.total = _int(m['number_of_episodes']);
    f.detailed = true;
    return f;
  }

  void _fillShow(Found f, Map m) {
    f.genres = [for (final g in (m['genres'] as List? ?? const [])) '${(g as Map)['name']}'];
    final rt = m['episode_run_time'] as List?;
    f.runtime = rt != null && rt.isNotEmpty ? _int(rt.first) : null;
    f.releaseStatus = switch (m['status']) {
      'Ended' => 'finished',
      'Canceled' => 'cancelled',
      'Returning Series' => 'releasing',
      'In Production' || 'Planned' => 'upcoming',
      _ => 'releasing',
    };
    f.creators = [for (final c in (m['created_by'] as List? ?? const [])) '${(c as Map)['name']}'];
    f.studios = [for (final c in (m['networks'] as List? ?? const []).take(3)) '${(c as Map)['name']}'];
    final oc = m['origin_country'] as List?;
    if (oc != null && oc.isNotEmpty) f.country = '${oc.first}';
  }

  /// One season as its own title: "Show — Season 2", linked to the other seasons.
  // Shows asked for lately: importing many seasons of one asks once.
  final _shows = <String, (DateTime, Map)>{};
  Future<Map> _showRaw(String id) async {
    final old = _shows[id];
    if (old != null && DateTime.now().difference(old.$1).inMinutes < 30) return old.$2;
    final m = await _get('/tv/$id', {'append_to_response': 'credits'}) as Map;
    if (_shows.length > 300) _shows.clear();
    _shows[id] = (DateTime.now(), m);
    return m;
  }

  /// A show's season ids → season numbers.
  Future<Map<int, int>> seasonNumbers(String showId) async => {
        for (final x in ((await _showRaw(showId))['seasons'] as List? ?? const []))
          if (_int((x as Map)['id']) != null && _int(x['season_number']) != null) _int(x['id'])!: _int(x['season_number'])!,
      };

  Future<Found> season(String showId, int n) async {
    final show = await _showRaw(showId);
    final s = await _get('/tv/$showId/season/$n') as Map;
    final base = _parseBasic(show, 'tv');
    _fillShow(base, show);
    final seasons = [for (final x in (show['seasons'] as List? ?? const [])) x as Map].where((x) => _int(x['season_number']) != 0).toList();
    final showName = base.name;
    final sName = '${s['name'] ?? 'Season $n'}';
    final eps = [for (final e in (s['episodes'] as List? ?? const [])) e as Map];
    final runtimes = [for (final e in eps) _int(e['runtime'])].whereType<int>().toList();
    final today = DateTime.now();
    final todayStr = _date(today.year, today.month, today.day)!;
    Map<String, Object?>? next;
    for (final e in eps) {
      final ad = e['air_date'] as String?;
      if (ad != null && ad.compareTo(todayStr) >= 0) {
        next = {'date': ad, 'number': _int(e['episode_number'])};
        break;
      }
    }
    final lastAir = eps.isEmpty ? null : eps.last['air_date'] as String?;
    final single = seasons.length <= 1;
    return Found(
      source: 'tmdb',
      sourceId: 'tv:$showId:s$n',
      name: single && !RegExp(r'season', caseSensitive: false).hasMatch(sName) ? showName : '$showName — $sName',
      media: 'tv',
      altNames: [showName, ...base.altNames],
      release: _nz(s['air_date']) ?? base.release,
      cover: s['poster_path'] != null ? '${img}w500${s['poster_path']}' : base.cover,
      banner: base.banner,
      description: _nz(s['overview']) ?? base.description,
      genres: base.genres,
      score: s['vote_average'] is num && (s['vote_average'] as num) > 0 ? ((s['vote_average'] as num) * 10).round() : base.score,
      releaseStatus: next != null || (lastAir == null) ? (eps.isEmpty ? 'upcoming' : 'releasing') : 'finished',
      total: eps.isEmpty ? null : eps.length,
      runtime: runtimes.isEmpty ? base.runtime : (runtimes.reduce((a, b) => a + b) / runtimes.length).round(),
      creators: base.creators,
      studios: base.studios,
      country: base.country,
      language: base.language,
      next: next,
      url: 'https://www.themoviedb.org/tv/$showId/season/$n',
      format: 'Season $n',
      relations: [
        for (final x in seasons)
          if (_int(x['season_number']) != n)
            Relation(
              kind: 'season',
              name: '$showName — ${x['name']}',
              source: 'tmdb',
              sourceId: 'tv:$showId:s${x['season_number']}',
              type: 'tv',
              year: int.tryParse('${x['air_date'] ?? ''}'.split('-').first),
              cover: x['poster_path'] == null ? null : '${img}w185${x['poster_path']}',
            ),
      ],
      detailed: true,
    );
  }

  /// An IMDb id (tt…) → the film, or the first season of the show.
  Future<Found?> byImdb(String imdb) async {
    final r = await _get('/find/$imdb', {'external_source': 'imdb_id'}) as Map;
    final films = r['movie_results'] as List? ?? const [];
    if (films.isNotEmpty) return _movie('${(films.first as Map)['id']}');
    final shows = r['tv_results'] as List? ?? const [];
    if (shows.isNotEmpty) return season('${(shows.first as Map)['id']}', 1);
    return null;
  }

  /// Refreshes a film's date or a season's next episode.
  Future<Map<String, Object?>> refresh(String sourceId) async {
    final f = await details(Found(source: 'tmdb', sourceId: sourceId, name: '', media: sourceId.startsWith('movie') ? 'movie' : 'tv'));
    return {
      'release': f.release,
      'releaseStatus': f.releaseStatus,
      'total': f.total,
      'next': f.next,
      if (f.relations.isNotEmpty) 'relations': [for (final r in f.relations) r.toJson()],
    };
  }
}

// ---------------------------------------------------------------- IGDB

class Igdb extends Source {
  @override
  String get id => 'igdb';
  @override
  String get name => 'IGDB';
  @override
  List<String> get media => const ['game'];
  @override
  bool get ready => Settings.I.igdbId.trim().isNotEmpty && Settings.I.igdbSecret.trim().isNotEmpty;
  @override
  String get needs => 'a free Twitch app (client ID and secret) for IGDB';

  String? _token;
  DateTime _expires = DateTime(0);

  Future<String> _auth() async {
    if (_token != null && DateTime.now().isBefore(_expires)) return _token!;
    final r = await Net.I.postForm(Uri.parse('https://id.twitch.tv/oauth2/token'), {
      'client_id': Settings.I.igdbId.trim(),
      'client_secret': Settings.I.igdbSecret.trim(),
      'grant_type': 'client_credentials',
    }) as Map;
    _token = r['access_token'] as String?;
    if (_token == null) throw const NetError('Twitch didn\'t accept the IGDB client ID and secret. Check them in Settings → Lookup.');
    _expires = DateTime.now().add(Duration(seconds: (_int(r['expires_in']) ?? 3600) - 300));
    return _token!;
  }

  Future<List> _q(String endpoint, String body) async {
    final tok = await _auth();
    final r = await Net.I.postText(Uri.parse('https://api.igdb.com/v4/$endpoint'), body,
        headers: {'client-id': Settings.I.igdbId.trim(), 'authorization': 'Bearer $tok'});
    return r is List ? r : const [];
  }

  static const _fields = 'fields name,alternative_names.name,cover.image_id,artworks.image_id,screenshots.image_id,first_release_date,summary,'
      'genres.name,themes.name,platforms.abbreviation,platforms.name,total_rating,rating,aggregated_rating,'
      'involved_companies.company.name,involved_companies.developer,involved_companies.publisher,game_type,game_status,url,'
      'collections.name,franchises.name,parent_game.name,parent_game.cover.image_id,parent_game.first_release_date,'
      'dlcs.name,dlcs.cover.image_id,dlcs.first_release_date,expansions.name,expansions.cover.image_id,expansions.first_release_date,'
      'remakes.name,remakes.first_release_date,remasters.name,remasters.first_release_date';

  static String _cover(String id, [String size = 't_cover_big']) => 'https://images.igdb.com/igdb/image/upload/$size/$id.jpg';

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final q = query.replaceAll('"', '\\"');
    final r = await _q('games', '$_fields; search "$q"; limit 20;');
    return [for (final m in r) _parse(m as Map)];
  }

  @override
  Future<Found> details(Found f) async {
    final r = await _q('games', '$_fields; where id = ${f.sourceId};');
    if (r.isEmpty) throw const NetError('IGDB doesn\'t have that any more.');
    final out = _parse(r.first as Map);
    // How long it takes (IGDB's "time to beat", in seconds).
    try {
      final t = await _q('game_time_to_beats', 'fields normally,hastily,completely; where game_id = ${f.sourceId};');
      if (t.isNotEmpty) {
        final m = t.first as Map;
        final secs = _int(m['normally'] ?? m['hastily'] ?? m['completely']);
        if (secs != null && secs > 0) out.total = (secs / 3600).round();
      }
    } catch (_) {}
    // Other games in the same series.
    try {
      final colls = (r.first as Map)['collections'] as List?;
      if (colls != null && colls.isNotEmpty) {
        final cid = (colls.first as Map)['id'];
        final g = await _q('games', 'fields name,cover.image_id,first_release_date; where collections = ($cid) & game_type = (0,8,9,10) & id != ${f.sourceId}; sort first_release_date asc; limit 30;');
        out.relations = [
          ...out.relations,
          for (final x in g)
            Relation(
              kind: 'collection',
              name: '${(x as Map)['name']}',
              source: 'igdb',
              sourceId: '${x['id']}',
              type: 'game',
              year: int.tryParse((_dayFromEpoch(_int(x['first_release_date'])) ?? '').split('-').first),
              cover: (x['cover'] as Map?)?['image_id'] == null ? null : _cover('${(x['cover'] as Map)['image_id']}', 't_thumb'),
            ),
        ];
      }
    } catch (_) {}
    out.detailed = true;
    return out;
  }

  /// Steam app ids → game names (IGDB keeps Steam's ids).
  Future<Map<String, String>> steamNames(List<String> appIds) async {
    final out = <String, String>{};
    for (var i = 0; i < appIds.length; i += 100) {
      final part = appIds.sublist(i, (i + 100).clamp(0, appIds.length));
      final r = await _q('external_games', 'fields uid,game.name; where external_game_source = 1 & uid = (${part.map((x) => '"$x"').join(',')}); limit 500;');
      for (final x in r) {
        final m = x as Map;
        final n = (m['game'] as Map?)?['name'];
        if (n != null) out['${m['uid']}'] = '$n';
      }
    }
    return out;
  }

  Future<Found?> bySteam(String appId) async {
    final r = await _q('external_games', 'fields game; where external_game_source = 1 & uid = "$appId"; limit 1;');
    if (r.isEmpty) return null;
    final g = (r.first as Map)['game'];
    final gid = g is Map ? g['id'] : g;
    if (gid == null) return null;
    return details(Found(source: 'igdb', sourceId: '$gid', name: '', media: 'game'));
  }

  Found _parse(Map m) {
    final companies = [for (final c in (m['involved_companies'] as List? ?? const [])) c as Map];
    String compName(Map c) => '${(c['company'] as Map?)?['name'] ?? ''}';
    final release = _dayFromEpoch(_int(m['first_release_date']));
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final rels = <Relation>[];
    void rel(String kind, Object? x) {
      if (x is Map) {
        rels.add(Relation(
          kind: kind,
          name: '${x['name']}',
          source: 'igdb',
          sourceId: '${x['id']}',
          type: 'game',
          year: int.tryParse((_dayFromEpoch(_int(x['first_release_date'])) ?? '').split('-').first),
          cover: (x['cover'] as Map?)?['image_id'] == null ? null : _cover('${(x['cover'] as Map)['image_id']}', 't_thumb'),
        ));
      } else if (x is List) {
        for (final y in x) {
          rel(kind, y);
        }
      }
    }

    rel('source', m['parent_game']);
    rel('dlc', m['dlcs']);
    rel('dlc', m['expansions']);
    rel('alternative', m['remakes']);
    rel('alternative', m['remasters']);
    final art = (m['artworks'] as List?)?.cast<Map>() ?? (m['screenshots'] as List?)?.cast<Map>();
    final score = m['total_rating'] ?? m['rating'] ?? m['aggregated_rating'];
    return Found(
      source: 'igdb',
      sourceId: '${m['id']}',
      name: '${m['name'] ?? ''}',
      media: 'game',
      altNames: [for (final a in (m['alternative_names'] as List? ?? const []).take(5)) '${(a as Map)['name']}'],
      release: release,
      cover: (m['cover'] as Map?)?['image_id'] == null ? null : _cover('${(m['cover'] as Map)['image_id']}'),
      banner: art == null || art.isEmpty ? null : _cover('${art.first['image_id']}', 't_1080p'),
      description: '${m['summary'] ?? ''}',
      genres: {
        for (final g in (m['genres'] as List? ?? const [])) '${(g as Map)['name']}',
        for (final g in (m['themes'] as List? ?? const [])) '${(g as Map)['name']}',
      }.toList(),
      score: score is num ? score.round() : null,
      releaseStatus: m['first_release_date'] == null ? 'upcoming' : (_int(m['first_release_date'])! > now ? 'upcoming' : 'finished'),
      creators: [for (final c in companies) if (c['developer'] == true) compName(c)],
      studios: [for (final c in companies) if (c['publisher'] == true) compName(c)],
      platforms: [for (final p in (m['platforms'] as List? ?? const [])) '${(p as Map)['abbreviation'] ?? p['name']}'],
      relations: rels,
      url: m['url'] as String?,
      format: switch (_int(m['game_type'])) { 1 => 'DLC', 2 => 'Expansion', 4 => 'Standalone expansion', 8 => 'Remake', 9 => 'Remaster', 3 => 'Bundle', _ => 'Game' },
    );
  }
}

// ---------------------------------------------------------------- Open Library and Google Books

class OpenLibrary extends Source {
  @override
  String get id => 'openlibrary';
  @override
  String get name => 'Open Library';
  @override
  List<String> get media => const ['book'];

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final r = await Net.I.getJson(Uri.https('openlibrary.org', '/search.json', {
      'q': query,
      'limit': '20',
      'fields': 'key,title,subtitle,author_name,first_publish_year,cover_i,number_of_pages_median,subject,isbn,language,ratings_average,publisher,series_name,series_position',
    }));
    return [for (final d in ((r as Map?)?['docs'] as List? ?? const [])) _parse(d as Map)];
  }

  Future<Found?> byIsbn(String isbn, {bool detailed = true}) async {
    final r = await Net.I.getJson(Uri.https('openlibrary.org', '/search.json', {
      'isbn': isbn,
      'limit': '1',
      'fields': 'key,title,subtitle,author_name,first_publish_year,cover_i,number_of_pages_median,subject,isbn,language,ratings_average,publisher',
    }));
    final docs = (r as Map?)?['docs'] as List? ?? const [];
    if (docs.isEmpty) return null;
    final f = _parse(docs.first as Map);
    return detailed ? details(f) : f;
  }

  /// The cover of exactly this edition (a volume's own, in its own language).
  Future<String?> editionCover(String isbn) async {
    try {
      final e = await Net.I.getJson(Uri.https('openlibrary.org', '/isbn/$isbn.json')) as Map?;
      final id = (e?['covers'] as List?)?.whereType<int>().where((c) => c > 0).firstOrNull;
      return id == null ? null : 'https://covers.openlibrary.org/b/id/$id-L.jpg';
    } catch (_) {
      return null;
    }
  }

  Found _parse(Map d) {
    final cover = d['cover_i'];
    final subjects = [for (final s in (d['subject'] as List? ?? const []).take(40)) '$s'];
    return Found(
      source: 'openlibrary',
      sourceId: '${d['key']}'.replaceFirst('/works/', ''),
      name: [d['title'], if (d['subtitle'] != null && '${d['subtitle']}'.length < 40) d['subtitle']].join(': '),
      media: 'book',
      release: _date(_int(d['first_publish_year'])),
      cover: cover == null ? null : 'https://covers.openlibrary.org/b/id/$cover-L.jpg',
      genres: _bookGenres(subjects),
      score: d['ratings_average'] is num ? ((d['ratings_average'] as num) * 20).round() : null,
      total: _int(d['number_of_pages_median']),
      creators: [for (final a in (d['author_name'] as List? ?? const []).take(3)) '$a'],
      studios: [for (final a in (d['publisher'] as List? ?? const []).take(2)) '$a'],
      url: 'https://openlibrary.org${d['key']}',
      releaseStatus: 'finished',
      format: 'Book',
    );
  }

  @override
  Future<Found> details(Found f) async {
    final w = await Net.I.getJson(Uri.https('openlibrary.org', '/works/${f.sourceId}.json')) as Map;
    final desc = w['description'];
    f.description = _clean(desc is Map ? '${desc['value']}' : (desc as String? ?? f.description));
    final subj = [for (final s in (w['subjects'] as List? ?? const []).take(60)) '$s'];
    if (subj.isNotEmpty) f.genres = _bookGenres(subj);
    f.detailed = true;
    return f;
  }
}

class GoogleBooks extends Source {
  @override
  String get id => 'googlebooks';
  @override
  String get name => 'Google Books';
  @override
  List<String> get media => const ['book'];

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final r = await Net.I.getJson(Uri.https('www.googleapis.com', '/books/v1/volumes', {'q': query, 'maxResults': '20', 'printType': 'books'}));
    return [for (final v in ((r as Map?)?['items'] as List? ?? const [])) _parse(v as Map)];
  }

  Found _parse(Map v) {
    final i = (v['volumeInfo'] as Map?) ?? const {};
    final links = (i['imageLinks'] as Map?) ?? const {};
    var cover = (links['thumbnail'] ?? links['smallThumbnail']) as String?;
    cover = cover?.replaceFirst('http://', 'https://').replaceFirst('&edge=curl', '');
    return Found(
      source: 'googlebooks',
      sourceId: '${v['id']}',
      name: [i['title'], if (i['subtitle'] != null && '${i['subtitle']}'.length < 40) i['subtitle']].join(': '),
      media: 'book',
      release: i['publishedDate'] as String?,
      cover: cover,
      description: _clean(i['description'] as String?),
      genres: _bookGenres([for (final c in (i['categories'] as List? ?? const [])) '$c']),
      score: i['averageRating'] is num ? ((i['averageRating'] as num) * 20).round() : null,
      total: _int(i['pageCount']),
      creators: [for (final a in (i['authors'] as List? ?? const [])) '$a'],
      studios: [if (i['publisher'] != null) '${i['publisher']}'],
      language: i['language'] as String?,
      url: i['infoLink'] as String?,
      releaseStatus: 'finished',
      format: 'Book',
    );
  }

  @override
  Future<Found> details(Found f) async {
    final v = await Net.I.getJson(Uri.https('www.googleapis.com', '/books/v1/volumes/${f.sourceId}')) as Map;
    final out = _parse(v);
    out.detailed = true;
    return out;
  }
}

/// Book subjects are long and messy; these are the ones worth filtering by.
List<String> _bookGenres(List<String> subjects) {
  const known = [
    'Fantasy', 'Science Fiction', 'Mystery', 'Thriller', 'Horror', 'Romance', 'Historical Fiction', 'Biography', 'History',
    'Self-Help', 'Philosophy', 'Psychology', 'Science', 'Poetry', 'Classics', 'Young Adult', 'Adventure', 'Crime', 'Humor',
    'Business', 'Religion', 'Literary Fiction', 'Short Stories', 'Dystopian', 'Memoir', 'Travel', 'Cooking', 'Art', 'Children',
  ];
  final out = <String>{};
  for (final s in subjects) {
    final l = s.toLowerCase();
    for (final k in known) {
      if (l.contains(k.toLowerCase()) || (k == 'Science Fiction' && (l.contains('sci-fi') || l == 'science fiction'))) out.add(k);
    }
    if (l == 'fiction' && out.isEmpty) out.add('Fiction');
  }
  return out.take(6).toList();
}

// ---------------------------------------------------------------- Comic Vine

class ComicVine extends Source {
  @override
  String get id => 'comicvine';
  @override
  String get name => 'Comic Vine';
  @override
  List<String> get media => const ['comic'];
  @override
  bool get ready => Settings.I.comicVineKey.trim().isNotEmpty;
  @override
  String get needs => 'a free Comic Vine key';

  Future<Object?> _get(String path, Map<String, String> q) =>
      Net.I.getJson(Uri.https('comicvine.gamespot.com', '/api$path', {...q, 'api_key': Settings.I.comicVineKey.trim(), 'format': 'json'}));

  static const _fields = 'id,name,start_year,publisher,image,count_of_issues,deck,description,site_detail_url,aliases,first_issue,last_issue';

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final r = await _get('/search/', {'resources': 'volume', 'query': query, 'limit': '20', 'field_list': _fields});
    final m = r as Map? ?? const {};
    if (m['status_code'] != null && m['status_code'] != 1) throw NetError('Comic Vine: ${m['error']}');
    return [for (final v in (m['results'] as List? ?? const [])) _parse(v as Map)];
  }

  Found _parse(Map v) {
    final img = (v['image'] as Map?) ?? const {};
    return Found(
      source: 'comicvine',
      sourceId: '${v['id']}',
      name: '${v['name'] ?? ''}',
      media: 'comic',
      altNames: [for (final a in '${v['aliases'] ?? ''}'.split('\n')) if (a.trim().isNotEmpty) a.trim()],
      release: _date(_int(v['start_year'])),
      cover: (img['super_url'] ?? img['medium_url'] ?? img['original_url']) as String?,
      description: _clean((v['description'] ?? v['deck']) as String?),
      total: _int(v['count_of_issues']),
      studios: [if ((v['publisher'] as Map?)?['name'] != null) '${(v['publisher'] as Map)['name']}'],
      url: v['site_detail_url'] as String?,
      format: 'Volume',
    );
  }

  @override
  Future<Found> details(Found f) async {
    final r = await _get('/volume/4050-${f.sourceId}/', {'field_list': '$_fields,people,concepts'}) as Map;
    final v = (r['results'] as Map?) ?? const {};
    final out = _parse(v);
    out.creators = [for (final p in (v['people'] as List? ?? const []).take(4)) '${(p as Map)['name']}'];
    out.genres = [for (final c in (v['concepts'] as List? ?? const []).take(5)) '${(c as Map)['name']}'];
    out.detailed = true;
    return out;
  }
}

// ---------------------------------------------------------------- MangaUpdates

class MangaUpdates extends Source {
  @override
  String get id => 'mangaupdates';
  @override
  String get name => 'MangaUpdates';
  @override
  List<String> get media => const ['manga', 'lightnovel', 'webnovel'];

  static const _adult = {'adult', 'hentai', 'smut', 'mature', 'doujinshi'};

  @override
  Future<List<Found>> search(String query, {String? media}) async {
    final types = switch (media) {
      'lightnovel' || 'webnovel' => ['Novel'],
      'manga' => ['Manga', 'Manhwa', 'Manhua', 'Doujinshi', 'OEL'],
      _ => null,
    };
    final r = await Net.I.postJson(Uri.parse('https://api.mangaupdates.com/v1/series/search'), {
      'search': query,
      'perpage': 20,
      if (types != null) 'type': types,
    });
    final out = <Found>[];
    for (final x in ((r as Map?)?['results'] as List? ?? const [])) {
      final rec = (x as Map)['record'] as Map? ?? const {};
      final f = _parse(rec, wanted: media);
      if (f.adult && !Settings.I.adultResults) continue;
      final hit = x['hit_title'] as String?;
      if (hit != null && hit != f.name) f.altNames = [hit, ...f.altNames];
      out.add(f);
    }
    return out;
  }

  Found _parse(Map rec, {String? wanted}) {
    final type = '${rec['type'] ?? ''}';
    final genres = [for (final g in (rec['genres'] as List? ?? const [])) '${(g as Map)['genre']}'];
    final media = type == 'Novel' ? (wanted == 'lightnovel' ? 'lightnovel' : 'webnovel') : 'manga';
    var name = '${rec['title'] ?? ''}';
    name = name.replaceFirst(RegExp(r'\s*\(Novel\)$'), '');
    final img = ((rec['image'] as Map?)?['url'] as Map?) ?? const {};
    final rating = rec['bayesian_rating'];
    return Found(
      source: 'mangaupdates',
      sourceId: '${rec['series_id']}',
      name: name,
      media: media,
      release: _date(int.tryParse('${rec['year'] ?? ''}')),
      cover: img['original'] as String?,
      description: _clean((rec['description'] as String?)?.replaceAll(RegExp(r'\*\*|\\'), '')),
      genres: genres.where((g) => !_adult.contains(g.toLowerCase())).toList(),
      score: rating is num && rating > 0 ? (rating * 10).round() : null,
      url: rec['url'] as String?,
      adult: genres.any((g) => _adult.contains(g.toLowerCase()) && g != 'Mature'),
      format: type.isEmpty ? null : type,
    );
  }

  @override
  Future<Found> details(Found f) async {
    final r = await Net.I.getJson(Uri.parse('https://api.mangaupdates.com/v1/series/${f.sourceId}')) as Map;
    final out = _parse(r, wanted: f.media);
    out.altNames = [for (final a in (r['associated'] as List? ?? const []).take(10)) '${(a as Map)['title']}'].where((a) => RegExp(r'[A-Za-z]').hasMatch(a)).toList();
    out.creators = [for (final a in (r['authors'] as List? ?? const [])) '${(a as Map)['name']}'].toSet().toList();
    out.studios = [for (final p in (r['publishers'] as List? ?? const []).take(3)) '${(p as Map)['publisher_name']}'];
    final latest = int.tryParse('${r['latest_chapter'] ?? ''}');
    final done = r['completed'] == true;
    out.releaseStatus = done ? 'finished' : 'releasing';
    if (done && latest != null && latest > 0) out.total = latest;
    out.relations = [
      for (final x in (r['related_series'] as List? ?? const []))
        Relation(
          kind: switch ('${(x as Map)['relation_type']}') {
            'Sequel' => 'sequel',
            'Prequel' => 'prequel',
            'Side Story' => 'side',
            'Spin-Off' => 'spinoff',
            'Adapted From' => 'source',
            'Adaptation' => 'adaptation',
            'Alternate Story' => 'alternative',
            _ => 'other',
          },
          name: '${x['related_series_name']}'.replaceFirst(RegExp(r'\s*\(Novel\)$'), ' (novel)'),
          source: 'mangaupdates',
          sourceId: '${x['related_series_id']}',
          type: '${x['related_series_name']}'.contains('(Novel)') ? 'lightnovel' : 'manga',
        ),
    ];
    out.detailed = true;
    return out;
  }
}

// ---------------------------------------------------------------- the registry

class Lookup {
  Lookup._();
  static final Lookup I = Lookup._();

  final anilist = AniList();
  final tmdb = Tmdb();
  final igdb = Igdb();
  final openLibrary = OpenLibrary();
  final googleBooks = GoogleBooks();
  final comicVine = ComicVine();
  final mangaUpdates = MangaUpdates();

  List<Source> get all => [anilist, tmdb, igdb, openLibrary, googleBooks, comicVine, mangaUpdates];

  Source? byId(String? id) => all.where((s) => s.id == id).firstOrNull;

  /// The sources to try for a media type, best first.
  List<Source> forMedia(String media) => switch (media) {
        'movie' || 'tv' => [tmdb],
        'anime' => [anilist],
        'manga' => [anilist, mangaUpdates],
        'lightnovel' => [anilist, mangaUpdates],
        'webnovel' => [mangaUpdates, anilist],
        'book' => [openLibrary, googleBooks],
        'comic' => [comicVine],
        'game' => [igdb],
        _ => [anilist],
      };

  /// Searches the best ready source for [media], falling back to the next.
  /// With no media, searches a few sources and mixes the results.
  Future<(List<Found>, String?)> search(String query, {String? media}) async {
    if (media == null) {
      final out = <Found>[];
      String? note;
      for (final s in [anilist, if (tmdb.ready) tmdb, if (igdb.ready) igdb, openLibrary]) {
        try {
          out.addAll((await s.search(query)).take(8));
        } catch (e) {
          note = '$e';
        }
      }
      if (!tmdb.ready) note = 'Films and TV need ${tmdb.needs} (Settings → Lookup).';
      return (out, out.isEmpty ? note : null);
    }
    String? note;
    for (final s in forMedia(media)) {
      if (!s.ready) {
        note = '${mediaOf(media).plural} need ${s.needs}. Add it in Settings → Lookup.';
        continue;
      }
      try {
        final r = await s.search(query, media: media);
        if (r.isNotEmpty) return (_exactFirst(query, r), null);
      } catch (e) {
        note = '$e';
      }
    }
    return (<Found>[], note);
  }

  /// Puts results whose name matches the search exactly at the top.
  static List<Found> _exactFirst(String q, List<Found> r) {
    String n(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final k = n(q);
    final exact = r.where((f) => n(f.name) == k || f.altNames.any((a) => n(a) == k)).toList();
    return [...exact, ...r.where((f) => !exact.contains(f))];
  }

  Future<Found> details(Found f) async {
    final s = byId(f.source);
    if (s == null) return f;
    return s.details(f);
  }

  /// Turns a relation into something that can be looked up and added.
  Found fromRelation(Relation r) => Found(
        source: r.source ?? '',
        sourceId: r.sourceId ?? '',
        name: r.name,
        media: r.type ?? 'movie',
        cover: r.cover,
        release: r.year?.toString(),
      );

  /// Encodes a [Found] for keeping in memory between screens.
  static String encode(Found f) => jsonEncode(f.toJson());
}


/// English words, not romaji: "The Girl I Saved on the Train" yes,
/// "Kounai Sandai Bijo no Himo Shitemasu" no.
bool looksEnglish(String s) {
  if (!RegExp(r'^[\x20-\x7E\u2018-\u201F\u2013\u2014\u2026]+$').hasMatch(s)) return false;
  final w = s.toLowerCase().split(RegExp(r"[^a-z']+")).where((x) => x.isNotEmpty).toList();
  if (w.length < 3) return false;
  const en = {'the', 'a', 'an', 'of', 'in', 'my', 'to', 'is', 'and', 'with', 'i', 'who', 'that', 'for', 'at', 'me', 'her', 'his', 'be', 'when', 'how', 'was', 'into', 'from', 'school', 'girl', 'girls', 'world', 'life', 'love'};
  const romaji = {'no', 'wo', 'ga', 'ni', 'wa', 'de', 'desu', 'shite', 'suru', 'kun', 'san', 'chan', 'sama', 'ore', 'boku', 'watashi', 'kanojo', 'imouto', 'onii', 'tensei', 'isekai'};
  final e = w.where(en.contains).length;
  final r = w.where(romaji.contains).length;
  return e >= 2 && e > r;
}

// ---------------------------------------------------------------- recommendations

extension RecLookups on Lookup {
  /// What a source suggests for people who liked [f] ("if you liked this…").
  Future<List<Found>> similar(String source, String sourceId) async {
    switch (source) {
      case 'anilist':
        final d = await anilist._q('query(\$id: Int) { Media(id: \$id) { recommendations(perPage: 12, sort: RATING_DESC) { nodes { rating mediaRecommendation { ${AniList._fields} } } } } }', {'id': int.parse(sourceId)});
        final nodes = ((((d['Media'] as Map?)?['recommendations'] as Map?)?['nodes']) as List?) ?? const [];
        return [
          for (final n in nodes)
            if ((n as Map)['mediaRecommendation'] is Map && ((n['rating'] as num?) ?? 0) >= 0) AniList.parse(n['mediaRecommendation'] as Map),
        ];
      case 'tmdb':
        if (!tmdb.ready) return const [];
        final parts = sourceId.split(':');
        final r = await tmdb._get('/${parts[0]}/${parts[1]}/recommendations');
        return [for (final m in ((r as Map?)?['results'] as List? ?? const []).take(12)) tmdb._parseBasic(m as Map, parts[0])];
      case 'igdb':
        if (!igdb.ready) return const [];
        final r = await igdb._q('games', 'fields similar_games; where id = $sourceId;');
        final ids = r.isEmpty ? const [] : ((r.first as Map)['similar_games'] as List? ?? const []);
        if (ids.isEmpty) return const [];
        final g = await igdb._q('games', '${Igdb._fields}; where id = (${ids.take(12).join(',')}); limit 12;');
        return [for (final m in g) igdb._parse(m as Map)];
      default:
        return const [];
    }
  }

  /// Other works by a person or studio, in the media a title of yours came from.
  Future<List<Found>> worksBy(String who, String media) async {
    if (media == 'anime' || media == 'manga' || media == 'lightnovel' || media == 'webnovel') {
      Map d = const {};
      try {
        d = await anilist._q('query(\$q: String) { Staff(search: \$q) { staffMedia(perPage: 15, sort: POPULARITY_DESC) { nodes { ${AniList._fields} } } } }', {'q': who});
      } catch (_) {}
      final staff = ((((d['Staff'] as Map?)?['staffMedia'] as Map?)?['nodes']) as List?);
      if (staff != null && staff.isNotEmpty) return [for (final m in staff) AniList.parse(m as Map)];
      final s = await anilist._q('query(\$q: String) { Studio(search: \$q) { media(perPage: 15, sort: POPULARITY_DESC, isMain: true) { nodes { ${AniList._fields} } } } }', {'q': who});
      return [for (final m in ((((s['Studio'] as Map?)?['media'] as Map?)?['nodes']) as List? ?? const [])) AniList.parse(m as Map)];
    }
    if (media == 'movie' || media == 'tv') {
      if (!tmdb.ready) return const [];
      final p = await tmdb._get('/search/person', {'query': who}) as Map?;
      final people = (p?['results'] as List?) ?? const [];
      if (people.isEmpty) return const [];
      final id = (people.first as Map)['id'];
      final c = await tmdb._get('/person/$id/combined_credits') as Map?;
      final all = <Map>[for (final x in [...(c?['crew'] as List? ?? const []), ...(c?['cast'] as List? ?? const [])]) x as Map];
      all.sort((a, b) => ((b['popularity'] as num?) ?? 0).compareTo((a['popularity'] as num?) ?? 0));
      final seen = <Object?>{};
      return [
        for (final m in all)
          if ((m['media_type'] == 'movie' || m['media_type'] == 'tv') && seen.add('${m['media_type']}${m['id']}') && (m['vote_count'] as num? ?? 0) > 20)
            tmdb._parseBasic(m, m['media_type'] as String),
      ].take(15).toList();
    }
    if (media == 'book') {
      final r = await Net.I.getJson(Uri.https('openlibrary.org', '/search.json', {
        'author': who,
        'limit': '15',
        'sort': 'rating',
        'fields': 'key,title,subtitle,author_name,first_publish_year,cover_i,number_of_pages_median,subject,isbn,language,ratings_average,publisher',
      }));
      return [for (final d in ((r as Map?)?['docs'] as List? ?? const [])) openLibrary._parse(d as Map)];
    }
    if (media == 'game' && igdb.ready) {
      final q = who.replaceAll('"', '\\"');
      final co = await igdb._q('companies', 'fields developed; where name = "$q"; limit 1;');
      final ids = co.isEmpty ? const [] : ((co.first as Map)['developed'] as List? ?? const []);
      if (ids.isEmpty) return const [];
      final g = await igdb._q('games', '${Igdb._fields}; where id = (${ids.take(40).join(',')}) & game_type = (0,8,9,10); sort total_rating_count desc; limit 15;');
      return [for (final m in g) igdb._parse(m as Map)];
    }
    return const [];
  }
}

/// A [Found] read back from [Found.toJson].
Found foundFromJson(Map m) => Found(
      source: '${m['source'] ?? ''}',
      sourceId: '${m['sourceId'] ?? ''}',
      name: '${m['name'] ?? ''}',
      media: '${m['media'] ?? 'movie'}',
      altNames: [for (final x in (m['altNames'] as List? ?? const [])) '$x'],
      release: m['release'] as String?,
      cover: m['cover'] as String?,
      banner: m['banner'] as String?,
      description: (m['description'] as String?) ?? '',
      genres: [for (final x in (m['genres'] as List? ?? const [])) '$x'],
      score: _int(m['score']),
      releaseStatus: m['releaseStatus'] as String?,
      total: _int(m['total']),
      volumes: _int(m['volumes']),
      runtime: _int(m['runtime']),
      creators: [for (final x in (m['creators'] as List? ?? const [])) '$x'],
      studios: [for (final x in (m['studios'] as List? ?? const [])) '$x'],
      platforms: [for (final x in (m['platforms'] as List? ?? const [])) '$x'],
      country: m['country'] as String?,
      language: m['language'] as String?,
      url: m['sourceUrl'] as String?,
      format: m['format'] as String?,
    );
