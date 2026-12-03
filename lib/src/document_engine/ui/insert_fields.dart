/// Inserir → Texto → "Data e Hora" e "Campo" — a lógica, sem DOM.
///
/// Um campo do Word é uma SEQUÊNCIA de marcadores de run (`begin`, a
/// instrução, `separate`, o resultado em cache, `end`). A forma criada aqui
/// é a MESMA que a importação produz (`docx_codec.appendRunMarker`): cada
/// marcador é um `opaqueInline` com o `officeXml` verbatim do
/// `w:fldChar`/`w:instrText`, e o resultado é TEXTO comum entre `separate` e
/// `end`, com as marcas do cursor. É isso que faz a exportação devolver um
/// campo que o Word reconhece (e atualiza com F9), e o que deixa o
/// compositor resolver PAGE/NUMPAGES por página.
///
/// O resultado em cache é calculado aqui quando há como: DATE/TIME pelo
/// formatador de imagem de data do Word ([officeFormatWordDate]), as
/// propriedades do documento pelo [OfficeFieldDocumentInfo] registrado no
/// controlador, NUMWORDS/NUMCHARS contando o corpo e PAGE/NUMPAGES/
/// SECTIONPAGES com um valor provisório da paginação corrente (o compositor
/// os resolve por página).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../../office/ce_xml.dart' show XmlDocument, XmlEscape;
import '../../office/document/zip/zip_archive.dart';
import '../model/index.dart';
import '../office/snapshot.dart';
import 'controller.dart';
import 'table_formula.dart' show officeFormatFormula;

// ---------------------------------------------------------------------------
// Formatador de imagem de data/hora (`\@`) em pt-BR
// ---------------------------------------------------------------------------

const officePtBrMonths = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];
const officePtBrMonthsShort = [
  'jan',
  'fev',
  'mar',
  'abr',
  'mai',
  'jun',
  'jul',
  'ago',
  'set',
  'out',
  'nov',
  'dez',
];

/// Índice = `DateTime.weekday % 7` (domingo primeiro).
const officePtBrWeekdays = [
  'domingo',
  'segunda-feira',
  'terça-feira',
  'quarta-feira',
  'quinta-feira',
  'sexta-feira',
  'sábado',
];
const officePtBrWeekdaysShort = [
  'dom',
  'seg',
  'ter',
  'qua',
  'qui',
  'sex',
  'sáb',
];

/// Os formatos da lista "Formatos disponíveis" do diálogo Data e Hora do
/// Word em Português (Brasil), na mesma ordem. Texto literal vai entre
/// aspas simples, exatamente como o Word grava no `\@`.
const officeDateTimeFormats = [
  'dd/MM/yyyy',
  "dddd, d' de 'MMMM' de 'yyyy",
  "d' de 'MMMM' de 'yyyy",
  'dd/MM/yy',
  'yyyy-MM-dd',
  'd-MMM-yy',
  'dd.MM.yyyy',
  'MMM. d, yy',
  "d' de 'MMMM' de 'yy",
  "MMMM' de 'yy",
  'MMM-yy',
  'dd/MM/yyyy HH:mm',
  'dd/MM/yyyy HH:mm:ss',
  'HH:mm',
  'HH:mm:ss',
];

String _two(int value) => value.toString().padLeft(2, '0');

/// Formata [value] com a imagem de data/hora do Word ([picture], o
/// argumento de `\@`), em pt-BR.
///
/// * `d`/`dd` dia (com zero), `ddd`/`dddd` dia da semana abreviado/completo;
/// * `M`/`MM` mês, `MMM`/`MMMM` nome do mês abreviado/completo (maiúsculo:
///   `m` minúsculo é MINUTO, como no Word);
/// * `yy` ano com dois dígitos, `yyyy` com quatro;
/// * `H`/`HH` hora 0–23, `h`/`hh` hora 1–12; `m`/`mm` minuto; `s`/`ss`
///   segundo;
/// * `AM/PM`, `am/pm`, `A/P`, `a/p` o designador de 12 horas;
/// * texto entre aspas simples é literal (`''` dentro dele é um apóstrofo);
///   qualquer outro caractere (`/`, `-`, `.`, `,`, `:`, espaço…) passa como
///   está.
String officeFormatWordDate(DateTime value, String picture) {
  final out = StringBuffer();
  var i = 0;
  int run(String char) {
    var j = i;
    while (j < picture.length && picture[j] == char) {
      j++;
    }
    return j - i;
  }

  int runIgnoreCase(String lower) {
    var j = i;
    while (j < picture.length && picture[j].toLowerCase() == lower) {
      j++;
    }
    return j - i;
  }

  while (i < picture.length) {
    final char = picture[i];
    if (char == "'") {
      // Literal até a próxima aspa simples; '' dentro do literal = '.
      i++;
      while (i < picture.length) {
        if (picture[i] == "'") {
          if (i + 1 < picture.length && picture[i + 1] == "'") {
            out.write("'");
            i += 2;
            continue;
          }
          i++;
          break;
        }
        out.write(picture[i]);
        i++;
      }
      continue;
    }
    final rest = picture.substring(i);
    if (rest.startsWith('AM/PM') || rest.startsWith('am/pm')) {
      final upper = rest.startsWith('AM');
      final pm = value.hour >= 12;
      out.write(upper ? (pm ? 'PM' : 'AM') : (pm ? 'pm' : 'am'));
      i += 5;
      continue;
    }
    if (rest.startsWith('A/P') || rest.startsWith('a/p')) {
      final upper = rest.startsWith('A');
      final pm = value.hour >= 12;
      out.write(upper ? (pm ? 'P' : 'A') : (pm ? 'p' : 'a'));
      i += 3;
      continue;
    }
    switch (char) {
      case 'd' || 'D':
        final n = runIgnoreCase('d');
        out.write(switch (n) {
          1 => '${value.day}',
          2 => _two(value.day),
          3 => officePtBrWeekdaysShort[value.weekday % 7],
          _ => officePtBrWeekdays[value.weekday % 7],
        });
        i += n;
      case 'M':
        final n = run('M');
        out.write(switch (n) {
          1 => '${value.month}',
          2 => _two(value.month),
          3 => officePtBrMonthsShort[value.month - 1],
          _ => officePtBrMonths[value.month - 1],
        });
        i += n;
      case 'y' || 'Y':
        final n = runIgnoreCase('y');
        out.write(n <= 2
            ? _two(value.year % 100)
            : value.year.toString().padLeft(4, '0'));
        i += n;
      case 'H':
        final n = run('H');
        out.write(n == 1 ? '${value.hour}' : _two(value.hour));
        i += n;
      case 'h':
        final n = run('h');
        final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
        out.write(n == 1 ? '$hour' : _two(hour));
        i += n;
      case 'm':
        final n = run('m');
        out.write(n == 1 ? '${value.minute}' : _two(value.minute));
        i += n;
      case 's' || 'S':
        final n = runIgnoreCase('s');
        out.write(n == 1 ? '${value.second}' : _two(value.second));
        i += n;
      default:
        out.write(char);
        i++;
    }
  }
  return out.toString();
}

/// Se a imagem só tem componentes de HORA (nenhum d/M/y fora de literais).
/// É o que decide entre `TIME` e `DATE` ao inserir com atualização
/// automática, como faz o Word.
bool officeDatePictureIsTimeOnly(String picture) {
  var literal = false;
  for (var i = 0; i < picture.length; i++) {
    final char = picture[i];
    if (char == "'") {
      literal = !literal;
      continue;
    }
    if (literal) continue;
    if ('dDMyY'.contains(char)) return false;
  }
  return true;
}

/// A instrução que o diálogo Data e Hora grava: `DATE \@ "dd/MM/yyyy"`
/// (ou `TIME \@ "HH:mm"` para um formato só de hora).
String officeDateTimeInstruction(String picture) =>
    '${officeDatePictureIsTimeOnly(picture) ? 'TIME' : 'DATE'} '
    '\\@ "$picture"';

// ---------------------------------------------------------------------------
// Instrução de campo
// ---------------------------------------------------------------------------

/// Uma instrução de campo decomposta: `DATE \@ "dd/MM/yyyy" \* Upper`.
class OfficeFieldInstruction {
  const OfficeFieldInstruction({
    required this.command,
    this.arguments = const [],
    this.datePicture,
    this.numericPicture,
    this.formats = const [],
    this.flags = const [],
  });

  /// Primeira palavra, em maiúsculas (`DATE`, `PAGE`…).
  final String command;

  /// Argumentos posicionais (sem aspas), ex.: `TITLE "Novo título"`.
  final List<String> arguments;

  /// Argumento de `\@`.
  final String? datePicture;

  /// Argumento de `\#`.
  final String? numericPicture;

  /// Argumentos de `\*` (`Upper`, `ROMAN`, `MERGEFORMAT`…), na ordem.
  final List<String> formats;

  /// Outras chaves sem argumento conhecidas (`\p`, `\h`…), sem a barra.
  final List<String> flags;
}

List<String> _fieldTokens(String code) {
  final tokens = <String>[];
  var i = 0;
  while (i < code.length) {
    final char = code[i];
    if (char.trim().isEmpty) {
      i++;
      continue;
    }
    if (char == '"') {
      final buffer = StringBuffer();
      i++;
      while (i < code.length && code[i] != '"') {
        // `\"` e `\\` são os escapes de uma string de campo do Word.
        if (code[i] == '\\' &&
            i + 1 < code.length &&
            (code[i + 1] == '"' || code[i + 1] == '\\')) {
          buffer.write(code[i + 1]);
          i += 2;
          continue;
        }
        buffer.write(code[i]);
        i++;
      }
      i++; // aspas de fechamento
      tokens.add('\u0000$buffer'); // marca: veio entre aspas
      continue;
    }
    final start = i;
    if (char == '\\') {
      // Uma chave: barra + UM caractere (`\@`, `\*`, `\#`, `\p`…).
      i += math.min(2, code.length - i);
      tokens.add(code.substring(start, i));
      continue;
    }
    while (i < code.length && code[i].trim().isNotEmpty && code[i] != '"') {
      i++;
    }
    tokens.add(code.substring(start, i));
  }
  return tokens;
}

String _unquote(String token) =>
    token.startsWith('\u0000') ? token.substring(1) : token;

/// Decompõe a instrução [code] de um campo.
OfficeFieldInstruction officeParseFieldInstruction(String code) {
  final tokens = _fieldTokens(code.trim());
  if (tokens.isEmpty) return const OfficeFieldInstruction(command: '');
  final command = _unquote(tokens.first).toUpperCase();
  final arguments = <String>[];
  final formats = <String>[];
  final flags = <String>[];
  String? datePicture, numericPicture;
  for (var i = 1; i < tokens.length; i++) {
    final token = tokens[i];
    if (!token.startsWith('\\')) {
      arguments.add(_unquote(token));
      continue;
    }
    final key = token.length > 1 ? token[1] : '';
    String? next() => i + 1 < tokens.length && !tokens[i + 1].startsWith('\\')
        ? _unquote(tokens[++i])
        : null;
    switch (key) {
      case '@':
        datePicture = next() ?? datePicture;
      case '#':
        numericPicture = next() ?? numericPicture;
      case '*':
        final value = next();
        if (value != null) formats.add(value);
      default:
        flags.add(key);
    }
  }
  return OfficeFieldInstruction(
    command: command,
    arguments: arguments,
    datePicture: datePicture,
    numericPicture: numericPicture,
    formats: formats,
    flags: flags,
  );
}

// ---------------------------------------------------------------------------
// Formatos gerais (`\*`)
// ---------------------------------------------------------------------------

/// Algarismos romanos (`\* ROMAN`); 0 e negativos ficam em arábico.
String officeRomanNumeral(int value) {
  if (value <= 0) return '$value';
  const table = [
    (1000, 'M'),
    (900, 'CM'),
    (500, 'D'),
    (400, 'CD'),
    (100, 'C'),
    (90, 'XC'),
    (50, 'L'),
    (40, 'XL'),
    (10, 'X'),
    (9, 'IX'),
    (5, 'V'),
    (4, 'IV'),
    (1, 'I'),
  ];
  final out = StringBuffer();
  var rest = value;
  for (final (amount, numeral) in table) {
    while (rest >= amount) {
      out.write(numeral);
      rest -= amount;
    }
  }
  return out.toString();
}

/// `\* ALPHABETIC` do Word: 1 → A … 26 → Z, 27 → AA, 28 → BB, 53 → AAA.
String officeAlphabeticNumeral(int value) {
  if (value <= 0) return '$value';
  final letter = String.fromCharCode(0x41 + (value - 1) % 26);
  return letter * ((value - 1) ~/ 26 + 1);
}

String _firstCap(String value) {
  final index = value.indexOf(RegExp(r'\p{L}', unicode: true));
  if (index < 0) return value;
  return value.substring(0, index) +
      value[index].toUpperCase() +
      value.substring(index + 1);
}

String _caps(String value) => value.replaceAllMapped(
    RegExp(r'(^|[\s\-])(\p{L})', unicode: true),
    (m) => '${m[1]}${m[2]!.toUpperCase()}');

/// Aplica os formatos gerais `\*` a [value], na ordem.
///
/// Numéricos (`ARABIC`, `ROMAN`, `roman`, `ALPHABETIC`, `alphabetic`) só
/// valem quando o valor é inteiro; de caixa (`Upper`, `Lower`, `FirstCap`,
/// `Caps`) valem para qualquer texto. `MERGEFORMAT`/`CHARFORMAT` não mudam o
/// texto.
String officeApplyFieldFormats(String value, List<String> formats) {
  var result = value;
  for (final format in formats) {
    final number = int.tryParse(result.trim());
    switch (format) {
      case 'ROMAN' when number != null:
        result = officeRomanNumeral(number);
      case 'roman' when number != null:
        result = officeRomanNumeral(number).toLowerCase();
      case 'ALPHABETIC' when number != null:
        result = officeAlphabeticNumeral(number);
      case 'alphabetic' when number != null:
        result = officeAlphabeticNumeral(number).toLowerCase();
      case 'Arabic' || 'ARABIC' || 'arabic' when number != null:
        result = '$number';
      default:
        switch (format.toLowerCase()) {
          case 'upper':
            result = result.toUpperCase();
          case 'lower':
            result = result.toLowerCase();
          case 'firstcap':
            result = _firstCap(result);
          case 'caps':
            result = _caps(result.toLowerCase());
        }
    }
  }
  return result;
}

// ---------------------------------------------------------------------------
// Propriedades do documento
// ---------------------------------------------------------------------------

/// As propriedades que os campos de informação do documento e do usuário
/// leem (`docProps/core.xml` + as opções do usuário).
///
/// O controlador não expõe o pacote do DOCX aberto, então quem abre o
/// documento registra as propriedades com [officeSetFieldDocumentInfo] —
/// por exemplo `OfficeFieldDocumentInfo.fromDocx(bytes)` logo depois de
/// abrir o arquivo. Sem registro, só FILENAME tem valor (o nome corrente).
class OfficeFieldDocumentInfo {
  const OfficeFieldDocumentInfo({
    this.title,
    this.subject,
    this.author,
    this.keywords,
    this.comments,
    this.lastSavedBy,
    this.created,
    this.saved,
    this.printed,
    this.fileName,
    this.userName,
    this.userInitials,
    this.userAddress,
  });

  final String? title, subject, author, keywords, comments, lastSavedBy;
  final DateTime? created, saved, printed;

  /// Nome do arquivo COM extensão (FILENAME).
  final String? fileName;
  final String? userName, userInitials, userAddress;

  /// Lê o `docProps/core.xml`. XML inválido devolve propriedades vazias.
  factory OfficeFieldDocumentInfo.fromCoreXml(String xml, {String? fileName}) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(xml);
    } catch (_) {
      return OfficeFieldDocumentInfo(fileName: fileName);
    }
    String? value(String localName) {
      for (final element in document.rootElement.descendants) {
        if (element.localName == localName) {
          final text = element.text.trim();
          return text.isEmpty ? null : text;
        }
      }
      return null;
    }

    DateTime? date(String localName) {
      final text = value(localName);
      return text == null ? null : DateTime.tryParse(text)?.toLocal();
    }

    return OfficeFieldDocumentInfo(
      title: value('title'),
      subject: value('subject'),
      author: value('creator'),
      keywords: value('keywords'),
      comments: value('description'),
      lastSavedBy: value('lastModifiedBy'),
      created: date('created'),
      saved: date('modified'),
      printed: date('lastPrinted'),
      fileName: fileName,
    );
  }

  /// As propriedades de um snapshot importado com as partes do pacote
  /// (`includePackageResources: true`); null quando não há `core.xml`.
  static OfficeFieldDocumentInfo? fromSnapshot(OfficeDocumentSnapshot snapshot,
      {String? fileName}) {
    for (final part in snapshot.resources.opaqueParts) {
      if (part['uri'] == 'docProps/core.xml' && part['data'] is String) {
        return OfficeFieldDocumentInfo.fromCoreXml(part['data'] as String,
            fileName: fileName);
      }
    }
    return null;
  }

  /// As propriedades de um `.docx`; null quando não há `core.xml` ou os
  /// bytes não são um ZIP.
  static OfficeFieldDocumentInfo? fromDocx(Uint8List bytes,
      {String? fileName}) {
    try {
      final xml = ZipArchive.decodeBytes(bytes).readString('docProps/core.xml');
      return xml == null
          ? null
          : OfficeFieldDocumentInfo.fromCoreXml(xml, fileName: fileName);
    } on FormatException {
      return null;
    }
  }

  /// Copia trocando só o que foi informado.
  OfficeFieldDocumentInfo copyWith({
    String? title,
    String? subject,
    String? author,
    String? keywords,
    String? comments,
    String? lastSavedBy,
    DateTime? created,
    DateTime? saved,
    DateTime? printed,
    String? fileName,
    String? userName,
    String? userInitials,
    String? userAddress,
  }) =>
      OfficeFieldDocumentInfo(
        title: title ?? this.title,
        subject: subject ?? this.subject,
        author: author ?? this.author,
        keywords: keywords ?? this.keywords,
        comments: comments ?? this.comments,
        lastSavedBy: lastSavedBy ?? this.lastSavedBy,
        created: created ?? this.created,
        saved: saved ?? this.saved,
        printed: printed ?? this.printed,
        fileName: fileName ?? this.fileName,
        userName: userName ?? this.userName,
        userInitials: userInitials ?? this.userInitials,
        userAddress: userAddress ?? this.userAddress,
      );
}

final Expando<OfficeFieldDocumentInfo> _documentInfo =
    Expando('officeFieldDocumentInfo');

/// Registra (ou limpa, com null) as propriedades que os campos do
/// controlador [c] leem.
void officeSetFieldDocumentInfo(
        OfficeWordController c, OfficeFieldDocumentInfo? info) =>
    _documentInfo[c] = info;

/// As propriedades registradas para [c]; FILENAME cai no nome corrente do
/// documento quando o registro não o traz.
OfficeFieldDocumentInfo officeFieldDocumentInfo(OfficeWordController c) {
  final info = _documentInfo[c] ?? const OfficeFieldDocumentInfo();
  if (info.fileName != null) return info;
  String? base;
  try {
    base = c.documentBaseName;
  } catch (_) {/* controlador sem nome */}
  return base == null || base.isEmpty
      ? info
      : info.copyWith(fileName: '$base.docx');
}

// ---------------------------------------------------------------------------
// Catálogo do diálogo Campo
// ---------------------------------------------------------------------------

/// Que propriedades o diálogo Campo oferece para o campo.
enum OfficeFieldKind { date, text, number }

class OfficeFieldDefinition {
  const OfficeFieldDefinition(
      this.name, this.category, this.kind, this.description);
  final String name, category, description;
  final OfficeFieldKind kind;
}

const officeFieldCategories = [
  'Data e Hora',
  'Informações do Documento',
  'Numeração',
  'Informações do Usuário',
];

const officeFieldCatalog = [
  OfficeFieldDefinition('CREATEDATE', 'Data e Hora', OfficeFieldKind.date,
      'A data de criação do documento'),
  OfficeFieldDefinition(
      'DATE', 'Data e Hora', OfficeFieldKind.date, 'A data de hoje'),
  OfficeFieldDefinition('PRINTDATE', 'Data e Hora', OfficeFieldKind.date,
      'A data em que o documento foi impresso pela última vez'),
  OfficeFieldDefinition('SAVEDATE', 'Data e Hora', OfficeFieldKind.date,
      'A data em que o documento foi salvo pela última vez'),
  OfficeFieldDefinition(
      'TIME', 'Data e Hora', OfficeFieldKind.date, 'A hora atual'),
  OfficeFieldDefinition('AUTHOR', 'Informações do Documento',
      OfficeFieldKind.text, 'O nome do autor do documento'),
  OfficeFieldDefinition('COMMENTS', 'Informações do Documento',
      OfficeFieldKind.text, 'Os comentários das propriedades do documento'),
  OfficeFieldDefinition('FILENAME', 'Informações do Documento',
      OfficeFieldKind.text, 'O nome do arquivo do documento'),
  OfficeFieldDefinition('KEYWORDS', 'Informações do Documento',
      OfficeFieldKind.text, 'As palavras-chave do documento'),
  OfficeFieldDefinition('LASTSAVEDBY', 'Informações do Documento',
      OfficeFieldKind.text, 'O nome de quem salvou o documento por último'),
  OfficeFieldDefinition('NUMCHARS', 'Informações do Documento',
      OfficeFieldKind.number, 'O número de caracteres do documento'),
  OfficeFieldDefinition('NUMPAGES', 'Informações do Documento',
      OfficeFieldKind.number, 'O número de páginas do documento'),
  OfficeFieldDefinition('NUMWORDS', 'Informações do Documento',
      OfficeFieldKind.number, 'O número de palavras do documento'),
  OfficeFieldDefinition('SUBJECT', 'Informações do Documento',
      OfficeFieldKind.text, 'O assunto do documento'),
  OfficeFieldDefinition('TITLE', 'Informações do Documento',
      OfficeFieldKind.text, 'O título do documento'),
  OfficeFieldDefinition(
      'PAGE', 'Numeração', OfficeFieldKind.number, 'O número da página atual'),
  OfficeFieldDefinition('SECTION', 'Numeração', OfficeFieldKind.number,
      'O número da seção atual'),
  OfficeFieldDefinition('SECTIONPAGES', 'Numeração', OfficeFieldKind.number,
      'O número de páginas da seção'),
  OfficeFieldDefinition('USERADDRESS', 'Informações do Usuário',
      OfficeFieldKind.text, 'O endereço do usuário'),
  OfficeFieldDefinition('USERINITIALS', 'Informações do Usuário',
      OfficeFieldKind.text, 'As iniciais do usuário'),
  OfficeFieldDefinition('USERNAME', 'Informações do Usuário',
      OfficeFieldKind.text, 'O nome do usuário'),
];

OfficeFieldDefinition? officeFieldDefinition(String name) {
  final upper = name.toUpperCase();
  for (final field in officeFieldCatalog) {
    if (field.name == upper) return field;
  }
  return null;
}

/// A imagem padrão de um campo de data sem `\@` (pt-BR).
String officeDefaultDatePicture(String command) => switch (command) {
      'DATE' => 'dd/MM/yyyy',
      'TIME' => 'HH:mm',
      _ => 'dd/MM/yyyy HH:mm:ss',
    };

// ---------------------------------------------------------------------------
// Resultado em cache
// ---------------------------------------------------------------------------

int _bodyWordCount(PMNode doc, {bool characters = false}) {
  final text = doc.textBetween(0, doc.content.size,
      blockSeparator: '\n', leafText: (_) => ' ');
  return characters
      ? text.replaceAll(RegExp(r'\s'), '').runes.length
      : RegExp(r'\S+').allMatches(text).length;
}

({int page, int pages, int section, int sectionPages}) _pagination(
    OfficeWordController c) {
  try {
    if (!c.viewReady) return (page: 1, pages: 1, section: 1, sectionPages: 1);
    final graph = c.view.pageGraph;
    final pages = graph.pages.length < 1 ? 1 : graph.pages.length;
    // No cabeçalho/rodapé a página não é a do cursor do corpo; o compositor
    // resolve PAGE por página de qualquer forma.
    final inBody = identical(c.activeView, c.view);
    final pageIndex =
        inBody ? graph.positionMap.pageOf(c.view.state.selection.from) : 0;
    final section = c.sectionIndexOfPage(pageIndex);
    var sectionPages = pages;
    if (section != null) {
      sectionPages = 0;
      for (var i = 0; i < graph.pages.length; i++) {
        if (c.sectionIndexOfPage(i) == section) sectionPages++;
      }
    }
    return (
      page: pageIndex + 1,
      pages: pages,
      section: (section ?? 0) + 1,
      sectionPages: sectionPages < 1 ? 1 : sectionPages,
    );
  } catch (_) {
    return (page: 1, pages: 1, section: 1, sectionPages: 1);
  }
}

/// O resultado que o Word mostraria para a instrução [code], ou null para
/// um campo que este editor não sabe calcular (fica sem cache até o Word
/// atualizá-lo).
///
/// PAGE, NUMPAGES e SECTIONPAGES devolvem o valor da paginação corrente — um
/// valor PROVISÓRIO: o compositor os resolve por página.
String? officeFieldResult(OfficeWordController c, String code,
    {DateTime? now}) {
  final field = officeParseFieldInstruction(code);
  final info = officeFieldDocumentInfo(c);
  final at = now ?? DateTime.now();
  String? text(String? value) =>
      field.arguments.isNotEmpty ? field.arguments.first : (value ?? '');
  String date(DateTime? value) => value == null
      ? ''
      : officeFormatWordDate(
          value, field.datePicture ?? officeDefaultDatePicture(field.command));
  String number(int value) => field.numericPicture == null
      ? '$value'
      : officeFormatFormula(value, field.numericPicture!);

  final String? raw = switch (field.command) {
    'DATE' || 'TIME' => date(at),
    // Um documento novo foi criado e está sendo salvo nesta sessão.
    'CREATEDATE' => date(info.created ?? at),
    'SAVEDATE' => date(info.saved ?? at),
    'PRINTDATE' => date(info.printed),
    'AUTHOR' => text(info.author),
    'TITLE' => text(info.title),
    'SUBJECT' => text(info.subject),
    'KEYWORDS' => text(info.keywords),
    'COMMENTS' => text(info.comments),
    'LASTSAVEDBY' => text(info.lastSavedBy),
    'FILENAME' => info.fileName ?? '',
    'USERNAME' => text(info.userName),
    'USERINITIALS' => text(info.userInitials),
    'USERADDRESS' => text(info.userAddress),
    'NUMWORDS' => number(_bodyWordCount(c.view.state.doc)),
    'NUMCHARS' => number(_bodyWordCount(c.view.state.doc, characters: true)),
    'PAGE' => number(_pagination(c).page),
    'NUMPAGES' => number(_pagination(c).pages),
    'SECTION' => number(_pagination(c).section),
    'SECTIONPAGES' => number(_pagination(c).sectionPages),
    _ => null,
  };
  return raw == null ? null : officeApplyFieldFormats(raw, field.formats);
}

// ---------------------------------------------------------------------------
// Inserção
// ---------------------------------------------------------------------------

/// A sequência de runs de um campo: begin, instrução, separate, [result]
/// (texto com [marks]) e end — a forma da importação DOCX.
Fragment officeFieldFragment(
    Schema schema, String instruction, String result, List<Mark> marks) {
  final type = schema.nodes['opaqueInline']!;
  final code = instruction.trim();
  final command = officeParseFieldInstruction(code).command;
  PMNode marker(String qname, String xml,
          {required String fieldMarker, String? fieldCommand}) =>
      type.create(
        {
          'insert': {
            'qname': qname,
            'officeXml': xml,
            'runContent': true,
            'fieldMarker': fieldMarker,
            if (fieldCommand != null) 'fieldCommand': fieldCommand,
          }
        },
        null,
        marks,
      );
  return Fragment.from([
    marker('w:fldChar', '<w:fldChar w:fldCharType="begin"/>',
        fieldMarker: 'begin'),
    marker(
        'w:instrText',
        '<w:instrText xml:space="preserve"> ${XmlEscape.text(code)} '
            '</w:instrText>',
        fieldMarker: 'instruction'),
    marker('w:fldChar', '<w:fldChar w:fldCharType="separate"/>',
        fieldMarker: 'separate',
        fieldCommand: command.isEmpty ? null : command),
    if (result.isNotEmpty) schema.text(result, marks),
    marker('w:fldChar', '<w:fldChar w:fldCharType="end"/>', fieldMarker: 'end'),
  ]);
}

/// Insere no cursor o campo com a instrução [instruction] (ex.:
/// `DATE \@ "dd/MM/yyyy"`), substituindo a seleção.
///
/// [result] é o resultado em cache; omitido, é calculado por
/// [officeFieldResult] (vazio quando o campo não é calculável aqui).
/// Devolve false quando nada foi inserido (instrução vazia).
bool officeInsertField(OfficeWordController c, String instruction,
    {String? result, DateTime? now}) {
  final code = instruction.trim();
  if (code.isEmpty || c.schema.nodes['opaqueInline'] == null) return false;
  c.syncSelection();
  final cached = result ?? officeFieldResult(c, code, now: now) ?? '';
  final state = c.activeView.state;
  final marks = state.selection.empty
      ? (state.storedMarks ?? state.selection.fromRes.marks())
      : state.doc.resolve(state.selection.from + 1).marks();
  final field = officeFieldFragment(c.schema, code, cached, marks);
  c.dispatch(state.tr..replaceSelection(Slice(field, 0, 0)));
  return true;
}

/// "Data e Hora" do Word: insere a data/hora [now] (padrão: agora) com a
/// imagem [picture].
///
/// Sem [update], é TEXTO puro com as marcas do cursor. Com [update]
/// ("Atualizar automaticamente"), é o campo `DATE \@ "<picture>"` (ou
/// `TIME`, para um formato só de hora) com o texto como resultado em cache.
void officeInsertDateTime(OfficeWordController c, String picture,
    {bool update = false, DateTime? now}) {
  final text = officeFormatWordDate(now ?? DateTime.now(), picture);
  if (update) {
    officeInsertField(c, officeDateTimeInstruction(picture), result: text);
    return;
  }
  if (text.isEmpty) return;
  c.syncSelection();
  c.dispatch(c.activeView.state.tr.insertText(text));
}
