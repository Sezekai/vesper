import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/jobs.dart';
import '../core/model.dart';
import '../core/store.dart';
import '../core/sync_service.dart';
import '../core/updates.dart';
import 'common.dart';
import 'add_dialog.dart';
import 'app.dart';
import 'history_page.dart';
import 'recs_page.dart';
import 'tracking_page.dart';
import 'library_page.dart';
import 'lists_page.dart';
import 'look.dart';
import 'look_page.dart';
import 'settings_page.dart';
import 'title_panel.dart';
import 'trash_page.dart';
import 'upcoming_page.dart';
import 'widgets.dart';

/// The phone app: the same library as the PC, with a bar along the bottom.
class PhoneApp extends StatelessWidget {
  const PhoneApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Look.I,
    builder: (_, _) => MaterialApp(
      navigatorKey: navKey,
      debugShowCheckedModeBanner: false,
      title: 'Vesper',
      theme: Look.I.themeData(),
      builder: (context, child) => Stack(
        children: [
          Positioned.fill(child: child ?? const SizedBox()),
          const ToastLayer(),
        ],
      ),
      home: const PhoneHome(),
    ),
  );
}

const phonePages = [PageId.library, PageId.lists, PageId.upcoming, PageId.tracking, PageId.recs, PageId.settings];

class PhoneHome extends StatefulWidget {
  const PhoneHome({super.key});
  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState extends State<PhoneHome> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The phone has no settings list on the side: it starts on the list of parts.
    Nav.I.settingsPart = '';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Fetch the PC's changes when Vesper comes back to the front, and send
    // this phone's when it goes to the back.
    if (s == AppLifecycleState.resumed || s == AppLifecycleState.paused) SyncService.I.syncNow();
  }

  /// Back: closes the open title, then a list or settings part, then goes to the Library.
  bool _back() {
    final nav = Nav.I;
    if (nav.ticked.isNotEmpty) {
      nav.clearTicks();
    } else if (nav.title != null) {
      nav.closeTitle();
    } else if (nav.page == PageId.lists && nav.list != null) {
      nav.list = null;
      nav.changed();
    } else if (nav.page == PageId.settings && nav.settingsPart.isNotEmpty) {
      nav.settingsPart = '';
      nav.changed();
    } else if (nav.page == PageId.trash) {
      nav.go(PageId.settings);
    } else if (nav.page != PageId.library) {
      nav.go(PageId.library);
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Nav.I, Updates.I]),
      builder: (context, _) {
        final nav = Nav.I;
        final i = nav.page == PageId.trash
            ? 5
            : nav.page == PageId.history
                ? 3
                : phonePages.indexOf(nav.page).clamp(0, phonePages.length - 1);
        final page = nav.page == PageId.trash
            ? const PhoneBack(label: 'Settings', child: TrashPage())
            : switch (nav.page == PageId.history ? PageId.history : phonePages[i]) {
                PageId.library => const LibraryPage(),
                PageId.lists => const ListsPage(),
                PageId.upcoming => const UpcomingPage(),
                PageId.tracking => const PhoneActivity(history: false),
                PageId.history => const PhoneActivity(history: true),
                PageId.recs => const RecsPage(),
                _ => const PhoneSettings(),
              };
        final title = nav.title;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (!_back()) SystemNavigator.pop();
          },
          child: Scaffold(
            backgroundColor: tk.ground,
            body: SafeArea(
              bottom: false,
              child: Stack(
                children: [
                  Positioned.fill(child: page),
                  if (title != null) Positioned.fill(child: PhoneTitlePage(id: title)),
                ],
              ),
            ),
            floatingActionButton: title == null && nav.page == PageId.library && nav.ticked.isEmpty
                ? FloatingActionButton(
                    backgroundColor: lk.acc,
                    foregroundColor: lk.light ? Colors.white : Colors.black,
                    tooltip: 'Add a title',
                    onPressed: () => showAddDialog(context, status: nav.tab == allTab ? S.planned : nav.tab),
                    child: const Icon(Icons.add, size: 28),
                  )
                : null,
            bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
              const PhoneJobBar(),
              NavigationBar(
              selectedIndex: i,
              onDestinationSelected: (n) {
                nav.closeTitle();
                if (phonePages[n] == nav.page || (phonePages[n] == PageId.tracking && nav.page == PageId.history)) {
                  // Tapping the screen you're on goes back to its start.
                  if (nav.page == PageId.lists) nav.list = null;
                  if (nav.page == PageId.settings) nav.settingsPart = '';
                  nav.changed();
                } else {
                  nav.go(phonePages[n]);
                }
              },
              backgroundColor: tk.panel,
              indicatorColor: lk.tint(tk.panel, 0.22),
              height: 64,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.video_library_outlined),
                  selectedIcon: Icon(Icons.video_library, color: lk.acc),
                  label: 'Library',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.format_list_bulleted),
                  selectedIcon: Icon(Icons.format_list_bulleted, color: lk.acc),
                  label: 'Lists',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.event_outlined),
                  selectedIcon: Icon(Icons.event, color: lk.acc),
                  label: 'Upcoming',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.event_available_outlined),
                  selectedIcon: Icon(Icons.event_available, color: lk.acc),
                  label: 'Tracking',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.auto_awesome_outlined),
                  selectedIcon: Icon(Icons.auto_awesome, color: lk.acc),
                  label: 'For you',
                ),
                NavigationDestination(
                  icon: Badge(isLabelVisible: Updates.I.available != null, backgroundColor: lk.acc, child: const Icon(Icons.settings_outlined)),
                  selectedIcon: Icon(Icons.settings, color: lk.acc),
                  label: 'Settings',
                ),
            ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Tracking and History share a tab on the phone, with a switch at the top.
class PhoneActivity extends StatelessWidget {
  const PhoneActivity({super.key, required this.history});
  final bool history;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Seg<bool>(
            value: history,
            items: const [(false, 'Started and finished'), (true, 'Every change')],
            onChanged: (v) => Nav.I.go(v ? PageId.history : PageId.tracking),
          ),
        ),
        Expanded(child: history ? const HistoryPage() : const TrackingPage()),
      ]);
}

/// A title, over the whole screen.
class PhoneTitlePage extends StatelessWidget {
  const PhoneTitlePage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => Material(
    color: tk.panel,
    child: TitlePanel(id: id),
  );
}

/// Sync state as a small icon; tap to sync now. Shows the % while it runs.
class PhoneSyncIcon extends StatelessWidget {
  const PhoneSyncIcon({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: SyncService.I,
    builder: (_, _) {
      final sv = SyncService.I;
      if (!sv.connected) return const SizedBox.shrink();
      if (sv.running) {
        final f = sv.fraction;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.4, value: f, color: lk.acc),
              ),
              const SizedBox(width: 6),
              Text(f == null ? '' : '${(f * 100).floor()}%', style: ts(size: 12, c: tk.sec, tab: true)),
            ],
          ),
        );
      }
      final bad = sv.prefs.lastError != null;
      return IconBtn(bad ? Icons.sync_problem : Icons.cloud_done_outlined, tooltip: bad ? sv.prefs.lastError! : sv.status(), color: bad ? tk.danger : tk.faint, onTap: () => sv.syncNow(manual: true));
    },
  );
}

/// Settings on the phone: the parts as a list, each opening over it.
class PhoneSettings extends StatelessWidget {
  const PhoneSettings({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Nav.I, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final part = Nav.I.settingsPart;
    if (part.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 8, 0),
            child: Row(
              children: [
                IconBtn(
                  Icons.arrow_back,
                  tooltip: 'Back',
                  onTap: () {
                    Nav.I.settingsPart = '';
                    Nav.I.changed();
                  },
                ),
                const SizedBox(width: 4),
                Text('Settings', style: ts(c: tk.sec)),
              ],
            ),
          ),
          Expanded(child: part == 'look' ? const LookPage() : const SettingsPage()),
        ],
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([SyncService.I, Updates.I]),
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(10, 16, 10, 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text('Settings', style: ts(size: 24, w: FontWeight.w700)),
                ),
                const PhoneSyncIcon(),
              ],
            ),
          ),
          if (Updates.I.available != null)
            Container(
              margin: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              decoration: BoxDecoration(color: lk.tint(tk.panel, 0.15), borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: lk.acc)),
              child: Row(children: [
                Icon(Icons.system_update_alt, color: lk.acc),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Vesper ${Updates.I.available!.version} is out', style: ts(w: FontWeight.w700)),
                    Text('You have $appVersion', style: ts(c: tk.faint, size: 12)),
                  ]),
                ),
                Btn.primary('Get it', onTap: () => openUrl(Updates.I.available!.page)),
              ]),
            ),
          for (final (id, name, icon) in settingsParts)
            InkWell(
              onTap: () => Nav.I.openSettings(id),
              borderRadius: BorderRadius.circular(lk.rControl),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                child: Row(
                  children: [
                    Icon(icon, color: tk.sec, size: 22),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(name, style: ts(size: 15, w: FontWeight.w500)),
                    ),
                    if (id == 'sync') Text(SyncService.I.status(), style: ts(c: tk.faint, size: 12)),
                    const SizedBox(width: 6),
                    Icon(Icons.chevron_right, color: tk.faint),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text('Trash', style: ts(c: tk.faint, size: 12)),
          ),
          InkWell(
            onTap: () => Nav.I.go(PageId.trash),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.delete_outline, color: tk.sec, size: 22),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text('Trash', style: ts(size: 15, w: FontWeight.w500)),
                  ),
                  Text('${Store.I.trash.length}', style: ts(c: tk.faint, tab: true)),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right, color: tk.faint),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Center(child: Text('Vesper $appVersion', style: ts(c: tk.faint, size: 12))),
        ],
      ),
    );
  }
}

/// A screen opened from another, with a back arrow above it.
class PhoneBack extends StatelessWidget {
  const PhoneBack({super.key, required this.label, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 8, 0),
        child: Row(
          children: [
            IconBtn(Icons.arrow_back, tooltip: 'Back', onTap: () => Nav.I.go(PageId.settings)),
            const SizedBox(width: 4),
            Text(label, style: ts(c: tk.sec)),
          ],
        ),
      ),
      Expanded(child: child),
    ],
  );
}

/// What's running (matching, adding, syncing a big batch…): a bar, the
/// percentage, time gone and time left, above the bottom bar.
class PhoneJobBar extends StatefulWidget {
  const PhoneJobBar({super.key});
  @override
  State<PhoneJobBar> createState() => _PhoneJobBarState();
}

class _PhoneJobBarState extends State<PhoneJobBar> {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Jobs.I,
        builder: (context, _) {
          final j = Jobs.I.current;
          if (j == null) return const SizedBox.shrink();
          final f = j.fraction;
          final left = j.timeLeft;
          return Container(
            color: tk.panel,
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(j.name, style: ts(w: FontWeight.w600, size: 13), overflow: TextOverflow.ellipsis)),
                Text(f == null ? '' : '${(f * 100).floor()}%', style: ts(tab: true, w: FontWeight.w700)),
                IconBtn(Icons.stop_circle_outlined, tooltip: 'Stop', onTap: Jobs.I.stop),
              ]),
              Progress(value: f),
              const SizedBox(height: 4),
              Text(
                '${j.detail.isEmpty ? '' : '${j.detail} · '}${formatDuration(j.elapsed)} gone${left == null ? '' : ' · ${humanLeft(left)}'}',
                style: ts(c: tk.faint, size: 11.5, tab: true),
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          );
        },
      );
}
