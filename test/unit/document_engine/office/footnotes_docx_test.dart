import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);

  PMNode footnote(String id, String text) => schema.node('footnote', {
        'noteId': id,
        'noteDoc': officeNewFootnoteContent(schema, text: text).toJSON(),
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
            footnote('1', 'Lei nº 14.133, de 1º de abril de 2021.'),
            schema.text(' e o decreto'),
            footnote('2', 'Decreto municipal nº 100/2023.'),
            schema.text('.'),
          ]),
        ])),
      );

  test('documento novo grava footnotes.xml, relacionamento e estilos', () {
    final bytes = created();
    final document = part(bytes, 'word/document.xml');
    expect(RegExp('<w:footnoteReference').allMatches(document), hasLength(2));
    final rels = part(bytes, 'word/_rels/document.xml.rels');
    expect(rels, contains('relationships/footnotes'));
    final notes = part(bytes, 'word/footnotes1.xml');
    expect(notes, contains('w:type="separator"'));
    expect(notes, contains('Lei nº 14.133'));
    expect(notes, contains('<w:footnoteRef/>'));
    expect(part(bytes, '[Content_Types].xml'), contains('footnotes+xml'));
    final styles = part(bytes, 'word/styles.xml');
    expect(styles, contains('w:styleId="FootnoteText"'));
    expect(styles, contains('w:styleId="FootnoteReference"'));
  });

  test('importa as notas como átomos com o conteúdo dentro', () {
    final snapshot = codec.import(created()).snapshot;
    final notes = notesOf(snapshot);
    expect(notes, hasLength(2));
    expect(officeFootnoteText(notes[0]), 'Lei nº 14.133, de 1º de abril de 2021.');
    expect(officeFootnoteText(notes[1]), 'Decreto municipal nº 100/2023.');
    final content = officeFootnoteContent(notes[0]);
    var hasMarker = false;
    content.descendants((node, pos, parent, index) {
      if (officeIsFootnoteRefMarker(node)) hasMarker = true;
      return true;
    });
    expect(hasMarker, isTrue, reason: 'o número da nota (w:footnoteRef)');
    expect(snapshot.sourceMap['footnoteIds'], hasLength(2));
  });

  test('nota intocada volta byte a byte; editada é regenerada', () {
    final snapshot = codec.import(created()).snapshot;
    final originalNotes = part(codec.export(snapshot), 'word/footnotes1.xml');
    final doc = PMNode.fromJSON(schema, snapshot.body);

    // Sem edição: a parte não muda.
    final same = codec.exportEdited(snapshot, doc);
    expect(part(same, 'word/footnotes1.xml'), originalNotes);

    // Edita SÓ a segunda nota.
    final notes = <int>[];
    doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'footnote') notes.add(pos);
      return true;
    });
    final tr = Transform(doc);
    final second = doc.nodeAt(notes[1])!;
    tr.setNodeMarkup(notes[1], null, {
      ...second.attrs,
      'noteDoc': officeNewFootnoteContent(schema, text: 'Decreto revisado.')
          .toJSON(),
    });
    final edited = codec.exportEdited(snapshot, tr.doc);
    final xml = part(edited, 'word/footnotes1.xml');
    expect(xml, contains('Decreto revisado.'));
    expect(xml, isNot(contains('100/2023')));
    final firstOriginal = RegExp(r'<w:footnote w:id="1">.*?</w:footnote>')
        .firstMatch(originalNotes)!
        .group(0)!;
    expect(xml, contains(firstOriginal), reason: 'a nota 1 não foi tocada');
    final reimported = notesOf(codec.import(edited).snapshot);
    expect(reimported.map(officeFootnoteText),
        ['Lei nº 14.133, de 1º de abril de 2021.', 'Decreto revisado.']);
  });

  test('apagar a chamada apaga a nota do pacote', () {
    final snapshot = codec.import(created()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    int? first;
    doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'footnote') first ??= pos;
      return true;
    });
    final tr = Transform(doc)..delete(first!, first! + 1);
    final bytes = codec.exportEdited(snapshot, tr.doc);
    final xml = part(bytes, 'word/footnotes1.xml');
    expect(xml, isNot(contains('14.133')),
        reason: 'texto apagado não pode ficar escondido no arquivo');
    expect(xml, contains('100/2023'));
    expect(xml, contains('w:type="separator"'));
  });

  test('nota copiada ganha id próprio no save', () {
    final snapshot = codec.import(created()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    int? first;
    doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'footnote') first ??= pos;
      return true;
    });
    final copy = doc.nodeAt(first!)!;
    final tr = Transform(doc)..insert(doc.content.size - 1, copy);
    final bytes = codec.exportEdited(snapshot, tr.doc);
    final ids = RegExp(r'<w:footnoteReference[^>]*w:id="(-?\d+)"')
        .allMatches(part(bytes, 'word/document.xml'))
        .map((m) => m.group(1))
        .toList();
    expect(ids, hasLength(3));
    expect(ids.toSet(), hasLength(3));
    final notes = notesOf(codec.import(bytes).snapshot);
    expect(notes.map(officeFootnoteText).toList(), [
      'Lei nº 14.133, de 1º de abril de 2021.',
      'Decreto municipal nº 100/2023.',
      'Lei nº 14.133, de 1º de abril de 2021.',
    ]);
  });

  test('o PDF do backend desenha as notas', () {
    final snapshot = codec.import(created()).snapshot;
    final graph = LayoutComposer().compose(PMNode.fromJSON(schema, snapshot.body));
    expect(graph.pages.single.footnotes, hasLength(2));
    expect(OfficePdfService().fromSnapshot(snapshot).pageCount, 1);
  });

  group('corpus Apache POI', () {
    const base = '/Volumes/ssd_dock/MyProjectsDart/poe/referencias/poi/test-data';
    for (final name in const [
      'document/footnotes.docx',
      'document/table_footnotes.docx',
      'document/bug65649.docx',
      'integration/stress004.docx',
    ]) {
      final file = File('$base/$name');
      test(name, () {
        final bytes = file.readAsBytesSync();
        final references = RegExp('<w:footnoteReference')
            .allMatches(part(bytes, 'word/document.xml'))
            .length;
        final imported = codec.import(bytes).snapshot;
        final notes = notesOf(imported);
        expect(notes.length, references);
        final graph = LayoutComposer(
          sections: OfficeDocxCodec.pageSetupsOf(imported),
        ).compose(PMNode.fromJSON(schema, imported.body));
        final placed = graph.pages.fold<int>(
            0, (sum, page) => sum + page.footnotes.length);
        expect(placed, notes.map((n) => n.attrs['noteId']).toSet().length);
        // Round-trip sem edição: mesmas notas, mesmo texto.
        final again = codec.import(codec.exportEdited(
                imported, PMNode.fromJSON(schema, imported.body)))
            .snapshot;
        expect(notesOf(again).map(officeFootnoteText).toList(),
            notes.map(officeFootnoteText).toList());
      }, skip: file.existsSync() ? false : 'corpus POI ausente');
    }
  });
}
