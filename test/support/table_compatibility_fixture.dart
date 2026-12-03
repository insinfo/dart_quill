import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/ce_opc.dart';
import 'package:dart_quill/src/office/document/docx/reader.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';

/// A document with no tables: insertion must use document settings, not look
/// for the mode on an existing table. Null exercises Word's implicit mode 12.
Uint8List tableCompatibilityFixture(int? mode) {
  final schema = officeQuillSchema();
  final bytes = OfficeDocxCodec(schema: schema).exportDocument(schema.node(
      'doc', null, Fragment.from([schema.node('paragraph')])));
  final file = DocxReader.read(bytes);
  final rel = file.package.relationshipsFor(file.mainPartName)
      .firstOfType(RelType.settings)!;
  final part = file.package.resolveTarget(file.mainPartName, rel.target);
  final zip = ZipArchive.decodeBytes(bytes);
  final xml = zip.readString(part)!;
  zip.setFile(part, utf8.encode(mode == null
      ? xml.replaceFirst(RegExp(r'<w:compat>.*?</w:compat>'), '')
      : xml.replaceFirst('w:val="15"', 'w:val="$mode"')));
  return zip.encode();
}
