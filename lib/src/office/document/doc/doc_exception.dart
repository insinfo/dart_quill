/// Erros da importação de `.doc` (Word 97–2003).
library;

/// Motivo pelo qual um arquivo não pôde ser convertido.
enum DocErrorKind {
  /// Não é um documento OLE2 do Word (ex.: DOCX, RTF, planilha XLS).
  notWordDocument,

  /// Documento protegido por senha para abrir (RC4/CryptoAPI ou XOR).
  encrypted,

  /// Word 6.0/95 ou anterior (nFib < 106), que tem outro layout de FIB.
  legacyWordVersion,

  /// Estrutura binária inválida ou truncada.
  corrupt,
}

/// Falha ao converter um `.doc`.
class DocConversionException implements Exception {
  final DocErrorKind kind;
  final String message;

  const DocConversionException(this.kind, this.message);

  @override
  String toString() => 'DocConversionException(${kind.name}): $message';
}
