/// Apoio comum aos testes da importação de `.doc`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/src/office/ce_xml.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';

/// Fixture binária de `test/assets/doc/` (amostras do Apache POI,
/// Apache-2.0 — proveniência em `THIRD_PARTY.md`).
Uint8List docFixture(String name) =>
    File('test/assets/doc/$name').readAsBytesSync();

/// Parte XML [name] de um pacote DOCX, ou `null`.
String? docxPart(Uint8List docx, String name) =>
    ZipArchive.decodeBytes(docx).readString(name);

/// Nomes das partes de um pacote DOCX.
List<String> docxPartNames(Uint8List docx) =>
    ZipArchive.decodeBytes(docx).entryNames;

/// Bytes da parte [name] de um pacote DOCX.
Uint8List? docxBytes(Uint8List docx, String name) =>
    ZipArchive.decodeBytes(docx).readBytes(name);

XmlElement docxRoot(Uint8List docx, String name) =>
    XmlDocument.parse(docxPart(docx, name)!).rootElement;

/// Texto de um `w:p` (ou de qualquer contêiner) como o usuário o vê: `w:t`,
/// `w:tab` → `\t`, sem o código dos campos (`w:instrText`) nem o conteúdo
/// de caixas de texto.
String paragraphText(XmlElement p) {
  final b = StringBuffer();
  void walk(XmlElement el) {
    for (final child in el.childElements) {
      switch (child.qname) {
        case 'w:t':
          b.write(child.text);
        case 'w:tab':
          b.write('\t');
        case 'w:txbxContent' || 'w:instrText':
          break;
        default:
          walk(child);
      }
    }
  }

  walk(p);
  return b.toString();
}

/// Parágrafos (em ordem de documento) de [root], sem os de caixas de texto.
List<XmlElement> paragraphsOf(XmlElement root) => [
      for (final p in root.descendantsNamed('w:p'))
        if (!_insideTextBox(p)) p,
    ];

bool _insideTextBox(XmlElement p) {
  var node = p.parent;
  while (node is XmlElement) {
    if (node.qname == 'w:txbxContent') return true;
    node = node.parent;
  }
  return false;
}

/// Diretório `resources/` do checkout (o worktree pode estar aninhado
/// dentro dele), ou `null` quando os documentos de produção não existem.
Directory? findResourcesDirectory() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 8; i++) {
    final candidate = Directory('${dir.path}/resources');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}
