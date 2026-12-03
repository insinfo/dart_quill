@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart';
import 'package:dart_quill/src/document_engine/ui/table_to_text.dart';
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
  PMNode cell(List<PMNode> blocks) =>
      schema.node('tableCell', null, Fragment.from(blocks));
  PMNode row(List<PMNode> cells) =>
      schema.node('tableRow', null, Fragment.from(cells));
  PMNode table(List<PMNode> rows) => schema.node(
      'table',
      {
        'colWidths': [2400, 2400]
      },
      Fragment.from(rows));
  PMNode doc(List<PMNode> blocks) =>
      schema.node('doc', null, Fragment.from(blocks));
  PMNode fixture() => table([
        row([
          cell([p('Alfa', bold: true), p('Segundo')]),
          cell([p('Beta')])
        ]),
        row([
          cell([p('Gama')]),
          cell([p('Delta')])
        ])
      ]);
  EditorState stateFor(PMNode document, {String text = 'Alfa'}) {
    var position = 0;
    document.descendants((node, pos, parent, index) {
      if (node.isText && node.text == text) position = pos;
      return true;
    });
    return EditorState.create(EditorStateConfig(
        doc: document,
        selection: TextSelection.create(document, position),
        plugins: [history()]));
  }

  String plain(PMNode doc) => doc.textBetween(0, doc.content.size,
      blockSeparator: '\n',
      leafText: (node) => node.type.name == 'tab' ? '\t' : '');

  test('tabs preserve paragraphs, marks, selection and atomic undo/redo', () {
    final original = doc([fixture()]);
    var state = stateFor(original);
    void dispatch(Transaction tr) => state = state.apply(tr);
    expect(convertTableToText(state, dispatch), isTrue);
    final result = state.doc;
    expect(plain(result), 'Alfa\nSegundo\tBeta\nGama\tDelta');
    expect(result.child(0).child(0).marks.single.type.name, 'bold');
    expect(state.selection.from, 1);
    expect(state.selection.to, result.content.size - 1);
    expect(undo(state, dispatch), isTrue);
    expect(state.doc.eq(original), isTrue);
    expect(redo(state, dispatch), isTrue);
    expect(state.doc.eq(result), isTrue);
  });

  for (final separator in <String?>[null, '; ', '|']) {
    test('separator $separator keeps cell paragraphs and row boundaries', () {
      var state = stateFor(doc([fixture()]));
      convertTableToText(state, (tr) => state = state.apply(tr),
          separator: separator);
      expect(
          plain(state.doc),
          separator == null
              ? 'Alfa\nSegundo\nBeta\nGama\nDelta'
              : 'Alfa\nSegundo${separator}Beta\nGama${separator}Delta');
    });
  }

  test('complete selected middle row leaves tables above and below', () {
    final originalTable = table([
      row([
        cell([p('Antes')]),
        cell([p('Um')])
      ]),
      ...fixture().children,
      row([
        cell([p('Depois')]),
        cell([p('Dois')])
      ])
    ]);
    var state = stateFor(doc([originalTable]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    selectTableRow(state, dispatch);
    convertTableToText(state, dispatch);
    expect(state.doc.children.map((node) => node.type.name),
        ['table', 'paragraph', 'paragraph', 'table']);
    expect(state.doc.child(0).textContent, 'AntesUm');
    expect(state.doc.child(3).textContent, 'GamaDeltaDepoisDois');
    expect(state.doc.child(3).attrs['colWidths'], [2400, 2400]);
  });

  test('selected single cell converts whole table like Word', () {
    var state = stateFor(doc([fixture()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    selectCellRange(
        state, dispatch, state.selection.from, state.selection.from);
    convertTableToText(state, dispatch);
    expect(state.doc.children.every((node) => node.isTextblock), isTrue);
    expect(plain(state.doc), 'Alfa\nSegundo\tBeta\nGama\tDelta');
  });

  for (final nested in [false, true]) {
    test('nested conversion option $nested retains all rich content', () {
      final inner = table([
        row([
          cell([p('Um')]),
          cell([p('Dois')])
        ])
      ]);
      final outer = table([
        row([
          cell([p('Alfa'), inner, p('Fim')]),
          cell([p('Vizinha')])
        ])
      ]);
      var state = stateFor(doc([outer]));
      convertTableToText(state, (tr) => state = state.apply(tr),
          convertNested: nested);
      expect(
          state.doc.children.where((node) => node.type.name == 'table').length,
          nested ? 0 : 1);
      expect(state.doc.textContent,
          nested ? 'AlfaUm\tDoisFim\tVizinha' : 'AlfaUmDoisFim\tVizinha');
      final exported =
          OfficeDocxCodec(schema: schema).exportDocument(state.doc);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(exported).snapshot.body);
      expect(loaded.textContent, state.doc.textContent);
      expect(loaded.children.where((node) => node.type.name == 'table').length,
          nested ? 0 : 1);
    });
  }

  test('converting inner table leaves outer cell and neighbor intact', () {
    final original = doc([
      table([
        row([
          cell([p('Start'), fixture(), p('End')]),
          cell([p('Neighbor')])
        ])
      ])
    ]);
    var state = stateFor(original);
    convertTableToText(state, (tr) => state = state.apply(tr));
    final outerRow = state.doc.child(0).child(0);
    expect(outerRow.child(1).textContent, 'Neighbor');
    expect(
        outerRow.child(0).children.every((node) => node.isTextblock), isTrue);
    expect(plain(outerRow.child(0)),
        'Start\nAlfa\nSegundo\tBeta\nGama\tDelta\nEnd');
  });
}
