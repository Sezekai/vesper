// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:window_manager/window_manager.dart';

import '../core/jobs.dart';
import '../core/log.dart';
import '../core/model.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/app_updater.dart';
import '../core/version.dart';
import 'add_dialog.dart';
import 'common.dart';
import 'look.dart';
import 'history_page.dart';
import 'recs_page.dart';
import 'tracking_page.dart';
import 'file_add.dart';
import 'library_page.dart';
import 'lists_page.dart';
import 'settings_page.dart';
import 'title_panel.dart';
import 'trash_page.dart';
import 'upcoming_page.dart';
import 'widgets.dart';
import 'update_ui.dart';

enum PageId { library, lists, upcoming, tracking, recs, history, trash, settings }

/// Where the app is: which screen, which tab, which title is open.
class Nav extends ChangeNotifier {
  Nav._();
  static final Nav I = Nav._();

  PageId page = PageId.library;

  /// The Library tab: progress, planned, hold, completed, dropped.
  String tab = S.progress;

  /// The list open on the Lists screen.
  String? list;

  /// The title open in the side panel.
  String? title;

  /// The side panel takes the whole page.
  bool wide = false;

  /// Settings: which part is showing.
  String settingsPart = 'stats';

  /// Titles ticked for a bulk action.
  final Set<String> ticked = {};
  String? lastTicked;

  bool railHidden = false;
  bool panelsHidden = false;
  bool logOpen = false;
  bool keysOpen = false;
  DateTime _keysAt = DateTime(0);
  bool fullScreen = false;
  final FocusNode searchFocus = FocusNode();
  String search = '';

  /// The titles currently shown, in order (for ← →, Ctrl+A and range ticking).
  List<String> visible = [];

  /// Keys for the screen that's open, set by that screen.
  bool Function(LogicalKeyboardKey k)? pageKeys;

  final List<(PageId, String, String?, String?)> _back = [];
  final List<(PageId, String, String?, String?)> _forward = [];
  (PageId, String, String?, String?) get _here => (page, tab, list, title);

  void _remember() {
    if (_back.isNotEmpty && _back.last == _here) return;
    _back.add(_here);
    if (_back.length > 100) _back.removeAt(0);
    _forward.clear();
  }

  void _restore((PageId, String, String?, String?) s) {
    page = s.$1;
    tab = s.$2;
    list = s.$3;
    title = s.$4;
    notifyListeners();
  }

  /// Mouse back: closes the open title first, then goes back a screen.
  void back() {
    if (title != null && wide) {
      wide = false;
      notifyListeners();
      return;
    }
    if (_back.isEmpty) {
      if (title != null) closeTitle();
      return;
    }
    _forward.add(_here);
    _restore(_back.removeLast());
  }

  void forward() {
    if (_forward.isEmpty) return;
    _back.add(_here);
    _restore(_forward.removeLast());
  }

  void go(PageId p) {
    if (p == page) return;
    _remember();
    page = p;
    ticked.clear();
    notifyListeners();
  }

  void openTab(String t) {
    _remember();
    page = PageId.library;
    tab = t;
    ticked.clear();
    Settings.I.lastTab = t;
    Settings.I.save();
    notifyListeners();
  }

  void openList(String? id) {
    _remember();
    page = PageId.lists;
    list = id;
    ticked.clear();
    notifyListeners();
  }

  void openTitle(String? id, {bool wide = false}) {
    if (title != id) _remember();
    title = id;
    this.wide = wide && id != null;
    notifyListeners();
  }

  void closeTitle() {
    if (title == null) return;
    _remember();
    title = null;
    wide = false;
    notifyListeners();
  }

  void openSettings(String part) {
    _remember();
    page = PageId.settings;
    settingsPart = part;
    notifyListeners();
  }

  void tick(String id, {bool range = false}) {
    if (range && lastTicked != null) {
      final a = visible.indexOf(lastTicked!), b = visible.indexOf(id);
      if (a >= 0 && b >= 0) {
        for (var i = a < b ? a : b; i <= (a < b ? b : a); i++) {
          ticked.add(visible[i]);
        }
        notifyListeners();
        return;
      }
    }
    if (!ticked.remove(id)) ticked.add(id);
    lastTicked = id;
    notifyListeners();
  }

  void clearTicks() {
    ticked.clear();
    notifyListeners();
  }

  /// The next or previous title shown (← →).
  void step(int by) {
    if (visible.isEmpty) return;
    final i = title == null ? -1 : visible.indexOf(title!);
    final n = (i + by).clamp(0, visible.length - 1);
    title = visible[n];
    notifyListeners();
  }

  void toggle(String what) {
    switch (what) {
      case 'rail':
        railHidden = !railHidden;
        Settings.I.railHidden = railHidden;
        Settings.I.save();
      case 'panels':
        panelsHidden = !panelsHidden;
      case 'log':
        logOpen = !logOpen;
      case 'keys':
        final now = DateTime.now();
        if (now.difference(_keysAt) < const Duration(milliseconds: 150)) return;
        _keysAt = now;
        keysOpen = !keysOpen;
    }
    notifyListeners();
  }

  Future<void> toggleFullScreen() async {
    fullScreen = !fullScreen;
    try {
      if (isDesktop) await windowManager.setFullScreen(fullScreen);
    } catch (_) {}
    notifyListeners();
  }

  void changed() => notifyListeners();

  String get screenName => switch (page) {
        PageId.library => tab == allTab ? 'All' : S.tabName(tab),
        PageId.lists => list == null ? 'Lists' : (Store.I.list(list)?.name ?? 'Lists'),
        PageId.upcoming => 'Upcoming',
        PageId.tracking => 'Tracking',
        PageId.recs => 'For you',
        PageId.history => 'History',
        PageId.trash => 'Trash',
        PageId.settings => 'Settings',
      };
}

final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

class VesperApp extends StatelessWidget {
  const VesperApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Look.I,
      builder: (_, _) => MaterialApp(
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        title: 'Vesper',
        theme: Look.I.themeData(),
        builder: (context, child) => ListenableBuilder(
          listenable: Nav.I,
          builder: (_, _) => Stack(
            children: [
              Positioned.fill(child: child ?? const SizedBox()),
              if (Nav.I.keysOpen) const KeysPopup(),
            ],
          ),
        ),
        home: const Shell(),
      ),
    );
  }
}

bool get typingInField {
  final f = FocusManager.instance.primaryFocus;
  final ctx = f?.context;
  if (ctx == null) return false;
  return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final FocusNode _focus = FocusNode(debugLabel: 'shell');

  @override
  void initState() {
    super.initState();
    Nav.I.railHidden = Settings.I.railHidden;
    AppLog.I.addListener(_onLog);
    HardwareKeyboard.instance.addHandler(_globalKey);
  }

  /// Keys that work everywhere, over dialogs too.
  bool _globalKey(KeyEvent e) {
    if (e is! KeyDownEvent) return Nav.I.keysOpen;
    final k = e.logicalKey;
    final kb = HardwareKeyboard.instance;
    if (Nav.I.keysOpen) {
      if (k == LogicalKeyboardKey.keyK || k == LogicalKeyboardKey.escape) Nav.I.toggle('keys');
      return true;
    }
    if (k == LogicalKeyboardKey.keyW && kb.isControlPressed && isDesktop) {
      windowManager.close();
      return true;
    }
    if (k == LogicalKeyboardKey.keyK && !typingInField && !kb.isControlPressed && !kb.isAltPressed && !kb.isMetaPressed) {
      Nav.I.toggle('keys');
      return true;
    }
    // A dialog or pop-up is open: its own keys (Enter, Esc) come first.
    if (navKey.currentState?.canPop() ?? false) return false;
    if (kb.isAltPressed || kb.isMetaPressed) return false;
    return _onKey(e);
  }

  int _seenErrors = 0;
  void _onLog() {
    if (AppLog.I.errorCount > _seenErrors) {
      _seenErrors = AppLog.I.errorCount;
      if (!Nav.I.logOpen) {
        Nav.I.logOpen = true;
        Nav.I.changed();
      }
    }
  }

  @override
  void dispose() {
    AppLog.I.removeListener(_onLog);
    HardwareKeyboard.instance.removeHandler(_globalKey);
    super.dispose();
  }

  void _undo() {
    final what = Store.I.undo();
    if (what == null) {
      toast('Nothing to undo', ToastKind.info);
    } else {
      toast(what);
    }
  }

  bool _onKey(KeyEvent e) {
    final k = e.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final nav = Nav.I;
    if (k == LogicalKeyboardKey.escape) {
      if (typingInField) {
        WidgetsBinding.instance.addPostFrameCallback((_) => FocusManager.instance.primaryFocus?.unfocus());
        return false;
      } else if (nav.ticked.isNotEmpty) {
        nav.clearTicks();
      } else if (nav.title != null) {
        nav.closeTitle();
      } else if (nav.panelsHidden) {
        nav.toggle('panels');
      } else if (nav.fullScreen) {
        nav.toggleFullScreen();
      } else if (nav.logOpen) {
        nav.toggle('log');
      } else {
        return false;
      }
      return true;
    }
    if (k == LogicalKeyboardKey.f11) {
      nav.toggleFullScreen();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyF) {
      _focusSearch();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyZ && !typingInField) {
      _undo();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyA && !typingInField && (nav.page == PageId.library || nav.page == PageId.lists)) {
      nav.ticked.addAll(nav.visible);
      nav.changed();
      return true;
    }
    if (typingInField || ctrl) return false;
    if (nav.pageKeys != null && nav.pageKeys!(k)) return true;
    final t = Store.I.title(nav.title);
    switch (k) {
      case LogicalKeyboardKey.slash:
        _focusSearch();
      case LogicalKeyboardKey.keyF:
        nav.toggleFullScreen();
      case LogicalKeyboardKey.keyH:
        nav.toggle('panels');
      case LogicalKeyboardKey.keyL:
        nav.toggle('log');
      case LogicalKeyboardKey.keyM:
        nav.toggle('rail');
      case LogicalKeyboardKey.keyS:
        nav.openSettings(nav.settingsPart);
      case LogicalKeyboardKey.keyN:
      case LogicalKeyboardKey.keyA:
        showAddDialog(context, status: nav.page == PageId.library && nav.tab != allTab ? nav.tab : S.planned);
      case LogicalKeyboardKey.digit1:
      case LogicalKeyboardKey.digit2:
      case LogicalKeyboardKey.digit3:
      case LogicalKeyboardKey.digit4:
      case LogicalKeyboardKey.digit5:
      case LogicalKeyboardKey.digit6:
        final digits = [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6];
        nav.openTab([allTab, ...S.all][digits.indexOf(k)]);
      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.pageDown:
        nav.step(1);
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.pageUp:
        nav.step(-1);
      case LogicalKeyboardKey.home:
        if (nav.visible.isNotEmpty) nav.openTitle(nav.visible.first);
      case LogicalKeyboardKey.end:
        if (nav.visible.isNotEmpty) nav.openTitle(nav.visible.last);
      case LogicalKeyboardKey.equal:
      case LogicalKeyboardKey.add:
      case LogicalKeyboardKey.numpadAdd:
        if (t != null && !shift) {
          bumpProgress(context, t, 1);
        } else {
          zoomCovers(1);
        }
      case LogicalKeyboardKey.minus:
      case LogicalKeyboardKey.numpadSubtract:
        if (t != null) {
          bumpProgress(context, t, -1);
        } else {
          zoomCovers(-1);
        }
      case LogicalKeyboardKey.keyR:
        randomPickFromShown(context);
      case LogicalKeyboardKey.enter:
        if (t != null) nav.openTitle(t.id, wide: !nav.wide);
      case LogicalKeyboardKey.delete:
        if (nav.ticked.isNotEmpty) {
          trashTicked(context);
        } else if (t != null) {
          deleteWithConfirm(context, t);
        }
      default:
        return false;
    }
    return true;
  }

  void _focusSearch() {
    final nav = Nav.I;
    if (nav.page != PageId.library && nav.page != PageId.lists) nav.openTab(nav.tab);
    WidgetsBinding.instance.addPostFrameCallback((_) => nav.searchFocus.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) Nav.I.back();
          if (e.buttons & kForwardMouseButton != 0) Nav.I.forward();
        },
        child: ListenableBuilder(
          listenable: Listenable.merge([Nav.I, Look.I]),
          builder: (context, _) {
            final nav = Nav.I;
            final showTitle = nav.title != null && (Store.I.title(nav.title) != null || Store.I.series(nav.title) != null) && nav.page != PageId.settings;
            return Scaffold(
              backgroundColor: tk.ground,
              body: Stack(
                children: [
                  Column(
                    children: [
                      if (!nav.fullScreen) TitleBar(),
                      Expanded(
                        child: Row(
                          children: [
                            if (!nav.railHidden && !nav.panelsHidden) ...[Rail(), Container(width: 1, color: tk.line)],
                            Expanded(child: _content(nav)),
                          ],
                        ),
                      ),
                      if (!nav.panelsHidden) StatusBar(),
                    ],
                  ),
                  if (showTitle) Positioned.fill(child: TitlePopup(id: nav.title!)),
                  if (nav.logOpen) const Positioned(left: 0, right: 0, bottom: 36, child: LogDrawer()),
                  const ToastLayer(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _content(Nav nav) {
    final page = switch (nav.page) {
      PageId.library => FileDropArea(status: nav.tab == allTab || nav.tab == S.dropped ? S.planned : nav.tab, child: LibraryPage()),
      PageId.lists => FileDropArea(listId: nav.list, child: ListsPage()),
      PageId.upcoming => UpcomingPage(),
      PageId.tracking => TrackingPage(),
      PageId.recs => RecsPage(),
      PageId.history => HistoryPage(),
      PageId.trash => TrashPage(),
      PageId.settings => SettingsPage(),
    };
    return page;
  }
}

/// A title, in a window over the screen. Drag its edges to resize it (the
/// size is kept); click outside or press Esc to close it.
class TitlePopup extends StatefulWidget {
  const TitlePopup({super.key, required this.id});
  final String id;
  @override
  State<TitlePopup> createState() => _TitlePopupState();
}

class _TitlePopupState extends State<TitlePopup> {
  double get w => Settings.I.popupW;
  double get h => Settings.I.popupH;

  Widget _edge({required MouseCursor cursor, required void Function(Offset d) onDrag, double? width, double? height}) => MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (d) => onDrag(d.delta),
          onPanEnd: (_) => Settings.I.save(),
          child: SizedBox(width: width, height: height),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final maxW = box.maxWidth - 24, maxH = box.maxHeight - 24;
      final full = Nav.I.wide;
      final pw = full ? maxW : w.clamp(560.0, maxW);
      final ph = full ? maxH : h.clamp(420.0, maxH);
      void resize(double dx, double dy) {
        setState(() {
          Settings.I.popupW = (pw + dx * 2).clamp(560.0, maxW);
          Settings.I.popupH = (ph + dy * 2).clamp(420.0, maxH);
        });
      }

      return Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: Nav.I.closeTitle,
            child: Container(color: Colors.black.withValues(alpha: 0.55)),
          ),
        ),
        Center(
          child: SizedBox(
            width: pw,
            height: ph,
            child: Stack(children: [
              Positioned.fill(
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: tk.panel,
                    borderRadius: BorderRadius.circular(lk.rPanel),
                    border: Border.all(color: tk.line2),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 10))],
                  ),
                  child: TitlePanel(id: widget.id, wide: pw >= 920),
                ),
              ),
              if (!full) ...[
                Positioned(right: 0, top: 12, bottom: 12, child: _edge(cursor: SystemMouseCursors.resizeLeftRight, width: 6, onDrag: (d) => resize(d.dx, 0))),
                Positioned(left: 0, top: 12, bottom: 12, child: _edge(cursor: SystemMouseCursors.resizeLeftRight, width: 6, onDrag: (d) => resize(-d.dx, 0))),
                Positioned(bottom: 0, left: 12, right: 12, child: _edge(cursor: SystemMouseCursors.resizeUpDown, height: 6, onDrag: (d) => resize(0, d.dy))),
                Positioned(top: 0, left: 12, right: 12, child: _edge(cursor: SystemMouseCursors.resizeUpDown, height: 6, onDrag: (d) => resize(0, -d.dy))),
                Positioned(right: 0, bottom: 0, child: _edge(cursor: SystemMouseCursors.resizeDownRight, width: 16, height: 16, onDrag: (d) => resize(d.dx, d.dy))),
                Positioned(left: 0, bottom: 0, child: _edge(cursor: SystemMouseCursors.resizeDownLeft, width: 16, height: 16, onDrag: (d) => resize(-d.dx, d.dy))),
              ],
            ]),
          ),
        ),
      ]);
    });
  }
}

// ---------------- title bar ----------------

class TitleBar extends StatelessWidget {
  const TitleBar({super.key});
  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final bar = Container(
      height: 32,
      decoration: BoxDecoration(color: tk.ground, border: Border(bottom: BorderSide(color: tk.line))),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Text('Vesper', style: ts(size: 12, w: FontWeight.w600)),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([Nav.I, Store.I]),
              builder: (_, _) => Text('  ·  ${Nav.I.screenName}', style: ts(size: 12, c: tk.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const StatusPills(),
          if (desktop) const WindowButtons(),
        ],
      ),
    );
    if (!desktop) return bar;
    return GestureDetector(
      onDoubleTap: () async {
        if (await windowManager.isMaximized()) {
          windowManager.unmaximize();
        } else {
          windowManager.maximize();
        }
      },
      child: DragToMoveArea(child: bar),
    );
  }
}

class WindowButtons extends StatefulWidget {
  const WindowButtons({super.key});
  @override
  State<WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<WindowButtons> with WindowListener {
  bool maxed = false;
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) => mounted ? setState(() => maxed = v) : null);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => maxed = true);
  @override
  void onWindowUnmaximize() => setState(() => maxed = false);

  Widget _b(IconData icon, VoidCallback onTap, {bool close = false}) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: 46,
            height: 31,
            color: h ? (close ? const Color(0xFFE81123) : tk.raised2) : Colors.transparent,
            child: Icon(icon, size: 15 * sc, color: h && close ? Colors.white : tk.sec),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(
        children: [
          _b(Icons.remove, () => windowManager.minimize()),
          _b(maxed ? Icons.filter_none : Icons.crop_square, () => maxed ? windowManager.unmaximize() : windowManager.maximize()),
          _b(Icons.close, () => windowManager.close(), close: true),
        ],
      );
}

class StatusPills extends StatelessWidget {
  const StatusPills({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Jobs.I,
      builder: (_, _) {
        final j = Jobs.I.current;
        if (j == null) return const SizedBox();
        final f = j.fraction;
        final count = Jobs.I.queue.length;
        return GestureDetector(
          onTap: () => Nav.I.toggle('log'),
          child: Container(
            height: 22,
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: lk.tint(tk.raised, 0.2), borderRadius: BorderRadius.circular(11)),
            child: Row(
              children: [
                Icon(Icons.circle, size: 7 * sc, color: j.stalled ? tk.warn : lk.acc),
                const SizedBox(width: 6),
                Text(
                  '${j.name}${f != null ? ' · ${(f * 100).floor()}%' : ''}${count > 0 ? ' · $count more queued' : ''}',
                  style: ts(size: 11.5, w: FontWeight.w600, tab: true),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 40, child: Progress(value: f, height: 4)),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------- rail ----------------

class Rail extends StatelessWidget {
  const Rail({super.key});
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: Listenable.merge([Nav.I, Store.I, AppUpdater.I]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final nav = Nav.I;
    Widget item(IconData icon, String label, bool active, VoidCallback onTap, {int? badge}) => Hoverable(
          builder: (h) => GestureDetector(
            onTap: onTap,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                height: 36 * sc,
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active ? tk.raised : (h ? tk.raised.withValues(alpha: 0.5) : null),
                  borderRadius: BorderRadius.circular(lk.rControl + 2),
                ),
                child: Row(children: [
                  Icon(icon, size: 20 * sc, color: active ? lk.acc : tk.sec),
                  const SizedBox(width: 12),
                  Expanded(child: Text(label, style: ts(size: 14, c: active ? tk.text : tk.sec, w: active ? FontWeight.w600 : null), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (badge != null && badge > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: lk.acc, borderRadius: BorderRadius.circular(9)),
                      child: Text('$badge', style: ts(size: 11, w: FontWeight.w700, c: lk.onAcc, tab: true)),
                    ),
                ]),
              ),
            ),
          ),
        );
    final soon = upcomingSoonCount();
    return Container(
      width: 176 * sc,
      color: tk.rail,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 14),
            child: Row(children: [
              VesperLogo(size: 34 * sc),
              const SizedBox(width: 10),
              Text('Vesper', style: ts(size: 16, w: FontWeight.w700)),
            ]),
          ),
          item(Icons.video_library_outlined, 'Library', nav.page == PageId.library, () => nav.go(PageId.library)),
          item(Icons.format_list_numbered, 'Lists', nav.page == PageId.lists, () => nav.go(PageId.lists)),
          item(Icons.event_outlined, 'Upcoming', nav.page == PageId.upcoming, () => nav.go(PageId.upcoming), badge: soon),
          item(Icons.event_available_outlined, 'Tracking', nav.page == PageId.tracking, () => nav.go(PageId.tracking)),
          item(Icons.auto_awesome_outlined, 'For you', nav.page == PageId.recs, () => nav.go(PageId.recs)),
          item(Icons.history, 'History', nav.page == PageId.history || nav.page == PageId.trash, () => nav.go(PageId.history)),
          const Spacer(),
          if (newVesper != null && !AppUpdater.I.busy) _updateButton(newVesper!),
          Container(height: 1, color: tk.line, margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6)),
          item(Icons.settings_outlined, 'Settings', nav.page == PageId.settings, () => nav.go(PageId.settings)),
          item(Icons.keyboard_outlined, 'Keys', nav.keysOpen, () => nav.toggle('keys')),
          ListenableBuilder(listenable: AppLog.I, builder: (_, _) => item(Icons.notes, 'Log', nav.logOpen, () => nav.toggle('log'))),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// "Update to 1.5.0": asks, then downloads and installs it.
Widget _updateButton(Release u) => Tooltip(
      message: 'Vesper ${u.version} is out (you have $appVersion). Press to update.',
      child: Hoverable(
        builder: (h) => GestureDetector(
          onTap: startUpdate,
          onSecondaryTap: () => Nav.I.openSettings('about'),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: lk.tint(tk.rail, h ? 0.3 : 0.18),
                borderRadius: BorderRadius.circular(lk.rControl + 2),
                border: Border.all(color: lk.acc.withValues(alpha: 0.6)),
              ),
              child: Row(children: [
                Icon(Icons.system_update_alt, size: 18 * sc, color: lk.acc),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(AppUpdater.I.ready ? 'Restart to update' : 'Update to ${u.version}', style: ts(w: FontWeight.w700, size: 13)),
                    Text('You have $appVersion', style: ts(c: tk.faint, size: 11)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );

// ---------------- status bar ----------------

class StatusBar extends StatelessWidget {
  const StatusBar({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Jobs.I,
      builder: (_, _) {
        final j = Jobs.I.current;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Nav.I.toggle('log'),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: tk.panel, border: Border(top: BorderSide(color: tk.line))),
              child: j == null ? _idle() : _running(j),
            ),
          ),
        );
      },
    );
  }

  Widget _idle() => Row(
        children: [
          Text('Ready', style: ts(w: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              Jobs.I.lastResult.isEmpty ? 'Nothing running' : Jobs.I.lastResult,
              style: ts(c: Jobs.I.lastFailed ? tk.danger : tk.sec),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const UpdateChip(),
          ListenableBuilder(
            listenable: Store.I,
            builder: (_, _) {
              final s = Store.I;
              final going = s.inTab(S.progress).length;
              return Text('${s.titles.length} titles · $going in progress', style: ts(c: tk.faint, tab: true));
            },
          ),
          const SizedBox(width: 10),
          Btn.ghost('Log', icon: Icons.notes, dense: true, onTap: () => Nav.I.toggle('log')),
        ],
      );

  Widget _running(Job j) {
    final f = j.fraction;
    final left = j.timeLeft;
    final queued = Jobs.I.queue.length;
    final stall = j.stalled;
    final stallFor = DateTime.now().difference(j.lastProgress).inSeconds;
    return Row(
      children: [
        Text(j.name, style: ts(w: FontWeight.w600)),
        const SizedBox(width: 8),
        Flexible(
          flex: 4,
          child: Text('${j.detail}${queued > 0 ? ' · $queued more queued' : ''}', style: ts(c: tk.sec, tab: true), overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 12),
        SizedBox(width: 180, child: Progress(value: f)),
        const SizedBox(width: 8),
        SizedBox(width: 38, child: Text(f == null ? '' : '${(f * 100).floor()}%', style: ts(tab: true, w: FontWeight.w600))),
        Flexible(
          flex: 3,
          child: Text(
            j.paused
                ? 'Paused · ${formatDuration(j.elapsed)} elapsed'
                : stall
                    ? 'No progress for $stallFor s · the log shows what is running · ${formatDuration(j.elapsed)} elapsed'
                    : '${formatDuration(j.elapsed)} elapsed · ${f == null ? 'size not known yet' : left == null ? 'working out time left…' : humanLeft(left)}',
            style: ts(c: stall ? tk.warn : tk.sec, tab: true),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        if (j.canPause) Btn.ghost(j.paused ? 'Resume' : 'Pause', dense: true, onTap: Jobs.I.togglePause),
        Btn.ghost('Stop', dense: true, icon: Icons.stop_circle_outlined, onTap: Jobs.I.stop),
        Btn.ghost('Log', dense: true, icon: Icons.notes, onTap: () => Nav.I.toggle('log')),
      ],
    );
  }
}

// ---------------- log drawer ----------------

class LogDrawer extends StatelessWidget {
  const LogDrawer({super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: tk.panel,
        border: Border(top: BorderSide(color: tk.line2)),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 12)],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
            child: Row(
              children: [
                Text('Log', style: ts(w: FontWeight.w600)),
                const SizedBox(width: 8),
                Expanded(child: Text(AppLog.I.logDir ?? '', style: ts(c: tk.faint, size: 11.5, mono: true), overflow: TextOverflow.ellipsis)),
                Btn.ghost('Copy', dense: true, onTap: () {
                  Clipboard.setData(ClipboardData(text: AppLog.I.lines.join('\n')));
                  toast('Log copied');
                }),
                Btn.ghost('Clear', dense: true, onTap: AppLog.I.clear),
                Btn.ghost('Close', dense: true, onTap: () => Nav.I.toggle('log')),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: AppLog.I,
              builder: (_, _) {
                final lines = AppLog.I.lines;
                return Container(
                  color: tk.field,
                  child: ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    itemCount: lines.length,
                    itemBuilder: (_, i) {
                      final l = lines[lines.length - 1 - i];
                      return SelectableText(l,
                          style: ts(mono: true, size: 11.5, c: l.contains('ERROR') ? tk.danger : l.contains('WARN') ? tk.warn : tk.sec));
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- keyboard shortcuts popup ----------------

const keyGroups = <(String, List<(String, String)>)>[
  (
    'Anywhere',
    [
      ('K', 'Keyboard shortcuts'),
      ('N, A', 'Add a title'),
      ('/', 'Search'),
      ('Ctrl+F', 'Search'),
      ('Ctrl+Z', 'Undo the last change'),
      ('1 to 6', 'All, In Progress, Planned, On Hold, Completed, Dropped'),
      ('R', 'Random pick from what\'s shown'),
      ('F, F11', 'Full screen'),
      ('H', 'Hide panels'),
      ('M', 'Show or hide the side menu'),
      ('L', 'Open or close the log'),
      ('S', 'Settings'),
      ('Ctrl+W', 'Close Vesper'),
      ('Mouse ◀ ▶', 'Back / forward'),
      ('Esc', 'Close, innermost first'),
    ],
  ),
  (
    'Library and lists',
    [
      ('Click', 'Open a title (in a window: drag its edges to resize, click outside to close)'),
      ('Ctrl+click', 'Tick'),
      ('Shift+click', 'Tick a range'),
      ('Ctrl+A', 'Tick everything shown'),
      ('Right-click', 'Quick actions'),
      ('Drag', 'Move a title into any category, at the exact place you drop it'),
      ('+ −', 'Cover size'),
      ('Ctrl+wheel', 'Cover size'),
    ],
  ),
  (
    'An open title',
    [
      ('← →', 'Previous / next title'),
      ('PgUp PgDn', 'Previous / next title'),
      ('Home End', 'First / last title'),
      ('+ −', 'One more / one less episode, chapter…'),
      ('Enter', 'Fill the window / back to its own size'),
      ('Delete', 'Move to the trash'),
    ],
  ),
  ('Dialogs', [('Enter', 'Confirm'), ('Esc', 'Cancel')]),
];

class KeysPopup extends StatelessWidget {
  const KeysPopup({super.key});
  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: GestureDetector(
          onTap: () => Nav.I.toggle('keys'),
          child: Container(
            color: Colors.black54,
            alignment: Alignment.center,
            child: GestureDetector(
              onTap: () {},
              child: LayoutBuilder(
                builder: (context, c) {
                  final maxW = c.maxWidth - 48;
                  final maxH = c.maxHeight - 48;
                  final cols = (maxW / 340).floor().clamp(1, 4);
                  return ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: cols * 340.0 + 42, maxHeight: maxH),
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: tk.panel,
                        borderRadius: BorderRadius.circular(lk.rPanel),
                        border: Border.all(color: tk.line2),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Text('Keyboard shortcuts', style: ts(size: 15, w: FontWeight.w700)),
                            const SizedBox(width: 10),
                            Text('K or Esc closes', style: ts(size: 12, c: tk.faint)),
                          ]),
                          const SizedBox(height: 14),
                          Flexible(
                            child: SingleChildScrollView(
                              child: Wrap(
                                runSpacing: 16,
                                children: [
                                  for (final g in keyGroups)
                                    Container(
                                      width: 340,
                                      padding: const EdgeInsets.only(right: 16),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(g.$1, style: ts(size: 12, c: tk.sec, w: FontWeight.w600)),
                                          const SizedBox(height: 6),
                                          for (final k in g.$2)
                                            Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 2),
                                              child: Row(children: [
                                                SizedBox(
                                                  width: 128,
                                                  child: Align(
                                                    alignment: Alignment.centerLeft,
                                                    child: Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                      decoration: BoxDecoration(
                                                          color: tk.raised, borderRadius: BorderRadius.circular(4), border: Border.all(color: tk.line2)),
                                                      child: Text(k.$1, style: ts(mono: true, size: 11.5)),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(child: Text(k.$2, style: ts(c: tk.sec))),
                                              ]),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
