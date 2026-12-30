import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_updater.dart';
import '../core/jobs.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../core/version.dart';
import 'app.dart' show navKey;
import 'common.dart';
import 'widgets.dart';

// Updating Vesper from inside the app (app-standards updates/UPDATES.md): ask,
// download with the full progress display, then restart into it (PC) or open
// Android's installer (phone).

/// Quits Vesper properly (set by main.dart), so everything is saved.
VoidCallback? quitVesper;

/// "When I quit": the downloaded update goes in when Vesper closes.
bool installOnQuit = false;

AppUpdater get _u => AppUpdater.I;

/// A newer Vesper that has this device's file. (A release can be out a while
/// before its APK is, when the phone build has to be run again.)
Release? get newVesper => _u.available && _u.latest!.asset != null ? _u.latest : null;

String _jobName(Release r) => 'Downloading Vesper ${r.version}';
bool get _waiting => newVesper != null && !_u.busy && Jobs.I.isQueued(_jobName(newVesper!));

void openReleasePage() =>
    openUrl(_u.latest?.page.isNotEmpty == true ? _u.latest!.page : 'https://github.com/${_u.cfg.repo}/releases/latest');

/// A few seconds after start-up, then twice a day while Vesper runs.
void watchForUpdates() {
  String? told;
  Future<void> look() async {
    if (!Settings.I.checkUpdates || _u.busy || _u.ready) return;
    await _u.check();
    final r = newVesper;
    if (r == null || r.version == told) return;
    told = r.version;
    toastAction('Vesper ${r.version} is out (you have ${_u.cfg.current})', 'Update', startUpdate);
  }

  Timer(const Duration(seconds: 4), look);
  Timer.periodic(const Duration(hours: 12), (_) => look());
}

/// After start-up: says what the last update did, and tidies up after it a
/// minute in, once apply-update.ps1 has surely finished with the old version.
void afterUpdate({required String lastVersion}) {
  if (lastVersion.isNotEmpty && AppUpdater.newer(appVersion, lastVersion)) {
    Timer(const Duration(seconds: 2), () => toast('Updated to Vesper $appVersion'));
  }
  Timer(const Duration(seconds: 60), () async {
    // Tidying empties the folder updates download to, so leave it alone when
    // one is already under way (it's tidied next time instead).
    if (_u.busy || _u.ready) return;
    if (Platform.isAndroid) {
      try {
        final d = Directory(p.join((await getTemporaryDirectory()).path, 'update'));
        if (!_u.busy && !_u.ready && d.existsSync()) d.deleteSync(recursive: true);
      } catch (_) {}
      return;
    }
    final r = _u.finishOnStart();
    if (r != null && !r.ok) Toasts.I.show('The update didn\'t finish: ${r.message}', ToastKind.error);
  });
}

/// The Update button: asks, downloads with progress, then installs.
Future<void> startUpdate() async {
  final ctx = navKey.currentContext;
  final r = newVesper;
  if (ctx == null || r == null) return;
  if (_u.ready) return finishUpdate();
  if (_u.busy || _waiting) return;
  final why = _u.cantUpdate;
  if (why != null) {
    if (await confirm(ctx, 'Update Vesper by hand', why, confirmLabel: 'Open the download page')) openReleasePage();
    return;
  }
  final ok = await showDialog<bool>(context: ctx, barrierColor: Colors.black54, builder: (c) => UpdateAsk(r));
  if (ok != true || _u.busy || _waiting) return;
  final done = Completer<bool>();
  Jobs.I.add(Job(_jobName(r), (job) async {
    final watch = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (job.cancelled) _u.cancel();
      if (_u.phase == UpdatePhase.checking) job.setDetail(_u.step);
    });
    var ok = false;
    try {
      ok = await _u.download(onProgress: (d, t) => job.progress(d, total: t > 0 ? t : null, detail: _amount()));
      if (!ok && !job.cancelled && _u.error != null) throw Exception(_u.error);
      return ok ? 'Vesper ${r.version} downloaded and checked' : null;
    } finally {
      watch.cancel();
      done.complete(ok);
    }
  }));
  if (await done.future) await finishUpdate();
}

String _amount() {
  final s = _u.speed;
  return '${humanSize(_u.received)} of ${_u.total > 0 ? humanSize(_u.total) : '?'}${s > 0 ? ' · ${(s / 1048576).toStringAsFixed(1)} MB/s' : ''}';
}

/// Downloaded: restart now or later (PC), or open Android's installer (phone).
Future<void> finishUpdate() async {
  final ctx = navKey.currentContext;
  if (ctx == null || !_u.ready) return;
  final v = _u.latest!.version;
  if (Platform.isAndroid) {
    if (!await _u.install() && _u.error != null) toast(_u.error!, ToastKind.error);
    return;
  }
  final now = await showDialog<bool>(
    context: ctx,
    barrierColor: Colors.black54,
    builder: (c) {
      final running = Jobs.I.current;
      return AppDialog(
        title: 'Restart to finish?',
        body: Text(
          'Vesper $v is downloaded and checked. Vesper closes for a few seconds while it\'s put in place, then opens again.'
          '${running == null ? '' : '\n\n"${running.name}" is still running and would be stopped. What it has done so far is kept.'}',
          style: ts(c: tk.sec),
        ),
        actions: [
          Btn('When I quit', onTap: () => Navigator.pop(c, false)),
          Btn.primary('Restart now', icon: Icons.restart_alt, onTap: () => Navigator.pop(c, true)),
        ],
        onEnter: () => Navigator.pop(c, true),
      );
    },
  );
  if (now == true) {
    installOnQuit = false;
    // Close only once the install has started. Otherwise say why and stay open.
    if (await _u.install(restart: true)) {
      quitVesper?.call();
    } else {
      await installProblem();
    }
  } else if (now == false) {
    installOnQuit = true;
    toast('Vesper $v goes in when you close Vesper.');
  }
}

/// The install couldn't start: says why, and offers to try again (without
/// downloading it again, unless its files have gone).
Future<void> installProblem() async {
  final ctx = navKey.currentContext;
  if (ctx == null || !ctx.mounted) return;
  final again = await confirm(ctx, 'The update couldn\'t be installed', _u.error ?? 'It didn\'t start. Nothing was changed.', confirmLabel: 'Try again');
  if (again) await (_u.ready ? finishUpdate() : startUpdate());
}

/// "Update to Vesper 1.8.0?": the size, what happens and what's new.
class UpdateAsk extends StatelessWidget {
  const UpdateAsk(this.r, {super.key});
  final Release r;
  @override
  Widget build(BuildContext context) {
    final notes = notesSince(r.notes, _u.cfg.current);
    final size = r.size > 0 ? humanSize(r.size) : 'size not known';
    return AppDialog(
      title: 'Update to Vesper ${r.version}?',
      width: 540,
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          isPhone
              ? 'It downloads from GitHub ($size) and is checked. Then Android\'s installer opens: press Install. Your library and settings stay as they are.'
              : 'It downloads from GitHub ($size) and is checked. Then Vesper closes, the new version goes in place of this one, and Vesper opens again. '
                  'Your library, covers and settings aren\'t touched, and if anything goes wrong the old version is put back.',
          style: ts(c: tk.sec),
        ),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('What\'s new', style: ts(w: FontWeight.w700)),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(child: Text(notes, style: ts(size: 13, c: tk.sec).copyWith(height: 1.45))),
          ),
        ],
      ]),
      actions: [
        Btn('Cancel', onTap: () => Navigator.pop(context, false)),
        Btn.primary(r.size > 0 ? 'Download $size' : 'Download', icon: Icons.download, onTap: () => Navigator.pop(context, true)),
      ],
      onEnter: () => Navigator.pop(context, true),
    );
  }
}

/// The version, how an update is going, and its buttons (Settings → About, and
/// at the top of the phone's settings).
class UpdateBox extends StatelessWidget {
  const UpdateBox({super.key, this.leading});
  final Widget? leading;

  static String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_u, Jobs.I]),
        builder: (context, _) {
          final u = _u;
          final r = newVesper;
          final downloading = u.phase == UpdatePhase.downloading || u.phase == UpdatePhase.checking;
          final waiting = _waiting;
          final at = u.checkedAt;
          final d = r?.published?.toLocal();
          final status = downloading
              ? 'Downloading Vesper ${u.latest?.version ?? ''}'
              : waiting
                  ? 'Vesper ${r!.version} downloads after "${Jobs.I.current?.name}" finishes'
                  : u.checking
                      ? 'Checking for updates…'
                      : u.ready
                          ? 'Vesper ${u.latest!.version} is downloaded and ready to install'
                          : r != null
                              ? 'Vesper ${r.version} is out${d == null ? '' : ' (${_two(d.day)}/${_two(d.month)}/${d.year})'}'
                              : u.checkError != null
                                  ? 'Couldn\'t check for updates: ${u.checkError}'
                                  : at != null
                                      ? 'Up to date · checked at ${_two(at.hour)}:${_two(at.minute)}'
                                      : 'Not checked yet';
          final checking = u.phase == UpdatePhase.checking;
          final f = checking ? null : u.fraction;
          final left = u.timeLeft;
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tk.raised,
              borderRadius: BorderRadius.circular(lk.rPanel),
              border: Border.all(color: r != null ? lk.acc : tk.line),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (leading != null) ...[leading!, const SizedBox(width: 16)],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Vesper ${u.cfg.current}', style: ts(size: 18, w: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(status,
                        style: ts(c: r != null ? lk.acc : (u.checkError != null ? tk.danger : tk.sec), w: r != null ? FontWeight.w600 : null)),
                  ]),
                ),
              ]),
              if (downloading) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Progress(value: f, height: 8)),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 44,
                    child: Text(f == null ? '' : '${(f * 100).floor()}%', textAlign: TextAlign.right, style: ts(tab: true, w: FontWeight.w700)),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(checking ? u.step : _amount(), style: ts(size: 13, c: tk.sec, tab: true)),
                Text(
                  '${formatDuration(u.elapsed)} elapsed · ${checking ? 'almost done' : left == null ? 'working out time left…' : humanLeft(left)}',
                  style: ts(size: 13, c: tk.sec, tab: true),
                ),
              ],
              if (u.error != null && !downloading) ...[
                const SizedBox(height: 10),
                Text(u.error!, style: ts(c: u.phase == UpdatePhase.failed ? tk.danger : tk.warn)),
              ],
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (downloading || waiting)
                  Btn('Stop', icon: Icons.stop_circle_outlined, onTap: () {
                    if (waiting) {
                      Jobs.I.queue.removeWhere((j) => j.name == _jobName(r!));
                      Jobs.I.changed();
                    } else {
                      u.cancel();
                      Jobs.I.current?.cancelled = true;
                    }
                  })
                else if (u.ready)
                  Btn.primary(isPhone ? 'Install ${u.latest!.version}' : 'Restart to update',
                      icon: isPhone ? Icons.install_mobile : Icons.restart_alt, onTap: finishUpdate)
                else if (r != null)
                  Btn.primary('Update to ${r.version}', icon: Icons.system_update_alt, onTap: startUpdate),
                if (!downloading && !waiting)
                  Btn('Check for updates', icon: Icons.refresh, onTap: u.checking ? null : () => u.check()),
                if (r != null || u.error != null) Btn.ghost('Download page', icon: Icons.open_in_new, onTap: openReleasePage),
              ]),
            ]),
          );
        },
      );
}

/// In the PC's status bar when there's a newer Vesper.
class UpdateChip extends StatelessWidget {
  const UpdateChip({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _u,
        builder: (_, _) {
          final r = newVesper;
          if (r == null || _u.busy) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Tooltip(
              message: _u.ready ? 'Restart into Vesper ${r.version}' : 'Download and install Vesper ${r.version}',
              child: GestureDetector(
                onTap: startUpdate,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_u.ready ? Icons.restart_alt : Icons.system_update_alt, size: 15 * sc, color: lk.acc),
                    const SizedBox(width: 6),
                    Text(_u.ready ? 'Restart to update' : 'Update to ${r.version}', style: ts(c: lk.acc, w: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
