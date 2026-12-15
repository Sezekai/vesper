import 'dart:math' as math;
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:url_launcher/url_launcher.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'widgets.dart';

Store get st => Store.I;
Settings get cfg => Settings.I;

String whenText(int ms, {bool seconds = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final day = Day.of(d);
  final t = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}${seconds ? ':${d.second.toString().padLeft(2, '0')}' : ''}';
  return '${dayLabel(day)}${day.y == DateTime.now().year ? '' : ''} $t';
}

String fullWhen(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${fullDayLabel(Day.of(d))} at ${timeLabel('${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}')}';
}

// ---------------- title actions ----------------

Future<void> deleteWithConfirm(BuildContext context, Rec r) async {
  final what = switch (r) {
    Title t => '"${t.name}"${st.notesOf(t.id).isEmpty ? '' : ' and its ${st.notesOf(t.id).length} notes'}',
    MediaCategory c => 'the category "${c.name}" (its titles stay in the tab)',
    MediaList l => 'the list "${l.name}" (the titles stay in your library)',
    _ => '"${r.title}"',
  };
  final trash = r is Title;
  final ok = await confirm(context, 'Delete?',
      trash ? 'This moves $what to the trash, where it stays for 30 days and can be restored. Ctrl+Z brings it back now.' : 'This deletes $what. Ctrl+Z brings it back now, and the history can restore it.',
      confirmLabel: trash ? 'Move to trash' : 'Delete', danger: true);
  if (!ok) return;
  st.delete(r);
  toastAction('${trash ? 'Moved to trash' : 'Deleted'}: "${r.title}"', 'Undo', () => st.undo());
}

/// A toast with one action button ("Undo").
void toastAction(String msg, String action, VoidCallback onTap) => Toasts.I.showAction(msg, action, onTap);

extension ToastAction on Toasts {
  void showAction(String msg, String action, VoidCallback onTap) {
    actions[msg] = (action, onTap);
    show(msg, ToastKind.ok);
  }
}

// ---------------- popups ----------------

/// Opens [builder] as a pop-up next to the widget with [anchor]'s context.
Offset? _lastDown;
bool _watching = false;

/// Remembers where the last click or tap was, for menus opened from big things.
void watchPointer() {
  if (_watching) return;
  _watching = true;
  GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
    if (e is PointerDownEvent) _lastDown = e.position;
  });
}

Future<T?> popupAt<T>(BuildContext anchor, Widget Function(BuildContext context) builder, {double width = 300, bool above = false, double? height}) {
  watchPointer();
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = Navigator.of(anchor).overlay!.context.findRenderObject() as RenderBox;
  var rect = box == null ? Rect.zero : box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  // Opened from something big (a whole dialog or panel): open where you clicked.
  if ((rect.width > 420 || rect.height > 420 || rect == Rect.zero) && _lastDown != null) {
    rect = Rect.fromCenter(center: overlay.globalToLocal(_lastDown!), width: 2, height: 2);
  }
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, _) {
      final screen = MediaQuery.of(ctx).size;
      final need = height ?? 320;
      var left = rect.left;
      double? top;
      double? bottom;
      double maxH;
      final below = rect.bottom + 4;
      final spaceBelow = screen.height - below - 8;
      final spaceAbove = rect.top - 12;
      // A big thing (a cover) or no room above or below: open beside it,
      // moved up or down so all of it shows.
      final beside = rect.height > 120 || (!above && spaceBelow < need && spaceAbove < need);
      if (beside) {
        left = rect.right + 6;
        if (left + width > screen.width - 8) left = rect.left - width - 6;
        if (left < 8) left = rect.left + 12;
        top = (rect.top).clamp(8.0, math.max(8.0, screen.height - need - 8));
        maxH = screen.height - top - 8;
      } else {
        final goUp = above || (spaceBelow < need && spaceAbove > spaceBelow);
        if (goUp) {
          bottom = screen.height - rect.top + 4;
          maxH = spaceAbove;
        } else {
          top = below;
          maxH = spaceBelow;
        }
      }
      if (left + width > screen.width - 8) left = screen.width - width - 8;
      if (left < 8) left = 8;
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            bottom: bottom,
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Material(
                color: tk.panel,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
                elevation: 12,
                shadowColor: Colors.black,
                clipBehavior: Clip.antiAlias,
                child: builder(ctx),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );
}

/// A row in a pop-up menu.
class MenuRow extends StatelessWidget {
  const MenuRow(this.label, {super.key, this.icon, this.onTap, this.trailing, this.color, this.selected = false, this.iconColor});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;
  final Color? iconColor;
  final bool selected;
  @override
  Widget build(BuildContext context) => Hoverable(
        builder: (h) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: MouseRegion(
            cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
            child: Container(
              height: lk.hControl + 2,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              color: selected ? lk.tint(tk.panel, 0.12) : (h && onTap != null ? tk.raised2 : null),
              child: Row(
                children: [
                  if (icon != null) ...[Icon(icon, size: 16 * sc, color: iconColor ?? color ?? tk.sec), const SizedBox(width: 10)],
                  Expanded(child: Text(label, style: ts(c: color ?? tk.text), overflow: TextOverflow.ellipsis)),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      );
}

class MenuLine extends StatelessWidget {
  const MenuLine({super.key});
  @override
  Widget build(BuildContext context) => Container(height: 1, color: tk.line, margin: const EdgeInsets.symmetric(vertical: 4));
}

Future<String?> menuAt(BuildContext anchor, List<(String, IconData?, String)> items, {double width = 230, String? danger}) {
  return popupAt<String>(
    anchor,
    (c) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final it in items)
            if (it.$3 == '-')
              const MenuLine()
            else
              MenuRow(it.$1, icon: it.$2, color: it.$3 == danger || it.$3 == 'delete' ? tk.danger : null, onTap: () => Navigator.pop(c, it.$3)),
        ],
      ),
    ),
    width: width,
    height: 8 + items.fold<double>(0, (h, it) => h + (it.$3 == '-' ? 9 : lk.hControl + 2)),
  );
}

// ---------------- splitters ----------------

/// A thin handle that drags a side panel wider or narrower.
class Splitter extends StatefulWidget {
  const Splitter({super.key, required this.onDrag, this.onEnd});
  final ValueChanged<double> onDrag;
  final VoidCallback? onEnd;
  @override
  State<Splitter> createState() => _SplitterState();
}

class _SplitterState extends State<Splitter> {
  bool h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => h = true),
        onExit: (_) => setState(() => h = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) => widget.onEnd?.call(),
          child: SizedBox(width: 6, child: Center(child: Container(width: 1, color: h ? lk.acc : tk.line))),
        ),
      );
}

// ---------------- text ----------------

/// Light Markdown, as Todoist allows in titles and descriptions:
/// **bold**, *italic*, `code`, [links](url), bare links, ~~strike~~.
TextSpan markdownSpan(String text, TextStyle base, {bool links = true}) {
  final spans = <InlineSpan>[];
  final re = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?!\w)|`([^`]+)`|~~(.+?)~~|\[([^\]]+)\]\(([^)\s]+)\)|(https?://[^\s)]+)');
  var i = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > i) spans.add(TextSpan(text: text.substring(i, m.start)));
    if (m.group(1) != null || m.group(2) != null) {
      spans.add(TextSpan(text: m.group(1) ?? m.group(2), style: const TextStyle(fontWeight: FontWeight.w700)));
    } else if (m.group(3) != null) {
      spans.add(TextSpan(text: m.group(3), style: const TextStyle(fontStyle: FontStyle.italic)));
    } else if (m.group(4) != null) {
      spans.add(TextSpan(text: m.group(4), style: TextStyle(fontFamily: 'JetBrains Mono', backgroundColor: tk.raised, fontSize: (base.fontSize ?? 13) - 1)));
    } else if (m.group(5) != null) {
      spans.add(TextSpan(text: m.group(5), style: const TextStyle(decoration: TextDecoration.lineThrough)));
    } else {
      final label = m.group(6) ?? m.group(8)!;
      final url = m.group(7) ?? m.group(8)!;
      spans.add(TextSpan(
        text: label,
        style: TextStyle(color: links ? lk.acc : null, decoration: links ? TextDecoration.underline : null, decorationColor: lk.acc),
        recognizer: links ? (TapGestureRecognizer()..onTap = () => openUrl(url)) : null,
        mouseCursor: links ? SystemMouseCursors.click : null,
      ));
    }
    i = m.end;
  }
  if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
  return TextSpan(style: base, children: spans);
}

String plainMarkdown(String s) => s
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'\*\*|__|~~|`'), '')
    .replaceAllMapped(RegExp(r'(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?!\w)'), (m) => m[1]!);

Future<void> openUrl(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    toast('That link couldn\'t be opened.', ToastKind.error);
  }
}

Future<void> openPath(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.start('explorer', [path]);
    } else {
      await Process.start('xdg-open', [path]);
    }
  } catch (_) {
    toast('That couldn\'t be opened.', ToastKind.error);
  }
}

/// A small round colour dot.
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 9});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// Bold title + one-line description, as at the top of each screen.
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, this.desc, {super.key, this.leading, this.trailing, this.maxWidth});

  /// Lines the header up with a centred list below it.
  final double? maxWidth;
  final String title;
  final String desc;
  final Widget? leading;
  final List<Widget>? trailing;
  @override
  Widget build(BuildContext context) {
    // Like Todoist: the page's buttons sit along the top on the right, then the
    // big title (with its count underneath) lines up with the list below it,
    // with a clear gap above and below.
    final buttons = Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 0),
      child: SizedBox(
        height: lk.hControl + 4,
        child: trailing == null
            ? null
            : Row(children: [
                const Spacer(),
                Flexible(
                  flex: 0,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Row(mainAxisSize: MainAxisSize.min, children: trailing!),
                  ),
                ),
              ]),
      ),
    );
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: 10)],
          Flexible(child: Text(title, style: ts(size: 26, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        if (desc.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(desc, style: ts(c: tk.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      buttons,
      if (maxWidth == null) head else Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth! + 32), child: head)),
    ]);
  }
}

/// Section heading inside a page.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.sub, this.trailing});
  final String text;
  final String? sub;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Row(
          children: [
            Text(text, style: ts(w: FontWeight.w700)),
            if (sub != null) ...[const SizedBox(width: 8), Flexible(child: Text(sub!, style: ts(c: tk.faint, size: 12), overflow: TextOverflow.ellipsis))],
            const Spacer(),
            ?trailing,
          ],
        ),
      );
}

/// A label + control row for forms (88 px label column).
class FormRow extends StatelessWidget {
  const FormRow(this.label, this.child, {super.key, this.labelWidth = 110});
  final String label;
  final Widget child;
  final double labelWidth;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: labelWidth, child: Text(label, style: ts(c: tk.sec))),
            Expanded(child: Align(alignment: Alignment.centerLeft, child: child)),
          ],
        ),
      );
}

/// Ticks a periodic rebuild (clocks, "overdue" colours).
class Ticker extends StatefulWidget {
  const Ticker({super.key, required this.every, required this.builder});
  final Duration every;
  final WidgetBuilder builder;
  @override
  State<Ticker> createState() => _TickerState();
}

class _TickerState extends State<Ticker> {
  late final Timer _t = Timer.periodic(widget.every, (_) {
    if (mounted) setState(() {});
  });
  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _t.isActive;
    return widget.builder(context);
  }
}

bool get ctrlDown => HardwareKeyboard.instance.isControlPressed;
bool get shiftDown => HardwareKeyboard.instance.isShiftPressed;

Future<void> copyText(String s) async {
  await Clipboard.setData(ClipboardData(text: s));
  toast('Copied');
}

/// The look of multi-line and special text boxes, matching [Field].
InputDecoration fieldDeco({String? hint}) => InputDecoration(
      hintText: hint,
      hintStyle: ts(c: tk.faint),
      isDense: true,
      filled: true,
      fillColor: tk.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: tk.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: lk.acc, width: 1.5)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: tk.line)),
    );
