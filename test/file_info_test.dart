import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/file_info.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vesper-files'));
  tearDown(() => dir.deleteSync(recursive: true));

  String zip(String name, Map<String, List<int>> files) {
    final a = Archive();
    files.forEach((k, v) => a.addFile(ArchiveFile(k, v.length, v)));
    final path = '${dir.path}/$name';
    File(path).writeAsBytesSync(ZipEncoder().encode(a));
    return path;
  }

  final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);

  test('EPUB: title, author, description, genres, date, publisher, cover', () async {
    final path = zip('whatever.epub', {
      'mimetype': utf8.encode('application/epub+zip'),
      'META-INF/container.xml': utf8.encode('<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'),
      'OEBPS/content.opf': utf8.encode('''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:title>Dune</dc:title><dc:creator>Herbert, Frank</dc:creator>
<dc:description>&lt;p&gt;Set on the desert planet &lt;b&gt;Arrakis&lt;/b&gt;.&lt;/p&gt;</dc:description>
<dc:subject>Science Fiction</dc:subject><dc:subject>Classics</dc:subject>
<dc:date>1965-08-01T00:00:00+00:00</dc:date><dc:publisher>Chilton Books</dc:publisher><dc:language>en-GB</dc:language>
<meta name="cover" content="cov"/></metadata>
<manifest><item id="cov" href="images/front%20cover.png" media-type="image/png"/></manifest></package>'''),
      'OEBPS/images/front cover.png': png,
    });
    final i = await readTitleFile(path);
    expect(i.kind, 'EPUB');
    expect(i.fields['name'], 'Dune');
    expect(i.fields['creators'], ['Frank Herbert']);
    expect(i.fields['description'], 'Set on the desert planet Arrakis.');
    expect(i.fields['genres'], ['Science Fiction', 'Classics']);
    expect(i.fields['release'], '1965-08-01');
    expect(i.fields['studios'], ['Chilton Books']);
    expect(i.fields['media'], 'book');
    expect(i.coverBytes, png);
    expect(i.coverExt, '.png');
    expect(i.onlyName, isFalse);
  });

  test('PDF: info dictionary, page count, and the file name for the rest', () async {
    final path = '${dir.path}/The Hobbit - J. R. R. Tolkien.pdf';
    File(path).writeAsStringSync('%PDF-1.4\n1 0 obj <</Type /Catalog>> endobj\n2 0 obj <</Type /Pages /Count 3>> endobj\n'
        '3 0 obj <</Type /Page>> endobj 4 0 obj <</Type /Page>> endobj 5 0 obj <</Type /Page>> endobj\n'
        '6 0 obj <</Title (Microsoft Word - hobbit.docx) /Author (Tolkien, J. R. R.) /Keywords (fantasy, classic)>> endobj\n%%EOF');
    final i = await readTitleFile(path, pdfCover: (_) async => png);
    expect(i.fields['name'], 'The Hobbit', reason: 'a junk PDF title falls back to the file name');
    expect(i.fields['creators'], ['J. R. R. Tolkien']);
    expect(i.fields['total'], 3);
    expect(i.fields['genres'], ['fantasy', 'classic']);
    expect(i.coverBytes, png);
  });

  test('comic archive: ComicInfo and the first page as the cover', () async {
    final path = zip('saga.cbz', {
      'p10.jpg': [9],
      'p2.jpg': [2],
      'ComicInfo.xml': utf8.encode('<ComicInfo><Series>Saga</Series><Writer>Brian K. Vaughan</Writer><Year>2012</Year><Month>3</Month><Count>54</Count><Summary>Space opera.</Summary></ComicInfo>'),
    });
    final i = await readTitleFile(path);
    expect(i.fields['name'], 'Saga');
    expect(i.fields['release'], '2012-03');
    expect(i.fields['total'], 54);
    expect(i.fields['media'], 'comic');
    expect(i.coverBytes, [2], reason: 'pages sort naturally: p2 before p10');
  });

  test('Word document: a two-column table and paragraphs', () async {
    String p(String t) => '<w:p><w:r><w:t>$t</w:t></w:r></w:p>';
    String row(String a, String b) => '<w:tr><w:tc>${p(a)}</w:tc><w:tc>${p(b)}</w:tc></w:tr>';
    final path = zip('notes.docx', {
      'word/document.xml': utf8.encode('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
          '${p('Frieren: Beyond Journey\'s End')}<w:tbl>${row('Type', 'Anime')}${row('Episodes', '28')}${row('Studio', 'Madhouse')}</w:tbl>'
          '${p('An elf mage outlives her party.')}</w:body></w:document>'),
      'word/media/image1.png': png,
    });
    final i = await readTitleFile(path);
    expect(i.fields['name'], "Frieren: Beyond Journey's End");
    expect(i.fields['media'], 'anime');
    expect(i.fields['total'], 28);
    expect(i.fields['studios'], ['Madhouse']);
    expect(i.fields['description'], 'An elf mage outlives her party.');
    expect(i.coverBytes, png);
  });

  test('markdown notes with front matter, bold labels and a heading', () async {
    final path = '${dir.path}/note.md';
    File(path).writeAsStringSync('''---
type: light novel
genres:
  - Fantasy
  - Isekai
---
# Ascendance of a Bookworm

**Author:** Miya Kazuki
**Volumes:** 33
- Status: Completed
- Read at: https://example.com/bookworm

## Synopsis
A book lover is reborn in a world
where books are rare.

Rating: 8.7/10
''');
    final i = await readTitleFile(path);
    expect(i.fields['name'], 'Ascendance of a Bookworm');
    expect(i.fields['media'], 'lightnovel');
    expect(i.fields['genres'], ['Fantasy', 'Isekai']);
    expect(i.fields['creators'], ['Miya Kazuki']);
    expect(i.fields['volumes'], 33);
    expect(i.fields['releaseStatus'], 'finished');
    expect(i.fields['readUrl'], 'https://example.com/bookworm');
    expect(i.fields['description'], 'A book lover is reborn in a world where books are rare.');
    expect(i.fields['score'], 87);
  });

  test('plain text: labels, a runtime and a bare info link', () async {
    final path = '${dir.path}/film.txt';
    File(path).writeAsStringSync('Title: Spirited Away\nType: Film\nDirector: Hayao Miyazaki\nReleased: 20 July 2001\nRuntime: 2h 5m\nhttps://www.imdb.com/title/tt0245429/\n');
    final i = await readTitleFile(path);
    expect(i.fields['name'], 'Spirited Away');
    expect(i.fields['media'], 'movie');
    expect(i.fields['release'], '2001-07-20');
    expect(i.fields['runtime'], 125);
    expect(i.fields['sourceUrl'], 'https://www.imdb.com/title/tt0245429/');
  });

  test('an image is the cover, and its file name the title', () async {
    final path = '${dir.path}/[SubsPlease] Sousou_no_Frieren (2023) [1080p].png';
    File(path).writeAsBytesSync(png);
    final i = await readTitleFile(path);
    expect(i.fields['name'], 'Sousou no Frieren');
    expect(i.fields['release'], '2023');
    expect(i.coverFile, path);
    expect(i.onlyName, isTrue);
  });

  test('file names: episodes, "by" and dotted names', () async {
    Future<Map<String, Object?>> name(String n) async {
      final path = '${dir.path}/$n';
      File(path).writeAsStringSync('');
      return (await readTitleFile(path)).fields;
    }

    expect((await name('Severance.S02E05.1080p.WEB-DL.mkv'))['name'], 'Severance');
    final b = await name('Piranesi by Susanna Clarke.txt');
    expect(b['name'], 'Piranesi');
    expect(b['creators'], ['Susanna Clarke']);
    expect((await name('Sanderson, Brandon - Mistborn.pdf'))['creators'], ['Brandon Sanderson']);
  });

  test('a saved Novel Updates page (unquoted attributes, cover kept inside the page)', () async {
    final pngB64 = base64Encode(png);
    final path = '${dir.path}/Some Novel - Novel Updates.html';
    File(path).writeAsStringSync('<html><head><meta property=og:url content=https://www.novelupdates.com/series/some-novel/>'
        '<meta property=ratingValue content=4.2><meta property=bestRating content=5></head><body>'
        '<div class=seriestitlenu style=font-size:18px>Some Novel</div>'
        '<div class=seriesimg> <img src="data:image/png;base64,$pngB64"></div>'
        '<div id=showtype> <a class="genre type" href=x>Web Novel</a> <span>(KR)</span><br></div>'
        '<div id=seriesgenre> <a class=genre href=x>Comedy</a> <a class=genre href=x>Romance</a></div>'
        '<div id=showauthors> <a class=genre href=x>An Author</a><br></div>'
        '<div id=edityear> 2023</div><div id=editstatus> 170 Chapters (Completed) </div>'
        '<div id=showlang> <a class="genre lang" href=x>Korean</a><br></div>'
        '<div id=editdescription><p>Line one.<br> Line two.</p> </div>'
        '<div id=editassociated>Some Novel (Novelpia Global)<br>Another Name<br>어떤 소설</div></body></html>');
    final i = await readTitleFile(path);
    expect(i.kind, 'Novel Updates page');
    expect(i.fields['name'], 'Some Novel');
    expect(i.fields['media'], 'webnovel');
    expect(i.fields['country'], 'KR');
    expect(i.fields['genres'], ['Comedy', 'Romance']);
    expect(i.fields['creators'], ['An Author']);
    expect(i.fields['release'], '2023');
    expect(i.fields['total'], 170);
    expect(i.fields['releaseStatus'], 'finished');
    expect(i.fields['language'], 'ko');
    expect(i.fields['description'], 'Line one.\nLine two.');
    expect(i.fields['altNames'], ['Another Name', '어떤 소설']);
    expect(i.fields['score'], 84);
    expect(i.fields['sourceUrl'], 'https://www.novelupdates.com/series/some-novel/');
    expect(i.coverBytes, png);
  });
}
