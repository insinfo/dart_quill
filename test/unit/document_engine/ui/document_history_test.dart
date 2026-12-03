@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/ribbon_actions.dart'
    as actions;
import 'package:dart_quill/src/platform/dom.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  late OfficeWordEditor editor;
  late DomElement host;
  PMNode doc(String text) => schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node('paragraph', null,
            text.isEmpty ? Fragment.empty : Fragment.from([schema.text(text)]))
      ]));
  setUpAll(initializeFakeDom);
  setUp(() {
    host = testAdapter.document.createElement('div');
    testAdapter.document.body.append(host);
    editor = OfficeWordEditor.mount(
        host: host,
        adapter: testAdapter,
        document: doc('corpo'),
        schema: schema);
    editor.openDocument(editor.state.doc,
        header: doc('cabeçalho'), footer: doc('rodapé'));
  });
  tearDown(() {
    editor.dispose();
    host.remove();
  });
  void type(String text) =>
      editor.dispatch(editor.activeView.state.tr..insertText(text));
  String region(bool header) =>
      editor.regionForPage(0, isHeader: header).doc!.textContent;

  test('undo e redo seguem corpo, cabeçalho, rodapé e corpo na ordem global',
      () {
    type('A ');
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('B ');
    editor.headerFooter.goTo(header: false);
    type('C ');
    editor.headerFooter.exit();
    type('D ');
    expect(editor.state.doc.textContent, 'A D corpo');
    editor.runCommand('undo');
    expect(editor.state.doc.textContent, 'A corpo');
    editor.runCommand('undo');
    expect(region(false), 'rodapé');
    editor.runCommand('undo');
    expect(region(true), 'cabeçalho');
    editor.runCommand('undo');
    expect(editor.state.doc.textContent, 'corpo');
    expect(editor.runCommand('undo'), isFalse);
    for (var i = 0; i < 4; i++) expect(editor.runCommand('redo'), isTrue);
    expect(editor.state.doc.textContent, 'A D corpo');
    expect(region(true), 'B cabeçalho');
    expect(region(false), 'C rodapé');
    expect(editor.runCommand('redo'), isFalse);
  });

  test('desfazer no corpo alcança cabeçalho fechado e restaura modo e seleção',
      () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('novo ');
    editor.headerFooter.exit();
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.headerFooter.isActive, isTrue);
    expect(editor.headerFooter.isHeader, isTrue);
    expect(editor.activeView.state.selection.from, 1);
    expect(region(true), 'cabeçalho');
  });

  test(
      'nova edição em outra raiz invalida todo o redo, sem ressuscitar ramo antigo',
      () {
    type('A ');
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('B ');
    editor.headerFooter.exit();
    editor.runCommand('undo');
    editor.headerFooter.exit();
    type('C ');
    expect(editor.runCommand('redo'), isFalse);
    editor.runCommand('undo');
    expect(editor.state.doc.textContent, 'A corpo');
    editor.runCommand('redo');
    expect(editor.state.doc.textContent, 'A C corpo');
    expect(editor.runCommand('redo'), isFalse);
    expect(region(true), 'cabeçalho');
  });

  test('estilo global é desfeito a partir da região antes do texto anterior',
      () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('novo ');
    final normal = editor.styleCatalog!['Normal']!;
    actions.applyStyleDefinition(editor,
        normal.copyWith(formatting: normal.formatting.copyWith(sizePt: 18)));
    editor.runCommand('undo');
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 12);
    expect(region(true), 'novo cabeçalho');
    editor.runCommand('undo');
    expect(region(true), 'cabeçalho');
    editor.runCommand('redo');
    editor.runCommand('redo');
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 18);
    expect(region(true), 'novo cabeçalho');
  });

  test('caixa fechada, cabeçalho e inserção mantêm a sequência global', () {
    final pos = insertTextBox(editor, enterEditing: true)!;
    type('texto da caixa');
    editor.textBoxSession.exit();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('novo ');
    editor.headerFooter.exit();
    editor.runCommand('undo');
    expect(region(true), 'cabeçalho');
    editor.runCommand('undo');
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], '');
    editor.runCommand('undo');
    expect(editor.state.doc.textContent, 'corpo');
    expect(editor.state.doc.nodeAt(pos)!.type.name, isNot('textBox'));
    for (var i = 0; i < 3; i++) editor.runCommand('redo');
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'texto da caixa');
    expect(region(true), 'novo cabeçalho');
  });

  test('grupos internos sobrevivem à saída, mudança de posição e exclusão', () {
    final pos = insertTextBox(editor)!;
    type('primeiro');
    editor.dispatch(history.closeHistory(editor.activeView.state.tr)
      ..insertText(' segundo'));
    editor.textBoxSession.exit();
    editor.view.dispatch(editor.state.tr..insertText('antes ', pos));
    final shifted = pos + 6;
    final id = editor.state.doc.nodeAt(shifted)!.attrs['textBoxId'];
    editor.view.dispatch(
        history.closeHistory(editor.state.tr)..delete(shifted, shifted + 1));
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.state.doc.nodeAt(shifted)!.attrs['textBoxId'], id);
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.state.doc.nodeAt(pos)!.attrs['textBoxId'], id);
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.textBoxSession.isActive, isTrue);
    expect(editor.activeView.state.doc.textContent, 'primeiro');
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.activeView.state.doc.textContent, '');
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.state.doc.textContent, 'corpo');
    for (var i = 0; i < 4; i++) expect(editor.runCommand('redo'), isTrue);
    expect(editor.state.doc.nodeAt(shifted)!.attrs['text'], 'primeiro segundo');
    expect(editor.runCommand('redo'), isTrue);
    expect(editor.state.doc.nodeAt(shifted)!.type.name, isNot('textBox'));
  });

  test('gravar caixa aberta reencontra o objeto após alteração do dono', () {
    final pos = insertTextBox(editor)!;
    type('preservado');
    editor.view.dispatch(editor.state.tr..insertText('antes ', pos));
    editor.textBoxSession.exit();
    expect(editor.state.doc.nodeAt(pos + 6)!.attrs['text'], 'preservado');
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'preservado');
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.activeView.state.doc.textContent, '');
  });

  test('duas caixas no cabeçalho preservam seus históricos separados', () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final first = insertTextBox(editor)!;
    type('primeira');
    editor.textBoxSession.exit();
    final owner = editor.activeView;
    owner.dispatch(owner.state.tr
      ..setSelection(TextSelection.create(owner.state.doc, first + 1)));
    final second = insertTextBox(editor)!;
    type('segunda');
    editor.textBoxSession.exit();
    editor.headerFooter.exit();
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.textBoxSession.boxRef!.pos, second);
    expect(editor.activeView.state.doc.textContent, '');
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.textBoxSession.boxRef!.pos, first);
    expect(editor.activeView.state.doc.textContent, '');
    for (var i = 0; i < 3; i++) expect(editor.runCommand('redo'), isTrue);
    expect(
        editor
            .regionForPage(0, isHeader: true)
            .doc!
            .nodeAt(first)!
            .attrs['text'],
        'primeira');
    expect(
        editor
            .regionForPage(0, isHeader: true)
            .doc!
            .nodeAt(second)!
            .attrs['text'],
        'segunda');
  });

  test('copiar caixa antes do original não transfere o histórico da original',
      () {
    final pos = insertTextBox(editor)!;
    type('original');
    editor.textBoxSession.exit();
    final original = editor.state.doc.nodeAt(pos)!;
    editor.view.dispatch(editor.state.tr..insert(pos, original));
    expect(editor.state.doc.nodeAt(pos)!.attrs['textBoxId'],
        isNot(original.attrs['textBoxId']));
    expect(editor.state.doc.nodeAt(pos + 1)!.attrs['textBoxId'],
        original.attrs['textBoxId']);
    editor.textBoxSession.enter(pos);
    type('cópia ');
    editor.textBoxSession.exit();
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.textBoxSession.boxRef!.pos, pos);
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.runCommand('undo'), isTrue);
    expect(editor.activeView.state.doc.textContent, '');
    for (var i = 0; i < 3; i++) expect(editor.runCommand('redo'), isTrue);
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'cópia original');
    expect(editor.state.doc.nodeAt(pos + 1)!.attrs['text'], 'original');
  });

  for (final close in [false, true]) {
    test('estilo global e texto da caixa seguem a ordem, caixa fechada=$close',
        () {
      final pos = insertTextBox(editor)!;
      type('texto');
      if (close) editor.textBoxSession.exit();
      final normal = editor.styleCatalog!['Normal']!;
      actions.applyStyleDefinition(editor,
          normal.copyWith(formatting: normal.formatting.copyWith(sizePt: 18)));
      expect(editor.runCommand('undo'), isTrue);
      expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 12);
      expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'texto');
      expect(editor.runCommand('undo'), isTrue);
      expect(editor.activeView.state.doc.textContent, '');
      expect(editor.runCommand('redo'), isTrue);
      expect(editor.activeView.state.doc.textContent, 'texto');
      expect(editor.runCommand('redo'), isTrue);
      expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 18);
      expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'texto');
      expect(editor.runCommand('redo'), isFalse);
    });
  }

  test('limite do histórico não deixa eventos globais sem steps regionais', () {
    for (var i = 0; i < 140; i++) {
      editor.dispatch(history.closeHistory(editor.state.tr)..insertText('x'));
    }
    final available = history.undoDepth(editor.state);
    var undone = 0;
    while (editor.runCommand('undo')) undone++;
    expect(undone, available);
    expect(history.undoDepth(editor.state), 0);
    var redone = 0;
    while (editor.runCommand('redo')) redone++;
    expect(redone, available);
    expect(editor.state.doc.textContent, '${'x' * 140}corpo');
  });

  test('abrir outro documento limpa a sequência global', () {
    type('velho ');
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('velho ');
    editor.openDocument(doc('novo'), header: doc('novo cabeçalho'));
    expect(editor.runCommand('undo'), isFalse);
    expect(editor.runCommand('redo'), isFalse);
    expect(editor.state.doc.textContent, 'novo');
  });
}
