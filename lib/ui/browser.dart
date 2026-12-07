import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/log.dart';
import '../core/model.dart';
import '../core/paths.dart';
import 'common.dart';
import 'cover.dart';
import 'widgets.dart';

/// Vesper's own browser: for looking things up by hand (covers, descriptions
/// and other details for titles the sources don't have) and for reading web
/// novels where you left off.

bool get browserWorks => Platform.isWindows || Platform.isAndroid;

WebViewEnvironment? _env;
Future<WebViewEnvironment?> _environment() async {
  if (!Platform.isWindows) return null;
  if (_env != null) return _env;
  try {
    // Sign-ins and cookies are kept in Vesper's data folder (not beside the program, which updates replace).
    _env = await WebViewEnvironment.create(settings: WebViewEnvironmentSettings(userDataFolder: AppPaths.I.browser));
  } catch (e) {
    AppLog.I.warn('The browser couldn\'t start: $e. Is Microsoft Edge WebView2 installed?');
  }
  return _env;
}

/// What was picked in the lookup browser.
class Picked {
  String? cover;
  String? url;
  final Map<String, String> fields = {};
}

/// Searches Google Images (or Google, NovelUpdates, MangaUpdates) for [name];
/// click a picture to use it as the cover, select text to use it as the
/// description or another detail.
Future<Picked?> openLookupBrowser(BuildContext context, String name, {String media = '', bool coverOnly = false}) async {
  if (!browserWorks) {
    openUrl(_searchUrl('images', name, media));
    toast('Vesper\'s browser works on Windows and Android; the search opened in your usual browser.', ToastKind.info);
    return null;
  }
  final env = await _environment();
  if (!context.mounted) return null;
  return showDialog<Picked>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _LookupBrowser(name: name, media: media, env: env, coverOnly: coverOnly),
  );
}

String _searchUrl(String where, String name, String media) {
  final q = Uri.encodeQueryComponent(name);
  final kind = media.isEmpty ? '' : ' ${mediaOf(media).name.toLowerCase()}';
  return switch (where) {
    'images' => 'https://www.google.com/search?tbm=isch&q=${Uri.encodeQueryComponent('$name$kind cover')}',
    'google' => 'https://www.google.com/search?q=${Uri.encodeQueryComponent('$name$kind')}',
    'novelupdates' => 'https://www.novelupdates.com/?s=$q&post_type=seriesplans',
    'mangaupdates' => 'https://www.mangaupdates.com/search.html?search=$q',
    _ => where,
  };
}

/// Clicking a picture (while picking) posts its address; the page keeps working otherwise.
const _pickScript = r'''
(function () {
  if (window.__vesperReady) return;
  window.__vesperReady = true;
  window.__vesperPicking = window.__vesperPicking || false;
  function best(img) {
    var s = img.currentSrc || img.src || '';
    if (img.srcset) {
      var parts = img.srcset.split(',').map(function (x) { return x.trim().split(' ')[0]; });
      if (parts.length) s = parts[parts.length - 1];
    }
    return s;
  }
  document.addEventListener('click', function (e) {
    if (!window.__vesperPicking) return;
    var el = e.target;
    var img = el && el.tagName === 'IMG' ? el : (el && el.querySelector ? el.querySelector('img') : null);
    if (!img) return;
    e.preventDefault();
    e.stopPropagation();
    var src = best(img);
    window.__vesperPick = src;
    try { window.flutter_inappwebview.callHandler('vesperPick', src); } catch (_) {}
  }, true);
})();
''';

class _LookupBrowser extends StatefulWidget {
  const _LookupBrowser({required this.name, required this.media, required this.env, required this.coverOnly});
  final String name;
  final String media;
  final WebViewEnvironment? env;
  final bool coverOnly;
  @override
  State<_LookupBrowser> createState() => _LookupBrowserState();
}

class _LookupBrowserState extends State<_LookupBrowser> {
  InAppWebViewController? web;
  final picked = Picked();
  bool picking = true;
  String where = 'images';
  String url = '';
  int progress = 0;
  Timer? _poll;
  late final fields = <String, TextEditingController>{
    'description': TextEditingController(),
    'creators': TextEditingController(),
    'total': TextEditingController(),
    'release': TextEditingController(),
    'genres': TextEditingController(),
    'altNames': TextEditingController(),
  };
  static const labels = {
    'description': 'Description',
    'creators': 'Author',
    'total': 'Chapters',
    'release': 'Released',
    'genres': 'Genres',
    'altNames': 'Other titles',
  };

  @override
  void initState() {
    super.initState();
    if (widget.media == 'webnovel' || widget.media == 'lightnovel') where = 'images';
    // A fallback for pages where the message from the page doesn't arrive.
    _poll = Timer.periodic(const Duration(milliseconds: 600), (_) async {
      final w = web;
      if (w == null || !picking) return;
      try {
        final v = await w.evaluateJavascript(source: 'var x = window.__vesperPick || ""; window.__vesperPick = ""; x');
        if (v is String && v.isNotEmpty) _gotCover(v);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _gotCover(String src) {
    if (src.startsWith('data:')) {
      toast('That picture is only a small preview. Click it so it opens larger, then click the large one.', ToastKind.info);
      return;
    }
    setState(() => picked.cover = src);
  }

  Future<void> _setPicking(bool on) async {
    setState(() => picking = on);
    await web?.evaluateJavascript(source: 'window.__vesperPicking = ${on ? 'true' : 'false'};');
  }

  Future<void> _useSelection(String field) async {
    final sel = await web?.evaluateJavascript(source: 'window.getSelection ? window.getSelection().toString() : ""');
    final text = (sel is String ? sel : '').trim();
    if (text.isEmpty) return toast('Select some text on the page first.', ToastKind.info);
    setState(() {
      final c = fields[field]!;
      c.text = field == 'total' ? (RegExp(r'\d+').allMatches(text).map((m) => m.group(0)!).lastOrNull ?? text) : text;
    });
  }

  void _go(String w) {
    setState(() => where = w);
    web?.loadUrl(urlRequest: URLRequest(url: WebUri(_searchUrl(w, widget.name, widget.media))));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Dialog(
      backgroundColor: tk.panel,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
      child: SizedBox(
        width: size.width - 32,
        height: size.height - 32,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Row(children: [
              Text('Look up "${widget.name}"', style: ts(size: 15, w: FontWeight.w700)),
              const SizedBox(width: 12),
              Seg<String>(
                value: where,
                items: const [('images', 'Google Images'), ('google', 'Google'), ('novelupdates', 'NovelUpdates'), ('mangaupdates', 'MangaUpdates')],
                onChanged: _go,
              ),
              const SizedBox(width: 8),
              IconBtn(Icons.arrow_back, tooltip: 'Back', onTap: () => web?.goBack()),
              IconBtn(Icons.refresh, tooltip: 'Reload', onTap: () => web?.reload()),
              const Spacer(),
              IconBtn(Icons.close, tooltip: 'Close', onTap: () => Navigator.pop(context)),
            ]),
          ),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Column(children: [
                  if (progress < 100) Progress(value: progress / 100, height: 2),
                  Expanded(
                    child: InAppWebView(
                      webViewEnvironment: widget.env,
                      initialUrlRequest: URLRequest(url: WebUri(_searchUrl(where, widget.name, widget.media))),
                      initialSettings: InAppWebViewSettings(javaScriptEnabled: true, isInspectable: false),
                      onWebViewCreated: (c) {
                        web = c;
                        c.addJavaScriptHandler(handlerName: 'vesperPick', callback: (args) {
                          if (args.isNotEmpty && args.first is String) _gotCover(args.first as String);
                          return null;
                        });
                      },
                      onLoadStop: (c, u) async {
                        await c.evaluateJavascript(source: _pickScript);
                        await c.evaluateJavascript(source: 'window.__vesperPicking = ${picking ? 'true' : 'false'};');
                        if (mounted) setState(() => url = u?.toString() ?? '');
                      },
                      onProgressChanged: (_, p) {
                        if (mounted) setState(() => progress = p);
                      },
                    ),
                  ),
                ]),
              ),
              Container(
                width: 320,
                decoration: BoxDecoration(border: Border(left: BorderSide(color: tk.line))),
                padding: const EdgeInsets.all(12),
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('Click a picture to use it as the cover', style: ts(w: FontWeight.w700))),
                      Switch(value: picking, onChanged: _setPicking),
                    ]),
                    Text(
                      picking
                          ? 'On Google Images, click a result so it opens larger, then click the large picture. Turn this off to click links normally.'
                          : 'Picking is off: clicks follow links as usual.',
                      style: ts(c: tk.faint, size: 12),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: SizedBox(
                        width: 160,
                        height: 240,
                        child: picked.cover == null
                            ? Container(
                                decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line)),
                                alignment: Alignment.center,
                                child: Text('No cover picked yet', style: ts(c: tk.faint, size: 12)),
                              )
                            : CoverImage(picked.cover!, media: widget.media),
                      ),
                    ),
                    if (!widget.coverOnly) ...[
                      const SizedBox(height: 14),
                      Text('Details', style: ts(w: FontWeight.w700)),
                      Text('Select text on the page, then press the button beside a box to put it there. You can type in the boxes too.', style: ts(c: tk.faint, size: 12)),
                      const SizedBox(height: 6),
                      for (final e in fields.entries) ...[
                        Row(children: [
                          Expanded(child: Text(labels[e.key]!, style: ts(c: tk.sec, size: 12))),
                          Btn.ghost('Use selected text', dense: true, onTap: () => _useSelection(e.key)),
                        ]),
                        if (e.key == 'description')
                          TextField(
                            controller: e.value,
                            maxLines: 6,
                            minLines: 3,
                            style: ts(size: 12.5),
                            decoration: fieldDeco(),
                          )
                        else
                          Field(controller: e.value),
                        const SizedBox(height: 6),
                      ],
                      Row(children: [
                        Expanded(child: Text('Keep this page as its info page', style: ts(c: tk.sec, size: 12))),
                        Btn.ghost('Use page', dense: true, onTap: () => setState(() => picked.url = url)),
                      ]),
                      if (picked.url != null) Text(picked.url!, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(c: tk.faint, size: 11.5)),
                    ],
                    const SizedBox(height: 12),
                    Btn.primary(widget.coverOnly ? 'Use this cover' : 'Use these', icon: Icons.check, big: true, onTap: () {
                      for (final e in fields.entries) {
                        if (e.value.text.trim().isNotEmpty) picked.fields[e.key] = e.value.text.trim();
                      }
                      Navigator.pop(context, picked);
                    }),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// From the title panel: look a title up and save what's picked straight onto it.
Future<void> lookupInBrowser(BuildContext context, Title t) async {
  final got = await openLookupBrowser(context, t.name, media: t.media);
  if (got == null) return;
  final changes = <String, Object?>{};
  if (got.cover != null) changes['customCover'] = got.cover;
  List<String> split(String s, String by) => [for (final x in s.split(by)) if (x.trim().isNotEmpty) x.trim()];
  for (final e in got.fields.entries) {
    switch (e.key) {
      case 'description':
        changes['description'] = e.value;
      case 'creators':
        changes['creators'] = split(e.value, ',');
      case 'genres':
        changes['genres'] = split(e.value, ',');
      case 'altNames':
        changes['altNames'] = split(e.value, ';');
      case 'total':
        final n = int.tryParse(RegExp(r'\d+').allMatches(e.value).map((m) => m.group(0)).lastOrNull ?? '');
        if (n != null) changes['total'] = n;
      case 'release':
        final y = RegExp(r'(19|20)\d\d').firstMatch(e.value)?.group(0);
        if (y != null) changes['release'] = y;
    }
  }
  if (got.url != null) changes['sourceUrl'] = got.url;
  if (changes.isEmpty) return;
  st.update(t, {...changes, 'edited': {...t.strs('edited'), ...changes.keys}.toList()}, kind: 'edit');
  toast('Saved what you picked to "${t.name}"');
}

// ---------------------------------------------------------------- reading

/// Opens the title's reading link where you left off.
Future<void> readInBrowser(BuildContext context, Title t) async {
  final start = t.readPlace ?? t.readUrl;
  if (start == null) return;
  if (!browserWorks) {
    openUrl(start);
    return;
  }
  final env = await _environment();
  if (!context.mounted) return;
  await showDialog<void>(context: context, barrierColor: Colors.black87, barrierDismissible: false, builder: (_) => _Reader(t: t, start: start, env: env));
}

/// "Chapter 152", "/chapter-152", "ch152" → 152.
int? chapterIn(String text) {
  final m = RegExp(r'(?:chapter|chap|ch|episode|ep)[\s._\-/]*(\d{1,5})', caseSensitive: false).firstMatch(text);
  return m == null ? null : int.tryParse(m.group(1)!);
}

class _Reader extends StatefulWidget {
  const _Reader({required this.t, required this.start, required this.env});
  final Title t;
  final String start;
  final WebViewEnvironment? env;
  @override
  State<_Reader> createState() => _ReaderState();
}

class _ReaderState extends State<_Reader> {
  InAppWebViewController? web;
  String url = '';
  String pageTitle = '';
  int progress = 0;
  late String saved = widget.start;

  Future<void> _save({bool quiet = false}) async {
    final t = st.title(widget.t.id);
    if (t == null || url.isEmpty) return;
    final ch = chapterIn(pageTitle) ?? chapterIn(url);
    st.update(t, {'readPlace': url}, kind: 'reading', extra: {'page': pageTitle});
    setState(() => saved = url);
    if (ch != null && ch != t.progress && !quiet) {
      toastAction('Place saved. This looks like chapter $ch.', 'Set progress to $ch', () => st.setProgress(st.title(t.id)!, ch));
    } else if (!quiet) {
      toast('Place saved');
    }
  }

  Future<void> _close() async {
    if (url.isNotEmpty && url != saved) {
      final r = await showDialog<String>(
        context: context,
        builder: (dc) => AppDialog(
          title: 'Save where you are?',
          body: Text('Next time, Read opens this page:\n${pageTitle.isEmpty ? url : pageTitle}', style: ts(c: tk.sec)),
          actions: [
            Btn('Don\'t save', onTap: () => Navigator.pop(dc, 'no')),
            Btn.primary('Save my place', onTap: () => Navigator.pop(dc, 'yes')),
          ],
          onEnter: () => Navigator.pop(dc, 'yes'),
        ),
      );
      if (r == null) return;
      if (r == 'yes') await _save();
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _close();
      },
      child: Dialog.fullscreen(
        backgroundColor: tk.ground,
        child: Column(children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: tk.panel, border: Border(bottom: BorderSide(color: tk.line))),
            child: Row(children: [
              IconBtn(Icons.arrow_back, tooltip: 'Back', onTap: () => web?.goBack()),
              IconBtn(Icons.arrow_forward, tooltip: 'Forward', onTap: () => web?.goForward()),
              IconBtn(Icons.refresh, tooltip: 'Reload', onTap: () => web?.reload()),
              const SizedBox(width: 8),
              SizedBox(width: 30, height: 40, child: CoverImage(widget.t.coverUrl, media: widget.t.media, small: true)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.t.name, style: ts(w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(pageTitle.isEmpty ? url : pageTitle, style: ts(c: tk.faint, size: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              if (url == saved) Padding(padding: const EdgeInsets.only(right: 8), child: Text('This is your saved place', style: ts(c: tk.ok, size: 12))),
              Btn.primary('Save my place', icon: Icons.bookmark_added_outlined, onTap: url.isEmpty ? null : () => _save()),
              const SizedBox(width: 6),
              Btn('Close', icon: Icons.close, onTap: _close),
            ]),
          ),
          if (progress < 100) Progress(value: progress / 100, height: 2),
          Expanded(
            child: InAppWebView(
              webViewEnvironment: widget.env,
              initialUrlRequest: URLRequest(url: WebUri(widget.start)),
              initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
              onWebViewCreated: (c) => web = c,
              onUpdateVisitedHistory: (c, u, _) {
                if (mounted) setState(() => url = u?.toString() ?? url);
              },
              onTitleChanged: (c, title) {
                if (mounted) setState(() => pageTitle = title ?? '');
              },
              onProgressChanged: (_, p) {
                if (mounted) setState(() => progress = p);
              },
            ),
          ),
        ]),
      ),
    );
  }
}

String jsString(String s) => jsonEncode(s);
