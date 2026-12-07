import 'package:material_ui/material_ui.dart' hide Title;

import '../core/model.dart';
import '../core/query.dart';
import '../core/store.dart';
import 'common.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- where views live

/// The sort and filters for a place: 'tab:<status>', 'cat:<id>', 'list:<id>', 'upcoming', 'trash'.
ViewSpec viewFor(String key) {
  if (key.startsWith('cat:')) {
    final c = st.category(key.substring(4));
    if (c != null && c.view.isNotEmpty) return ViewSpec.fromJson(c.view);
    return ViewSpec();
  }
  if (key.startsWith('list:')) {
    final l = st.list(key.substring(5));
    return l == null ? ViewSpec() : ViewSpec.fromJson(l.view);
  }
  return ViewSpec.fromJson(cfg.view(key));
}

void saveView(String key, ViewSpec v) {
  final j = v.toJson();
  if (key.startsWith('cat:')) {
    final c = st.category(key.substring(4));
    if (c != null) st.update(c, {'view': j}, kind: 'view');
    return;
  }
  if (key.startsWith('list:')) {
    final l = st.list(key.substring(5));
    if (l != null) st.update(l, {'view': j}, kind: 'view');
    return;
  }
  cfg.views[key] = j;
  cfg.save();
}

/// Whether a category has its own sort and filters.
bool hasOwnView(MediaCategory c) => c.view.isNotEmpty;

// ---------------------------------------------------------------- sort controls

class SortControls extends StatelessWidget {
  const SortControls({super.key, required this.spec, required this.onChanged, this.custom = 'Your order', this.allowCustom = true});
  final ViewSpec spec;
  final ValueChanged<ViewSpec> onChanged;

  /// What "custom" is called here ("List order" in a list).
  final String custom;
  final bool allowCustom;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final e in sortNames.entries)
        if (e.key != 'custom' || allowCustom) (e.key, e.key == 'custom' ? custom : e.value),
    ];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Drop<String>(
        value: spec.sort,
        icon: Icons.sort,
        tooltip: 'Sort',
        items: items,
        onChanged: (v) => onChanged(spec.copy()
          ..sort = v
          ..seed = v == 'random' ? DateTime.now().millisecondsSinceEpoch : 0),
      ),
      const SizedBox(width: 4),
      IconBtn(
        spec.sort == 'random' ? Icons.shuffle : (spec.desc ? Icons.arrow_downward : Icons.arrow_upward),
        tooltip: spec.sort == 'random' ? 'Shuffle again' : (spec.desc ? 'Descending (click for ascending)' : 'Ascending (click for descending)'),
        onTap: () => onChanged(spec.sort == 'random' ? (spec.copy()..seed = DateTime.now().millisecondsSinceEpoch) : (spec.copy()..desc = !spec.desc)),
      ),
    ]);
  }
}

/// The Filter button: shows how many filters are on, opens the panel.
class FilterButton extends StatelessWidget {
  const FilterButton({super.key, required this.spec, required this.onChanged, required this.pool, this.label = 'Filter', this.showStatus = false});
  final ViewSpec spec;
  final ValueChanged<ViewSpec> onChanged;

  /// The titles the filters choose from (for the genre, tag and platform lists).
  final Iterable<Title> pool;
  final String label;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final n = spec.filterCount;
    return Builder(
      builder: (bctx) => Btn(n == 0 ? label : '$label · $n', icon: Icons.filter_alt_outlined, onTap: () async {
        await showFilterPanel(bctx, spec: spec, pool: pool, onChanged: onChanged, showStatus: showStatus);
      }),
    );
  }
}

// ---------------------------------------------------------------- the panel

Future<void> showFilterPanel(BuildContext context,
    {required ViewSpec spec, required Iterable<Title> pool, required ValueChanged<ViewSpec> onChanged, bool showStatus = false}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black38,
    builder: (c) => _FilterDialog(spec: spec, pool: pool.toList(), onChanged: onChanged, showStatus: showStatus),
  );
}

class _FilterDialog extends StatefulWidget {
  const _FilterDialog({required this.spec, required this.pool, required this.onChanged, required this.showStatus});
  final ViewSpec spec;
  final List<Title> pool;
  final ValueChanged<ViewSpec> onChanged;
  final bool showStatus;
  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late ViewSpec v = widget.spec.copy();
  late final people = TextEditingController(text: v.people);
  bool allGenres = false;

  void _set(VoidCallback f) {
    setState(f);
    widget.onChanged(v.copy());
  }

  Widget _tri(String label, int state, VoidCallback onTap, {int? count}) {
    final on = state == 1, off = state == 2;
    return Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 6),
      child: Pill(
        '${off ? 'Not ' : ''}$label${count == null ? '' : '  $count'}',
        active: on || off,
        negative: off,
        onTap: onTap,
      ),
    );
  }

  Widget _triBool(String label, bool? value, ValueChanged<bool?> set, {String? yes, String? no}) => Row(children: [
        SizedBox(width: 150, child: Text(label, style: ts(c: tk.sec))),
        Seg<int>(
          value: value == null ? 0 : (value ? 1 : 2),
          items: [(0, 'Either'), (1, yes ?? 'Yes'), (2, no ?? 'No')],
          onChanged: (i) => _set(() => set(i == 0 ? null : i == 1)),
        ),
      ]);

  Widget _range(String label, Range r, {String unit = ''}) {
    String txt(num? n) => n == null ? '' : '$n';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        SizedBox(width: 150, child: Text(label, style: ts(c: tk.sec))),
        SizedBox(width: 90, child: _NumBox(initial: txt(r.min), hint: 'From', onChanged: (n) => _set(() => r.min = n))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('to', style: ts(c: tk.faint))),
        SizedBox(width: 90, child: _NumBox(initial: txt(r.max), hint: 'To', onChanged: (n) => _set(() => r.max = n))),
        if (unit.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8), child: Text(unit, style: ts(c: tk.faint))),
      ]),
    );
  }

  Widget _group(String title, List<Widget> children, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Text(title, style: ts(w: FontWeight.w700)), const Spacer(), ?trailing]),
          const SizedBox(height: 6),
          ...children,
        ]),
      );

  Map<String, int> _counts(List<String> Function(Title) get) {
    final m = <String, int>{};
    for (final t in widget.pool) {
      for (final x in get(t)) {
        if (x.trim().isNotEmpty) m[x] = (m[x] ?? 0) + 1;
      }
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final mediaCounts = _counts((t) => [t.media]);
    final genreCounts = _counts((t) => t.genres);
    final genres = valuesInUse(widget.pool, (t) => t.genres);
    final shownGenres = allGenres ? genres : genres.take(30).toList();
    for (final g in [...v.genres.inc, ...v.genres.exc]) {
      if (!shownGenres.contains(g)) shownGenres.add(g);
    }
    final tags = valuesInUse(widget.pool, (t) => t.tags);
    final platforms = valuesInUse(widget.pool, (t) => [...t.platforms, if (t.myPlatform != null) t.myPlatform!]).take(24).toList();
    const rs = {'releasing': 'Releasing', 'finished': 'Finished', 'upcoming': 'Not out yet', 'hiatus': 'On hiatus', 'cancelled': 'Cancelled'};
    final countries = valuesInUse(widget.pool, (t) => [if (t.country != null) t.country!]).take(20).toList();
    final countryCounts = _counts((t) => [if (t.country != null) t.country!]);
    return AppDialog(
      title: 'Filters',
      width: 760,
      body: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Click once to include, twice to leave out, three times to clear. Filters combine.', style: ts(c: tk.faint, size: 12)),
            const SizedBox(height: 10),
            _group('Type', [
              Wrap(children: [
                for (final m in mediaTypes)
                  _tri(m.plural, v.media.state(m.id), () => _set(() => v.media.cycle(m.id)), count: mediaCounts[m.id]),
              ]),
            ]),
            if (widget.showStatus)
              _group('Status', [
                Wrap(children: [for (final s in S.all) _tri(S.tabName(s), v.status.state(s), () => _set(() => v.status.cycle(s)))]),
              ]),
            if (genres.isNotEmpty)
              _group('Genres', [
                Wrap(children: [for (final g in shownGenres) _tri(g, v.genres.state(g), () => _set(() => v.genres.cycle(g)), count: genreCounts[g])]),
              ],
                  trailing: genres.length > 30
                      ? Btn.ghost(allGenres ? 'Fewer' : 'All ${genres.length}', dense: true, onTap: () => setState(() => allGenres = !allGenres))
                      : null),
            if (tags.isNotEmpty)
              _group('Your tags', [
                Wrap(children: [for (final g in tags) _tri(g, v.tags.state(g), () => _set(() => v.tags.cycle(g)))]),
              ]),
            if (platforms.isNotEmpty)
              _group('Platforms', [
                Wrap(children: [for (final g in platforms) _tri(g, v.platforms.state(g), () => _set(() => v.platforms.cycle(g)))]),
              ]),
            if (countries.isNotEmpty)
              _group('Country', [
                Wrap(children: [for (final c in countries) _tri(countryName(c), v.country.state(c), () => _set(() => v.country.cycle(c)), count: countryCounts[c])]),
              ]),
            _group('Release', [
              Wrap(children: [for (final e in rs.entries) _tri(e.value, v.releaseStatus.state(e.key), () => _set(() => v.releaseStatus.cycle(e.key)))]),
              _range('Released', v.year, unit: 'year'),
            ]),
            _group('Length and ratings', [
              _range('Time to finish', v.minutes, unit: 'minutes in all (90 = 1 h 30; reading is estimated)'),
              _range('Episodes, chapters, pages', v.count),
              _range('Your rating', v.rating, unit: 'out of 10'),
              _range('Public rating', v.score, unit: 'out of 100'),
              _range('Times finished', v.times),
            ]),
            _group('Yours', [
              _triBool('Favourite', v.favourite, (b) => v.favourite = b),
              const SizedBox(height: 4),
              _triBool('Still to go', v.unwatched, (b) => v.unwatched = b, yes: 'Has some left', no: 'Caught up'),
              const SizedBox(height: 4),
              _triBool('Rated', v.rated, (b) => v.rated = b),
              const SizedBox(height: 6),
              Row(children: [
                SizedBox(width: 150, child: Text('Made by', style: ts(c: tk.sec))),
                Expanded(child: Field(controller: people, hint: 'Author, director, studio, developer…', onChanged: (s) => _set(() => v.people = s))),
              ]),
            ]),
          ]),
        ),
      ),
      actions: [
        Btn('Clear all', kind: BtnKind.dangerGhost, onTap: () {
          _set(() {
            v.clearFilters();
            people.clear();
          });
        }),
        Btn('Save as preset', icon: Icons.bookmark_add_outlined, onTap: () async {
          final name = await ask(context, 'Save as preset', body: 'These filters and the sort can then be picked with one click.', confirmLabel: 'Save');
          if (name == null || name.isEmpty) return;
          final j = v.toJson();
          st.create(T.preset, {'name': name, 'view': j, 'order': st.nextOrder(st.presets)});
          toast('Preset "$name" saved');
        }),
        Btn.primary('Done', onTap: () => Navigator.pop(context)),
      ],
      onEnter: () => Navigator.pop(context),
    );
  }
}

class _NumBox extends StatefulWidget {
  const _NumBox({required this.initial, required this.hint, required this.onChanged});
  final String initial;
  final String hint;
  final ValueChanged<num?> onChanged;
  @override
  State<_NumBox> createState() => _NumBoxState();
}

class _NumBoxState extends State<_NumBox> {
  late final c = TextEditingController(text: widget.initial);
  @override
  Widget build(BuildContext context) => Field(
        controller: c,
        hint: widget.hint,
        onChanged: (s) => widget.onChanged(s.trim().isEmpty ? null : num.tryParse(s.trim())),
      );
}

// ---------------------------------------------------------------- presets

/// The Presets button: pick a saved mix of filters and sort, or manage them.
class PresetsButton extends StatelessWidget {
  const PresetsButton({super.key, required this.onPick});
  final ValueChanged<ViewSpec> onPick;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final ps = st.presets.toList()..sort((a, b) => a.order.compareTo(b.order));
        return Builder(
          builder: (bctx) => IconBtn(Icons.bookmarks_outlined, tooltip: 'Presets', onTap: () async {
            final r = await popupAt<String>(
              bctx,
              (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 4), child: Text('Presets', style: ts(w: FontWeight.w700))),
                if (ps.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    child: Text('None yet. Set up filters and a sort, then "Save as preset" in the Filter panel.', style: ts(c: tk.faint, size: 12)),
                  ),
                for (final p in ps)
                  MenuRow(p.name,
                      icon: Icons.bookmark_outline,
                      onTap: () => Navigator.pop(c, p.id),
                      trailing: IconBtn(Icons.close, size: 14, tooltip: 'Delete preset', onTap: () => Navigator.pop(c, 'del:${p.id}'))),
              ]),
              width: 280,
            );
            if (r == null) return;
            if (r.startsWith('del:')) {
              final p = st.get(T.preset, r.substring(4));
              if (p != null) {
                st.delete(p);
                toastAction('Preset deleted', 'Undo', () => st.undo());
              }
              return;
            }
            final p = st.get(T.preset, r) as Preset?;
            if (p != null) onPick(ViewSpec.fromJson(p.view));
          }),
        );
      },
    );
  }
}

/// The chips under the toolbar showing which filters are on, each with ×.
class ActiveFilters extends StatelessWidget {
  const ActiveFilters({super.key, required this.spec, required this.onChanged, this.hideMedia = false});
  final ViewSpec spec;

  /// The types already show in the type bar.
  final bool hideMedia;
  final ValueChanged<ViewSpec> onChanged;
  @override
  Widget build(BuildContext context) {
    if (!spec.hasFilters || (hideMedia && spec.filterCount == 1 && !spec.media.isEmpty)) return const SizedBox.shrink();
    final chips = <Widget>[];
    void tri(TriSet Function(ViewSpec) pick, String Function(String) name) {
      final set = pick(spec);
      for (final x in set.inc) {
        chips.add(Pill(name(x), active: true, onClose: () {
          final c = spec.copy();
          pick(c).inc.remove(x);
          onChanged(c);
        }));
      }
      for (final x in set.exc) {
        chips.add(Pill('Not ${name(x)}', active: true, negative: true, onClose: () {
          final c = spec.copy();
          pick(c).exc.remove(x);
          onChanged(c);
        }));
      }
    }

    const rs = {'releasing': 'Releasing', 'finished': 'Finished', 'upcoming': 'Not out yet', 'hiatus': 'On hiatus', 'cancelled': 'Cancelled'};
    if (!hideMedia) tri((v) => v.media, (m) => mediaOf(m).plural);
    tri((v) => v.status, S.tabName);
    tri((v) => v.genres, (g) => g);
    tri((v) => v.tags, (g) => g);
    tri((v) => v.platforms, (g) => g);
    tri((v) => v.releaseStatus, (g) => rs[g] ?? g);
    tri((v) => v.country, countryName);
    void range(Range Function(ViewSpec) pick, String label) {
      final r = pick(spec);
      if (r.isEmpty) return;
      final txt = r.min != null && r.max != null ? '${r.min}–${r.max}' : r.min != null ? '${r.min}+' : 'up to ${r.max}';
      chips.add(Pill('$label $txt', active: true, onClose: () {
        final c = spec.copy();
        pick(c)
          ..min = null
          ..max = null;
        onChanged(c);
      }));
    }

    range((v) => v.year, 'Released');
    range((v) => v.minutes, 'Time to finish (min)');
    range((v) => v.count, 'Length');
    range((v) => v.rating, 'Your rating');
    range((v) => v.score, 'Public rating');
    range((v) => v.times, 'Times finished');
    if (spec.favourite != null) chips.add(Pill(spec.favourite! ? 'Favourites' : 'Not favourites', active: true, onClose: () => onChanged(spec.copy()..favourite = null)));
    if (spec.unwatched != null) chips.add(Pill(spec.unwatched! ? 'Has some left' : 'Caught up', active: true, onClose: () => onChanged(spec.copy()..unwatched = null)));
    if (spec.rated != null) chips.add(Pill(spec.rated! ? 'Rated' : 'Not rated', active: true, onClose: () => onChanged(spec.copy()..rated = null)));
    if (spec.people.trim().isNotEmpty) chips.add(Pill('By "${spec.people.trim()}"', active: true, onClose: () => onChanged(spec.copy()..people = '')));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        ...chips,
        Btn.ghost('Clear filters', dense: true, onTap: () => onChanged(spec.copy()..clearFilters())),
      ]),
    );
  }

}
