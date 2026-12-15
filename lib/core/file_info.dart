import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

/// What could be read from a file dropped on (or opened in) the Add dialog:
/// a title's details, and maybe its cover. Nothing is added until you've
/// checked it.
class FileInfo {
  FileInfo(this.path);
  final String path;

  /// The same fields a title has (name, media, creators, description, …).
  final Map<String, Object?> fields = {};

  /// A cover found inside the file (EPUB, PDF, CBZ, DOCX), with its extension.
  Uint8List? coverBytes;
  String coverExt = '.jpg';

  /// The file itself is the cover (an image).
  String? coverFile;

  /// What kind of file it was, for the message ("EPUB", "PDF", "Image"…).
  String kind = 'File';

  /// What was read, in words ("title", "author", "cover"…), in order.
  final List<String> found = [];

  /// Only a name came out of it (from the file name): worth looking the rest up.
  bool get onlyName => found.every((f) => f == 'title' || f == 'year' || f == 'cover');

  String get fileName => p.basename(path);

  bool get hasCover => coverBytes != null || coverFile != null;

  void set(String key, Object? value, String what) {
    if (value == null) return;
    if (value is String && value.trim().isEmpty) return;
    if (value is List && value.isEmpty) return;
    if (fields[key] != null) return; // the first (best) source wins
    fields[key] = value is String ? value.trim() : value;
    if (!found.contains(what)) found.add(what);
  }
}

/// The files that can be read, by extension.
const titleFileTypes = [
  'epub', 'pdf', 'cbz', 'zip', //
  'txt', 'md', 'markdown', 'docx', 'odt', 'rtf', 'html', 'htm', 'json', 'url', 'webloc', 'nfo',
  'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp',
  'mkv', 'mp4', 'avi', 'mov', 'webm', 'm4v',
];

const _images = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};
const _videos = {'.mkv', '.mp4', '.avi', '.mov', '.webm', '.m4v', '.wmv'};

/// Reads [path]. [pdfCover] draws a PDF's first page (it needs the app, so
/// it's passed in); without it a PDF gives only its details.
Future<FileInfo> readTitleFile(String path, {Future<Uint8List?> Function(String path)? pdfCover}) async {
  final info = FileInfo(path);
  final ext = p.extension(path).toLowerCase();
  try {
    switch (ext) {
      case '.epub':
        info.kind = 'EPUB';
        _epub(info, await File(path).readAsBytes());
      case '.pdf':
        info.kind = 'PDF';
        _pdfMeta(info, await File(path).readAsBytes());
        if (pdfCover != null) {
          try {
            final png = await pdfCover(path);
            if (png != null) {
              info.coverBytes = png;
              info.coverExt = '.png';
              info.found.add('cover');
            }
          } catch (_) {}
        }
        info.fields['media'] ??= 'book';
      case '.cbz' || '.zip':
        info.kind = ext == '.cbz' ? 'Comic archive' : 'ZIP';
        _cbz(info, await File(path).readAsBytes());
      case '.docx':
        info.kind = 'Word document';
        _docx(info, await File(path).readAsBytes());
      case '.odt':
        info.kind = 'Document';
        _odt(info, await File(path).readAsBytes());
      case '.html' || '.htm':
        info.kind = 'Web page';
        _html(info, await _readText(path));
      case '.json':
        info.kind = 'JSON';
        _json(info, await _readText(path));
      case '.url' || '.webloc':
        info.kind = 'Link';
        final t = await _readText(path);
        final m = RegExp(r'(https?://[^\s<"]+)').firstMatch(t);
        if (m != null) info.set(_isInfoSite(m.group(1)!) ? 'sourceUrl' : 'readUrl', m.group(1), 'link');
      case '.rtf':
        info.kind = 'Document';
        parseTitleText(info, _rtfToText(await _readText(path)));
      case '.nfo':
        info.kind = 'NFO';
        final t = await _readText(path);
        if (t.trimLeft().startsWith('<')) {
          _nfoXml(info, t);
        } else {
          parseTitleText(info, t);
        }
      case '.txt' || '.md' || '.markdown':
        info.kind = ext == '.txt' ? 'Text file' : 'Markdown file';
        parseTitleText(info, await _readText(path));
      default:
        if (_images.contains(ext)) {
          info.kind = 'Image';
          info.coverFile = path;
          info.found.add('cover');
        } else if (_videos.contains(ext)) {
          info.kind = 'Video';
        }
    }
  } catch (_) {
    // A damaged or odd file: whatever the name gives is still useful.
  }
  // Last: the file name, for anything still missing.
  _fromFileName(info, ext);
  return info;
}

Future<String> _readText(String path) async {
  final bytes = await File(path).readAsBytes();
  try {
    return utf8.decode(bytes);
  } catch (_) {
    return latin1.decode(bytes);
  }
}

// ---------------------------------------------------------------- file names

/// Tidies a file name into a title, taking the year and an author out if
/// they're plainly there ("Dune (1965) - Frank Herbert", "Frieren_[1080p]").
void _fromFileName(FileInfo info, String ext) {
  var n = p.basenameWithoutExtension(info.path);
  if (!n.contains(' ') && RegExp(r'[._]').hasMatch(n)) n = n.replaceAll(RegExp(r'[._]+'), ' ');
  n = n.replaceAll('_', ' ');
  // Release-group and quality tags.
  n = n.replaceAll(RegExp(r'\[[^\]]*\]|\{[^}]*\}'), ' ');
  n = n.replaceAll(RegExp(r'\((?:z-lib(?:\.org)?|z-library|libgen|epub|pdf|retail|scan|digital|webrip|web-dl|bluray|\d{3,4}p)\)', caseSensitive: false), ' ');
  n = n.replaceAll(RegExp(r'\b(?:1080p|720p|2160p|480p|4k|x26[45]|h\.?26[45]|hevc|webrip|web-dl|bluray|bdrip|aac|flac|10bit)\b', caseSensitive: false), ' ');
  // TV: "Show S01E02" -> "Show".
  final ep = RegExp(r'\bS(\d{1,2})E\d{1,3}\b', caseSensitive: false).firstMatch(n);
  if (ep != null) n = n.substring(0, ep.start);
  final year = RegExp(r'\((\d{4})\)|\b((?:19|20)\d{2})\s*$').firstMatch(n.trim());
  if (year != null) {
    final y = year.group(1) ?? year.group(2)!;
    final yi = int.parse(y);
    if (yi >= 1800 && yi <= DateTime.now().year + 5) {
      info.set('release', y, 'year');
      n = n.trim().replaceFirst(year.group(0)!, ' ');
    }
  }
  n = n.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(RegExp(r'^[-–—\s]+|[-–—\s]+$'), '');

  String? author;
  final by = RegExp(r'^(.+?)\s+by\s+(.+)$', caseSensitive: false).firstMatch(n);
  if (by != null && _looksLikeName(by.group(2)!)) {
    n = by.group(1)!;
    author = by.group(2)!;
  } else {
    final parts = n.split(RegExp(r'\s+[-–—]\s+'));
    if (parts.length == 2) {
      // Calibre names files "Title - Author"; some use "Author - Title".
      if (_looksLikeName(parts[1]) && !_looksLikeName(parts[0])) {
        n = parts[0];
        author = parts[1];
      } else if (_looksLikeName(parts[0]) && !_looksLikeName(parts[1])) {
        n = parts[1];
        author = parts[0];
      }
    }
  }
  if (n.isNotEmpty) info.set('name', n, 'title');
  if (author != null && const {'.epub', '.pdf', '.docx', '.txt', '.md', '.odt', '.rtf'}.contains(ext)) {
    info.set('creators', [_flipName(author)], 'author');
  }
}

/// "Frank Herbert", "Herbert, Frank", "J. R. R. Tolkien": 2–4 capitalised words.
bool _looksLikeName(String s) {
  final t = s.trim();
  if (RegExp(r'\d').hasMatch(t)) return false;
  final words = t.replaceAll(',', ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.length < 2 || words.length > 4) return false;
  const small = {'the', 'of', 'a', 'an', 'and', 'in', 'to', 'vol', 'volume', 'book', 'part', 'chapter'};
  return words.every((w) => !small.contains(w.toLowerCase().replaceAll('.', '')) && RegExp(r"^[A-Z][\w'.-]*$").hasMatch(w));
}

String _flipName(String s) {
  final m = RegExp(r'^([^,]+),\s*([^,]+)$').firstMatch(s.trim());
  return m == null ? s.trim() : '${m.group(2)} ${m.group(1)}';
}

// ---------------------------------------------------------------- EPUB

void _epub(FileInfo info, Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  ArchiveFile? find(String name) {
    final want = name.toLowerCase();
    for (final f in zip.files) {
      if (f.name.toLowerCase() == want) return f;
    }
    return null;
  }

  final container = find('META-INF/container.xml');
  String? opfPath;
  if (container != null) {
    final x = XmlDocument.parse(utf8.decode(container.content));
    opfPath = x.descendants.whereType<XmlElement>().where((e) => e.localName == 'rootfile').firstOrNull?.getAttribute('full-path');
  }
  opfPath ??= zip.files.where((f) => f.name.toLowerCase().endsWith('.opf')).firstOrNull?.name;
  if (opfPath == null) return;
  final opfFile = find(opfPath);
  if (opfFile == null) return;
  final opf = XmlDocument.parse(utf8.decode(opfFile.content, allowMalformed: true));
  final els = opf.descendants.whereType<XmlElement>().toList();
  List<String> all(String local) => [for (final e in els) if (e.localName == local && e.innerText.trim().isNotEmpty) e.innerText.trim()];
  String? meta(String name) {
    for (final e in els) {
      if (e.localName != 'meta') continue;
      if (e.getAttribute('name') == name) return e.getAttribute('content');
      if (e.getAttribute('property') == name && e.innerText.trim().isNotEmpty) return e.innerText.trim();
    }
    return null;
  }

  final titles = all('title');
  if (titles.isNotEmpty) info.set('name', titles.first, 'title');
  if (titles.length > 1) info.set('altNames', titles.skip(1).toList(), 'other titles');
  // Calibre's series: "Series" with an index becomes the title's other name.
  final series = meta('calibre:series') ?? meta('belongs-to-collection');
  if (series != null && titles.isNotEmpty && series != titles.first) {
    final alts = [...?info.fields['altNames'] as List?, series];
    info.fields['altNames'] = alts;
  }
  info.set('creators', all('creator').map(_flipName).toSet().toList(), 'author');
  final desc = all('description');
  if (desc.isNotEmpty) info.set('description', htmlToText(desc.first), 'description');
  info.set('genres', _splitTags(all('subject')), 'genres');
  final date = all('date');
  if (date.isNotEmpty) info.set('release', normalDate(date.first), 'release date');
  info.set('studios', all('publisher'), 'publisher');
  final lang = all('language');
  if (lang.isNotEmpty) info.fields['language'] ??= lang.first.split('-').first.toLowerCase();
  final rating = meta('calibre:rating');
  if (rating != null && double.tryParse(rating) != null) info.set('score', (double.parse(rating) * 10).round().clamp(0, 100), 'rating');

  // The cover: EPUB 3 marks it; EPUB 2 points at it from a meta; else guess.
  final manifest = {for (final e in els) if (e.localName == 'item' && e.getAttribute('id') != null) e.getAttribute('id')!: e};
  XmlElement? coverItem = manifest.values.where((e) => (e.getAttribute('properties') ?? '').split(' ').contains('cover-image')).firstOrNull;
  final coverId = meta('cover');
  if (coverItem == null && coverId != null) coverItem = manifest[coverId];
  coverItem ??= manifest.values
      .where((e) => (e.getAttribute('media-type') ?? '').startsWith('image/') && '${e.getAttribute('id')} ${e.getAttribute('href')}'.toLowerCase().contains('cover'))
      .firstOrNull;
  final base = p.posix.dirname(opfPath);
  if (coverItem != null) {
    final href = Uri.decodeFull(coverItem.getAttribute('href') ?? '');
    final full = p.posix.normalize(base == '.' ? href : p.posix.join(base, href));
    final f = find(full);
    if (f != null && (coverItem.getAttribute('media-type') ?? 'image/').startsWith('image/')) {
      info.coverBytes = Uint8List.fromList(f.content);
      info.coverExt = p.extension(full).toLowerCase().isEmpty ? '.jpg' : p.extension(full).toLowerCase();
      info.found.add('cover');
    }
  }
  // Light novels are usually marked as such in their subjects.
  final genres = (info.fields['genres'] as List?)?.join(' ').toLowerCase() ?? '';
  info.fields['media'] ??= genres.contains('light novel') ? 'lightnovel' : (genres.contains('web novel') ? 'webnovel' : 'book');
}

List<String> _splitTags(List<String> subjects) {
  final out = <String>{};
  for (final s in subjects) {
    for (final t in s.split(RegExp(r'\s*[,;/]\s*|\s+--\s+'))) {
      final c = t.trim();
      if (c.isNotEmpty && c.length < 40) out.add(c);
    }
  }
  return out.take(12).toList();
}

// ---------------------------------------------------------------- PDF

/// The title, author, subject and keywords from a PDF's Info dictionary or its
/// XMP metadata (both plain text in most PDFs).
void _pdfMeta(FileInfo info, Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  String? xmp(String tag) {
    final m = RegExp('<$tag[^>]*>([\\s\\S]*?)</$tag>').firstMatch(text);
    if (m == null) return null;
    final inner = m.group(1)!;
    final li = RegExp(r'<rdf:li[^>]*>([\s\S]*?)</rdf:li>').allMatches(inner).map((x) => _xmlUnescape(x.group(1)!.trim())).where((s) => s.isNotEmpty).toList();
    return li.isNotEmpty ? li.join('; ') : _xmlUnescape(inner.trim());
  }

  String? info0(String key) {
    // /Title (Some text)  or  /Title <FEFF...>
    final m = RegExp('/$key\\s*(\\((?:\\\\.|[^\\\\)])*\\)|<[0-9A-Fa-f\\s]*>)').allMatches(text).lastOrNull;
    if (m == null) return null;
    final raw = m.group(1)!;
    return raw.startsWith('(') ? _pdfString(raw.substring(1, raw.length - 1)) : _pdfHex(raw.substring(1, raw.length - 1));
  }

  final title = xmp('dc:title') ?? info0('Title');
  if (title != null && !_junkPdfTitle(title)) info.set('name', title, 'title');
  final author = xmp('dc:creator') ?? info0('Author');
  if (author != null && author.trim().isNotEmpty && !RegExp(r'^(user|admin|owner|unknown)$', caseSensitive: false).hasMatch(author.trim())) {
    info.set('creators', author.split(RegExp(r'\s*(?:;|&| and )\s*')).map(_flipName).where((s) => s.isNotEmpty).toList(), 'author');
  }
  final subject = xmp('dc:description') ?? info0('Subject');
  if (subject != null && subject.length > 20) info.set('description', subject, 'description');
  final kw = info0('Keywords');
  if (kw != null) info.set('genres', _splitTags([kw]), 'genres');
  // Pages: count the page objects (good enough for an estimate you can fix).
  final pages = RegExp(r'/Type\s*/Page(?![s\w])').allMatches(text).length;
  if (pages > 0) info.set('total', pages, 'pages');
}

bool _junkPdfTitle(String t) {
  final s = t.trim();
  return s.isEmpty || RegExp(r'^(untitled|microsoft word|document\d*|\S+\.(docx?|pdf|indd|qxd))', caseSensitive: false).hasMatch(s);
}

String _pdfString(String s) {
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == '\\' && i + 1 < s.length) {
      final n = s[++i];
      b.write(switch (n) { 'n' => '\n', 'r' => '', 't' => ' ', '(' => '(', ')' => ')', '\\' => '\\', _ => n });
    } else {
      b.write(c);
    }
  }
  final out = b.toString();
  // UTF-16 with a byte-order mark.
  if (out.length >= 2 && out.codeUnitAt(0) == 0xFE && out.codeUnitAt(1) == 0xFF) {
    final units = <int>[];
    for (var i = 2; i + 1 < out.length; i += 2) {
      units.add((out.codeUnitAt(i) << 8) | out.codeUnitAt(i + 1));
    }
    return String.fromCharCodes(units);
  }
  return out;
}

String _pdfHex(String h) {
  final hex = h.replaceAll(RegExp(r'\s'), '');
  final bytes = [for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return String.fromCharCodes([for (var i = 2; i + 1 < bytes.length; i += 2) (bytes[i] << 8) | bytes[i + 1]]);
  }
  return latin1.decode(bytes);
}

// ---------------------------------------------------------------- comic archives

void _cbz(FileInfo info, Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final pages = zip.files.where((f) => f.isFile && _images.contains(p.extension(f.name).toLowerCase()) && !f.name.startsWith('__MACOSX')).toList()
    ..sort((a, b) => _natural(a.name, b.name));
  final ci = zip.files.where((f) => p.basename(f.name).toLowerCase() == 'comicinfo.xml').firstOrNull;
  if (ci != null) {
    final x = XmlDocument.parse(utf8.decode(ci.content, allowMalformed: true));
    String? g(String n) {
      final e = x.descendants.whereType<XmlElement>().where((e) => e.localName == n).firstOrNull;
      final t = e?.innerText.trim();
      return t == null || t.isEmpty ? null : t;
    }

    info.set('name', g('Series') ?? g('Title'), 'title');
    if (g('Series') != null && g('Title') != null && g('Title') != g('Series')) info.set('altNames', [g('Title')!], 'other titles');
    info.set('creators', [for (final k in ['Writer', 'Penciller']) ...?g(k)?.split(RegExp(r'\s*,\s*'))].toSet().toList(), 'author');
    info.set('description', g('Summary'), 'description');
    info.set('genres', _splitTags([?g('Genre'), ?g('Tags')]), 'genres');
    info.set('studios', [?g('Publisher')], 'publisher');
    final y = g('Year');
    if (y != null) info.set('release', [y, if (g('Month') != null) g('Month')!.padLeft(2, '0')].join('-'), 'release date');
    final count = int.tryParse(g('Count') ?? '');
    if (count != null && count > 0) info.set('total', count, 'issues');
    if ((g('Manga') ?? '').toLowerCase().startsWith('yes')) info.fields['media'] ??= 'manga';
    info.fields['language'] ??= g('LanguageISO');
  }
  info.fields['media'] ??= 'comic';
  if (pages.isNotEmpty) {
    info.coverBytes = Uint8List.fromList(pages.first.content);
    info.coverExt = p.extension(pages.first.name).toLowerCase();
    info.found.add('cover');
  }
}

int _natural(String a, String b) {
  final ra = RegExp(r'(\d+)|(\D+)');
  final xa = ra.allMatches(a.toLowerCase()).toList();
  final xb = ra.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < xa.length && i < xb.length; i++) {
    final na = int.tryParse(xa[i].group(0)!), nb = int.tryParse(xb[i].group(0)!);
    final c = (na != null && nb != null) ? na.compareTo(nb) : xa[i].group(0)!.compareTo(xb[i].group(0)!);
    if (c != 0) return c;
  }
  return xa.length.compareTo(xb.length);
}

// ---------------------------------------------------------------- documents

void _docx(FileInfo info, Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  ArchiveFile? find(String n) => zip.files.where((f) => f.name == n).firstOrNull;
  final doc = find('word/document.xml');
  if (doc != null) {
    final x = XmlDocument.parse(utf8.decode(doc.content, allowMalformed: true));
    final lines = <String>[];
    final body = x.descendants.whereType<XmlElement>().where((e) => e.localName == 'body').firstOrNull;
    if (body != null) {
      for (final e in body.children.whereType<XmlElement>()) {
        if (e.localName == 'p') {
          lines.add(_wordText(e));
        } else if (e.localName == 'tbl') {
          // A two-column table reads as "Label: value".
          for (final row in e.descendants.whereType<XmlElement>().where((r) => r.localName == 'tr')) {
            final cells = row.children.whereType<XmlElement>().where((c) => c.localName == 'tc').map(_wordText).toList();
            lines.add(cells.length == 2 ? '${cells[0]}: ${cells[1]}' : cells.join(' '));
          }
          lines.add('');
        }
      }
    }
    // A heading style on the first line makes it the title.
    parseTitleText(info, lines.join('\n'));
  }
  final core = find('docProps/core.xml');
  if (core != null) _coreProps(info, utf8.decode(core.content, allowMalformed: true));
  final img = zip.files.where((f) => f.name.startsWith('word/media/') && _images.contains(p.extension(f.name).toLowerCase())).toList()
    ..sort((a, b) => _natural(a.name, b.name));
  if (img.isNotEmpty) {
    info.coverBytes = Uint8List.fromList(img.first.content);
    info.coverExt = p.extension(img.first.name).toLowerCase();
    info.found.add('cover');
  }
}

String _wordText(XmlElement e) {
  final b = StringBuffer();
  for (final n in e.descendants.whereType<XmlElement>()) {
    if (n.localName == 't') b.write(n.innerText);
    if (n.localName == 'tab') b.write(' ');
    if (n.localName == 'br') b.write('\n');
  }
  return b.toString();
}

void _odt(FileInfo info, Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final content = zip.files.where((f) => f.name == 'content.xml').firstOrNull;
  if (content != null) {
    final x = XmlDocument.parse(utf8.decode(content.content, allowMalformed: true));
    final lines = [for (final e in x.descendants.whereType<XmlElement>()) if (e.localName == 'p' || e.localName == 'h') e.innerText];
    parseTitleText(info, lines.join('\n'));
  }
  final meta = zip.files.where((f) => f.name == 'meta.xml').firstOrNull;
  if (meta != null) _coreProps(info, utf8.decode(meta.content, allowMalformed: true));
  final pics = zip.files.where((f) => f.name.startsWith('Pictures/') && _images.contains(p.extension(f.name).toLowerCase())).toList();
  if (pics.isNotEmpty) {
    info.coverBytes = Uint8List.fromList(pics.first.content);
    info.coverExt = p.extension(pics.first.name).toLowerCase();
    info.found.add('cover');
  }
}

void _coreProps(FileInfo info, String xml) {
  final x = XmlDocument.parse(xml);
  String? g(String n) {
    final e = x.descendants.whereType<XmlElement>().where((e) => e.localName == n).firstOrNull;
    final t = e?.innerText.trim();
    return t == null || t.isEmpty ? null : t;
  }

  final t = g('title');
  if (t != null && !_junkPdfTitle(t)) info.set('name', t, 'title');
  final c = g('creator') ?? g('initial-creator');
  // A document's "author" is usually whoever wrote the notes, so it's only
  // used when the text named none.
  if (c != null && info.fields['creators'] == null && g('title') != null) info.set('creators', [c], 'author');
  info.set('description', g('description'), 'description');
  final kw = g('keywords') ?? g('keyword');
  if (kw != null) info.set('genres', _splitTags([kw]), 'genres');
}

String _rtfToText(String rtf) {
  var s = rtf.replaceAll(RegExp(r'\\par[d]?\b'), '\n');
  s = s.replaceAllMapped(RegExp(r"\\'([0-9a-fA-F]{2})"), (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)));
  s = s.replaceAll(RegExp(r'\{\\\*[^{}]*\}'), '');
  s = s.replaceAll(RegExp(r'\\[a-zA-Z]+-?\d* ?'), '');
  return s.replaceAll(RegExp(r'[{}]'), '');
}

// ---------------------------------------------------------------- web pages, JSON, NFO

/// A saved Novel Updates series page (Firefox's "Save Page", SingleFile and so on).
bool _novelUpdates(FileInfo info, String html) {
  if (!html.contains('seriestitlenu') || !html.contains('novelupdates')) return false;
  String? div(String id) {
    final m = RegExp('<div[^>]*\\bid="?$id"?[^>]*>([\\s\\S]*?)</div>').firstMatch(html);
    return m?.group(1);
  }

  String text(String? h) => h == null ? '' : htmlToText(h).trim();
  List<String> links(String? h) => h == null
      ? const []
      : [for (final m in RegExp(r'<a[^>]*>([\s\S]*?)</a>').allMatches(h)) htmlToText(m.group(1)!).trim()].where((x) => x.isNotEmpty).toList();

  final title = RegExp(r'<div[^>]*class="?seriestitlenu"?[^>]*>([\s\S]*?)</div>').firstMatch(html)?.group(1);
  info.kind = 'Novel Updates page';
  info.set('name', text(title), 'title');
  info.set('altNames', [
    for (final l in (div('editassociated') ?? '').split(RegExp(r'<br\s*/?>')))
      if (text(l).isNotEmpty) text(l).replaceFirst(RegExp(r'\s*\((?:[A-Z][\w .]*?(?:Global|Novel|Press|Books?|Publishing|Official|TL|Translation)[\w .]*)\)\s*$'), ''),
  ].toSet().where((a) => a.toLowerCase() != text(title).toLowerCase()).toList(), 'other titles');
  final type = text(div('showtype'));
  info.fields['media'] ??= type.toLowerCase().contains('web novel')
      ? 'webnovel'
      : type.toLowerCase().contains('light novel')
          ? 'lightnovel'
          : 'book';
  final country = RegExp(r'\((KR|JP|CN|TW|US|UK|FR|ID|TH|VN|PH|MY)\)').firstMatch(type)?.group(1);
  if (country != null) info.fields['country'] ??= country == 'UK' ? 'GB' : country;
  info.set('genres', links(div('seriesgenre')), 'genres');
  info.set('creators', links(div('showauthors')), 'author');
  final year = text(div('edityear'));
  if (RegExp(r'^\d{4}$').hasMatch(year)) info.set('release', year, 'year');
  final status = text(div('editstatus'));
  final ch = RegExp(r'(\d+)\s*(Chapters?|Volumes?|Episodes?)', caseSensitive: false).firstMatch(status);
  if (ch != null) {
    final n = int.parse(ch.group(1)!);
    if (ch.group(2)!.toLowerCase().startsWith('vol')) {
      info.set('volumes', n, 'volumes');
    } else {
      info.set('total', n, 'chapters');
    }
  }
  final rs = releaseStatusFromWord(status);
  if (rs != null) info.set('releaseStatus', rs, 'status');
  info.set('studios', [...links(div('showopublisher')), ...links(div('showepublisher'))], 'publisher');
  final lang = text(div('showlang')).toLowerCase();
  final code = {'korean': 'ko', 'japanese': 'ja', 'chinese': 'zh', 'english': 'en', 'vietnamese': 'vi', 'thai': 'th', 'indonesian': 'id'}[lang];
  if (code != null) info.fields['language'] ??= code;
  info.set('description', text(div('editdescription')), 'description');
  final rating = RegExp(r'property="?ratingValue"?\s+content="?([\d.]+)').firstMatch(html)?.group(1);
  final best = RegExp(r'property="?bestRating"?\s+content="?([\d.]+)').firstMatch(html)?.group(1);
  if (rating != null) info.set('score', ((double.parse(rating) / double.parse(best ?? '5')) * 100).round(), 'rating');
  final url = RegExp(r'property="?og:url"?\s+content="?(https?://[^"\s>]+)').firstMatch(html)?.group(1);
  if (url != null) info.set('sourceUrl', url, 'link');
  // The cover: saved pages often keep it inside the page (a data: link).
  final i = html.indexOf('seriesimg">') >= 0 ? html.indexOf('seriesimg">') : html.indexOf('class=seriesimg>');
  if (i >= 0) {
    final img = RegExp(r'<img[^>]*?\ssrc="?(data:image/(\w+);base64,([A-Za-z0-9+/=]+)|https?://[^"\s>]+)').firstMatch(html.substring(i, math.min(html.length, i + 2000000)));
    if (img != null && img.group(3) != null) {
      try {
        info.coverBytes = base64Decode(img.group(3)!);
        info.coverExt = '.${img.group(2) == 'jpeg' ? 'jpg' : img.group(2)}';
        info.found.add('cover');
      } catch (_) {}
    } else if (img != null && !img.group(1)!.contains('noimagefound')) {
      info.fields['cover'] ??= img.group(1);
      info.found.add('cover');
    }
  }
  if (!info.hasCover && info.fields['cover'] == null) {
    final og = RegExp(r'property="?og:image"?\s+content="?(https?://[^"\s>]+)').firstMatch(html)?.group(1);
    if (og != null) {
      info.fields['cover'] = og;
      info.found.add('cover');
    }
  }
  return true;
}

void _html(FileInfo info, String html) {
  if (_novelUpdates(info, html)) return;
  String? meta(String key) {
    final a = RegExp('<meta[^>]+(?:property|name)=["\']?${RegExp.escape(key)}["\']?\\s[^>]*content=(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))', caseSensitive: false).firstMatch(html);
    final b = RegExp('<meta[^>]+content=(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))[^>]*(?:property|name)=["\']?${RegExp.escape(key)}["\'\\s>]', caseSensitive: false).firstMatch(html);
    final m = a ?? b;
    final v = m == null ? null : (m.group(1) ?? m.group(2) ?? m.group(3));
    return v == null ? null : _xmlUnescape(v);
  }

  final title = meta('og:title') ?? RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false).firstMatch(html)?.group(1);
  if (title != null) info.set('name', _xmlUnescape(title).split(RegExp(r'\s+[|–—-]\s+')).first, 'title');
  info.set('description', meta('og:description') ?? meta('description'), 'description');
  final author = meta('author') ?? meta('book:author');
  if (author != null && !author.startsWith('http')) info.set('creators', [author], 'author');
  final kw = meta('keywords');
  if (kw != null) info.set('genres', _splitTags([kw]), 'genres');
  final image = meta('og:image');
  if (image != null && image.startsWith('http')) {
    info.fields['cover'] ??= image;
    info.found.add('cover');
  }
  final url = meta('og:url') ?? RegExp(r'''<link[^>]+rel=["']canonical["'][^>]*href=["']([^"']+)''', caseSensitive: false).firstMatch(html)?.group(1);
  if (url != null && url.startsWith('http')) info.set(_isInfoSite(url) ? 'sourceUrl' : 'readUrl', url, 'link');
}

void _json(FileInfo info, String text) {
  final data = jsonDecode(text);
  final m = data is List && data.isNotEmpty ? data.first : data;
  if (m is! Map) return;
  final lines = <String>[];
  m.forEach((k, v) {
    if (v == null) return;
    lines.add('$k: ${v is List ? v.join(', ') : v}');
  });
  parseTitleText(info, lines.join('\n'));
}

void _nfoXml(FileInfo info, String xml) {
  // Kodi/Jellyfin .nfo files: <movie>, <tvshow>, <episodedetails>.
  final x = XmlDocument.parse(xml);
  final root = x.rootElement;
  String? g(String n) => root.children.whereType<XmlElement>().where((e) => e.localName == n).firstOrNull?.innerText.trim();
  List<String> all(String n) => [for (final e in root.children.whereType<XmlElement>()) if (e.localName == n && e.innerText.trim().isNotEmpty) e.innerText.trim()];
  info.fields['media'] ??= switch (root.localName) { 'movie' => 'movie', 'tvshow' || 'episodedetails' => 'tv', _ => null };
  info.set('name', g('title'), 'title');
  info.set('altNames', [?g('originaltitle')].where((s) => s != g('title')).toList(), 'other titles');
  info.set('description', g('plot') ?? g('outline'), 'description');
  info.set('genres', all('genre'), 'genres');
  info.set('release', normalDate(g('premiered') ?? g('year') ?? ''), 'release date');
  info.set('runtime', int.tryParse(g('runtime') ?? ''), 'runtime');
  info.set('creators', all('director'), 'director');
  info.set('studios', all('studio'), 'studio');
}

// ---------------------------------------------------------------- text

/// Reads "Label: value" notes (also YAML front matter, **Label:** value,
/// markdown tables and a # heading) into a title's fields. What isn't a
/// label becomes the description.
void parseTitleText(FileInfo info, String text) {
  var lines = const LineSplitter().convert(text.replaceAll('\r', ''));
  // YAML front matter.
  if (lines.isNotEmpty && lines.first.trim() == '---') {
    final end = lines.indexWhere((l) => l.trim() == '---', 1);
    if (end > 0) {
      final front = <String>[];
      String? listKey;
      for (final l in lines.sublist(1, end)) {
        final item = RegExp(r'^\s*-\s+(.*)$').firstMatch(l);
        if (item != null && listKey != null) {
          front.add('$listKey: ${item.group(1)}');
        } else {
          final kv = RegExp(r'^([\w ]+):\s*(.*)$').firstMatch(l);
          if (kv != null) {
            listKey = kv.group(1);
            if (kv.group(2)!.trim().isNotEmpty) front.add(l);
          }
        }
      }
      lines = [...front, ...lines.sublist(end + 1)];
    }
  }

  final values = <String, List<String>>{};
  final prose = <String>[];
  String? descKey;
  String? heading;
  for (final raw in lines) {
    var l = raw.trim();
    if (l.isEmpty) {
      if (descKey != null && (values[descKey]?.isNotEmpty ?? false)) values[descKey]!.add('\n');
      if (prose.isNotEmpty && prose.last != '\n') prose.add('\n');
      continue;
    }
    // Markdown: headings, table rows, list bullets, bold labels.
    final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(l);
    if (h != null) {
      final ht = _stripMd(h.group(2)!);
      if (_labelKey(ht) != null) {
        // "## Description" opens that section.
        descKey = _labelKey(ht) == 'description' ? 'description' : null;
        continue;
      }
      heading ??= ht;
      descKey = null;
      continue;
    }
    if (RegExp(r'^\|?\s*:?-{2,}').hasMatch(l)) continue;
    final cells = l.startsWith('|') ? l.split('|').map((c) => c.trim()).where((c) => c.isNotEmpty).toList() : null;
    if (cells != null && cells.length == 2) l = '${cells[0]}: ${cells[1]}';
    l = l.replaceFirst(RegExp(r'^[-*•]\s+'), '');
    final kv = RegExp(r'^\**([A-Za-z][\w /&().-]{0,30}?)\**\s*[:=：]\s*\**\s*(.*)$').firstMatch(l);
    final key = kv == null ? null : _labelKey(_stripMd(kv.group(1)!));
    if (key != null) {
      final v = _stripMd(kv!.group(2)!);
      descKey = key == 'description' ? key : null;
      (values[key] ??= []).add(v);
      continue;
    }
    // A bare link.
    final url = RegExp(r'^<?(https?://\S+?)>?$').firstMatch(l);
    if (url != null) {
      (values[_isInfoSite(url.group(1)!) ? 'sourceUrl' : 'readUrl'] ??= []).add(url.group(1)!);
      continue;
    }
    if (descKey != null) {
      (values[descKey] ??= []).add(_stripMd(l));
    } else {
      // Notes with no label for the title usually start with it.
      if (heading == null && values.isEmpty && prose.isEmpty && l.length <= 120 && !l.endsWith('.')) {
        heading = _stripMd(l);
        continue;
      }
      prose.add(_stripMd(l));
    }
  }

  String? one(String k) {
    final v = values[k];
    if (v == null) return null;
    final s = v.join(' ').replaceAll(RegExp(r' ?\n ?'), '\n').trim();
    return s.isEmpty ? null : s;
  }

  List<String> list(String k) => [
        for (final v in values[k] ?? const <String>[])
          for (final x in v.split(RegExp(r'\s*[,;]\s*|\s+&\s+'))) if (x.trim().isNotEmpty) x.trim()
      ];

  info.set('name', one('name') ?? heading, 'title');
  info.set('altNames', [for (final v in values['altNames'] ?? const <String>[]) ...v.split(RegExp(r'\s*;\s*')).where((s) => s.isNotEmpty)], 'other titles');
  final type = one('media');
  if (type != null) info.fields['media'] ??= mediaFromWord(type);
  info.set('creators', list('creators').map(_flipName).toList(), 'author');
  info.set('studios', list('studios'), 'studio');
  info.set('genres', list('genres'), 'genres');
  info.set('platforms', list('platforms'), 'platforms');
  final rel = one('release');
  if (rel != null) info.set('release', normalDate(rel), 'release date');
  final status = one('releaseStatus');
  if (status != null) info.set('releaseStatus', releaseStatusFromWord(status), 'status');
  for (final (k, what) in [('episodes', 'episodes'), ('chapters', 'chapters'), ('pages', 'pages'), ('issues', 'issues'), ('total', 'length'), ('hours', 'hours')]) {
    final n = int.tryParse(RegExp(r'\d+').firstMatch(one(k) ?? '')?.group(0) ?? '');
    if (n != null) info.set('total', n, what);
  }
  final vols = int.tryParse(RegExp(r'\d+').firstMatch(one('volumes') ?? '')?.group(0) ?? '');
  info.set('volumes', vols, 'volumes');
  final rt = one('runtime');
  if (rt != null) info.set('runtime', minutesFrom(rt), 'runtime');
  final score = one('score');
  if (score != null) info.set('score', scoreFrom(score), 'rating');
  final read = one('readUrl');
  if (read != null) info.set('readUrl', read.split(RegExp(r'\s')).first, 'reading link');
  final src = one('sourceUrl');
  if (src != null) info.set('sourceUrl', src.split(RegExp(r'\s')).first, 'info page');
  final desc = one('description') ?? prose.join(' ').replaceAll(RegExp(r' ?\n ?'), '\n\n').trim();
  if (desc.isNotEmpty) info.set('description', desc, 'description');

  // No type given: guess from what's there.
  if (info.fields['media'] == null) {
    if (values.containsKey('pages')) info.fields['media'] = 'book';
    if (values.containsKey('issues')) info.fields['media'] = 'comic';
    if (values.containsKey('platforms') || values.containsKey('hours')) info.fields['media'] = 'game';
  }
}

String _stripMd(String s) => s.replaceAll(RegExp(r'\*\*|__|`'), '').replaceAll(RegExp(r'\[([^\]]+)\]\(([^)]+)\)'), r'$1').trim();

/// Which field a label means ("Author", "Written by", "Synopsis" …).
String? _labelKey(String label) {
  final l = label.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  const map = {
    'name': ['title', 'name', 'english title', 'english name', 'series', 'series title'],
    'altNames': ['alt', 'alt title', 'alt titles', 'alternative title', 'alternative titles', 'alternate titles', 'other titles', 'other names', 'aliases', 'also known as', 'aka', 'japanese', 'native title', 'original title', 'romaji', 'synonyms'],
    'media': ['type', 'media', 'media type', 'format', 'kind', 'category'],
    'creators': ['author', 'authors', 'writer', 'writers', 'written by', 'by', 'creator', 'creators', 'created by', 'director', 'directed by', 'directors', 'developer', 'developers', 'artist', 'artists', 'story', 'illustrator', 'mangaka'],
    'studios': ['studio', 'studios', 'publisher', 'publishers', 'network', 'channel', 'label', 'imprint', 'production'],
    'genres': ['genre', 'genres', 'tags', 'tag', 'subjects', 'themes', 'keywords'],
    'platforms': ['platform', 'platforms', 'console', 'consoles', 'systems'],
    'release': ['year', 'released', 'release', 'release date', 'released on', 'published', 'publication date', 'date', 'aired', 'first aired', 'premiered', 'start date', 'air date'],
    'releaseStatus': ['status', 'release status', 'publishing', 'airing', 'state'],
    'episodes': ['episodes', 'eps', 'episode count', 'number of episodes'],
    'chapters': ['chapters', 'chapter count', 'number of chapters'],
    'pages': ['pages', 'page count', 'number of pages', 'length pages'],
    'issues': ['issues', 'issue count'],
    'volumes': ['volumes', 'volume count', 'vols'],
    'hours': ['hours', 'hours to beat', 'how long to beat', 'playtime', 'play time'],
    'runtime': ['runtime', 'run time', 'duration', 'length', 'episode length', 'running time'],
    'score': ['score', 'rating', 'public rating', 'mal score', 'average score', 'imdb rating'],
    'readUrl': ['link', 'url', 'read', 'read at', 'reading link', 'read online', 'watch', 'watch at', 'where to read', 'where to watch', 'stream'],
    'sourceUrl': ['info', 'info page', 'source', 'page', 'website', 'wiki', 'wikipedia', 'mal', 'myanimelist', 'anilist', 'novelupdates', 'novel updates', 'imdb', 'goodreads', 'more info'],
    'description': ['description', 'synopsis', 'summary', 'plot', 'about', 'overview', 'blurb', 'premise', 'story summary'],
  };
  for (final e in map.entries) {
    if (e.value.contains(l)) return e.key;
  }
  return null;
}

/// "Light novel", "Manhwa", "Film", "TV series" → a media type id.
String? mediaFromWord(String w) {
  final s = w.toLowerCase();
  if (s.contains('light novel') || RegExp(r'\bln\b').hasMatch(s)) return 'lightnovel';
  if (s.contains('web novel') || s.contains('webnovel') || RegExp(r'\bwn\b').hasMatch(s)) return 'webnovel';
  if (s.contains('anime') || s.contains('ova') || s.contains('ona')) return 'anime';
  if (s.contains('manga') || s.contains('manhwa') || s.contains('manhua') || s.contains('webtoon')) return 'manga';
  if (s.contains('comic') || s.contains('graphic novel')) return 'comic';
  if (s.contains('game')) return 'game';
  if (s.contains('movie') || s.contains('film')) return 'movie';
  if (s.contains('tv') || s.contains('series') || s.contains('show') || s.contains('drama')) return 'tv';
  if (s.contains('book') || s.contains('novel')) return 'book';
  return null;
}

String? releaseStatusFromWord(String w) {
  final s = w.toLowerCase();
  if (s.contains('hiatus')) return 'hiatus';
  if (s.contains('cancel') || s.contains('dropped') || s.contains('discontinued')) return 'cancelled';
  if (s.contains('ongoing') || s.contains('releasing') || s.contains('airing') || s.contains('publishing')) return 'releasing';
  if (s.contains('complete') || s.contains('finished') || s.contains('ended')) return 'finished';
  if (s.contains('upcoming') || s.contains('not yet') || s.contains('announced')) return 'upcoming';
  return null;
}

/// "2 h 5 min", "125 min", "1:45", "24m" → minutes.
int? minutesFrom(String s) {
  final t = s.toLowerCase();
  final hm = RegExp(r'^(\d+):(\d{2})').firstMatch(t.trim());
  if (hm != null) return int.parse(hm.group(1)!) * 60 + int.parse(hm.group(2)!);
  final h = RegExp(r'(\d+(?:\.\d+)?)\s*(?:h|hr|hrs|hour|hours)\b').firstMatch(t);
  final m = RegExp(r'(\d+)\s*(?:m|min|mins|minute|minutes)\b').firstMatch(t);
  if (h == null && m == null) return int.tryParse(RegExp(r'\d+').firstMatch(t)?.group(0) ?? '');
  return ((h == null ? 0 : double.parse(h.group(1)!) * 60) + (m == null ? 0 : int.parse(m.group(1)!))).round();
}

/// "8.6/10", "86%", "4.3/5", "86" → 0–100.
int? scoreFrom(String s) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(?:/\s*(\d+))?').firstMatch(s);
  if (m == null) return null;
  final v = double.parse(m.group(1)!);
  final of = m.group(2) == null ? (s.contains('%') || v > 10 ? 100 : 10) : int.parse(m.group(2)!);
  return (v / of * 100).round().clamp(0, 100);
}

/// Any date written the usual ways → "2015", "2015-06" or "2015-06-30".
String? normalDate(String s) {
  final t = s.trim();
  final iso = RegExp(r'(\d{4})(?:-(\d{1,2})(?:-(\d{1,2}))?)?').firstMatch(t);
  const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
  final named = RegExp(r'(?:(\d{1,2})\s+)?([A-Za-z]{3,9})\.?\s+(?:(\d{1,2}),?\s+)?(\d{4})').firstMatch(t);
  if (named != null) {
    final mi = months.indexOf(named.group(2)!.substring(0, 3).toLowerCase());
    if (mi >= 0) {
      final d = named.group(1) ?? named.group(3);
      return '${named.group(4)}-${'${mi + 1}'.padLeft(2, '0')}${d == null ? '' : '-${d.padLeft(2, '0')}'}';
    }
  }
  final dmy = RegExp(r'^(\d{1,2})[/.](\d{1,2})[/.](\d{4})$').firstMatch(t);
  if (dmy != null) return '${dmy.group(3)}-${dmy.group(2)!.padLeft(2, '0')}-${dmy.group(1)!.padLeft(2, '0')}';
  if (iso == null) return null;
  final y = iso.group(1)!, mo = iso.group(2), d = iso.group(3);
  return [y, if (mo != null) mo.padLeft(2, '0'), if (mo != null && d != null) d.padLeft(2, '0')].join('-');
}

bool _isInfoSite(String url) =>
    RegExp(r'novelupdates|anilist|myanimelist|wikipedia|imdb|themoviedb|goodreads|mangaupdates|igdb|comicvine|kitsu|anidb|openlibrary', caseSensitive: false).hasMatch(url);

String htmlToText(String s) {
  var t = s.replaceAll(RegExp(r'<br\s*/?>|</p>|</div>', caseSensitive: false), '\n');
  t = t.replaceAll(RegExp(r'<[^>]+>'), '');
  t = _xmlUnescape(t);
  return t.replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r' ?\n ?'), '\n').replaceAll(RegExp(r'\n\s*\n+'), '\n\n').trim();
}

String _xmlUnescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16)))
    .replaceAll('&amp;', '&');
