@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart';
import 'package:dart_quill/src/document_engine/ui/table_text_style.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import 'dart:convert';
import 'package:test/test.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import '../../../support/conditional_table_fixture.dart';

void main() {
  test(
      'Tab append preserves row height, creates fresh cells and enters the first cell',
      () {
    for (final rule in [null, 'exact']) {
      final schema = officeQuillSchema();
      final codec = OfficeDocxCodec(schema: schema);
      final snapshot = codec.import(conditionalTableTextFixture()).snapshot;
      final doc = PMNode.fromJSON(schema, snapshot.body);
      var state = EditorState.create(EditorStateConfig(
          doc: doc,
          plugins: [history.history(), officeTableTextStylePlugin()]));
      void dispatch(Transaction tr) => state = state.apply(tr);
      final rowPos = tableRowPositions(OfficeTableMap.of(state.doc, 0)).last;
      if (rule != null)
        dispatch(state.tr
          ..setNodeAttribute(rowPos, 'word', {
            ...state.doc.nodeAt(rowPos)!.attrs['word'] as Map,
            'heightRule': rule,
          }));
      final before = state.doc;
      final last = OfficeTableMap.of(before, 0).cells.last;
      dispatch(
          state.tr..setSelection(TextSelection.create(before, last.pos + 2)));
      expect(tableAppendRow(state, dispatch, tablePos: 0), isTrue);
      final row = state.doc.firstChild!.lastChild!;
      expect(row.attrs['word']['heightTwips'], 600);
      expect(row.attrs['word']['heightRule'], rule);
      expect(row.textContent, isEmpty);
      expect(state.selection, isA<TextSelection>());
      expect(state.selection.from, before.firstChild!.nodeSize + 2);
      for (final cell in row.children) {
        expect(cell.attrs['id'], isNull);
        expect(cell.attrs['cellId'], isNull);
        expect(cell.attrs['word']['sourceSignature'], isNull);
      }
      expect(row.firstChild!.attrs['word']['width'],
          before.firstChild!.lastChild!.firstChild!.attrs['word']['width']);
      final saved = codec.exportEdited(snapshot, state.doc);
      final reopened =
          PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
      expect(reopened.firstChild!.lastChild!.attrs['word']['heightTwips'], 600);
      expect(reopened.firstChild!.lastChild!.attrs['word']['heightRule'], rule);
      expect(history.undo(state, dispatch), isTrue);
      expect(state.doc.eq(before), isTrue);
    }
  });

  test('inserting above and below preserves row height and selects the new row',
      () {
    for (final above in [true, false]) {
      final schema = officeQuillSchema();
      final codec = OfficeDocxCodec(schema: schema);
      final snapshot = codec.import(conditionalTableTextFixture()).snapshot;
      final doc = PMNode.fromJSON(schema, snapshot.body);
      var state = EditorState.create(EditorStateConfig(
          doc: doc,
          selection: TextSelection.create(doc, 4),
          plugins: [history.history(), officeTableTextStylePlugin()]));
      void dispatch(Transaction tr) => state = state.apply(tr);
      tableInsertRow(state, dispatch, schema, above: above);
      final newIndex = above ? 0 : 1;
      final row = state.doc.firstChild!.child(newIndex);
      expect(row.attrs['word']['heightTwips'], 600);
      expect(row.textContent, isEmpty);
      final selection = state.selection as CellSelection;
      final cells = OfficeTableMap.of(state.doc, 0)
          .cells
          .where((cell) => cell.row == newIndex)
          .toList();
      expect(selection.cellPositions, cells.map((cell) => cell.pos).toList());
      expect(history.undo(state, dispatch), isTrue);
      expect(state.selection.from, 4);
      expect(state.doc.eq(doc), isTrue);
      expect(history.redo(state, dispatch), isTrue);
      expect(state.selection, isA<CellSelection>());
      final saved = codec.exportEdited(snapshot, state.doc);
      final reopened =
          PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
      expect(reopened.firstChild!.child(newIndex).attrs['word']['heightTwips'],
          600);
    }
  });

  test(
      'inserting above the header rebases inherited text, keeps direct exceptions and history',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [history.history(), officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    PMNode p(int row, int col) =>
        state.doc.firstChild!.child(row).child(col).firstChild!;
    String? size(int row, int col) => p(row, col)
        .firstChild
        ?.marks
        .where((m) => m.type.name == 'size')
        .firstOrNull
        ?.attrs['value'] as String?;
    tableInsertRow(state, dispatch, schema, above: true);
    expect(state.doc.firstChild!.childCount, 6);
    expect(size(1, 0), '14.0pt');
    expect(p(1, 0).attrs['style']['align'], 'right');
    expect(p(1, 0).firstChild!.marks.any((m) => m.type.name == 'bold'), false);
    expect(p(1, 0).firstChild!.marks.any((m) => m.type.name == 'italic'), true);
    expect(size(1, 1), '10.0pt');
    expect(p(0, 0).attrs['style']['sizePt'], 18);
    expect(p(0, 0).attrs['style']['align'], 'center');
    expect(state.selection, isA<CellSelection>());
    expect(state.selection.fromRes.parent.textContent, isEmpty);
    expect(history.undo(state, dispatch), true);
    expect(state.doc.firstChild!.childCount, 5);
    expect(size(0, 0), '18.0pt');
    expect(history.redo(state, dispatch), true);
    expect(size(1, 0), '14.0pt');
    final saved = codec.exportEdited(snapshot, state.doc);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    expect(
        reopened.firstChild!.child(1).firstChild!.firstChild!.attrs['style']
            ['align'],
        'right');
  });
  test('typing in a new header stays inherited after it becomes a body row',
      () async {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    tableInsertRow(state, dispatch, schema, above: true);
    dispatch(state.tr..setSelection(TextSelection.create(state.doc, 4)));
    dispatch(state.tr..insertText('Novo'));
    expect(
        state.doc.firstChild!.firstChild!.firstChild!.firstChild!.firstChild!
            .marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '18.0pt');
    tableInsertRow(state, dispatch, schema, above: true);
    final body = state.doc.firstChild!.child(1).firstChild!.firstChild!;
    expect(body.textContent, 'Novo');
    expect(
        body.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '14.0pt');
    final saved = await codec.exportEditedFromDocxAsync(
        bytes, snapshot.sourceMap, state.doc);
    final xml = ZipArchive.decodeBytes(saved).readString('word/document.xml')!;
    expect(RegExp('<w:rFonts').allMatches(xml), hasLength(1));
    expect(RegExp('<w:sz ').allMatches(xml), hasLength(1));
    expect(RegExp('<w:jc ').allMatches(xml), isEmpty);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    expect(
        reopened.firstChild!.child(1).firstChild!.firstChild!.attrs['style']
            ['align'],
        'right');
  });

  test(
      'region changes retain direct block typography, hyperlinks, atoms and cell selection',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    var state = EditorState.create(
        EditorStateConfig(doc: doc, plugins: [officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    final p = doc.firstChild!.firstChild!.firstChild!.firstChild!;
    dispatch(state.tr
      ..setNodeAttribute(3, 'style', {
        ...p.attrs['style'] as Map,
        'family': 'Arial',
        'sizePt': 22,
        'align': 'left'
      }));
    dispatch(state.tr
      ..addMark(
          4, 9, schema.marks['link']!.create({'href': 'https://example.com'})));
    final image = schema.node('image', {
      'src': 'data:image/png;base64,AA==',
      'alt': 'preservar',
      'width': 10,
      'height': 10
    });
    dispatch(state.tr..insert(4 + p.content.size, image));
    var map = OfficeTableMap.of(state.doc, 0);
    dispatch(state.tr
      ..setSelection(CellSelection.create(state.doc, map.cells.first.pos,
          map.cells[1].pos, [map.cells.first.pos, map.cells[1].pos])));
    final selection = state.selection.toJSON();
    for (final look in ['0480', '04A0', '0480']) {
      final table = state.doc.firstChild!;
      dispatch(state.tr
        ..setNodeAttribute(0, 'word', {
          ...table.attrs['word'] as Map,
          'tableLookXml': '<w:tblLook w:val="$look"/>'
        }));
      final result = state.doc.firstChild!.firstChild!.firstChild!.firstChild!;
      expect(result.attrs['style']['family'], 'Arial');
      expect(result.attrs['style']['sizePt'], 22);
      expect(result.attrs['style']['align'], 'left');
      expect(
          result.firstChild!.marks
              .firstWhere((m) => m.type.name == 'font')
              .attrs['value'],
          'Arial');
      expect(result.firstChild!.marks.any((m) => m.type.name == 'link'), true);
      expect(result.lastChild!.toJSON(), image.toJSON());
      expect(state.selection.toJSON(), selection);
    }
    // A no-op style update must not append an endless normalization loop.
    final result = state.applyTransaction(state.tr
      ..setNodeAttribute(0, 'word', state.doc.firstChild!.attrs['word']));
    expect(result.transactions, hasLength(1));
    final saved = codec.exportEdited(snapshot, state.doc);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    final text =
        reopened.firstChild!.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(text.marks.firstWhere((m) => m.type.name == 'font').attrs['value'],
        'Arial');
    expect(text.marks.firstWhere((m) => m.type.name == 'size').attrs['value'],
        '22.0pt');
  });

  test('logical grid includes omitted leading and trailing columns', () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final doc = PMNode.fromJSON(
        schema, codec.import(conditionalTableTextFixture()).snapshot.body);
    final table = doc.firstChild!;
    final first = table.firstChild!;
    final row = first.type.create({
      ...first.attrs,
      'word': {...first.attrs['word'] as Map, 'gridBefore': 1}
    }, Fragment.from([first.firstChild!, first.lastChild!]));
    final word = {...table.attrs['word'] as Map};
    final presentation = {...word['stylePresentation'] as Map};
    presentation['regions'] = {
      ...presentation['regions'] as Map,
      'firstCol': {
        'run': {'sizeHalfPoints': 44}
      },
      'lastCol': {
        'run': {'sizeHalfPoints': 48}
      }
    };
    word['stylePresentation'] = presentation;
    word['tableLookXml'] = '<w:tblLook w:val="0780"/>';
    final changed = table.type.create(
        {...table.attrs, 'word': word},
        Fragment.from(
            [row, for (var r = 1; r < table.childCount; r++) table.child(r)]));
    var state = EditorState.create(
        EditorStateConfig(doc: doc, plugins: [officeTableTextStylePlugin()]));
    state = state.apply(state.tr..replaceWith(0, table.nodeSize, changed));
    final grid = OfficeTableMap.of(state.doc, 0);
    expect(grid.cells.first.column, 1);
    expect(grid.columns, 3);
    final cells = state.doc.firstChild!.firstChild!;
    expect(
        cells.firstChild!.firstChild!.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '14.0pt');
    expect(
        cells.lastChild!.firstChild!.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '24.0pt');
    state = state.apply(state.tr
      ..setNodeAttribute(1, 'word', {
        ...state.doc.firstChild!.firstChild!.attrs['word'] as Map,
        'gridAfter': 2,
      }));
    expect(OfficeTableMap.of(state.doc, 0).columns, 5);
    expect(
        state.doc.firstChild!.firstChild!.lastChild!.firstChild!.firstChild!
            .marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '14.0pt');
  });

  test('merged cell reaching the last row receives the last-row typography',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final doc = PMNode.fromJSON(
        schema, codec.import(conditionalTableTextFixture()).snapshot.body);
    var state = EditorState.create(
        EditorStateConfig(doc: doc, plugins: [officeTableTextStylePlugin()]));
    var grid = OfficeTableMap.of(doc, 0);
    final tr = state.tr;
    for (final (index, merge) in [(9, 'restart'), (12, 'continue')]) {
      final cell = grid.cells[index];
      tr.setNodeAttribute(cell.pos, 'word',
          {...cell.node.attrs['word'] as Map, 'vMerge': merge});
    }
    final table = tr.doc.firstChild!;
    final word = {...table.attrs['word'] as Map};
    final presentation = {...word['stylePresentation'] as Map};
    presentation['regions'] = {
      ...presentation['regions'] as Map,
      'lastRow': {
        'run': {'sizeHalfPoints': 48}
      }
    };
    word['stylePresentation'] = presentation;
    word['tableLookXml'] = '<w:tblLook w:val="04E0"/>';
    tr.setNodeAttribute(0, 'word', word);
    state = state.apply(tr);
    final p = state.doc.firstChild!.child(3).firstChild!.firstChild!;
    expect(
        p.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '24.0pt');
    expect(
        state.doc.firstChild!
            .child(3)
            .child(1)
            .firstChild!
            .firstChild!
            .marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '14.0pt');
  });

  test('deleting the header promotes a plain body row into a text-only region',
      () {
    final zip = ZipArchive.decodeBytes(conditionalTableTextFixture());
    var styles = zip.readString('word/styles.xml')!;
    styles = styles.replaceFirst(
        RegExp(r'<w:pPr><w:jc w:val="right"/></w:pPr><w:rPr>.*?</w:rPr>'), '');
    zip.setFile('word/styles.xml', utf8.encode(styles));
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(zip.encode()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [officeTableTextStylePlugin()]));
    tableDeleteRow(state, (tr) => state = state.apply(tr));
    final p = state.doc.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(p.textContent, 'Linha 2, coluna 1');
    expect(
        p.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '18.0pt');
    expect(p.firstChild!.marks.any((m) => m.type.name == 'bold'), true);
    final xml = ZipArchive.decodeBytes(codec.exportEdited(snapshot, state.doc))
        .readString('word/document.xml')!;
    expect(RegExp('<w:sz ').allMatches(xml), isEmpty);
  });
}
