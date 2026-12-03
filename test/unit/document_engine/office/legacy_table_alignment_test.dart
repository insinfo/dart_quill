@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/ce_opc.dart';
import 'package:dart_quill/src/office/document/docx/reader.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  PMNode paragraph(String text) =>
      schema.node('paragraph', null, Fragment.from([schema.text(text)]));
  PMNode table(String alignment,
          {int indent = 0,
          int margin = 108,
          PMNode? nested,
          bool directMargins = false}) =>
      schema.node(
          'table',
          {
            'colWidths': [1800, 1800, 1800],
            'word': {
              'jc': alignment,
              'indentTwips': indent,
              'cellMargins': {
                'left': {'value': margin, 'type': 'dxa'}
              },
            },
          },
          Fragment.from([
            schema.node(
                'tableRow',
                null,
                Fragment.from([
                  for (var i = 0; i < 3; i++)
                    schema.node(
                        'tableCell',
                        directMargins
                            ? {
                                'word': {
                                  'margins': {
                                    'left': {'value': 300, 'type': 'dxa'},
                                    'right': {'value': 240, 'type': 'dxa'},
                                  }
                                }
                              }
                            : null,
                        Fragment.from([
                          paragraph('Cell $i'),
                          if (i == 0 && nested != null) nested
                        ])),
                ])),
          ]));
  Uint8List fixture(int? mode) {
    final doc = schema.node(
        'doc',
        null,
        Fragment.from([
          table('left'),
          table('left', indent: 360),
          table('left', margin: 300),
          table('center'),
          table('right'),
          table('left', directMargins: true),
          table('right', directMargins: true),
          table('left', nested: table('left')),
        ]));
    final bytes = codec.exportDocument(doc);
    final file = DocxReader.read(bytes);
    final rel = file.package
        .relationshipsFor(file.mainPartName)
        .firstOfType(RelType.settings)!;
    final part = file.package.resolveTarget(file.mainPartName, rel.target);
    final archive = ZipArchive.decodeBytes(bytes);
    final settings = archive.readString(part)!;
    archive.setFile(
        part,
        utf8.encode(mode == null
            ? settings.replaceFirst(RegExp(r'<w:compat>.*?</w:compat>'), '')
            : settings.replaceFirst('w:val="15"', 'w:val="$mode"')));
    return archive.encode();
  }

  for (final mode in [null, 12, 14, 15]) {
    test(
        'table alignment respects compatibility $mode in sync and async import',
        () async {
      final bytes = fixture(mode);
      expect(DocxReader.read(bytes).settings.compatibilityMode, mode ?? 12);
      for (final imported in [
        codec.import(bytes),
        await codec.importAsync(bytes)
      ]) {
        final doc = PMNode.fromJSON(schema, imported.snapshot.body);
        final graph = LayoutComposer().compose(doc);
        final tables = graph.pages
            .expand((p) => p.fragments)
            .whereType<TableFragment>()
            .toList();
        final legacy = (mode ?? 12) < 15;
        final width = const PageSetupTwips().contentWidthTwips;
        final expected = [
          legacy ? -108 : 0,
          legacy ? 252 : 360,
          legacy ? -300 : 0,
          (width - 5400) ~/ 2,
          width - 5400 + (legacy ? 108 : 0),
          legacy ? -300 : 0,
          width - 5400 + (legacy ? 240 : 0),
          legacy ? -108 : 0
        ];
        expect(tables.map((t) => t.rows.first.cells.first.xTwips), expected);
        // The table inside the first cell keeps its own grid aligned to that
        // cell's content edge, even in legacy documents.
        final inner = tables.last.rows.first.cells.first.tables.single;
        expect(inner.rows.first.cells.first.xTwips, 0);
        expect(tables.first.rows.first.cells.first.widthTwips, 1800);
        final exported = codec.exportEdited(imported.snapshot, doc);
        final reopened = codec.import(exported).snapshot;
        final again =
            LayoutComposer().compose(PMNode.fromJSON(schema, reopened.body));
        expect(
            again.pages.first.fragments
                .whereType<TableFragment>()
                .first
                .rows
                .first
                .cells
                .first
                .xTwips,
            expected.first);
      }
    });
  }
}
