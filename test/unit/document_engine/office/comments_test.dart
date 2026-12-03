/// Comentários DOCX: importação de `comments.xml`, realce no layout, edição
/// pelo editor (inserir, editar, excluir) e exportação.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:test/test.dart';

import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);

  String part(Uint8List docx, String name) {
    final bytes = ZipArchive.decodeBytes(docx).readBytes(name);
    return bytes == null ? '' : utf8.decode(bytes);
  }

  PMNode comment(String id, String text, {String author = 'Ana Souza'}) =>
      schema.node('comment', {
        'commentId': id,
        'author': author,
        'initials': 'AS',
        'date': '2026-12-01T10:00:00Z',
        'noteDoc': officeNewCommentContent(schema, text: text).toJSON(),
      });

  /// "O prazo [de entrega]¹ é curto [demais]²." com dois comentários.
  Uint8List created() => codec.exportDocument(
        schema.node('doc', null, Fragment.fromArray([
          schema.node('paragraph', null, Fragment.fromArray([
            schema.text('O prazo '),
            officeCommentRangeMarker(schema, '0', start: true),
            schema.text('de entrega'),
            officeCommentRangeMarker(schema, '0', start: false),
            comment('0', 'Confirmar com o setor.'),
            schema.text(' é curto '),
            officeCommentRangeMarker(schema, '1', start: true),
            schema.text('demais'),
            officeCommentRangeMarker(schema, '1', start: false),
            comment('1', 'Rever.\nSegunda linha.', author: 'Bruno Lima'),
            schema.text('.'),
          ])),
        ])),
      );

  test('documento novo grava comments.xml, marcadores e estilos', () {
    final bytes = created();
    final document = part(bytes, 'word/document.xml');
    expect(document, contains('<w:commentRangeStart w:id="0"/>'));
    expect(document, contains('<w:commentRangeEnd w:id="0"/>'));
    expect(document, contains('<w:commentReference w:id="1"/>'));
    expect(part(bytes, 'word/_rels/document.xml.rels'),
        contains('relationships/comments'));
    final xml = part(bytes, 'word/comments1.xml');
    expect(xml, contains('w:author="Ana Souza"'));
    expect(xml, contains('w:date="2026-12-01T10:00:00Z"'));
    expect(xml, contains('<w:annotationRef/>'));
    expect(xml, contains('Confirmar com o setor.'));
    expect(xml, contains('Segunda linha.'));
    expect(part(bytes, '[Content_Types].xml'), contains('comments+xml'));
    expect(part(bytes, 'word/styles.xml'), contains('w:styleId="CommentText"'));
    expect(DocxValidator.validate(bytes), isEmpty);
  });

  test('importa comentários como átomos com autor, data e texto', () {
    final snapshot = codec.import(created()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    final comments = officeCommentsIn(doc);
    expect(comments, hasLength(2));
    expect(comments.first.attrs['author'], 'Ana Souza');
    expect(comments.first.attrs['date'], '2026-12-01T10:00:00Z');
    expect(officeCommentText(comments.first), 'Confirmar com o setor.');
    expect(officeCommentText(comments.last), 'Rever.\nSegunda linha.');
    expect(snapshot.sourceMap['commentIds'], ['0', '1']);
  });

  test('round-trip intocado preserva comments.xml; apagar remove tudo', () {
    final snapshot = codec.import(created()).snapshot;
    final original = part(codec.export(snapshot), 'word/comments1.xml');
    final doc = PMNode.fromJSON(schema, snapshot.body);
    expect(part(codec.exportEdited(snapshot, doc), 'word/comments1.xml'),
        original);

    // Apaga SÓ o átomo do comentário 0: os marcadores dele saem no save.
    int? at;
    doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'comment' && node.attrs['commentId'] == '0') {
        at = pos;
      }
      return true;
    });
    final bytes =
        codec.exportEdited(snapshot, (Transform(doc)..delete(at!, at! + 1)).doc);
    final xml = part(bytes, 'word/comments1.xml');
    expect(xml, isNot(contains('Confirmar com o setor.')));
    expect(xml, contains('Rever.'));
    final document = part(bytes, 'word/document.xml');
    expect(document, isNot(contains('w:commentRangeStart w:id="0"')));
    expect(document, isNot(contains('w:commentRangeEnd w:id="0"')));
    expect(document, contains('w:commentRangeStart w:id="1"'));
    expect(DocxValidator.validate(bytes), isEmpty);
  });

  test('editar o texto regenera só aquele comentário', () {
    final snapshot = codec.import(created()).snapshot;
    final original = part(codec.export(snapshot), 'word/comments1.xml');
    final doc = PMNode.fromJSON(schema, snapshot.body);
    int? at;
    doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'comment' && node.attrs['commentId'] == '1') {
        at = pos;
      }
      return true;
    });
    final node = doc.nodeAt(at!)!;
    final tr = Transform(doc)
      ..setNodeMarkup(at!, null, {
        ...node.attrs,
        'noteDoc':
            officeNewCommentContent(schema, text: 'Texto revisto.').toJSON(),
      });
    final xml = part(codec.exportEdited(snapshot, tr.doc), 'word/comments1.xml');
    expect(xml, contains('Texto revisto.'));
    expect(xml, contains('w:author="Bruno Lima"'));
    final first = RegExp(r'<w:comment w:id="0".*?</w:comment>', dotAll: true)
        .firstMatch(original)!
        .group(0)!;
    expect(xml, contains(first), reason: 'o comentário 0 não foi tocado');
  });

  test('layout realça o trecho só com showComments', () {
    final doc = PMNode.fromJSON(schema, codec.import(created()).snapshot.body);
    List<LineSegment> segments(LayoutComposer composer) => [
          for (final fragment in composer.compose(doc).pages.single.fragments)
            if (fragment is BlockFragment)
              for (final line in fragment.lines) ...line.segments,
        ];
    final shown = segments(LayoutComposer(showComments: true));
    final highlighted = shown
        .where((s) =>
            s.style.backgroundColor == LayoutComposer.commentHighlightColor)
        .map((s) => s.text)
        .join();
    expect(highlighted, contains('entrega'));
    expect(highlighted, contains('demais'));
    expect(highlighted, isNot(contains('prazo')));
    expect(shown.where((s) => s.commentId != null).map((s) => s.commentId),
        ['0', '1']);

    final hidden = segments(LayoutComposer());
    expect(hidden.any((s) => s.style.backgroundColor != null), isFalse,
        reason: 'PDF sai sem marcação');
    expect(hidden.any((s) => s.commentId != null), isFalse);
  });

  group('editor', () {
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

    OfficeWordEditor mount(String text) => editor = OfficeWordEditor.mount(
          host: host,
          adapter: adapter,
          document: schema.node('doc', null, Fragment.from(
              schema.node('paragraph', null, Fragment.from(schema.text(text))))),
          schema: schema,
          options: const OfficeWordEditorOptions(userName: 'Carla Dias'),
        );

    test('inserir na seleção, editar, painel, excluir e desfazer', () {
      final e = mount('O prazo de entrega é curto.');
      // Seleciona "entrega" (posições 12..19).
      e.view.dispatch(e.state.tr
        ..setSelection(TextSelection.create(e.state.doc, 12, 19)));
      final id = officeInsertComment(e, text: 'Confirmar.');
      expect(id, '0');
      final list = officeCommentList(e);
      expect(list, hasLength(1));
      expect(list.single.author, 'Carla Dias');
      expect(list.single.initials, 'CD');
      expect(list.single.text, 'Confirmar.');
      expect(e.state.doc.textBetween(list.single.from, list.single.to),
          'entrega');
      expect(e.state.doc.textContent, 'O prazo de entrega é curto.');

      // Painel aberto com o cartão, e a marca projetada no texto.
      final pane = officeCommentsPane(e);
      expect(pane.isOpen, isTrue);
      final cards = host.querySelectorAll('.dq-office-comment-card');
      expect(cards, hasLength(1));
      expect(cards.single.textContent, contains('Carla Dias'));
      expect(host.querySelectorAll('.dq-office-comment-ref'), hasLength(1));

      expect(officeSetCommentText(e, id!, 'Confirmar com o setor.'), isTrue);
      expect(officeCommentList(e).single.text, 'Confirmar com o setor.');

      // Sem seleção, comenta a palavra do cursor.
      e.view.dispatch(e.state.tr
        ..setSelection(TextSelection.create(e.state.doc, 4)));
      final second = officeInsertComment(e, text: 'Qual?', openPane: false);
      expect(second, '1');
      final both = officeCommentList(e);
      expect(e.state.doc.textBetween(both.first.from, both.first.to), 'prazo');

      final bytes = e.exportDocx();
      final xml = part(bytes, 'word/comments1.xml');
      expect(xml, contains('w:author="Carla Dias"'));
      expect(xml, contains('Confirmar com o setor.'));
      expect(xml, contains('Qual?'));
      expect(DocxValidator.validate(bytes), isEmpty);

      expect(officeDeleteComment(e, '1'), isTrue);
      expect(officeCommentList(e).map((c) => c.commentId), ['0']);
      var hasMarker = false;
      e.state.doc.descendants((node, pos, parent, index) {
        if (officeCommentMarkerOf(node)?.id == '1') hasMarker = true;
        return true;
      });
      expect(hasMarker, isFalse);
      history.undo(e.view.state, e.view.dispatch);
      expect(officeCommentList(e), hasLength(2));

      expect(officeDeleteAllComments(e), 2);
      expect(officeCommentList(e), isEmpty);
      expect(e.state.doc.textContent, 'O prazo de entrega é curto.');
    });
  });
}
