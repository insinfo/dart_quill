/// Notas de rodapé — numeração e utilitários compartilhados pelo compositor,
/// pelo codec DOCX e pelo editor.
///
/// A nota é um átomo inline `footnote` cujo conteúdo é um `doc` PM em
/// `attrs.noteDoc`. O NÚMERO não é gravado em lugar nenhum: é a ordem da
/// chamada no documento, formatada por [OfficeFootnoteNumbering] — inserir
/// uma nota no meio renumera as seguintes, como no Word.
library;

import '../model/index.dart';

/// Nome do nó no schema.
const String officeFootnoteNodeName = 'footnote';

/// Valor de `attrs.kind` de uma NOTA DE FIM (`w:endnoteReference` +
/// `endnotes.xml`). Nota de fim é o mesmo átomo da nota de rodapé — muda só
/// onde o texto é desenhado (no fim do documento), a numeração (própria,
/// romanos minúsculos por padrão) e as partes do pacote.
const String officeEndnoteKind = 'endnote';

/// O átomo é uma nota de FIM?
bool officeIsEndnote(PMNode note) => note.attrs['kind'] == officeEndnoteKind;

/// O `w:id` OOXML do átomo. Notas de fim carregam o prefixo `e` no modelo
/// (`e3`): os ids de `footnotes.xml` e `endnotes.xml` são espaços distintos,
/// mas no editor o `noteId` é a chave ÚNICA da sessão de edição e da área
/// projetada.
String officeNoteXmlId(PMNode note) {
  final id = '${note.attrs['noteId'] ?? ''}';
  return officeIsEndnote(note) && id.startsWith('e') ? id.substring(1) : id;
}

/// Numeração padrão das notas de fim no Word (i, ii, iii...).
const OfficeFootnoteNumbering officeDefaultEndnoteNumbering =
    OfficeFootnoteNumbering(format: 'lowerRoman');

/// Formato de numeração das notas (`w:footnotePr/w:numFmt` + `w:numStart`).
final class OfficeFootnoteNumbering {
  const OfficeFootnoteNumbering({this.format = 'decimal', this.start = 1});

  /// `decimal`, `lowerRoman`, `upperRoman`, `lowerLetter`, `upperLetter` ou
  /// `chicago` (* † ‡ §, depois dobrados). Outro valor cai em `decimal`.
  final String format;
  final int start;

  /// Lê o JSON gravado em `resources.settings['footnotePr']`.
  factory OfficeFootnoteNumbering.fromJson(Object? json,
      {String defaultFormat = 'decimal'}) {
    if (json is! Map) return OfficeFootnoteNumbering(format: defaultFormat);
    final start = json['start'];
    return OfficeFootnoteNumbering(
      format:
          json['format'] is String ? json['format'] as String : defaultFormat,
      start: start is num ? start.toInt() : int.tryParse('$start') ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {'format': format, 'start': start};

  /// Rótulo da nota de ordem [ordinal] (0 = primeira nota numerada).
  String label(int ordinal) {
    final value = start + ordinal;
    switch (format) {
      case 'lowerRoman':
        return _roman(value).toLowerCase();
      case 'upperRoman':
        return _roman(value);
      case 'lowerLetter':
        return _letter(value);
      case 'upperLetter':
        return _letter(value).toUpperCase();
      case 'chicago':
        const symbols = ['*', '†', '‡', '§'];
        if (value < 1) return '$value';
        final symbol = symbols[(value - 1) % symbols.length];
        return symbol * ((value - 1) ~/ symbols.length + 1);
      default:
        return '$value';
    }
  }

  static String _roman(int value) {
    if (value <= 0 || value >= 4000) return '$value';
    const numerals = [
      (1000, 'M'), (900, 'CM'), (500, 'D'), (400, 'CD'), (100, 'C'),
      (90, 'XC'), (50, 'L'), (40, 'XL'), (10, 'X'), (9, 'IX'), (5, 'V'),
      (4, 'IV'), (1, 'I'),
    ];
    final out = StringBuffer();
    var rest = value;
    for (final (amount, symbol) in numerals) {
      while (rest >= amount) {
        out.write(symbol);
        rest -= amount;
      }
    }
    return out.toString();
  }

  /// a..z, depois aa..zz (convenção do Word, não base 26).
  static String _letter(int value) {
    if (value <= 0) return '$value';
    final letter = String.fromCharCode(0x61 + (value - 1) % 26);
    return letter * ((value - 1) ~/ 26 + 1);
  }

  @override
  bool operator ==(Object other) =>
      other is OfficeFootnoteNumbering &&
      other.format == format &&
      other.start == start;

  @override
  int get hashCode => Object.hash(format, start);
}

final Expando<List<PMNode>> _footnotesCache = Expando('officeFootnotes');

/// As notas de rodapé dentro de [node], em ordem de documento.
///
/// Nós PM são imutáveis, então o resultado é memorizado por instância: um
/// documento de 140 páginas recomposto a cada tecla só percorre de novo o
/// bloco editado.
List<PMNode> officeFootnotesIn(PMNode node) {
  final cached = _footnotesCache[node];
  if (cached != null) return cached;
  final List<PMNode> result;
  if (node.type.name == officeFootnoteNodeName) {
    result = [node];
  } else if (node.isLeaf || node.isText) {
    result = const [];
  } else {
    final found = <PMNode>[];
    for (var i = 0; i < node.childCount; i++) {
      found.addAll(officeFootnotesIn(node.child(i)));
    }
    result = found.isEmpty ? const [] : List.unmodifiable(found);
  }
  _footnotesCache[node] = result;
  return result;
}

/// A nota consome número? (`customMark` = símbolo próprio, sem número.)
bool officeFootnoteIsNumbered(PMNode footnote) {
  final custom = footnote.attrs['customMark'];
  return custom != true && custom != 'true' && custom != '1';
}

/// Rótulo de cada nota de [doc], por identidade do nó. Notas com marca
/// personalizada ficam com rótulo vazio (o símbolo é o texto seguinte).
/// Notas de rodapé e notas de fim têm contagens independentes.
Map<PMNode, String> officeFootnoteLabels(
  PMNode doc, {
  OfficeFootnoteNumbering numbering = const OfficeFootnoteNumbering(),
  OfficeFootnoteNumbering endnoteNumbering = officeDefaultEndnoteNumbering,
}) {
  final labels = Map<PMNode, String>.identity();
  var ordinal = 0;
  var endOrdinal = 0;
  for (final note in officeFootnotesIn(doc)) {
    if (!officeFootnoteIsNumbered(note)) {
      labels[note] = '';
    } else if (officeIsEndnote(note)) {
      labels[note] = endnoteNumbering.label(endOrdinal++);
    } else {
      labels[note] = numbering.label(ordinal++);
    }
  }
  return labels;
}

/// O conteúdo da nota como documento PM. Um `noteDoc` ausente ou corrompido
/// vira uma nota vazia — nunca uma exceção no meio da paginação.
PMNode officeFootnoteContent(PMNode footnote) {
  final schema = footnote.type.schema;
  final raw = footnote.attrs['noteDoc'];
  if (raw is Map) {
    try {
      final doc = PMNode.fromJSON(schema, Map<String, dynamic>.from(raw));
      if (doc.type.name == 'doc' && doc.childCount > 0) return doc;
    } catch (_) {
      // cai no documento vazio abaixo
    }
  }
  return officeNewFootnoteContent(schema, endnote: officeIsEndnote(footnote));
}

/// A nota recém-criada: o número da nota (`w:footnoteRef`) seguido de um
/// espaço, num parágrafo "Texto de nota de rodapé" — o que o Word insere.
PMNode officeNewFootnoteContent(Schema schema,
    {String text = '', bool endnote = false}) {
  return schema.node('doc', null, Fragment.from(schema.node(
    'paragraph',
    {
      'word': {'styleId': endnote ? 'EndnoteText' : 'FootnoteText'},
      'style': {
        'sizePt': 10.0,
        'spaceBeforeTwips': 0,
        'spaceAfterTwips': 0,
        'lineTwips': 240,
        'lineRule': 'auto',
      },
    },
    Fragment.fromArray([
      officeFootnoteRefMarker(schema, endnote: endnote),
      schema.text(' $text'),
    ]),
  )));
}

/// O marcador `w:footnoteRef` / `w:endnoteRef` (o número no início da
/// nota).
PMNode officeFootnoteRefMarker(Schema schema, {bool endnote = false}) {
  final qname = endnote ? 'w:endnoteRef' : 'w:footnoteRef';
  return schema.node('opaqueInline', {
    'insert': {
      'qname': qname,
      'officeXml': '<$qname/>',
      'runContent': true,
    }
  });
}

/// O átomo é o marcador do número dentro da nota?
bool officeIsFootnoteRefMarker(PMNode node) {
  if (node.type.name != 'opaqueInline') return false;
  final insert = node.attrs['insert'];
  return insert is Map &&
      (insert['qname'] == 'w:footnoteRef' || insert['qname'] == 'w:endnoteRef');
}

/// O átomo é o marcador `w:endnoteRef` (número dentro de uma nota de fim)?
bool officeIsEndnoteRefMarker(PMNode node) {
  if (node.type.name != 'opaqueInline') return false;
  final insert = node.attrs['insert'];
  return insert is Map && insert['qname'] == 'w:endnoteRef';
}

/// Texto plano da nota (busca, contagem de palavras, APIs).
String officeFootnoteText(PMNode footnote) {
  final doc = officeFootnoteContent(footnote);
  return [
    for (var i = 0; i < doc.childCount; i++) doc.child(i).textContent,
  ].join('\n').trim();
}

/// Um `noteId` livre em [doc] (inteiros, como o `w:id` do OOXML). Com
/// [endnote], o id de uma nota de FIM (`e<n>`, contado só entre elas).
String officeNextFootnoteId(PMNode doc, {bool endnote = false}) {
  var max = 0;
  for (final note in officeFootnotesIn(doc)) {
    if (officeIsEndnote(note) != endnote) continue;
    final id = int.tryParse(officeNoteXmlId(note));
    if (id != null && id > max) max = id;
  }
  return endnote ? 'e${max + 1}' : '${max + 1}';
}
