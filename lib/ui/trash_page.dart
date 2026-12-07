import 'package:material_ui/material_ui.dart' hide Title;

import '../core/model.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'widgets.dart';

/// Titles you deleted. They stay here for 30 days, then go for good.
class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final items = st.trash.toList()..sort((a, b) => (b.deletedAt ?? 0).compareTo(a.deletedAt ?? 0));
        final now = DateTime.now().millisecondsSinceEpoch;
        return Container(
          color: tk.ground,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PageHeader('Trash', 'Deleted titles stay here for ${Store.trashDays} days and can be brought back with everything they had', leading: IconBtn(Icons.arrow_back, tooltip: 'Back to History', onTap: () => Nav.I.go(PageId.history)), trailing: [
              if (items.isNotEmpty)
                Btn('Restore all', icon: Icons.restore, onTap: () {
                  st.batch(() {
                    for (final t in items) {
                      if (st.title(t.id)?.deleted ?? false) st.restore(st.title(t.id)!);
                    }
                  });
                  toastAction('${items.length} titles brought back', 'Undo', () => st.undo());
                }),
              const SizedBox(width: 6),
              if (items.isNotEmpty)
                Btn('Empty the trash', kind: BtnKind.dangerGhost, icon: Icons.delete_forever_outlined, onTap: () async {
                  final ok = await confirm(context, 'Empty the trash?',
                      '${items.length} titles, with their notes, go for good. They can\'t be brought back, and undo can\'t bring them back either. The history keeps a line saying they went.',
                      confirmLabel: 'Empty the trash', danger: true);
                  if (!ok) return;
                  final n = st.purgeTrash(all: true);
                  toast('$n things removed for good');
                }),
            ]),
            Expanded(
              child: items.isEmpty
                  ? const EmptyState(icon: Icons.delete_outline, text: 'The trash is empty.')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 40),
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final t = items[i];
                        final left = Store.trashDays - ((now - (t.deletedAt ?? now)) / 86400000).floor();
                        return Container(
                          height: 64,
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line)),
                          child: Row(children: [
                            AspectRatio(aspectRatio: 2 / 3, child: CoverImage(t.coverUrl, media: t.media, small: true)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(t.name, style: ts(w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                                Text('${t.mt.name} · was in ${S.tabName(t.status)} · deleted ${t.deletedAt == null ? '' : whenText(t.deletedAt!)}', style: ts(c: tk.faint, size: 12)),
                              ]),
                            ),
                            Text(left <= 1 ? 'Goes today' : '$left days left', style: ts(c: left <= 3 ? tk.warn : tk.sec, tab: true)),
                            const SizedBox(width: 12),
                            Btn('Restore', icon: Icons.restore, dense: true, onTap: () {
                              st.restore(t);
                              toastAction('"${t.name}" brought back to ${S.tabName(t.status)}', 'Open', () {
                                Nav.I.openTab(t.status);
                                Nav.I.openTitle(t.id);
                              });
                            }),
                          ]),
                        );
                      },
                    ),
            ),
          ]),
        );
      },
    );
  }
}
