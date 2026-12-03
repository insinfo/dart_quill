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
      document: doc('Corpo preservado'),
      schema: schema,
      options: const OfficeWordEditorOptions(
          headerText: 'Cabeçalho original', footerText: 'Rodapé original'),
    );
  });
  tearDown(() {
    editor.dispose();
    host.remove();
  });
  void type(String text) =>
      editor.dispatch(editor.activeView.state.tr..insertText(text));

  for (final header in [true, false]) {
    test(
        '${header ? 'cabeçalho' : 'rodapé'} conserva texto inicial e histórico ao reabrir',
        () {
      final original = header ? 'Cabeçalho original' : 'Rodapé original';
      editor.headerFooter.enter(header: header, pageIndex: 0);
      expect(editor.activeView.state.doc.textContent, original);
      type('novo ');
      final pos = editor.activeView.state.selection.from;
      editor.headerFooter.exit();
      editor.headerFooter.enter(header: header, pageIndex: 0);
      expect(editor.activeView.state.selection.from, pos);
      expect(editor.runCommand('undo'), isTrue);
      expect(editor.activeView.state.doc.textContent, original);
      editor.headerFooter.exit();
      editor.headerFooter.enter(header: header, pageIndex: 0);
      expect(editor.runCommand('redo'), isTrue);
      expect(editor.activeView.state.doc.textContent, 'novo $original');
      expect(editor.state.doc.textContent, 'Corpo preservado');
      type('outra sessão ');
      editor.runCommand('undo');
      expect(editor.activeView.state.doc.textContent, 'novo $original',
          reason: 'digitação de outra sessão não se agrupa com a anterior');
    });
  }

  test('históricos de primeira página, par, padrão e rodapé são separados', () {
    final body = schema.node(
        'doc',
        null,
        Fragment.from(
            [for (var i = 0; i < 160; i++) doc('linha $i').firstChild!]));
    editor.openDocument(body,
        headerVariants: {
          'default': doc('padrão'),
          'first': doc('primeira'),
          'even': doc('par'),
        },
        footer: doc('rodapé'),
        titlePage: true,
        evenAndOddHeaders: true);
    expect(editor.view.pageGraph.pages.length, greaterThan(2));
    for (var page = 0; page < 3; page++) {
      editor.headerFooter.enter(header: true, pageIndex: page);
      type('$page ');
    }
    editor.headerFooter.goTo(header: false);
    type('fim ');
    editor.headerFooter.exit();
    editor.headerFooter.enter(header: true, pageIndex: 1);
    // Exercita o estado regional armazenado, não uma ordem global de undo.
    history.undo(editor.activeView.state, editor.activeView.dispatch);
    expect(editor.activeView.state.doc.textContent, 'par');
    expect(
        editor.regionForPage(0, isHeader: true).doc!.textContent, '0 primeira');
    expect(
        editor.regionForPage(2, isHeader: true).doc!.textContent, '2 padrão');
    expect(editor.regionForPage(0, isHeader: false).doc!.textContent,
        'fim rodapé');
  });

  test('estilo global atualiza região fechada sem descartar o undo do texto',
      () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('novo ');
    editor.headerFooter.exit();
    final normal = editor.styleCatalog!['Normal']!;
    actions.applyStyleDefinition(editor,
        normal.copyWith(formatting: normal.formatting.copyWith(sizePt: 18)));
    editor.headerFooter.enter(header: true, pageIndex: 0);
    expect(
        (editor.activeView.state.doc.firstChild!.attrs['style']
            as Map)['sizePt'],
        18);
    expect(history.undo(editor.activeView.state, editor.activeView.dispatch),
        isTrue);
    expect(editor.activeView.state.doc.textContent, 'Cabeçalho original');
    expect(
        (editor.activeView.state.doc.firstChild!.attrs['style']
            as Map)['sizePt'],
        18);
    editor.headerFooter.exit();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    history.redo(editor.activeView.state, editor.activeView.dispatch);
    expect(editor.activeView.state.doc.textContent, 'novo Cabeçalho original');
  });

  test('abrir outro documento descarta históricos das regiões anteriores', () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('antigo ');
    editor.headerFooter.exit();
    editor.openDocument(doc('outro corpo'), header: doc('outro cabeçalho'));
    editor.headerFooter.enter(header: true, pageIndex: 0);
    expect(editor.runCommand('undo'), isFalse);
    expect(editor.activeView.state.doc.textContent, 'outro cabeçalho');
  });
}
