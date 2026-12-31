import 'imports.dart';
import 'lookup.dart';
import 'model.dart';
import 'site_import.dart';

// Goodreads: "goodreads_library_export.csv" (My Books → Import and export),
// one line a book, and finding each book on Open Library or Google Books.

/// What Goodreads' file says about a book, beyond what every import has.
class BookInfo {
  BookInfo({
    required this.title,
    required this.id,
    this.author = '',
    this.isbns = const [],
    this.year,
    this.pages,
    this.publisher = '',
    this.series,
    this.part,
    this.kind = 'book',
    this.shelves = const [],
  });

  /// The name without its series ("Dune Messiah", not "Dune Messiah (Dune, #2)").
  final String title;
  final String id;
  final String author;
  final List<String> isbns;
  final int? year;
  final int? pages;
  final String publisher;

  /// The series it's in, and its number there (null for a box set, "#1-3").
  final String? series;
  final num? part;

  /// book, manga, lightnovel, webnovel or comic (worked out; it can be changed in the review).
  String kind;

  /// The shelves you made yourself.
  final List<String> shelves;

  /// Added from the file alone, when neither site has the book.
  Found fromFile() => Found(
        source: 'goodreads',
        sourceId: id,
        name: title,
        media: 'book',
        release: year?.toString(),
        total: pages,
        creators: [if (author.isNotEmpty) author],
        studios: [if (publisher.isNotEmpty) publisher],
        url: 'https://www.goodreads.com/book/show/$id',
        releaseStatus: 'finished',
        format: 'Book',
        detailed: true,
      );
}

/// "Overlord, Vol. 1: The Undead King (Overlord Light Novels, #1)" → its name,
/// series and number. Only the first series counts when a book is in several.
(String, String?, num?) splitBookSeries(String full) {
  final m = RegExp(r'^(.*\S)\s*\(([^()]*(?:\([^()]*\)[^()]*)*#[^()]*)\)\s*$').firstMatch(full.trim());
  if (m == null) return (full.trim(), null, null);
  final first = m.group(2)!.split(';').first;
  final s = RegExp(r'^(.*?),?\s*#\s*(\d+(?:\.\d+)?)?(\s*[-–&,]\s*\d+)?').firstMatch(first);
  var name = s?.group(1)?.trim() ?? '';
  name = name.replaceFirst(RegExp(r'\s*\(?\b(light novels?|manga|graphic novels?)\)?$', caseSensitive: false), '').trim();
  if (name.isEmpty) return (m.group(1)!.trim(), null, null);
  return (m.group(1)!.trim(), name, s!.group(3) != null ? null : num.tryParse(s.group(2) ?? ''));
}

final _vol = RegExp(r'\bvol(?:ume)?s?\.?\s*(\d+(?:\.\d+)?)', caseSensitive: false);

/// Goodreads calls everything a book. Your shelves say best what it is, then
/// its name, then (for volumes) who published it.
String bookKind(String title, List<String> shelves, String publisher) {
  final own = shelves.map((s) => s.toLowerCase().replaceAll(RegExp(r'[-_]'), ' ')).join(' | ');
  for (final t in [own, title.toLowerCase()]) {
    if (RegExp(r'\blight novels?\b|\bln\b|\blns\b').hasMatch(t)) return 'lightnovel';
    if (RegExp(r'\bweb ?novels?\b').hasMatch(t)) return 'webnovel';
    if (RegExp(r'\bmanga\b|\bmanhwa\b|\bmanhua\b|\bwebtoons?\b').hasMatch(t)) return 'manga';
    if (RegExp(r'\bgraphic novels?\b|\bcomics?\b').hasMatch(t)) return 'comic';
  }
  final pub = publisher.toLowerCase();
  if (RegExp(r'\byen on\b|j-novel|\bairship\b|cross infinite').hasMatch(pub)) return 'lightnovel';
  if (_vol.hasMatch(title)) {
    if (RegExp(r'\bviz\b|kodansha|tokyopop|yen press|seven seas|square enix|shueisha|ghost ship|vertical|denpa').hasMatch(pub)) return 'manga';
    if (RegExp(r'marvel|\bdc\b|image comics|boom! studios|\bidw\b|dynamite|vertigo|dark horse').hasMatch(pub)) return 'comic';
  }
  return 'book';
}

String _plain(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&')
    .trim();

/// The export's lines → entries. False when it isn't Goodreads' file.
bool goodreadsFile(List<List<String>> rows, Map<String, SiteEntry> out) {
  final h = [for (final c in rows.first) c.trim().toLowerCase()];
  if (!h.contains('book id') || !h.contains('title')) return false;
  for (final r in rows.skip(1)) {
    String at(String n) {
      final i = h.indexOf(n);
      return i >= 0 && i < r.length ? r[i].trim() : '';
    }

    final id = at('book id'), full = at('title').replaceAll(RegExp(r'\s+'), ' ');
    if (id.isEmpty || full.isEmpty) continue;
    final (title, series, part) = splitBookSeries(full);
    final shelf = at('exclusive shelf').toLowerCase();
    final own = [
      for (final s in at('bookshelves').split(',').map((s) => s.trim()))
        if (s.isNotEmpty && s.toLowerCase() != shelf && !const {'read', 'to-read', 'currently-reading'}.contains(s.toLowerCase())) s,
    ];
    final isbns = [
      for (final n in ['isbn13', 'isbn'])
        if (at(n).replaceAll(RegExp(r'[^0-9Xx]'), '') case final x when x.length == 13 || x.length == 10) x,
    ];
    final author = at('author').replaceAll(RegExp(r'\s+'), ' ');
    final times = int.tryParse(at('read count')) ?? 0;
    final read = anyDate(at('date read'));

    final dnf = RegExp(r'\bdnf\b|did.?not.?finish|abandon|gave.?up|unfinished|dropped');
    final String status;
    if (dnf.hasMatch(shelf) || (shelf == 'read' && own.any((s) => dnf.hasMatch(s.toLowerCase())))) {
      status = S.dropped;
    } else {
      // A shelf of your own that doesn't say: read if there's any sign of it.
      status = switch (shelf) {
        'read' => S.completed,
        'currently-reading' => S.progress,
        'to-read' => S.planned,
        _ => statusFromList(shelf) ?? (read != null || times > 0 || (int.tryParse(at('my rating')) ?? 0) > 0 ? S.completed : S.planned),
      };
    }

    final e = out.putIfAbsent(
      id,
      () => SiteEntry(
        site: 'goodreads',
        key: id,
        name: author.isEmpty ? title : '$title — $author',
        media: 'book',
        group: 'read',
        year: int.tryParse(at('original publication year')) ?? int.tryParse(at('year published')),
        status: status,
        rating: anyRating(at('my rating'), outOf: 5),
      ),
    );
    e.book = BookInfo(
      title: title,
      id: id,
      author: author,
      isbns: isbns,
      year: e.year,
      pages: int.tryParse(at('number of pages')),
      publisher: at('publisher'),
      series: series,
      part: part,
      kind: bookKind(full, own, at('publisher')),
      shelves: own,
    );
    e.lists.add(at('exclusive shelf'));
    if (read != null) e.dates.add(DateChoice('the day you finished it on Goodreads', end: read, rank: 1));
    final added = anyDate(at('date added'));
    if (added != null) e.dates.add(DateChoice('the day you added it to Goodreads', end: added, rank: 23, auto: false));
    if (status == S.completed) {
      for (var n = 1; n < times && n < 100; n++) {
        e.runs.add(Run());
      }
    }
    e.favourite = own.any((s) => RegExp(r'^(all.?time.?)?fav(ou?rites?|e|es|s)?$').hasMatch(s.toLowerCase()));
    final notes = [_plain(at('my review')), _plain(at('private notes'))].where((x) => x.isNotEmpty);
    if (notes.isNotEmpty) e.note = notes.join('\n\n');
  }
  return true;
}

// ---------------------------------------------------------------- finding it

String _letters(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9À-￿]+"), ' ').trim();

/// Whether a result could be by this author (its last name turns up, or one
/// side is in another alphabet or doesn't say).
bool sameAuthor(String author, List<String> creators) {
  final a = _letters(author);
  if (a.isEmpty || creators.isEmpty) return true;
  if (!creators.any((c) => RegExp('[a-zA-Z]').hasMatch(c))) return true;
  final words = {for (final c in creators) ..._letters(c).split(' ')};
  return a.split(' ').where((w) => w.length > 2).any(words.contains);
}

/// How well a result fits the book (0–1): its name with or without the
/// subtitle, its author, and for a volume the same number.
double bookFit(BookInfo b, Found f) {
  String short(String s) => s.split(RegExp(r':\s')).first;
  var s = similarity(b.title, f.name);
  final brief = similarity(short(b.title), short(f.name)) * 0.95;
  if (brief > s) s = brief;
  if (!sameAuthor(b.author, f.creators)) s -= 0.45;
  final v = _vol.firstMatch(b.title)?.group(1);
  if (v != null && !_sameVolume(v, b.title, f.name)) s -= 0.45;
  if (b.year != null && f.year != null && (b.year! - f.year!).abs() > 3) s -= 0.05;
  return s.clamp(0.0, 1.0);
}

/// The same volume number, or (when the result's name has none) the same subtitle.
bool _sameVolume(String no, String title, String found) {
  final other = _vol.firstMatch(found)?.group(1) ?? RegExp(r'[^\d.](\d{1,3})\b').firstMatch(found)?.group(1);
  if (other != null) return other == no;
  final sub = title.split(RegExp(r':\s')).skip(1).join(' ');
  return sub.isNotEmpty && _letters(found).contains(_letters(sub));
}

class BookMatch {
  BookMatch(this.found, this.confidence, {this.others = const [], this.error});
  final Found? found;
  final double confidence;
  final List<Found> others;

  /// Neither site answered: it isn't known whether they have it.
  final String? error;
}

/// Google Books turns people away for a while when it's busy: don't ask again
/// (and wait again) for every book of a long import.
DateTime? _googleBusyUntil;

/// Finds a book: by its ISBN, then by name and author, then (when neither site
/// has it) from what the file itself says.
Future<BookMatch> findBook(BookInfo b) async {
  final lk = Lookup.I;
  var answered = false;
  Object? why;
  for (final isbn in b.isbns.take(1)) {
    try {
      final f = await lk.openLibrary.byIsbn(isbn, detailed: false);
      answered = true;
      if (f != null) {
        // A volume of a long series: that volume's own cover.
        if (b.part != null || f.cover == null) f.cover = await lk.openLibrary.editionCover(isbn) ?? f.cover;
        return BookMatch(f, 1, others: [f]);
      }
    } catch (e) {
      why = e;
    }
  }
  final others = <Found>[];
  Found? best;
  var conf = 0.0;
  final short = b.title.split(RegExp(r':\s')).first;
  final tries = [
    (lk.openLibrary, '$short ${b.author}'),
    // A volume's own subtitle finds it better than "Vol. 3" does.
    if (_vol.hasMatch(b.title)) (lk.openLibrary, b.title.replaceAll(_vol, ' ').replaceAll(RegExp(r'[^\w\sÀ-￿]+'), ' ').replaceAll(RegExp(r'\s+'), ' ')),
    (lk.googleBooks, '$short ${b.author}'),
  ];
  for (final (s, q) in tries) {
    final google = s == lk.googleBooks;
    if (google && (_googleBusyUntil?.isAfter(DateTime.now()) ?? false)) continue;
    try {
      final r = await s.search(q.trim(), media: 'book');
      answered = true;
      others.addAll(r.take(8));
      for (final f in r) {
        final c = bookFit(b, f);
        if (c > conf) (best, conf) = (f, c);
      }
      if (conf >= 0.75) break;
    } catch (e) {
      if (google) _googleBusyUntil = DateTime.now().add(const Duration(minutes: 10));
      why ??= e;
    }
  }
  if (best != null && conf >= 0.6) return BookMatch(best, conf, others: others);
  if (!answered) return BookMatch(null, 0, error: 'Open Library and Google Books didn\'t answer ($why). It isn\'t remembered: import again to retry.');
  return BookMatch(b.fromFile(), 1, others: others);
}
