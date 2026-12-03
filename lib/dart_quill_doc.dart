/// Importação de documentos binários do Word 97–2003 (`.doc`).
///
/// Conversor em Dart puro (VM e web, sem dependências novas) do formato
/// binário MS-DOC para DOCX. A leitura do contêiner OLE2 e do modelo HWPF é
/// um port do Apache POI (POIFS/HWPF, Apache-2.0); a saída é um pacote
/// WordprocessingML que o importador DOCX do editor já entende:
///
/// ```dart
/// import 'package:dart_quill/dart_quill_doc.dart';
/// import 'package:dart_quill/dart_quill_office.dart';
///
/// if (isLegacyWordDocument(bytes)) {
///   final result = convertDocToDocx(bytes);
///   for (final warning in result.warnings) print(warning);
///   final imported = OfficeDocxCodec(schema: officeQuillSchema())
///       .import(result.docx);
/// }
/// ```
///
/// Erros (arquivo criptografado, Word 6/95, arquivo que não é do Word ou
/// corrompido) saem como [DocConversionException] com [DocErrorKind].
library;

export 'src/office/document/doc/doc_exception.dart'
    show DocConversionException, DocErrorKind;
export 'src/office/document/doc/doc_import.dart'
    show convertDocToDocx, isLegacyWordDocument;
export 'src/office/document/doc/doc_to_docx.dart' show DocToDocxResult;
