/// Notas de fim (`w:endnoteReference` + `endnotes.xml`): importação,
/// numeração própria, layout no fim do documento, edição e exportação.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);

  PMNode note(String id, String text, {bool endnote = false}) =>
      schema.node('footnote', {
        'noteId': id,
        'kind': endnote ? officeEndnoteKind : null,
        'noteDoc':
            officeNewFootnoteContent(schema, text: text, endnote: endnote)
                .toJSON(),
      });

  PMNode paragraph(List<PMNode> inline) =>
      schema.node('paragraph', null, Fragment.fromArray(inline));

  String part(Uint8List docx, String name) {
    final bytes = ZipArchive.decodeBytes(docx).readBytes(name);
    return bytes == null ? '' : utf8.decode(bytes);
  }

  List<PMNode> notesOf(OfficeDocumentSnapshot snapshot) =>
      officeFootnotesIn(PMNode.fromJSON(schema, snapshot.body));

  Uint8List created() => codec.exportDocument(
        schema.node('doc', null, Fragment.fromArray([
          paragraph([
            schema.text('Conforme a lei'),
            note('1', 'Nota de rodapé.'),
            schema.text(' e o edital'),
            note('e1', 'Primeira nota de fim.', endnote: true),
            schema.text(' e o termo'),
            note('e2', 'Segunda nota de fim.', endnote: true),
            schema.text('.'),
          ]),
        ])),
      );

  test('documento novo grava endnotes.xml, relacionamento e estilos', () {
    final bytes = created();
    final document = part(bytes, 'word/document.xml');
    expect(RegExp('<w:endnoteReference').allMatches(document), hasLength(2));
    expect(RegExp('<w:footnoteReference').allMatches(document), hasLength(1));
    expect(document, contains('w:rStyle w:val="EndnoteReference"'));
    final rels = part(bytes, 'word/_rels/document.xml.rels');
    expect(rels, contains('relationships/endnotes'));
    final notes = part(bytes, 'word/endnotes1.xml');
    expect(notes, startsWith('<?xml'));
    expect(notes, contains('<w:endnotes '));
    expect(notes, contains('<w:endnote w:type="separator" w:id="-1">'));
    expect(notes, contains('<w:endnoteRef/>'));
    expect(notes, contains('Primeira nota de fim.'));
    expect(notes, isNot(contains('Nota de rodapé.')));
    expect(part(bytes, 'word/footnotes1.xml'), contains('Nota de rodapé.'));
    expect(part(bytes, '[Content_Types].xml'), contains('endnotes+xml'));
    final styles = part(bytes, 'word/styles.xml');
    expect(styles, contains('w:styleId="EndnoteText"'));
    expect(styles, contains('w:styleId="EndnoteReference"'));
    expect(DocxValidator.validate(bytes), isEmpty);
  });

  test('importa as notas de fim como átomos do tipo endnote', () {
    final snapshot = codec.import(created()).snapshot;
    final notes = notesOf(snapshot);
    expect(notes, hasLength(3));
    expect(notes.map(officeIsEndnote), [false, true, true]);
    expect(notes[1].attrs['noteId'], 'e1');
    expect(officeNoteXmlId(notes[1]), '1');
    expect(officeFootnoteText(notes[2]), 'Segunda nota de fim.');
    expect(snapshot.sourceMap['endnoteIds'], hasLength(2));
    final labels = officeFootnoteLabels(
        PMNode.fromJSON(schema, snapshot.body),
        endnoteNumbering:
            OfficeDocxCodec.endnoteNumberingOf(snapshot));
    expect(notes.map((n) => labels.entries
        .firstWhere((e) => e.key.attrs['noteId'] == n.attrs['noteId'])
        .value), ['1', 'i', 'ii']);
  });

  test('round-trip: intocada volta igual; apagar a chamada tira a nota', () {
    final snapshot = codec.import(created()).snapshot;
    final original = part(codec.export(snapshot), 'word/endnotes1.xml');
    final doc = PMNode.fromJSON(schema, snapshot.body);
    expect(part(codec.exportEdited(snapshot, doc), 'word/endnotes1.xml'),
        original);

    int? firstEnd;
    doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'footnote' && officeIsEndnote(node)) {
        firstEnd ??= pos;
      }
      return true;
    });
    final tr = Transform(doc)..delete(firstEnd!, firstEnd! + 1);
    final bytes = codec.exportEdited(snapshot, tr.doc);
    final xml = part(bytes, 'word/endnotes1.xml');
    expect(xml, isNot(contains('Primeira nota de fim.')));
    expect(xml, contains('Segunda nota de fim.'));
    expect(part(bytes, 'word/footnotes1.xml'), contains('Nota de rodapé.'));
    expect(DocxValidator.validate(bytes), isEmpty);
  });

  test('endnotePr do arquivo define a numeração', () {
    final bytes = created();
    final archive = ZipArchive.decodeBytes(bytes);
    final settings = utf8.decode(archive.readBytes('word/settings1.xml')!);
    final patched = settings.replaceFirst('</w:settings>',
        '<w:endnotePr><w:numFmt w:val="decimal"/><w:numStart w:val="5"/>'
            '</w:endnotePr></w:settings>');
    archive.setFile('word/settings1.xml', utf8.encode(patched));
    final snapshot = codec.import(archive.encode()).snapshot;
    final numbering = OfficeDocxCodec.endnoteNumberingOf(snapshot);
    expect(numbering.format, 'decimal');
    expect(numbering.label(0), '5');
  });

  test('layout: notas de fim depois do corpo, não no pé da página', () {
    final doc = PMNode.fromJSON(schema, codec.import(created()).snapshot.body);
    final graph = LayoutComposer().compose(doc);
    final page = graph.pages.single;
    expect(page.footnotes, hasLength(1));
    expect(page.endnotes, hasLength(2));
    expect(page.endnotes.map((n) => n.label), ['i', 'ii']);
    final bodyBottom = page.fragments
        .map((f) => f.yTwips + f.heightTwips)
        .reduce((a, b) => a > b ? a : b);
    expect(page.endnoteSeparatorYTwips, greaterThanOrEqualTo(bodyBottom));
    expect(page.endnotes.first.yTwips, lessThan(page.footnotes.first.yTwips),
        reason: 'as notas de fim seguem o texto; as de rodapé ficam no pé');
  });

  test('layout: muitas notas de fim transbordam para páginas novas', () {
    final doc = schema.node('doc', null, Fragment.fromArray([
      paragraph([
        schema.text('Texto'),
        for (var i = 1; i <= 90; i++)
          note('e$i', 'Nota de fim número $i com algum texto.', endnote: true),
      ]),
    ]));
    final graph = LayoutComposer().compose(doc);
    expect(graph.pages.length, greaterThan(1));
    final placed =
        graph.pages.fold<int>(0, (sum, page) => sum + page.endnotes.length);
    expect(placed, greaterThanOrEqualTo(90));
    expect(graph.pages.skip(1).every((p) => !p.signature.startsFreshBlock),
        isTrue,
        reason: 'página de transbordo das notas não é ponto de retomada');
    for (final page in graph.pages) {
      for (final area in page.endnotes) {
        expect(area.yTwips + area.heightTwips,
            lessThanOrEqualTo(page.setup.contentHeightTwips));
      }
    }
  });

  test('PDF desenha as notas de fim', () {
    final snapshot = codec.import(created()).snapshot;
    expect(OfficePdfService().fromSnapshot(snapshot).pageCount, 1);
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

    test('inserir nota de fim: numeração romana, área no fim e export', () {
      final e = editor = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: schema.node('doc', null, Fragment.fromArray([
          paragraph([schema.text('Prazo'), note('1', 'rodapé')]),
        ])),
        schema: schema,
      );
      e.view.dispatch(e.state.tr
        ..setSelection(TextSelection.create(e.state.doc, 6)));
      final id = officeInsertEndnote(e, text: 'Fonte: IBGE.', enterEditing: false);
      expect(id, 'e1');
      final ends = officeEndnoteList(e);
      expect(ends.single.label, 'i');
      expect(ends.single.text, 'Fonte: IBGE.');
      expect(officeFootnoteList(e).single.label, '1');
      final area = host.querySelector('.dq-office-endnotes');
      expect(area, isNotNull);
      expect(area!.textContent, contains('Fonte: IBGE.'));
      final ref = host
          .querySelectorAll('.dq-office-footnote-ref')
          .firstWhere((r) => r.getAttribute('data-footnote-id') == 'e1');
      expect(ref.textContent, 'i');

      // Edição in-place pela mesma sessão das notas de rodapé.
      expect(e.footnoteSession.enter('e1'), isTrue);
      final view = e.footnoteSession.noteView!;
      view.dispatch(view.state.tr.insertText(' Atualizado.'));
      e.footnoteSession.exit();
      expect(officeEndnoteList(e).single.text, 'Fonte: IBGE. Atualizado.');

      final bytes = e.exportDocx();
      expect(part(bytes, 'word/document.xml'),
          contains('<w:endnoteReference w:id="1"/>'));
      expect(part(bytes, 'word/endnotes1.xml'), contains('Atualizado.'));
    });
  });
}
