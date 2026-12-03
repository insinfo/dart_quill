@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/text_to_table.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode p(String text, {bool bold = false}) => schema.node(
      'paragraph',
      null,
      text.isEmpty
          ? Fragment.empty
          : Fragment.from(
              schema.text(text, bold ? [schema.mark('bold')] : [])));
  PMNode doc(List<PMNode> blocks) =>
      schema.node('doc', null, Fragment.from(blocks));
  EditorState selected(PMNode document) => EditorState.create(EditorStateConfig(
      doc: document, selection: AllSelection(document), plugins: [history()]));
  List<List<String>> values(PMNode table) => [
        for (final row in table.children)
          [for (final cell in row.children) cell.textContent],
      ];

  for (final columns in [1, 2, 3]) {
    test(
        'tab conversion $columns columns matches Word row boundaries, undo and DOCX',
        () {
      final original = doc([p('Alfa\tBeta', bold: true), p('Gama\tDelta')]);
      var state = selected(original);
      void dispatch(Transaction tr) => state = state.apply(tr);
      expect(convertTextToTable(state, dispatch, columns: columns), isTrue);
      final result = state.doc;
      final table = result.firstChild!;
      expect(
          values(table),
          columns == 1
              ? [
                  ['Alfa'],
                  ['Beta'],
                  ['Gama'],
                  ['Delta']
                ]
              : columns == 2
                  ? [
                      ['Alfa', 'Beta'],
                      ['Gama', 'Delta']
                    ]
                  : [
                      ['Alfa', 'Beta', ''],
                      ['Gama', 'Delta', '']
                    ]);
      expect(
          table
              .child(0)
              .child(1 < columns ? 1 : 0)
              .firstChild!
              .firstChild!
              .marks
              .single
              .type
              .name,
          'bold');
      expect(state.selection, isA<CellSelection>());
      expect((state.selection as CellSelection).cellPositions.length,
          table.childCount * columns);
      expect(undo(state, dispatch), isTrue);
      expect(state.doc.eq(original), isTrue);
      expect(redo(state, dispatch), isTrue);
      expect(state.doc.eq(result), isTrue);
      final codec = OfficeDocxCodec(schema: schema);
      final loaded = PMNode.fromJSON(
          schema, codec.import(codec.exportDocument(result)).snapshot.body);
      expect(values(loaded.firstChild!), values(table));
      expect(
          loaded.firstChild!
              .child(0)
              .child(0)
              .firstChild!
              .firstChild!
              .marks
              .any((m) => m.type.name == 'bold'),
          isTrue);
    });
  }

  test('paragraphs fill rows consecutively and pad the final cell', () {
    var state = selected(doc([p('A'), p('B'), p('C')]));
    convertTextToTable(state, (tr) => state = state.apply(tr),
        columns: 2, separator: null);
    expect(values(state.doc.firstChild!), [
      ['A', 'B'],
      ['C', '']
    ]);
  });

  test('custom separator retains empty fields and marks split across text runs',
      () {
    final block = schema.node(
        'paragraph',
        null,
        Fragment.from([
          schema.text('|Al', [schema.mark('bold')]),
          schema.text('fa||B|'),
        ]));
    var state = selected(doc([block]));
    convertTextToTable(state, (tr) => state = state.apply(tr),
        columns: 5, separator: '|');
    expect(values(state.doc.firstChild!), [
      ['', 'Alfa', '', 'B', '']
    ]);
    final paragraph = state.doc.firstChild!.child(0).child(1).firstChild!;
    expect(paragraph.child(0).text, 'Al');
    expect(paragraph.child(0).marks.single.type.name, 'bold');
    expect(paragraph.child(1).marks, isEmpty);
  });

  test('partial selection leaves surrounding text outside table', () {
    var state = selected(doc([p('Antes Alfa\tBeta Depois')]));
    state = state
        .apply(state.tr..setSelection(TextSelection.create(state.doc, 7, 16)));
    convertTextToTable(state, (tr) => state = state.apply(tr), columns: 2);
    expect(state.doc.childCount, 3);
    expect(state.doc.child(0).textContent, 'Antes ');
    expect(values(state.doc.child(1)), [
      ['Alfa', 'Beta']
    ]);
    expect(state.doc.child(2).textContent, ' Depois');
  });

  for (final mode in ['fixed', 'content', 'window']) {
    test('$mode width survives DOCX without losing table borders', () {
      var state = selected(doc([p('A\tB')]));
      convertTextToTable(state, (tr) => state = state.apply(tr),
          columns: 2,
          autoFit: mode,
          columnWidthTwips: mode == 'fixed' ? 1200 : null);
      final codec = OfficeDocxCodec(schema: schema);
      final loaded = PMNode.fromJSON(schema,
              codec.import(codec.exportDocument(state.doc)).snapshot.body)
          .firstChild!;
      final word = loaded.attrs['word'] as Map;
      expect(word['layout'], mode == 'fixed' ? 'fixed' : 'autofit');
      expect(
          (word['width'] as Map)['type'],
          mode == 'fixed'
              ? 'dxa'
              : mode == 'window'
                  ? 'pct'
                  : 'auto');
      expect((word['borders'] as Map)['top'], isNotNull);
    });
  }

  test(
      'selected text inside one cell becomes a nested table; whole tables are rejected',
      () {
    final inner = p('A\tB');
    final table = schema.node(
        'table',
        null,
        Fragment.from(schema.node(
            'tableRow',
            null,
            Fragment.from(
                schema.node('tableCell', null, Fragment.from(inner))))));
    var state = selected(doc([table]));
    expect(textToTableBlocks(state), isNull);
    state = state
        .apply(state.tr..setSelection(TextSelection.create(state.doc, 4, 7)));
    expect(
        convertTextToTable(state, (tr) => state = state.apply(tr), columns: 2),
        isTrue);
    final nested = state.doc.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(nested.type.name, 'table');
    expect(values(nested), [
      ['A', 'B']
    ]);
  });

  test('conversion of imported DOCX survives source-map export', () async {
    final codec = OfficeDocxCodec(schema: schema);
    final base = codec
        .exportDocument(doc([p('Alfa\tBeta', bold: true), p('Gama\tDelta')]));
    final source = codec.import(base).snapshot;
    var state = selected(PMNode.fromJSON(schema, source.body));
    convertTextToTable(state, (tr) => state = state.apply(tr), columns: 2);
    final bytes = await codec.exportEditedFromDocxAsync(
        base, source.sourceMap, state.doc);
    final result =
        PMNode.fromJSON(schema, codec.import(bytes).snapshot.body).firstChild!;
    expect(values(result), [
      ['Alfa', 'Beta'],
      ['Gama', 'Delta']
    ]);
    expect(
        result
            .child(0)
            .child(1)
            .firstChild!
            .firstChild!
            .marks
            .any((m) => m.type.name == 'bold'),
        isTrue);
  });

  test('cross-cell selection is rejected instead of losing structure', () {
    final cell = schema.node('tableCell', null, Fragment.from(p('A')));
    final table = schema.node(
        'table',
        null,
        Fragment.from(
            schema.node('tableRow', null, Fragment.from([cell, cell]))));
    var state = selected(doc([table]));
    expect(textToTableBlocks(state), isNull);
    expect(
        convertTextToTable(state, (tr) => state = state.apply(tr), columns: 2),
        isFalse);
  });
}
