import 'dart:convert';
import 'dart:typed_data';
import 'package:dart_quill/src/office/document/docx/namespaces.dart';
import 'package:dart_quill/src/office/document/docx/reader.dart';

Uint8List docxNamespaceFixture(String prefix, {bool defaultNamespace = false}) {
  final archive = DocxReader.createEmpty().package.archive;
  final tag = defaultNamespace ? '' : '$prefix:';
  final binding = defaultNamespace ? 'xmlns' : 'xmlns:$prefix';
  archive.setFile('word/document.xml',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<${tag}document $binding="$wordprocessingNamespace" xmlns:k="$wordprocessingNamespace"><!-- <w:body> fake </w:body> -->
<${tag}body xml:space="preserve"><${tag}p><${tag}pPr><${tag}jc k:val="center"/></${tag}pPr><${tag}r><${tag}rPr><${tag}b/><${tag}color k:val="0070C0"/></${tag}rPr><${tag}t>Prefixo alternativo</${tag}t></${tag}r></${tag}p><${tag}p><${tag}r><${tag}t>Segunda linha</${tag}t></${tag}r></${tag}p><${tag}sectPr><${tag}pgSz k:w="11906" k:h="16838"/></${tag}sectPr></${tag}body></${tag}document>'''));
  final styles = archive.readString('word/styles.xml')!;
  archive.setFile(
      'word/styles.xml',
      utf8.encode(styles
          .replaceAll('xmlns:w=', 'xmlns:s=')
          .replaceAll('<w:', '<s:')
          .replaceAll('</w:', '</s:')
          .replaceAll(' w:', ' s:')));
  archive.setFile('customXml/opaque.xml',
      utf8.encode('<x xmlns="urn:opaque">w:body stays text</x>'));
  return archive.encode();
}
