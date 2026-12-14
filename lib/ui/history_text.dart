import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/store.dart';
import 'widgets.dart' show tk, lk;

/// Icons and colours for kinds of change.
(IconData, Color) opIcon(Op op) => switch (op.kind) {
      'create' => (Icons.add_circle_outline, Color.lerp(tk.ok, tk.sec, 0.3)!),
      'status' => (op.set['status'] == S.completed ? Icons.check_circle : Icons.swap_horiz, op.set['status'] == S.completed ? tk.ok : lk.acc),
      'rewatch' => (Icons.replay, lk.acc),
      'progress' => (Icons.trending_up, lk.acc),
      'rating' => (Icons.star_rounded, const Color(0xFFFFD166)),
      'delete' => (Icons.delete_outline, tk.danger),
      'purge' => (Icons.delete_forever_outlined, tk.danger),
      'restore' => (Icons.restore, lk.acc),
      'move' => (Icons.drive_file_move_outline, tk.sec),
      'listAdd' => (Icons.playlist_add, tk.sec),
      'listRemove' => (Icons.playlist_remove, tk.sec),
      'refresh' || 'rematch' => (Icons.refresh, tk.faint),
      'reading' => (Icons.bookmark_added_outlined, tk.sec),
      _ => (Icons.edit_outlined, tk.sec),
    };

String typeWord(String type) => switch (type) {
      T.title => 'title',
      T.category => 'category',
      T.list => 'list',
      T.note => 'note',
      T.preset => 'preset',
      T.series => 'series',
      _ => type,
    };

const _fieldNames = {
  'name': 'title',
  'media': 'type',
  'altNames': 'other titles',
  'status': 'status',
  'category': 'category',
  'cover': 'cover',
  'customCover': 'cover',
  'banner': 'banner',
  'description': 'description',
  'genres': 'genres',
  'tags': 'tags',
  'release': 'release date',
  'score': 'public rating',
  'releaseStatus': 'release status',
  'total': 'length',
  'volumes': 'volumes',
  'runtime': 'running time',
  'creators': 'creators',
  'studios': 'studios',
  'platforms': 'platforms',
  'myPlatform': 'your platform',
  'progress': 'progress',
  'rating': 'rating',
  'favourite': 'favourite',
  'start': 'start date',
  'end': 'finish date',
  'runs': 'earlier watches',
  'readUrl': 'reading link',
  'readPlace': 'saved place',
  'next': 'next release',
  'relations': 'related titles',
  'order': 'position',
  'items': 'titles',
  'ranked': 'ranking',
  'text': 'text',
  'view': 'sort and filters',
  'sourceUrl': 'info page',
  'watchOrder': 'watch order',
  'tab': 'tab',
  'series': 'series',
  'seriesNo': 'number in the series',
};

/// A field's value in words.
String valueText(String field, Object? v) {
  if (v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty)) return 'none';
  switch (field) {
    case 'status':
    case 'tab':
      return S.tabName('$v');
    case 'category':
      return (Store.I.category('$v')?.name) ?? 'a category';
    case 'start':
    case 'end':
      final d = Day.tryParse('$v');
      return d == null ? '$v' : fullDayLabel(d);
    case 'favourite':
    case 'ranked':
      return v == true ? 'yes' : 'no';
    case 'media':
      return mediaOf('$v').name;
    case 'series':
      return Store.I.series('$v')?.name ?? 'a series';
    case 'rating':
      return '$v/10';
    case 'score':
      return '$v%';
    case 'items':
      return '${(v as List).length} titles';
    case 'next':
      if (v is Map) return '${v['date'] ?? ''}${v['number'] == null ? '' : ' (#${v['number']})'}';
  }
  if (v is List) {
    final s = v.map((x) => x is Map ? (x['name'] ?? '…') : '$x').join(', ');
    return s.length > 80 ? '${s.substring(0, 80)}…' : s;
  }
  if (v is Map) return '…';
  final s = '$v';
  return s.length > 80 ? '${s.substring(0, 80)}…' : s;
}

/// One line saying what a change did.
String describeOpLine(Op o) {
  final (a, b, c) = describeOp(o);
  return '$a $b$c';
}

/// What a change did, in words: (lead, name, rest).
(String, String, String) describeOp(Op o) {
  final what = typeWord(o.type);
  final t = o.type == T.title ? Store.I.title(o.eid) : null;
  final m = mediaOf((o.set['media'] ?? t?.media ?? 'movie') as String);
  String lead;
  var rest = '';
  switch (o.kind) {
    case 'create':
      lead = o.type == T.title ? 'Added' : (o.type == T.note ? 'Note added to' : 'Made the $what');
      if (o.type == T.title && o.set['status'] != null) rest = ' to ${S.tabName('${o.set['status']}')}';
      if (o.type == T.note) {
        final owner = Store.I.title(o.set['owner'] as String?);
        return (lead, owner?.name ?? 'a title', ': "${valueText('text', o.set['text'])}"');
      }
    case 'status':
      final to = '${o.set['status']}';
      lead = switch (to) {
        S.progress => 'Started',
        S.completed => 'Finished',
        S.hold => 'Put on hold',
        S.dropped => 'Dropped',
        _ => 'Moved to Planned:',
      };
      if (to == S.progress && o.extra['from'] == S.hold) lead = 'Carried on with';
      if (o.extra['from'] != null) rest = ' (was ${S.tabName('${o.extra['from']}')})';
    case 'rewatch':
      lead = 'Started again (${m.group == 'read' ? 'a reread' : m.group == 'play' ? 'a replay' : 'a rewatch'}):';
    case 'progress':
      lead = 'Progress on';
      final unit = '${o.extra['unit'] ?? m.unit}';
      rest = ': ${o.old['progress'] ?? 0} → ${o.set['progress']} ${unit == 'hour' ? 'hours' : '${unit}s'}';
    case 'rating':
      lead = o.set['rating'] == null ? 'Rating cleared on' : 'Rated';
      if (o.set['rating'] != null) rest = ' ${o.set['rating']}/10${o.old['rating'] != null ? ' (was ${o.old['rating']})' : ''}';
    case 'delete':
      lead = o.type == T.title ? 'Moved to the trash:' : 'Deleted the $what';
    case 'purge':
      lead = 'Gone for good from the trash:';
    case 'restore':
      lead = o.type == T.title ? 'Brought back' : 'Restored the $what';
    case 'move':
      lead = o.type == T.title && o.set.containsKey('category') ? 'Moved' : 'Reordered';
      if (o.set.containsKey('category')) rest = ' to ${valueText('category', o.set['category'])}';
    case 'listAdd':
      final n = (o.extra['added'] as List?)?.length ?? 1;
      lead = n == 1 ? 'Added ${_titleName(o.extra['added'])} to the list' : 'Added $n titles to the list';
    case 'listRemove':
      final n = (o.extra['removed'] as List?)?.length ?? 1;
      lead = n == 1 ? 'Took ${_titleName(o.extra['removed'])} off the list' : 'Took $n titles off the list';
    case 'refresh':
      lead = 'Looked up again:';
      rest = _changes(o, limit: 3);
    case 'rematch':
      lead = 'Matched to a different result:';
    case 'reading':
      lead = o.set.containsKey('readPlace') ? 'Saved your place in' : 'Reading link set for';
      if (o.extra['page'] != null && '${o.extra['page']}'.isNotEmpty) rest = ': ${o.extra['page']}';
    case 'dates':
      lead = 'Dates changed on';
      rest = _changes(o);
    case 'cover':
      lead = 'New cover for';
    case 'series':
      final sid = o.set['series'];
      if (sid == null) {
        lead = 'Taken out of its series:';
      } else {
        lead = 'Put in a series:';
        rest = ' ${partLabel('${o.set['media'] ?? t?.media ?? 'book'}', (o.set['seriesNo'] as num?) ?? 1)} of ${valueText('series', sid)}';
      }
    default:
      lead = 'Changed';
      rest = _changes(o);
  }
  return (lead, o.title.isEmpty ? what : o.title, rest);
}

String _titleName(Object? ids) {
  if (ids is List && ids.isNotEmpty) return '"${Store.I.title('${ids.first}')?.name ?? 'a title'}"';
  return 'a title';
}

String _changes(Op o, {int limit = 4}) {
  final keys = o.set.keys.where((k) => !const {'updated', 'lookedUp', 'edited', 'statusAt', 'releaseChanged', 'order'}.contains(k)).toList();
  if (keys.isEmpty) return '';
  final parts = [
    for (final k in keys.take(limit))
      const {'description', 'relations', 'cover', 'banner', 'customCover', 'runs', 'view'}.contains(k)
          ? (_fieldNames[k] ?? k)
          : '${_fieldNames[k] ?? k} ${valueText(k, o.old[k])} → ${valueText(k, o.set[k])}',
  ];
  return ': ${parts.join('; ')}${keys.length > limit ? ' and ${keys.length - limit} more' : ''}';
}

/// What a change did, without the title's name (shown on the title itself).
String describeOpShort(Op o) {
  if (o.type == T.list || o.kind == 'listAdd' || o.kind == 'listRemove') return describeOpLine(o);
  var (lead, _, rest) = describeOp(o);
  lead = lead.replaceFirst(RegExp(r'(:| on| for| in| with| to)$'), '');
  if (o.type == T.note && rest.startsWith(': ')) return '$lead$rest';
  return '$lead$rest';
}
