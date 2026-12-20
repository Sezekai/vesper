import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'jobs.dart';
import 'log.dart';
import 'lookup.dart';
import 'model.dart';
import 'paths.dart';
import 'site_import.dart' show normTitle;
import 'store.dart';

/// Why something is recommended.
enum RecKind { planned, related, people, similar }

const recKindNames = {
  RecKind.planned: 'On your plan list',
  RecKind.related: 'Sequels and series',
  RecKind.people: 'Same people',
  RecKind.similar: 'Liked by fans of',
};

/// One recommendation: the title, and every reason it came up.
class RecItem {
  RecItem(this.f, {this.local});
  final Found f;

  /// The title's id when it's already in your library.
  String? local;
  final why = <RecKind, List<String>>{};
  Iterable<RecKind> get kinds => why.keys;
  Iterable<String> get reasons => why.values.expand((x) => x);
  double score = 0;

  String get key => local ?? '${f.source}:${f.sourceId}';

  void add(RecKind k, String why, double w) {
    final l = this.why.putIfAbsent(k, () => []);
    if (!l.contains(why)) l.add(why);
    score += w;
  }

  /// Rough time to get through it, in minutes; null when unknown.
  int? get minutes {
    final f = this.f;
    switch (f.media) {
      case 'movie':
        return f.runtime;
      case 'tv':
      case 'anime':
        final eps = f.total;
        if (eps == null) return f.media == 'movie' ? f.runtime : null;
        return eps * (f.runtime ?? 24);
      case 'game':
        return f.total == null ? null : f.total! * 60;
      case 'book':
      case 'lightnovel':
      case 'webnovel':
        return f.total == null ? null : (f.total! * 1.5).round();
      case 'manga':
      case 'comic':
        return f.total == null ? null : f.total! * 5;
    }
    return null;
  }
}

/// Suggestions of what to watch, read or play next: your plan list, sequels and
/// other parts of things you've seen, more by the people behind what you
/// liked, and what each source suggests for fans of your best-rated titles.
class Recs extends ChangeNotifier {
  Recs._();
  static final Recs I = Recs._();

  /// What the sources suggested last time, kept between runs:
  /// key → (found, [(kind, why, weight)]).
  final _fetched = <String, (Found, List<(RecKind, String, double)>)>{};
  int? fetchedAt;
  final hidden = <String>{};
  bool _loaded = false;
  bool running = false;

  File get _file => File(p.join(AppPaths.I.data, 'recommendations.json'));

  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!_file.existsSync()) return;
      final m = jsonDecode(_file.readAsStringSync()) as Map;
      fetchedAt = (m['at'] as num?)?.toInt();
      hidden.addAll([for (final x in (m['hidden'] as List? ?? const [])) '$x']);
      for (final e in (m['items'] as List? ?? const [])) {
        final mm = e as Map;
        final f = foundFromJson(mm['f'] as Map);
        _fetched['${f.source}:${f.sourceId}'] = (f, [
          for (final r in (mm['why'] as List? ?? const []))
            (RecKind.values.byName('${(r as List)[0]}'), '${r[1]}', (r[2] as num).toDouble()),
        ]);
      }
    } catch (e) {
      AppLog.I.warn('Recommendations couldn\'t be read: $e');
    }
  }

  void _save() {
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(jsonEncode({
        'at': fetchedAt,
        'hidden': hidden.toList(),
        'items': [
          for (final e in _fetched.values)
            {
              'f': e.$1.toJson(),
              'why': [for (final w in e.$2) [w.$1.name, w.$2, w.$3]],
            },
        ],
      }));
    } catch (e) {
      AppLog.I.warn('Recommendations couldn\'t be saved: $e');
    }
  }

  void hide(String key) {
    hidden.add(key);
    _save();
    notifyListeners();
  }

  void unhide(String key) {
    hidden.remove(key);
    _save();
    notifyListeners();
  }

  void unhideAll() {
    hidden.clear();
    _save();
    notifyListeners();
  }

  /// How much a title says about your taste: well-rated titles count most, a
  /// finished one with no rating a little, a badly rated one not at all.
  static double weight(Title t) {
    if (t.rating != null) return ((t.rating! - 5) / 5).clamp(-1, 1).toDouble();
    if (t.status == S.completed) return 0.35;
    if (t.status == S.progress) return 0.2;
    return 0;
  }

  /// Every suggestion, best first. Titles you've finished, are watching or
  /// dropped never show; ones on your plan list or on hold do.
  List<RecItem> build(Store st) {
    load();
    final out = <String, RecItem>{};
    final byName = <String, Title>{};
    final bySource = <String, Title>{};
    for (final t in st.titles) {
      if (t.source != null) bySource['${t.source}:${t.sourceId}'] = t;
      byName['${normTitle(t.name)}|${t.year ?? ''}'] = t;
    }
    Title? have(Found f) => bySource['${f.source}:${f.sourceId}'] ?? byName['${normTitle(f.name)}|${f.year ?? ''}'];
    bool open(Title t) => t.status == S.planned || t.status == S.hold;

    RecItem? item(Found f) {
      final t = have(f);
      if (t != null && !open(t)) return null;
      if (t != null) {
        return out.putIfAbsent(t.id, () => RecItem(_foundOf(t), local: t.id));
      }
      return out.putIfAbsent('${f.source}:${f.sourceId}', () => RecItem(f));
    }

    // Your plan list and anything on hold.
    for (final t in st.titles) {
      if (!open(t)) continue;
      final r = item(_foundOf(t))!;
      r.add(RecKind.planned, t.status == S.hold ? 'On hold' : 'On your plan list', 0.6 + (t.favourite ? 0.3 : 0) + (t.score ?? 60) / 400);
    }

    // Sequels, other seasons and series parts of what you've seen.
    const kinds = {'sequel': 1.0, 'prequel': 0.6, 'season': 0.9, 'side': 0.5, 'spinoff': 0.5, 'collection': 0.7, 'parent': 0.4, 'adaptation': 0.3, 'source': 0.3, 'alternative': 0.2};
    for (final t in st.titles) {
      if (t.status != S.completed && t.status != S.progress) continue;
      final w = weight(t);
      if (w < 0) continue;
      for (final rel in t.relations) {
        final k = kinds[rel.kind];
        if (k == null || rel.local != null || rel.source == null) continue;
        final r = item(Lookup.I.fromRelation(rel));
        r?.add(RecKind.related, '${_relWord(rel.kind)} ${t.name}', k * (0.6 + w));
      }
    }
    // Other parts of your series that you haven't added.
    for (final s in st.allSeries) {
      final parts = st.partsOf(s.id);
      if (parts.isEmpty) continue;
      final best = parts.map(weight).reduce((a, b) => a > b ? a : b);
      for (final t in parts) {
        if (open(t)) out[t.id]?.add(RecKind.related, 'Next in ${s.name}', 0.5 + best);
      }
    }

    // What the sources found last time.
    for (final e in _fetched.values) {
      final r = item(e.$1);
      if (r == null) continue;
      for (final w in e.$2) {
        r.add(w.$1, w.$2, w.$3);
      }
    }

    final list = out.values.where((r) => !hidden.contains(r.key)).toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return list;
  }

  static String _relWord(String kind) => switch (kind) {
        'sequel' => 'Sequel to',
        'prequel' => 'Prequel to',
        'season' => 'Another season of',
        'side' => 'Side story of',
        'spinoff' => 'Spin-off of',
        'collection' => 'In the same series as',
        'parent' => 'The main story of',
        'adaptation' => 'Adaptation of',
        'source' => 'The original of',
        _ => 'Related to',
      };

  static Found _foundOf(Title t) => Found(
        source: t.source ?? 'vesper',
        sourceId: t.sourceId ?? t.id,
        name: t.name,
        media: t.media,
        release: t.release,
        cover: t.coverUrl.isEmpty ? null : t.coverUrl,
        description: t.description,
        genres: t.genres,
        score: t.score,
        total: t.total,
        runtime: t.runtime,
        creators: t.creators,
        studios: t.studios,
      );

  /// Asks the sources for suggestions based on what you liked. Runs as a job.
  void refresh(Store st) {
    if (running) return;
    running = true;
    notifyListeners();
    Jobs.I.add(Job('Finding recommendations', (j) async {
      try {
        final liked = st.titles.where((t) => t.source != null && weight(t) > 0.3).toList()
          ..sort((a, b) => weight(b).compareTo(weight(a)));
        final top = liked.take(40).toList();
        AppLog.I.info('Recommendations: ${st.titles.where((t) => t.source != null).length} looked-up titles, ${liked.length} liked');
        // People and studios behind several of your favourites.
        final people = <String, (double, String, List<String>)>{};
        for (final t in liked) {
          for (final c in {...t.creators.take(3), ...t.studios.take(1)}) {
            final old = people[c];
            people[c] = ((old?.$1 ?? 0) + weight(t), t.media, [...?old?.$3, t.name]);
          }
        }
        final topPeople = (people.entries.where((e) => e.value.$3.length >= 2 || e.value.$1 >= 0.8).toList()
              ..sort((a, b) => b.value.$1.compareTo(a.value.$1)))
            .take(15)
            .toList();
        final total = top.length + topPeople.length;
        final got = <String, (Found, List<(RecKind, String, double)>)>{};
        void put(Found f, RecKind k, String why, double w) {
          final key = '${f.source}:${f.sourceId}';
          final e = got.putIfAbsent(key, () => (f, []));
          if (!e.$2.any((x) => x.$2 == why)) e.$2.add((k, why, w));
        }

        var i = 0;
        var failed = 0;
        for (final t in top) {
          if (!await j.checkpoint()) return 'Stopped';
          j.progress(i++, total: total, detail: 'Fans of ${t.name}');
          try {
            final found = await Lookup.I.similar(t.source!, t.sourceId!);
            for (var n = 0; n < found.length; n++) {
              put(found[n], RecKind.similar, t.name, weight(t) * (1 - n / 20));
            }
          } catch (e) {
            failed++;
            AppLog.I.warn('Recommendations for ${t.name}: $e');
          }
        }
        for (final e in topPeople) {
          if (!await j.checkpoint()) return 'Stopped';
          j.progress(i++, total: total, detail: 'More by ${e.key}');
          try {
            final found = await Lookup.I.worksBy(e.key, e.value.$2);
            final w = (e.value.$1 / 2).clamp(0.2, 1.2).toDouble();
            for (var n = 0; n < found.length; n++) {
              put(found[n], RecKind.people, e.key, w * (1 - n / 25));
            }
          } catch (err) {
            failed++;
            AppLog.I.warn('Works by ${e.key}: $err');
          }
        }
        j.progress(total, total: total);
        _fetched
          ..clear()
          ..addAll(got);
        fetchedAt = DateTime.now().millisecondsSinceEpoch;
        _save();
        final note = failed == 0 ? '' : ' ($failed lookups failed)';
        return top.isEmpty
            ? 'Rate or finish a few titles first, then recommendations can find more'
            : 'Found ${got.length} suggestions from ${top.length} favourites and ${topPeople.length} people$note';
      } finally {
        running = false;
        notifyListeners();
      }
    }, canPause: true));
  }

  /// For tests: what a source suggested, without the network.
  @visibleForTesting
  void setFetched(Map<String, (Found, List<(RecKind, String, double)>)> m) {
    _loaded = true;
    _fetched
      ..clear()
      ..addAll(m);
    notifyListeners();
  }
}
