/// Geração de documento a partir de MODELO, sem editor: snapshot (ou DOCX)
/// + valores → DOCX preenchido.
///
/// É o caminho do servidor ou de um job: o new_sali guarda o modelo de ETP
/// como JSON, recebe os dados do processo e produz o `.docx`/PDF final sem
/// montar UI. O writer é o preservador de sempre: só os parágrafos que
/// tinham lacunas são regenerados; o resto do pacote volta byte a byte.
library;

import 'dart:typed_data';

import '../model/index.dart';
import 'docx_codec.dart';
import 'schema.dart';
import 'snapshot.dart';
import 'template_fields.dart';

/// O snapshot com corpo, cabeçalhos e rodapés preenchidos.
///
/// O [OfficeDocumentSnapshot.sourceMap] é mantido: é ele que deixa o
/// exportador reaproveitar o XML original dos blocos sem lacunas.
OfficeDocumentSnapshot officeFillTemplateSnapshot(
  OfficeDocumentSnapshot snapshot,
  Map<String, String> values, {
  Schema? schema,
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  OfficeTemplateMissing missing = OfficeTemplateMissing.keep,
}) {
  final resolved = schema ?? officeQuillSchema();
  Map<String, dynamic> fill(Map<String, dynamic> json) {
    final doc = PMNode.fromJSON(resolved, json);
    final filled =
        officeFillTemplate(doc, values, syntax: syntax, missing: missing);
    return identical(filled, doc)
        ? json
        : (filled.toJSON() as Map).cast<String, dynamic>();
  }

  Map<String, Map<String, dynamic>> fillRegions(
          Map<String, Map<String, dynamic>> regions) =>
      {for (final entry in regions.entries) entry.key: fill(entry.value)};

  return OfficeDocumentSnapshot(
    documentId: snapshot.documentId,
    schemaVersion: snapshot.schemaVersion,
    revision: snapshot.revision,
    body: fill(snapshot.body),
    headers: fillRegions(snapshot.headers),
    footers: fillRegions(snapshot.footers),
    footnotes: fillRegions(snapshot.footnotes),
    endnotes: snapshot.endnotes,
    comments: snapshot.comments,
    textBoxes: snapshot.textBoxes,
    resources: snapshot.resources,
    sourceMap: snapshot.sourceMap,
    interop: snapshot.interop,
  );
}

/// Preenche o modelo e devolve o `.docx`.
///
/// [template] é um snapshot AUTOCONTIDO (importado com
/// `includePackageResources: true`, ou reaberto de JSON).
Uint8List officeFillTemplateToDocx(
  OfficeDocumentSnapshot template,
  Map<String, String> values, {
  Schema? schema,
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  OfficeTemplateMissing missing = OfficeTemplateMissing.keep,
}) {
  final resolved = schema ?? officeQuillSchema();
  final filled = officeFillTemplateSnapshot(template, values,
      schema: resolved, syntax: syntax, missing: missing);
  Map<String, PMNode> changed(Map<String, Map<String, dynamic>> before,
          Map<String, Map<String, dynamic>> after) =>
      {
        for (final entry in after.entries)
          if (!identical(entry.value, before[entry.key]))
            entry.key: PMNode.fromJSON(resolved, entry.value),
      };
  return OfficeDocxCodec(schema: resolved).exportEdited(
    template,
    PMNode.fromJSON(resolved, filled.body),
    headers: changed(template.headers, filled.headers),
    footers: changed(template.footers, filled.footers),
  );
}

/// Atalho para DOCX → DOCX: importa o modelo e preenche.
Uint8List officeFillDocxTemplate(
  Uint8List templateDocx,
  Map<String, String> values, {
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  OfficeTemplateMissing missing = OfficeTemplateMissing.keep,
}) {
  final schema = officeQuillSchema();
  final template = OfficeDocxCodec(schema: schema)
      .import(templateDocx, documentId: 'template')
      .snapshot;
  return officeFillTemplateToDocx(template, values,
      schema: schema, syntax: syntax, missing: missing);
}
