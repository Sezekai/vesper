import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'dates.dart';
import 'log.dart';
import 'model.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// One recorded change. Everything Vesper does is a list of these: the history
/// screen shows them, undo reverses them, and sync (stage 2) swaps them
/// between devices.
class Op {
  Op({
    required this.id,
    required this.hlc,
    required this.ts,
    required this.device,
    required this.kind,
    required this.type,
    required this.eid,
    this.set = const {},
    this.old = const {},
    this.title = '',
    this.source = 'vesper',
    this.group,
    this.extra = const {},
    this.histOnly = false,
  });

  final String id;

  /// Hybrid clock: orders changes across devices.
  final String hlc;

  /// When it happened (ms since 1970).
  final int ts;
  final String device;

  /// 'create', 'update', 'complete', 'uncomplete', 'delete', 'restore', 'move', 'archive', 'unarchive', 'paid', 'comment'.
  final String kind;
  final String type;
  final String eid;

  /// New values of the fields it changed, and their values before.
  final Map<String, Object?> set;
  final Map<String, Object?> old;

  /// The thing's name at the time (so the history can name deleted things).
  final String title;

  /// 'vesper', 'import' or 'undo'.
  final String source;

  /// Changes made together (a bulk action, a task and its sub-tasks) share a group.
  final String? group;
  final Map<String, Object?> extra;

  /// Only history (imported from Todoist's activity log): it doesn't change anything.
  final bool histOnly;

  DateTime get when => DateTime.fromMillisecondsSinceEpoch(ts);

  Map<String, Object?> toJson() => {
        'id': id,
        'hlc': hlc,
        'ts': ts,
        'device': device,
        'kind': kind,
        'type': type,
        'eid': eid,
        if (set.isNotEmpty) 'set': set,
        if (old.isNotEmpty) 'old': old,
        if (title.isNotEmpty) 'title': title,
        if (source != 'vesper') 'source': source,
        if (group != null) 'group': group,
        if (extra.isNotEmpty) 'extra': extra,
        if (histOnly) 'hist': true,
      };

  static Op fromJson(Map j) => Op(
        id: j['id'] as String,
        hlc: j['hlc'] as String,
        ts: (j['ts'] as num).toInt(),
        device: j['device'] as String? ?? '',
        kind: j['kind'] as String,
        type: j['type'] as String,
        eid: j['eid'] as String,
        set: (j['set'] as Map?)?.cast<String, Object?>() ?? const {},
        old: (j['old'] as Map?)?.cast<String, Object?>() ?? const {},
        title: j['title'] as String? ?? '',
        source: j['source'] as String? ?? 'vesper',
        group: j['group'] as String?,
        extra: (j['extra'] as Map?)?.cast<String, Object?>() ?? const {},
        histOnly: j['hist'] == true,
      );
}

/// Filters for reading the history.
class OpQuery {
  OpQuery({this.kinds, this.types, this.eid, this.text, this.from, this.to, this.owner, this.limit = 300, this.offset = 0, this.newestFirst = true});
  final Set<String>? kinds;
  final Set<String>? types;
  final String? eid;
  final String? text;
  final int? from, to;
  /// The title a change belongs to (its notes count too).
  final String? owner;
  final int limit, offset;
  final bool newestFirst;
}

/// The library database: every record in memory, every change on disk.
class Store extends ChangeNotifier {
  Store._(this.db, this.device);

  static late Store I;

  final Database db;
  final String device;
  final Map<String, Map<String, Rec>> _recs = {for (final t in T.all) t: {}};

  int _lastMs = 0;
  int _ctr = 0;
  int _batch = 0;
  bool _dirty = false;
  String? _group;

  /// Groups of changes that Ctrl+Z can take back, newest last.
  final List<List<Op>> undoStack = [];

  /// Settings for date maths (week start), set by the app.
  int weekStart = 1;

  static Store open(String path) {
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode=WAL');
    db.execute('PRAGMA synchronous=NORMAL');
    db.execute('''
      CREATE TABLE IF NOT EXISTS ops(
        id TEXT PRIMARY KEY, hlc TEXT NOT NULL, ts INTEGER NOT NULL, device TEXT, kind TEXT NOT NULL,
        type TEXT NOT NULL, eid TEXT NOT NULL, data TEXT NOT NULL, title TEXT, source TEXT, grp TEXT,
        hist INTEGER DEFAULT 0, project TEXT, synced INTEGER DEFAULT 0)''');
    db.execute('CREATE INDEX IF NOT EXISTS ops_eid ON ops(eid)');
    db.execute('CREATE INDEX IF NOT EXISTS ops_ts ON ops(ts)');
    db.execute('CREATE INDEX IF NOT EXISTS ops_grp ON ops(grp)');
    db.execute('CREATE TABLE IF NOT EXISTS recs(type TEXT, id TEXT, data TEXT, clk TEXT, PRIMARY KEY(type, id))');
    db.execute('CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT)');
    db.execute('CREATE TABLE IF NOT EXISTS purged(id TEXT PRIMARY KEY)');
    final dev = db.select("SELECT v FROM meta WHERE k='device'");
    String device;
    if (dev.isEmpty) {
      device = newId().substring(0, 8);
      db.execute("INSERT INTO meta(k, v) VALUES('device', ?)", [device]);
    } else {
      device = dev.first['v'] as String;
    }
    final s = Store._(db, device);
    s._load();
    return s;
  }

  void _load() {
    for (final r in db.select('SELECT type, id, data, clk FROM recs')) {
      final type = r['type'] as String;
      final f = (jsonDecode(r['data'] as String) as Map).cast<String, Object?>();
      final clk = (jsonDecode(r['clk'] as String) as Map).cast<String, String>();
      (_recs[type] ??= {})[r['id'] as String] = makeRec(type, r['id'] as String, f, clk);
    }
    final last = db.select('SELECT MAX(hlc) AS h FROM ops WHERE device = ?', [device]);
    final h = last.first['h'] as String?;
    if (h != null) _lastMs = int.tryParse(h.split(':').first) ?? 0;
  }

  void close() => db.dispose();

  /// Reads everything back from the disk (after another part of the app,
  /// like the phone's background sync, changed it).
  void reload() {
    for (final m in _recs.values) {
      m.clear();
    }
    _load();
    notifyListeners();
  }

  // ---------------- reading ----------------

  Map<String, Rec> raw(String type) => _recs[type] ??= {};
  Rec? get(String type, String id) => _recs[type]?[id];

  Iterable<Title> get allTitles => raw(T.title).values.cast<Title>();
  Iterable<Title> get titles => allTitles.where((t) => !t.deleted);
  Iterable<Title> get trash => allTitles.where((t) => t.deleted);
  Iterable<MediaCategory> get categories => raw(T.category).values.cast<MediaCategory>().where((c) => !c.deleted);
  Iterable<MediaList> get lists => raw(T.list).values.cast<MediaList>().where((l) => !l.deleted);
  Iterable<Note> get notes => raw(T.note).values.cast<Note>().where((n) => !n.deleted);
  Iterable<Preset> get presets => raw(T.preset).values.cast<Preset>().where((n) => !n.deleted);

  Title? title(String? id) => id == null ? null : raw(T.title)[id] as Title?;

  // ---------------------------------------------------------------- series

  Iterable<Series> get allSeries => raw(T.series).values.cast<Series>().where((x) => !x.deleted);
  Series? series(String? id) {
    final x = id == null ? null : raw(T.series)[id] as Series?;
    return x == null || x.deleted ? null : x;
  }

  Series? seriesOf(Title t) => series(t.seriesId);

  /// A series' parts in order (volume, book or season number).
  List<Title> partsOf(String seriesId) => titles.where((t) => t.seriesId == seriesId).toList()
    ..sort((a, b) {
      final c = (a.seriesNo ?? 1e9).compareTo(b.seriesNo ?? 1e9);
      return c != 0 ? c : a.name.compareTo(b.name);
    });

  /// What a series shares with its parts (each part can change its own).
  static const seriesFields = [
    'name', 'media', 'altNames', 'cover', 'banner', 'description', 'genres', 'release', 'score', 'releaseStatus',
    'creators', 'studios', 'platforms', 'country', 'language', 'sourceUrl', 'format', 'source', 'sourceId', 'volumes', 'relations',
  ];

  /// Makes a series out of [t]: the series gets its details and [t] becomes
  /// its first part ("Name Vol. 1"). Returns the series' id.
  String startSeries(Title t, {num number = 1}) => batch(() {
        final base = t.name.replaceFirst(RegExp(r'\s*[:·,-]?\s*(?:vol(?:ume)?\.?|book|season|part)\s*\d+(?:\.\d+)?\s*$', caseSensitive: false), '');
        final sid = create(T.series, {
          for (final k in seriesFields)
            if (t.f[k] != null) k: t.f[k],
          'name': base,
          if (t.customCover != null) 'cover': t.customCover,
        });
        update(t, {
          'series': sid,
          'seriesNo': number,
          'name': '$base ${partLabel(t.media, number)}',
          'edited': {...t.strs('edited'), 'name'}.toList(),
        }, kind: 'series');
        return sid;
      });

  /// Adds parts [from]..[to] to a series as new Planned titles, with the
  /// series' details (change any of them on the part itself).
  List<String> addParts(String seriesId, int from, int to, {String status = S.planned}) => batch(() {
        final x = series(seriesId)!;
        return [
          for (var i = from; i <= to; i++)
            addTitle({
              for (final k in seriesFields)
                if (x.f[k] != null && !const {'source', 'sourceId', 'relations', 'volumes', 'name'}.contains(k)) k: x.f[k],
              'name': '${x.name} ${partLabel(x.media, i)}',
              'series': seriesId,
              'seriesNo': i,
            }, status: status),
        ];
      });

  /// A series for a looked-up show or book series (found again if it exists).
  String seriesFor(Map<String, Object?> fields) {
    for (final x in allSeries) {
      if (fields['source'] != null && x.source == fields['source'] && x.sourceId == fields['sourceId']) return x.id;
    }
    return create(T.series, {for (final k in seriesFields) if (fields[k] != null) k: fields[k]});
  }

  /// A TV show's seasons in the library (added before there were series).
  List<Title> seasonsOfShow(String source, String showSourceId) =>
      titles.where((t) => t.source == source && (t.sourceId ?? '').startsWith('$showSourceId:s')).toList();

  /// Puts a title in a series as part [number].
  void joinSeries(Title t, String seriesId, num number) => update(t, {'series': seriesId, 'seriesNo': number}, kind: 'series');

  void leaveSeries(Title t) => update(t, {'series': null, 'seriesNo': null}, kind: 'series');

  /// The next free number in a series.
  int nextPartNo(String seriesId) {
    final ns = partsOf(seriesId).map((t) => t.seriesNo ?? 0);
    return ns.isEmpty ? 1 : ns.reduce((a, b) => a > b ? a : b).floor() + 1;
  }
  MediaCategory? category(String? id) => id == null ? null : raw(T.category)[id] as MediaCategory?;
  MediaList? list(String? id) => id == null ? null : raw(T.list)[id] as MediaList?;

  /// A tab's categories, in order.
  List<MediaCategory> categoriesOf(String tab) => categories.where((c) => c.tab == tab).toList()..sort((a, b) => a.order.compareTo(b.order));

  /// The titles in a tab.
  Iterable<Title> inTab(String tab) => titles.where((t) => t.status == tab);

  /// A title's category, if it still exists in the title's tab.
  String? categoryIdOf(Title t) {
    final c = category(t.category);
    if (c == null || c.deleted || c.tab != t.status) return null;
    return c.id;
  }

  List<Note> notesOf(String owner) => notes.where((n) => n.owner == owner).toList()..sort((a, b) => b.created.compareTo(a.created));

  /// The lists a title is in.
  List<MediaList> listsWith(String titleId) => lists.where((l) => l.items.contains(titleId)).toList()..sort((a, b) => a.order.compareTo(b.order));

  /// A title already in the library from the same source (to avoid adding it twice).
  Title? findBySource(String? source, String? id) {
    if (source == null || id == null) return null;
    for (final t in titles) {
      if (t.source == source && t.sourceId == id) return t;
    }
    // A series made from it: its first part.
    for (final x in allSeries) {
      if (x.source == source && x.sourceId == id) {
        final parts = partsOf(x.id);
        if (parts.isNotEmpty) return parts.first;
      }
    }
    return null;
  }

  /// Titles with the same name (and year, when known), ignoring case and punctuation.
  Title? findByName(String name, {int? year, String? media}) {
    final n = normName(name);
    if (n.isEmpty) return null;
    for (final t in titles) {
      if (media != null && t.media != media) continue;
      if (year != null && t.year != null && (t.year! - year).abs() > 1) continue;
      if (normName(t.name) == n || t.altNames.any((a) => normName(a) == n)) return t;
    }
    return null;
  }

  static String normName(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9À-￿]+'), ' ').trim();

  String? meta(String k) {
    final r = db.select('SELECT v FROM meta WHERE k = ?', [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  void setMeta(String k, String? v) {
    if (v == null) {
      db.execute('DELETE FROM meta WHERE k = ?', [k]);
    } else {
      db.execute('INSERT INTO meta(k, v) VALUES(?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v', [k, v]);
    }
  }


  // ---------------- history ----------------

  List<Op> history(OpQuery q) {
    // What imports remember isn't something you did: it stays out of History.
    final where = <String>["type != 'imported'"];
    final args = <Object?>[];
    if (q.kinds != null && q.kinds!.isNotEmpty) {
      where.add('kind IN (${List.filled(q.kinds!.length, '?').join(',')})');
      args.addAll(q.kinds!);
    }
    if (q.types != null && q.types!.isNotEmpty) {
      where.add('type IN (${List.filled(q.types!.length, '?').join(',')})');
      args.addAll(q.types!);
    }
    if (q.eid != null) {
      where.add('eid = ?');
      args.add(q.eid);
    }
    if (q.owner != null) {
      where.add('(project = ? OR eid = ?)');
      args..add(q.owner)..add(q.owner);
    }
    if (q.text != null && q.text!.trim().isNotEmpty) {
      where.add('(title LIKE ? OR data LIKE ?)');
      final like = '%${q.text!.trim()}%';
      args
        ..add(like)
        ..add(like);
    }
    if (q.from != null) {
      where.add('ts >= ?');
      args.add(q.from);
    }
    if (q.to != null) {
      where.add('ts < ?');
      args.add(q.to);
    }
    final sql = 'SELECT * FROM ops${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'} '
        'ORDER BY ts ${q.newestFirst ? 'DESC' : 'ASC'}, hlc ${q.newestFirst ? 'DESC' : 'ASC'} LIMIT ? OFFSET ?';
    args
      ..add(q.limit)
      ..add(q.offset);
    return [for (final r in db.select(sql, args)) _opFromRow(r)];
  }

  int historyCount() => db.select("SELECT COUNT(*) AS n FROM ops WHERE type != 'imported'").first['n'] as int;

  // ---------------------------------------------------------------- import memory

  /// Everything earlier imports did, by '<site>:<id there>'.
  Map<String, Rec> importMemo() => {for (final r in raw(T.imported).values) if (!r.deleted) '${r.f['site']}:${r.f['key']}': r};

  /// Remembers what an import did with one title: 'added', 'updated',
  /// 'same' (nothing new) or 'skipped' (you left it out).
  void rememberImport(String site, String key, String decision, {String? titleId, Map<String, Rec>? memo}) {
    final have = (memo ?? importMemo())['$site:$key'];
    final f = {'site': site, 'key': key, 'decision': decision, 'title': titleId, 'at': DateTime.now().millisecondsSinceEpoch};
    if (have == null) {
      create(T.imported, f, source: 'import');
    } else {
      update(have, f, kind: 'memo', source: 'import');
    }
  }

  /// Titles an import (before 1.9.0) gave the day of the import as a date,
  /// because the site had none.
  List<Title> importDayDates() {
    final out = <Title>[];
    for (final r in importMemo().values) {
      final t = r.f['decision'] == 'added' ? title(r.f['title'] as String?) : null;
      if (t == null || t.deleted) continue;
      final day = Day.of(DateTime.fromMillisecondsSinceEpoch(t.created));
      if ((t.status == S.completed && t.start == null && t.end == day) || (t.status == S.progress && t.start == day)) out.add(t);
    }
    return out;
  }

  void clearImportDayDates() => batch(() {
        for (final t in importDayDates()) {
          update(t, {t.status == S.completed ? 'end' : 'start': null}, kind: 'dates');
        }
      });

  /// Forgets what imports from [site] did (all of it, or only some decisions),
  /// so a later import offers those titles again.
  int forgetImports(String site, {Set<String>? decisions}) => batch(() {
        var n = 0;
        for (final r in raw(T.imported).values.toList()) {
          if (r.deleted || r.f['site'] != site) continue;
          if (decisions != null && !decisions.contains(r.f['decision'])) continue;
          delete(r);
          n++;
        }
        return n;
      });

  Op _opFromRow(Row r) {
    final d = (jsonDecode(r['data'] as String) as Map);
    return Op(
      id: r['id'] as String,
      hlc: r['hlc'] as String,
      ts: r['ts'] as int,
      device: r['device'] as String? ?? '',
      kind: r['kind'] as String,
      type: r['type'] as String,
      eid: r['eid'] as String,
      set: (d['set'] as Map?)?.cast<String, Object?>() ?? const {},
      old: (d['old'] as Map?)?.cast<String, Object?>() ?? const {},
      extra: (d['extra'] as Map?)?.cast<String, Object?>() ?? const {},
      title: r['title'] as String? ?? '',
      source: r['source'] as String? ?? 'vesper',
      group: r['grp'] as String?,
      histOnly: (r['hist'] as int? ?? 0) == 1,
    );
  }

  /// The changes made together with one (a bulk action), oldest first.
  List<Op> opsInGroup(String group) => [for (final r in db.select('SELECT * FROM ops WHERE grp = ? ORDER BY hlc', [group])) _opFromRow(r)];

  bool _isPurged(String id) => db.select('SELECT 1 FROM purged WHERE id = ?', [id]).isNotEmpty;

  bool hasOp(String id) => db.select('SELECT 1 FROM ops WHERE id = ?', [id]).isNotEmpty;

  /// The recorded changes with these ids, oldest first.
  List<Op> opsById(List<String> ids) {
    final out = <Op>[];
    for (var i = 0; i < ids.length; i += 500) {
      final part = ids.sublist(i, math.min(ids.length, i + 500));
      out.addAll(db.select('SELECT * FROM ops WHERE id IN (${List.filled(part.length, '?').join(',')}) ORDER BY hlc', part).map(_opFromRow));
    }
    out.sort((a, b) => a.hlc.compareTo(b.hlc));
    return out;
  }

  /// Moves the clock past a change from another device, so changes made here
  /// afterwards always count as newer.
  void observe(String hlc) {
    final ms = int.tryParse(hlc.split(':').first) ?? 0;
    if (ms > _lastMs) {
      _lastMs = ms;
      _ctr = 0;
    }
  }

  /// Tells the screens that things changed (after a sync).
  void refresh() => notifyListeners();

  // ---------------- writing ----------------

  String _tick([int? at]) {
    final ms = math.max(at ?? DateTime.now().millisecondsSinceEpoch, _lastMs);
    if (ms > _lastMs) {
      _lastMs = ms;
      _ctr = 0;
    } else {
      _ctr++;
    }
    return '${_lastMs.toString().padLeft(13, '0')}:${_ctr.toString().padLeft(5, '0')}:$device';
  }

  /// Runs [fn] as one database transaction and one group of changes (one undo).
  R batch<R>(R Function() fn, {bool undoable = true, String? group}) {
    final outer = _batch == 0;
    if (outer) {
      db.execute('BEGIN');
      _group = group ?? newId();
      _pendingUndo = [];
    }
    _batch++;
    try {
      final r = fn();
      _batch--;
      if (outer) {
        db.execute('COMMIT');
        if (undoable && _pendingUndo.isNotEmpty) {
          undoStack.add(_pendingUndo);
          if (undoStack.length > 100) undoStack.removeAt(0);
        }
        _group = null;
        if (_dirty) {
          _dirty = false;
          notifyListeners();
        }
      }
      return r;
    } catch (e) {
      _batch--;
      if (outer) {
        try {
          db.execute('ROLLBACK');
        } catch (_) {}
        _group = null;
        // Memory may now differ from the disk: read everything back.
        for (final m in _recs.values) {
          m.clear();
        }
        _load();
        notifyListeners();
      }
      rethrow;
    }
  }

  List<Op> _pendingUndo = [];

  Op _record(String kind, String type, String eid, Map<String, Object?> set, Map<String, Object?> old,
      {String title = '', String source = 'vesper', Map<String, Object?> extra = const {}, int? ts, bool histOnly = false}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final op = Op(
      id: newId(),
      hlc: _tick(),
      ts: ts ?? now,
      device: device,
      kind: kind,
      type: type,
      eid: eid,
      set: set,
      old: old,
      title: title,
      source: source,
      group: _group,
      extra: extra,
      histOnly: histOnly,
    );
    apply(op);
    if (_batch > 0 && source != 'import') _pendingUndo.add(op);
    return op;
  }

  /// Applies a change (made here, imported, or from another device) and saves it.
  /// A field only changes if this change is newer than the one that set it.
  bool apply(Op op, {bool notify = true}) {
    if (hasOp(op.id)) return false;
    String? projectOf;
    if (op.kind == 'purge') {
      // Gone for good (on this device or another): forget it, and ignore
      // late changes to it from devices that hadn't heard yet.
      final gone = get(op.type, op.eid);
      projectOf = gone == null ? null : _projectFor(gone);
      raw(op.type).remove(op.eid);
      db.execute('DELETE FROM recs WHERE type = ? AND id = ?', [op.type, op.eid]);
      db.execute('INSERT OR IGNORE INTO purged(id) VALUES(?)', [op.eid]);
    } else if (!op.histOnly && _isPurged(op.eid)) {
      // A change to something already gone for good: keep the line, change nothing.
    } else if (!op.histOnly) {
      final m = raw(op.type);
      final rec = m[op.eid] ?? (m[op.eid] = makeRec(op.type, op.eid));
      var changed = false;
      for (final e in op.set.entries) {
        final c = rec.clk[e.key];
        if (c == null || op.hlc.compareTo(c) > 0) {
          if (e.value == null) {
            rec.f.remove(e.key);
          } else {
            rec.f[e.key] = e.value;
          }
          rec.clk[e.key] = op.hlc;
          changed = true;
        }
      }
      if (changed) {
        if (op.kind != 'create' || rec.f['updated'] == null) rec.f['updated'] = op.ts;
        _saveRec(rec);
      }
      projectOf = _projectFor(rec);
    } else {
      final rec = get(op.type, op.eid);
      projectOf = rec == null ? null : _projectFor(rec);
    }
    db.execute(
      'INSERT OR IGNORE INTO ops(id, hlc, ts, device, kind, type, eid, data, title, source, grp, hist, project) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        op.id, op.hlc, op.ts, op.device, op.kind, op.type, op.eid,
        jsonEncode({if (op.set.isNotEmpty) 'set': op.set, if (op.old.isNotEmpty) 'old': op.old, if (op.extra.isNotEmpty) 'extra': op.extra}),
        op.title, op.source, op.group, op.histOnly ? 1 : 0, projectOf,
      ],
    );
    if (_batch > 0) {
      _dirty = true;
    } else if (notify) {
      notifyListeners();
    }
    return true;
  }

  String? _projectFor(Rec r) => switch (r) {
        Title t => t.id,
        Note n => n.owner,
        _ => null,
      };

  void _saveRec(Rec r) {
    db.execute('INSERT INTO recs(type, id, data, clk) VALUES(?,?,?,?) ON CONFLICT(type, id) DO UPDATE SET data = excluded.data, clk = excluded.clk',
        [r.type, r.id, jsonEncode(r.f), jsonEncode(r.clk)]);
  }

  /// Makes something new. Returns its id.
  String create(String type, Map<String, Object?> fields, {String? id, String source = 'vesper', int? ts, Map<String, Object?> extra = const {}}) {
    final rid = id ?? newId();
    final now = ts ?? DateTime.now().millisecondsSinceEpoch;
    final set = <String, Object?>{'created': now, ...fields};
    set.removeWhere((k, v) => v == null);
    batch(() {
      _record('create', type, rid, set, const {}, title: (set['name'] ?? set['text'] ?? '') as String, source: source, ts: ts, extra: extra);
    });
    return rid;
  }

  /// Changes some fields. Only fields that really change are recorded.
  void update(Rec r, Map<String, Object?> changes, {String kind = 'update', String source = 'vesper', Map<String, Object?> extra = const {}, int? ts}) {
    final set = <String, Object?>{};
    final old = <String, Object?>{};
    for (final e in changes.entries) {
      final before = r.f[e.key];
      if (_same(before, e.value)) continue;
      set[e.key] = e.value;
      old[e.key] = before;
    }
    if (set.isEmpty) return;
    batch(() {
      _record(kind, r.type, r.id, set, old, title: r.title, source: source, extra: extra, ts: ts);
    });
  }

  static bool _same(Object? a, Object? b) {
    if (a == null && b == null) return true;
    if (a is List || a is Map || b is List || b is Map) return jsonEncode(a) == jsonEncode(b);
    return a == b;
  }

  /// Adds a history line that changes nothing (imported activity).
  void addHistory(Op op) => apply(op);

  Op makeHistoryOp({
    required String kind,
    required String type,
    required String eid,
    required int ts,
    String title = '',
    Map<String, Object?> set = const {},
    Map<String, Object?> old = const {},
    Map<String, Object?> extra = const {},
    String? id,
  }) =>
      Op(
        id: id ?? newId(),
        hlc: '${ts.toString().padLeft(13, '0')}:00000:import',
        ts: ts,
        device: 'import',
        kind: kind,
        type: type,
        eid: eid,
        set: set,
        old: old,
        title: title,
        source: 'import',
        extra: extra,
        histOnly: true,
      );

  // ---------------- titles ----------------

  double nextOrder(Iterable<Rec> siblings) {
    var m = 0.0;
    for (final s in siblings) {
      if (s.order > m) m = s.order;
    }
    return m + 1;
  }

  /// The category a title lands in when it moves to [tab]: the tab's first one.
  String? defaultCategory(String tab) {
    final cs = categoriesOf(tab);
    return cs.isEmpty ? null : cs.first.id;
  }

  /// Adds a title to the library. [fields] hold what the lookup found.
  /// [dates]: an unset start or finish becomes today. Not for imports, where
  /// no date means it isn't known.
  String addTitle(Map<String, Object?> fields, {String status = S.planned, String? category, String source = 'vesper', int? ts, bool dates = true}) {
    return batch(() {
      final cat = category ?? defaultCategory(status);
      final siblings = titles.where((t) => t.status == status && categoryIdOf(t) == cat);
      final today = Day.today().toString();
      return create(T.title, {
        ...fields,
        'status': status,
        'category': cat,
        'order': nextOrder(siblings),
        'statusAt': ts ?? DateTime.now().millisecondsSinceEpoch,
        if (dates && status == S.progress && fields['start'] == null) 'start': today,
        if (dates && status == S.completed && fields['end'] == null) 'end': today,
        if (status == S.completed && fields['progress'] == null && fields['total'] is num && fields['media'] != 'game') 'progress': fields['total'],
      }, source: source, ts: ts);
    });
  }

  /// Moves a title to another tab, setting its dates the way Mihon does:
  /// starting sets the start date, finishing sets the end date, and starting
  /// a finished title again begins a new watch or read (the old one is kept).
  void setStatus(Title t, String status, {String? category, bool keepProgress = false}) {
    if (t.status == status) return;
    final today = Day.today().toString();
    final changes = <String, Object?>{
      'status': status,
      'statusAt': DateTime.now().millisecondsSinceEpoch,
      'category': category ?? defaultCategory(status),
      'order': nextOrder(titles.where((x) => x.status == status && x.id != t.id)),
    };
    var kind = 'status';
    if (status == S.progress) {
      if (t.status == S.completed) {
        // A rewatch or reread: the finished run is kept with its dates.
        changes['runs'] = [...t.runs.map((r) => r.toJson()), Run(start: t.start, end: t.end ?? Day.today(), rating: t.rating, progress: t.progress).toJson()];
        changes['start'] = today;
        changes['end'] = null;
        if (!keepProgress) changes['progress'] = 0;
        kind = 'rewatch';
      } else if (t.start == null) {
        changes['start'] = today;
      }
    }
    if (status == S.completed) {
      changes['end'] = today;
      final tot = t.total;
      if (tot != null && t.progress < tot && !t.mt.isGame) changes['progress'] = tot;
    }
    if (status == S.planned && t.status == S.completed) {
      // Back to the plan: this run is kept too, so the count stays right.
      changes['runs'] = [...t.runs.map((r) => r.toJson()), Run(start: t.start, end: t.end ?? Day.today(), rating: t.rating, progress: t.progress).toJson()];
      changes['start'] = null;
      changes['end'] = null;
      changes['progress'] = 0;
    }
    update(t, changes, kind: kind, extra: {'from': t.status, 'to': status});
  }

  /// Sets progress. Starting something on the plan moves it to In Progress.
  void setProgress(Title t, int value) {
    final v = value < 0 ? 0 : value;
    if (v == t.progress) return;
    batch(() {
      update(t, {'progress': v}, kind: 'progress', extra: {'unit': t.mt.unit});
      if (v > 0 && (t.status == S.planned || t.status == S.hold)) setStatus(title(t.id)!, S.progress, keepProgress: true);
    });
  }

  /// Moves a title to another category (or place in it), within its tab.
  void moveTitle(Title t, {String? category, double? order}) {
    update(t, {
      'category': category,
      'order': order ?? nextOrder(titles.where((x) => x.status == t.status && categoryIdOf(x) == category && x.id != t.id)),
    }, kind: 'move');
  }

  /// Puts [t] before [before] (or at the end) in the custom order.
  void reorder(Title t, Title? before, List<Title> visible) {
    final others = visible.where((x) => x.id != t.id).toList();
    var at = before == null ? others.length : others.indexWhere((x) => x.id == before.id);
    if (at < 0) at = others.length;
    final prev = at > 0 ? others[at - 1].order : null;
    final next = at < others.length ? others[at].order : null;
    double o;
    if (prev == null && next == null) {
      o = 1;
    } else if (prev == null) {
      o = next! - 1;
    } else if (next == null) {
      o = prev + 1;
    } else {
      o = (prev + next) / 2;
    }
    update(t, {'order': o}, kind: 'move');
  }

  /// Deletes into the trash (kept 30 days). Its notes go with it.
  void delete(Rec r) {
    final now = DateTime.now().millisecondsSinceEpoch;
    batch(() {
      void del(Rec x) {
        if (x.deleted) return;
        _record('delete', x.type, x.id, {'deleted': true, 'deletedAt': now}, {'deleted': x.f['deleted'], 'deletedAt': x.f['deletedAt']}, title: x.title);
      }

      del(r);
      if (r is Title) {
        for (final n in notesOf(r.id)) {
          del(n);
        }
      } else if (r is MediaCategory) {
        // Its titles stay in the tab, without a category.
        for (final t in titles.where((t) => t.category == r.id).toList()) {
          update(t, {'category': null}, kind: 'move');
        }
      }
    });
  }

  /// Brings back something deleted, with whatever was deleted along with it.
  void restore(Rec r) {
    final when = r.deletedAt;
    batch(() {
      void res(Rec x) {
        if (!x.deleted) return;
        _record('restore', x.type, x.id, {'deleted': false, 'deletedAt': null}, {'deleted': true, 'deletedAt': x.f['deletedAt']}, title: x.title);
      }

      res(r);
      if (when == null) return;
      for (final type in T.all) {
        for (final x in raw(type).values.toList()) {
          if (x.deleted && x.deletedAt == when && x.id != r.id) res(x);
        }
      }
    });
  }

  /// Days a deleted title stays in the trash.
  static const trashDays = 30;

  /// Permanently removes what has been in the trash for 30 days. The history
  /// keeps a line saying it went.
  int purgeTrash({int? now, bool all = false}) {
    final cutoff = (now ?? DateTime.now().millisecondsSinceEpoch) - trashDays * 86400000;
    final gone = <Rec>[];
    for (final type in T.all) {
      for (final x in raw(type).values) {
        if (x.deleted && (all || (x.deletedAt ?? 0) < cutoff)) gone.add(x);
      }
    }
    if (gone.isEmpty) return 0;
    final ids = {for (final g in gone) g.id};
    batch(() {
      // Lists forget titles that are gone for good.
      for (final l in lists.toList()) {
        final keep = l.items.where((i) => !ids.contains(i)).toList();
        if (keep.length != l.items.length) update(l, {'items': keep}, extra: {'purge': true});
      }
      for (final g in gone) {
        apply(Op(
          id: newId(), hlc: _tick(), ts: DateTime.now().millisecondsSinceEpoch, device: device, kind: 'purge', type: g.type, eid: g.id,
          title: g.title, group: _group, histOnly: true,
        ));
      }
      _dirty = true;
    }, undoable: false);
    return gone.length;
  }

  // ---------------- lists ----------------

  void addToList(MediaList l, Iterable<String> ids) {
    final items = [...l.items];
    for (final id in ids) {
      if (!items.contains(id)) items.add(id);
    }
    update(l, {'items': items}, kind: 'listAdd', extra: {'added': [...ids]});
  }

  void removeFromList(MediaList l, Iterable<String> ids) {
    final drop = ids.toSet();
    update(l, {'items': l.items.where((i) => !drop.contains(i)).toList()}, kind: 'listRemove', extra: {'removed': [...drop]});
  }

  void setListOrder(MediaList l, List<String> items) => update(l, {'items': items}, kind: 'move');

  // ---------------- notes ----------------

  String addNote(String owner, String text) => create(T.note, {'owner': owner, 'text': text});


  /// Takes back the last group of changes (Ctrl+Z).
  String? undo() {
    if (undoStack.isEmpty) return null;
    return undoOps(undoStack.removeLast());
  }

  /// Takes back these changes (Ctrl+Z, or Undo in the history). Taking back
  /// is itself a change, so it can be taken back too.
  String undoOps(List<Op> ops) {
    var what = '';
    batch(() {
      for (final op in ops.reversed) {
        final r = get(op.type, op.eid);
        if (r == null) continue;
        final back = <String, Object?>{};
        if (op.kind == 'create') {
          back['deleted'] = true;
          back['deletedAt'] = DateTime.now().millisecondsSinceEpoch;
        } else {
          for (final k in op.set.keys) {
            back[k] = op.old[k];
          }
        }
        if (op.histOnly) continue;
        final kind = switch (op.kind) {
          'delete' => 'restore',
          'restore' => 'delete',
          'create' => 'delete',
          _ => op.kind,
        };
        _record(kind, op.type, op.eid, back, {for (final k in back.keys) k: r.f[k]}, title: r.title, source: 'vesper', extra: {'undo': true});
        what = _describeUndo(op);
      }
    }, undoable: false);
    return what;
  }

  String _describeUndo(Op op) => switch (op.kind) {
        'delete' => '"${op.title}" brought back',
        'create' => '"${op.title}" taken away again',
        _ => 'Change to "${op.title}" taken back',
      };

  // ---------------- maintenance ----------------

  /// A copy of the database, once a day, keeping the last [keep].
  void dailyBackup(String dir, {int keep = 14}) {
    try {
      final d = Directory(dir)..createSync(recursive: true);
      final stamp = Day.today().toString();
      final target = p.join(dir, 'vesper-$stamp.db');
      if (File(target).existsSync()) return;
      db.execute('VACUUM INTO ?', [target]);
      final old = d.listSync().whereType<File>().where((f) => p.basename(f.path).startsWith('vesper-')).toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final f in old.skip(keep)) {
        f.deleteSync();
      }
    } catch (e) {
      AppLog.I.warn('The daily backup couldn\'t be made: $e');
    }
  }

  /// Every change, for exporting or (later) syncing.
  Iterable<Op> allOps() sync* {
    const page = 5000;
    var off = 0;
    while (true) {
      final rows = db.select('SELECT * FROM ops ORDER BY hlc LIMIT ? OFFSET ?', [page, off]);
      if (rows.isEmpty) return;
      for (final r in rows) {
        yield _opFromRow(r);
      }
      off += page;
    }
  }

  /// Forgets everything (Settings → Reset). The history goes too.
  void wipe() {
    db.execute('DELETE FROM ops');
    db.execute('DELETE FROM recs');
    db.execute("DELETE FROM meta WHERE k != 'device'");
    for (final m in _recs.values) {
      m.clear();
    }
    undoStack.clear();
    notifyListeners();
  }

  void changed() => notifyListeners();
}
