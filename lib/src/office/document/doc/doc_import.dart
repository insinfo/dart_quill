/// Pontos de entrada da importação de `.doc` (reexportados por
/// `package:dart_quill/dart_quill_doc.dart`).
library;

import 'dart:typed_data';

import 'doc_to_docx.dart';
import 'poifs/header_block.dart';
import 'poifs/poifs_file_system.dart';

/// `true` quando [bytes] é um contêiner OLE2 (assinatura `D0 CF 11 E0 A1 B1
/// 1A E1`) com o stream `WordDocument` — isto é, um `.doc` do Word 97–2003
/// (ou um Word 6/95 gravado em OLE2, que [convertDocToDocx] recusa com
/// `DocErrorKind.legacyWordVersion`).
///
/// Não lança: bytes truncados ou corrompidos devolvem `false`.
bool isLegacyWordDocument(Uint8List bytes) {
  if (!hasOle2Magic(bytes)) return false;
  try {
    return POIFSFileSystem.open(bytes).hasEntry('WordDocument');
  } on Object {
    return false;
  }
}

/// Converte um `.doc` (Word 97–2003) em DOCX.
///
/// O resultado traz os bytes do DOCX e a lista de avisos com o que não foi
/// convertido ou foi aproximado (nada é descartado em silêncio).
///
/// Lança `DocConversionException` quando o arquivo é criptografado, é de
/// uma versão anterior ao Word 97, não é um documento do Word ou está
/// corrompido.
DocToDocxResult convertDocToDocx(Uint8List bytes) => convertHwpfToDocx(bytes);
