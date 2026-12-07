// Live lookups (only when VESPER_LIVE=1, so CI never depends on the network).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/lookup.dart';
import 'package:vesper/core/imports.dart';

void main() {
  final live = Platform.environment['VESPER_LIVE'] == '1';
  test('AniList finds Frieren with details and relations', () async {
    final (r, note) = await Lookup.I.search('Frieren', media: 'anime');
    expect(note, isNull);
    expect(r.first.name, contains('Frieren'));
    final d = await Lookup.I.details(r.first);
    expect(d.total, greaterThan(20));
    expect(d.relations, isNotEmpty);
    stdout.writeln('${d.name} · ${d.release} · ${d.total} eps · ${d.relations.length} relations · ${d.genres}');
  }, skip: !live);
  test('MangaUpdates finds a web novel', () async {
    final (r, note) = await Lookup.I.search("Omniscient Reader's Viewpoint", media: 'webnovel');
    expect(note, isNull);
    stdout.writeln([for (final x in r.take(3)) '${x.name} (${x.source}, ${x.media}, ${x.format})'].join(' | '));
    final d = await Lookup.I.details(r.first);
    stdout.writeln('${d.name} · ${d.creators} · ${d.releaseStatus} · ${d.relations.length} relations');
  }, skip: !live);
  test('Open Library finds a book', () async {
    final (r, _) = await Lookup.I.search('Project Hail Mary', media: 'book');
    final d = await Lookup.I.details(r.first);
    stdout.writeln('${d.name} · ${d.creators} · ${d.total} pages · ${d.genres} · ${d.description.length} chars');
    expect(d.name, contains('Hail Mary'));
  }, skip: !live);
  test('MAL id resolves through AniList', () async {
    final f = await resolveRef(ImportItem(name: 'Steins;Gate', ref: 'mal-anime:9253'));
    expect(f?.name, contains('Steins'));
  }, skip: !live);
  test('AniList user import', () async {
    final b = await importAniListUser('Josh');
    stdout.writeln('${b.items.length} items in ${b.lists.length} lists');
  }, skip: !live);
}
