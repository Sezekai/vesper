import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/crash_report.dart';
import 'package:vesper/core/imports.dart';

void main() {
  test('a log of what you watched: titles, seasons, dates, ratings, tabs', () {
    final b = textList('''Media Consumed
• [W] Beast Games. S:21/12/24. F:14/02/25. 8/10
• [W] Sidemen: Inside Season 2. S:18/03/25. F:24/03/25. 7/10
• [W] As a Reincarnated Aristocrat, I'll Use My Appraisal Skill to Rise in the World. S:01/05/25. F:10/05/25. 8/10
• [W] Tales of Wedding Rings.  S:14/08/25. F:07/09/25. 6/10
• [W] bâan: The Boundary of Adulthood. F:22/09/25. 8/10
• [W] The 100 Girlfriends Who Really, Really, Really, Really, Really Love You Season 2. S:29/09/25. F:06/10/25. 9/10
• [W] The Rehearsal. S:14/10/25.
• [R] Dune (1965). F:3/1/2025. 9.5/10
''');
    final it = b.items;
    expect(b.site, 'your log');
    expect(it.where((i) => i.name == 'Media Consumed'), isEmpty, reason: 'a heading isn\'t a title');
    it.insert(0, it.first);
    final beast = it[1];
    expect((beast.name, beast.group, beast.status, beast.start, beast.end, beast.rating), ('Beast Games', 'watch', 'completed', '2024-12-21', '2025-02-14', 8));
    expect((it[2].name, it[2].season), ('Sidemen: Inside', 2));
    expect(it[3].name, "As a Reincarnated Aristocrat, I'll Use My Appraisal Skill to Rise in the World");
    expect(it[4].name, 'Tales of Wedding Rings');
    expect((it[5].name, it[5].start, it[5].end, it[5].status), ('bâan: The Boundary of Adulthood', '2025-09-22', '2025-09-22', 'completed'));
    expect((it[6].name, it[6].season, it[6].rating), ('The 100 Girlfriends Who Really, Really, Really, Really, Really Love You', 2, 9));
    expect((it[7].name, it[7].status, it[7].start, it[7].end, it[7].rating), ('The Rehearsal', 'progress', '2025-10-14', null, null));
    expect((it[8].name, it[8].year, it[8].group, it[8].end, it[8].rating), ('Dune', 1965, 'read', '2025-01-03', 10));
  });

  test('Windows\' own crash report says whose driver failed', () {
    const t = 'Version=1\r\nEventType=BEX64\r\nSig[0].Name=Application Name\r\nSig[0].Value=Vesper.exe\r\nSig[3].Name=Fault Module Name\r\nSig[3].Value=nvwgf2umx.dll\r\n'
        'Sig[4].Name=Fault Module Version\r\nSig[4].Value=32.0.16.2114\r\nSig[7].Name=Exception Code\r\nSig[7].Value=c0000409\r\n';
    final bytes = [0xFF, 0xFE, for (final u in t.codeUnits) ...[u & 255, u >> 8]];
    final c = WindowsCrash.parse(bytes, DateTime(2026, 12, 31))!;
    expect((c.module, c.version, c.code, c.driver), ('nvwgf2umx.dll', '32.0.16.2114', 'c0000409', 'NVIDIA'));
    expect(WindowsCrash(DateTime(2026), 'ntdll.dll', '', '').driver, isNull);
    expect(WindowsCrash.parse(const [], DateTime(2026)), isNull);
  });
}
