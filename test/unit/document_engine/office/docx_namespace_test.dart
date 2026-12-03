@TestOn('vm')
library;

import 'dart:convert';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/ce_xml.dart';
import 'package:dart_quill/src/office/document/docx/namespaces.dart';
import 'package:dart_quill/src/office/document/docx/reader.dart';
import 'package:dart_quill/src/office/document/docx/writer.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';
import '../../../support/docx_namespace_fixture.dart';

void main() {
  for (final variant in ['q', 'ns0', 'default']) {
    test(
        '$variant namespace imports, preserves source and survives edited exports',
        () async {
      final source =
          docxNamespaceFixture(variant, defaultNamespace: variant == 'default');
      final schema = officeQuillSchema();
      final codec = OfficeDocxCodec(schema: schema);
      final snapshot = codec.import(source).snapshot;
      final asynchronous = (await codec.importAsync(source)).snapshot;
      expect(asynchronous.body, snapshot.body);
      final original = PMNode.fromJSON(schema, snapshot.body);
      expect(original.textContent, 'Prefixo alternativoSegunda linha');
      expect(original.child(0).attrs['style']['align'], 'center');
      expect(original.child(0).child(0).marks.map((mark) => mark.type.name),
          contains('bold'));
      expect(jsonEncode(original.toJSON()), contains('0070C0'));
      expect(codec.export(snapshot), source);
      final parsed = DocxReader.read(source);
      expect(parsed.styles.byId, isNotEmpty);
      expect(parsed.package.partBytes('word/document.xml'),
          ZipArchive.decodeBytes(source).readBytes('word/document.xml'));
      // Comparing against the normalized read view must not dirty the archive.
      expect(DocxWriter.write(parsed), source);
      expect(await DocxWriter.writeAsync(await DocxReader.readAsync(source)),
          source);
      final state = EditorState.create(EditorStateConfig(doc: original));
      final edited = (state.tr..insertText('EDITADO ', 1)).doc;
      for (final saved in [
        codec.exportEdited(snapshot, edited),
        codec.exportEditedFromDocx(source, snapshot.sourceMap, edited),
        await codec.exportEditedFromDocxAsync(
            source, snapshot.sourceMap, edited),
      ]) {
        final restored =
            PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
        expect(restored.textContent, edited.textContent);
        expect(restored.child(0).attrs['style']['align'], 'center');
        expect(restored.child(0).child(0).marks.map((mark) => mark.type.name),
            contains('bold'));
        final archive = ZipArchive.decodeBytes(saved);
        expect(archive.readBytes('customXml/opaque.xml'),
            ZipArchive.decodeBytes(source).readBytes('customXml/opaque.xml'));
        final root = XmlDocument.parse(archive.readString('word/document.xml')!)
            .rootElement;
        for (final node in [root, ...root.descendants]) {
          if (node.prefix == 'w')
            expect(node.namespaceUri, wordprocessingNamespace);
        }
      }
    });
  }

  test(
      'canonical XML stays verbatim and foreign w bindings keep their namespace',
      () {
    const canonical =
        '<w:document xmlns:w="$wordprocessingNamespace"><w:body/></w:document>';
    expect(normalizeWordprocessingNamespaces(canonical), canonical);
    const source =
        '<q:document xmlns:q="$wordprocessingNamespace" xmlns:w="urn:foreign" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" mc:Ignorable="w"><q:body><w:opaque w:val="q:literal"/><q:p xmlns:w="urn:other"><q:r><q:t>text w:body</q:t></q:r><w:extension/></q:p></q:body></q:document>';
    final normalized = normalizeWordprocessingNamespaces(source);
    final root = XmlDocument.parse(normalized).rootElement;
    expect(root.firstChild('w:body'), isNotNull);
    final opaque =
        root.descendants.firstWhere((node) => node.localName == 'opaque');
    expect(opaque.namespaceUri, 'urn:foreign');
    expect(opaque.attributes.single.value, 'q:literal');
    expect(
        root.resolvePrefix(root.getAttribute('mc:Ignorable')), 'urn:foreign');
    expect(
        root.descendants
            .firstWhere((node) => node.localName == 'extension')
            .namespaceUri,
        'urn:other');
    expect(root.text, 'text w:body');
  });

  test('empty body, attributes and quoted greater-than preserve valid envelope',
      () {
    for (final body in [
      '<w:body/>',
      '<w:body xml:space="preserve"></w:body>',
      '<w:body data="a>b"></w:body>'
    ]) {
      final source =
          '<w:document xmlns:w="$wordprocessingNamespace"><!-- <w:body> fake </w:body> -->$body</w:document>';
      final (prefix, suffix) = wordDocumentBodyEnvelope(source);
      final root = XmlDocument.parse(prefix + '<w:p/>' + suffix).rootElement;
      expect(root.firstChild('w:body')!.firstChild('w:p'), isNotNull);
      expect(root.children.whereType<XmlComment>().single.value,
          ' <w:body> fake </w:body> ');
    }
  });
}
