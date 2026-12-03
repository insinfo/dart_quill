/// Notas de rodapé no editor: inserir, editar in-place, renumerar, copiar,
/// desfazer e salvar.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';

import '../../../support/fake_dom.dart';
import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();

  late DomAdapter adapter;
  late DomElement host;
  OfficeWordEditor? editor;

  setUpAll(initializeFakeDom);

  setUp(() {
    adapter = testAdapter;
    host = adapter.document.createElement('div');
    adapter.document.body.append(host);
  });

  tearDown(() {
    editor?.dispose();
    editor = null;
    host.remove();
  });

  PMNode footnote(String id, String text) => schema.node('footnote', {
        'noteId': id,
        'noteDoc': officeNewFootnoteContent(schema, text: text).toJSON(),
      });

  OfficeWordEditor mount(List<PMNode> inline) => editor = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: schema.node('doc', null, Fragment.fromArray([
          schema.node('paragraph', null, Fragment.fromArray(inline)),
          schema.node('paragraph', null, Fragment.from(schema.text('fim'))),
        ])),
        schema: schema,
      );

  void doubleClickOn(DomElement target) {
    final canvas = host.querySelector('.dq-office-canvas')! as FakeDomElement;
    canvas.dispatchEvent(
        'dblclick', FakeDomMouseEvent(type: 'dblclick', target: target));
  }

  void placeCaret(OfficeWordEditor e, int pos) {
    e.view.dispatch(e.state.tr
      ..setSelection(TextSelection.create(e.state.doc, pos)));
  }

  test('a chamada e a nota são projetadas na página', () {
    mount([schema.text('Prazo'), footnote('4', 'Lei 14.133/2021.')]);
    final refs = host.querySelectorAll('.dq-office-footnote-ref');
    expect(refs, hasLength(1));
    expect(refs.single.textContent, '1');
    expect(refs.single.getAttribute('data-model-length'), '1');
    final notes = host.querySelectorAll('.dq-office-footnote');
    expect(notes, hasLength(1));
    expect(notes.single.getAttribute('data-footnote-id'), '4');
    expect(notes.single.textContent, contains('Lei 14.133/2021.'));
    expect(host.querySelectorAll('.dq-office-footnote-separator'), hasLength(1));
  });

  test('inserir abre a nota, digitar e sair grava no átomo', () {
    final e = mount([schema.text('Prazo')]);
    placeCaret(e, 6);
    final id = officeInsertFootnote(e);
    expect(id, isNotNull);
    expect(e.footnoteSession.isActive, isTrue);
    expect(e.activeView, same(e.footnoteSession.noteView));

    final note = e.footnoteSession.noteView!;
    note.dispatch(note.state.tr.insertText('Fonte: IBGE.'));
    e.footnoteSession.exit();

    expect(e.footnoteSession.isActive, isFalse);
    final notes = officeFootnoteList(e);
    expect(notes.single.label, '1');
    expect(notes.single.text, 'Fonte: IBGE.');
    expect(host.querySelector('.dq-office-footnote')!.textContent,
        contains('Fonte: IBGE.'));
  });

  test('duplo clique na nota entra; Esc volta para depois da chamada', () {
    final e = mount([schema.text('Prazo'), footnote('1', 'texto')]);
    doubleClickOn(host.querySelector('.dq-office-footnote')!);
    expect(e.footnoteSession.isActive, isTrue);
    expect(e.footnoteSession.noteView!.state.doc.textContent, contains('texto'));

    final surface = host.querySelector('.dq-office-fn-surface')! as FakeDomElement;
    surface.dispatchEvent(
        'keydown', FakeDomKeyboardEvent(type: 'keydown', key: 'Escape'));
    expect(e.footnoteSession.isActive, isFalse);
    expect(e.state.selection.from, 7, reason: 'logo depois da chamada');
  });

  test('nova nota acima renumera as seguintes', () {
    final e = mount([schema.text('Prazo'), footnote('1', 'primeira')]);
    placeCaret(e, 1);
    officeInsertFootnote(e, text: 'nova', enterEditing: false);
    expect(officeFootnoteList(e).map((n) => '${n.label}:${n.text}'),
        ['1:nova', '2:primeira']);
    expect(host.querySelectorAll('.dq-office-footnote-ref').map((r) => r.textContent),
        ['1', '2']);
  });

  test('colar uma cópia dá id novo à cópia, não à original', () {
    final e = mount([schema.text('Prazo'), footnote('1', 'nota')]);
    final copy = e.state.doc.nodeAt(6)!;
    e.view.dispatch(e.state.tr..insert(1, copy));
    final ids = officeFootnoteList(e).map((n) => n.noteId).toList();
    expect(ids.toSet(), hasLength(2));
    expect(ids.last, '1', reason: 'a original mantém o id');
  });

  test('desfazer a inserção leva a nota junto', () {
    final e = mount([schema.text('Prazo')]);
    placeCaret(e, 6);
    officeInsertFootnote(e, text: 'temporária', enterEditing: false);
    expect(officeFootnoteList(e), hasLength(1));
    history.undo(e.view.state, e.view.dispatch);
    expect(officeFootnoteList(e), isEmpty);
    expect(host.querySelectorAll('.dq-office-footnote'), isEmpty);
  });

  test('API: trocar texto, apagar e salvar no DOCX', () {
    final e = mount([schema.text('Prazo'), footnote('1', 'velho')]);
    expect(officeSetFootnoteText(e, '1', 'novo texto'), isTrue);
    expect(officeFootnoteList(e).single.text, 'novo texto');

    final bytes = e.exportDocx();
    final archive = ZipArchive.decodeBytes(bytes);
    final part = archive.readBytes('word/footnotes1.xml');
    expect(part, isNotNull);
    expect(utf8.decode(part!), contains('novo texto'));

    expect(officeDeleteFootnote(e, '1'), isTrue);
    expect(officeFootnoteList(e), isEmpty);
  });
}
