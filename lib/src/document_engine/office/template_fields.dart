/// Campos variáveis de MODELO — órgão, número do processo, data, objeto…
///
/// Um modelo de ETP, TR, ofício ou decreto é um documento comum com lacunas
/// nomeadas. Esta camada encontra as lacunas e as preenche, no corpo e nos
/// cabeçalhos/rodapés, sem tocar na formatação ao redor.
///
/// Duas formas de lacuna são reconhecidas, porque os modelos chegam de dois
/// jeitos:
///
/// 1. **Marcadores de texto** — `{{orgao}}`, `{{numero_processo}}`. É o que
///    quem escreve o modelo digita no Word ou no próprio editor; sobrevive a
///    qualquer conversão (DOCX, `.doc`, colar, Delta) porque é só texto. Os
///    delimitadores são configuráveis ([OfficeTemplateSyntax]).
/// 2. **Campos do Word** `MERGEFIELD`/`DOCVARIABLE` — modelos de mala direta
///    já existentes. O nome vem da instrução do campo e o preenchimento
///    troca o RESULTADO do campo, mantendo o campo em si.
///
/// O marcador pode atravessar runs com formatações diferentes
/// (`{{` em negrito, `orgao}}` normal — acontece quando o Word fragmenta o
/// texto por revisão ortográfica): a busca opera sobre o texto do parágrafo
/// inteiro e o valor herda as marcas do PRIMEIRO caractere do marcador.
///
/// ```dart
/// final campos = officeTemplateFieldNames(doc); // {orgao, numero_processo}
/// final preenchido = officeFillTemplate(doc, {
///   'orgao': 'Secretaria Municipal de Administração',
///   'numero_processo': '12.345/2026',
/// });
/// ```
///
/// No editor, `OfficeWordEditor.fillTemplateFields` aplica o mesmo
/// preenchimento ao corpo (desfazível) e às regiões.
library;

import '../layout/footnotes.dart';
import '../model/index.dart';
import '../transform/index.dart';

/// Delimitadores e regra de nome dos marcadores de texto.
final class OfficeTemplateSyntax {
  const OfficeTemplateSyntax({
    this.open = '{{',
    this.close = '}}',
    this.namePattern = r'[A-Za-zÀ-ÿ_][A-Za-zÀ-ÿ0-9_.\-]*',
  });

  /// `{{nome}}` — o padrão.
  static const OfficeTemplateSyntax braces = OfficeTemplateSyntax();

  /// `«nome»` — a forma que o Word mostra para campos de mala direta, e que
  /// muitos modelos antigos digitam como texto.
  static const OfficeTemplateSyntax guillemets =
      OfficeTemplateSyntax(open: '«', close: '»');

  /// `[[nome]]`.
  static const OfficeTemplateSyntax brackets =
      OfficeTemplateSyntax(open: '[[', close: ']]');

  final String open;
  final String close;

  /// Expressão regular (sem âncoras) de um nome válido. Espaços ao redor do
  /// nome dentro dos delimitadores são tolerados (`{{ orgao }}`).
  final String namePattern;

  RegExp get _regex => RegExp(
      '${RegExp.escape(open)}\\s*($namePattern)\\s*${RegExp.escape(close)}');

  /// O marcador de um nome, para inserir num documento.
  String marker(String name) => '$open$name$close';
}

/// De onde veio uma ocorrência.
enum OfficeTemplateFieldKind {
  /// Marcador de texto (`{{nome}}`).
  placeholder,

  /// Campo do Word (`MERGEFIELD`/`DOCVARIABLE`): a faixa é o RESULTADO.
  wordField,
}

/// Uma lacuna encontrada no documento.
final class OfficeTemplateField {
  const OfficeTemplateField({
    required this.name,
    required this.from,
    required this.to,
    required this.kind,
    required this.text,
  });

  final String name;

  /// Faixa no documento (posições PM). Para [OfficeTemplateFieldKind.wordField]
  /// cobre só o resultado visível do campo.
  final int from;
  final int to;
  final OfficeTemplateFieldKind kind;

  /// O texto atual da faixa (`{{orgao}}` ou o resultado do campo).
  final String text;

  @override
  String toString() => 'OfficeTemplateField($name, $kind, $from-$to)';
}

/// O que fazer com uma lacuna sem valor em [officeFillTemplate].
enum OfficeTemplateMissing {
  /// Mantém o marcador (o modelo continua editável) — padrão.
  keep,

  /// Remove o marcador (texto vazio).
  remove,

  /// Lança [OfficeTemplateMissingValues] com todos os nomes sem valor.
  error,
}

/// Lançada por [OfficeTemplateMissing.error].
final class OfficeTemplateMissingValues implements Exception {
  const OfficeTemplateMissingValues(this.names);

  final Set<String> names;

  @override
  String toString() =>
      'OfficeTemplateMissingValues: sem valor para ${names.join(', ')}';
}

/// Todas as lacunas de [doc], na ordem do documento.
List<OfficeTemplateField> officeFindTemplateFields(
  PMNode doc, {
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  bool includeWordFields = true,
}) {
  final result = <OfficeTemplateField>[];
  final regex = syntax._regex;
  doc.descendants((node, pos, parent, index) {
    if (!node.isTextblock) return true;
    _scanTextblock(node, pos + 1, regex, includeWordFields, result);
    return false;
  });
  return result;
}

/// Os nomes distintos das lacunas de [doc] (e das [extra] raízes, como
/// cabeçalhos/rodapés), na ordem em que aparecem pela primeira vez.
List<String> officeTemplateFieldNames(
  PMNode doc, {
  Iterable<PMNode> extra = const [],
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  bool includeWordFields = true,
}) {
  final names = <String>{};
  for (final root in [doc, ...extra]) {
    // O texto das notas de rodapé faz parte do modelo ("Processo nº
    // {{processo}}" numa nota é comum em ofícios).
    for (final tree in [
      root,
      for (final note in officeFootnotesIn(root)) officeFootnoteContent(note),
    ]) {
      for (final field in officeFindTemplateFields(tree,
          syntax: syntax, includeWordFields: includeWordFields)) {
        names.add(field.name);
      }
    }
  }
  return names.toList();
}

/// Aplica o preenchimento a uma [Transform] já existente (o caminho do
/// editor: a transação inteira vira UM passo de desfazer). Devolve quantas
/// lacunas foram preenchidas.
int officeFillTemplateInto(
  Transform tr,
  Map<String, String> values, {
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  OfficeTemplateMissing missing = OfficeTemplateMissing.keep,
  bool includeWordFields = true,
}) {
  final fields = officeFindTemplateFields(tr.doc,
      syntax: syntax, includeWordFields: includeWordFields);
  if (missing == OfficeTemplateMissing.error) {
    final absent = {
      for (final name in officeTemplateFieldNames(tr.doc,
          syntax: syntax, includeWordFields: includeWordFields))
        if (!values.containsKey(name)) name
    };
    if (absent.isNotEmpty) throw OfficeTemplateMissingValues(absent);
  }
  var filled = 0;
  // Notas de rodapé primeiro: trocar o atributo não desloca posições.
  final notes = <int>[];
  tr.doc.descendants((node, pos, parent, index) {
    if (node.type.name == officeFootnoteNodeName) notes.add(pos);
    return true;
  });
  for (final pos in notes) {
    final note = tr.doc.nodeAt(pos)!;
    final inner = Transform(officeFootnoteContent(note));
    final count = officeFillTemplateInto(inner, values,
        syntax: syntax, missing: missing, includeWordFields: includeWordFields);
    if (count == 0) continue;
    tr.setNodeAttribute(pos, 'noteDoc', inner.doc.toJSON());
    filled += count;
  }
  // De trás para frente: cada substituição não desloca as anteriores.
  for (final field in fields.reversed) {
    final value = values[field.name] ??
        (missing == OfficeTemplateMissing.remove ? '' : null);
    if (value == null) continue;
    final marks = tr.doc.resolve(field.from + 1).marks();
    final content = _valueNodes(tr.doc.type.schema, value, marks);
    if (content.isEmpty) {
      tr.delete(field.from, field.to);
    } else {
      tr.replaceWith(field.from, field.to, Fragment.fromArray(content));
    }
    filled++;
  }
  return filled;
}

/// Versão pura: devolve o documento preenchido (o original não muda).
PMNode officeFillTemplate(
  PMNode doc,
  Map<String, String> values, {
  OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  OfficeTemplateMissing missing = OfficeTemplateMissing.keep,
  bool includeWordFields = true,
}) {
  final tr = Transform(doc);
  officeFillTemplateInto(tr, values,
      syntax: syntax, missing: missing, includeWordFields: includeWordFields);
  return tr.doc;
}

// ---------------------------------------------------------------------------

/// O valor como nós inline: quebras de linha viram `hardBreak` quando o
/// schema tem o nó (um endereço em três linhas continua em três linhas).
List<PMNode> _valueNodes(Schema schema, String value, List<Mark> marks) {
  final nodes = <PMNode>[];
  final hardBreak = schema.nodes['hardBreak'];
  final lines = value.replaceAll('\r\n', '\n').split('\n');
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) {
      if (hardBreak != null) {
        nodes.add(hardBreak.create(null, null, marks));
      } else {
        nodes.add(schema.text(' ', marks));
      }
    }
    if (lines[i].isNotEmpty) nodes.add(schema.text(lines[i], marks));
  }
  return nodes;
}

/// Uma unidade inline do parágrafo com sua posição no documento.
final class _Piece {
  _Piece(this.node, this.pos);
  final PMNode node;
  final int pos;
}

void _scanTextblock(
  PMNode block,
  int start,
  RegExp regex,
  bool includeWordFields,
  List<OfficeTemplateField> out,
) {
  final pieces = <_Piece>[];
  var offset = start;
  for (var i = 0; i < block.childCount; i++) {
    final child = block.child(i);
    pieces.add(_Piece(child, offset));
    offset += child.nodeSize;
  }
  final found = <OfficeTemplateField>[];

  // 1. Marcadores de texto, por TRECHO contínuo de texto: um átomo (imagem,
  //    marcador de campo) interrompe o trecho, porque um `{{` antes de uma
  //    imagem e um `}}` depois dela não são o mesmo marcador.
  var runText = StringBuffer();
  final runStarts = <int>[]; // posição PM de cada caractere do trecho
  void flushRun() {
    if (runText.isEmpty) return;
    final text = runText.toString();
    for (final match in regex.allMatches(text)) {
      final from = runStarts[match.start];
      final to = runStarts[match.end - 1] + 1;
      found.add(OfficeTemplateField(
        name: match.group(1)!,
        from: from,
        to: to,
        kind: OfficeTemplateFieldKind.placeholder,
        text: match.group(0)!,
      ));
    }
    runText = StringBuffer();
    runStarts.clear();
  }

  for (final piece in pieces) {
    final node = piece.node;
    if (node.isText) {
      final text = node.text ?? '';
      // Posições PM contam unidades UTF-16, como String.length.
      for (var i = 0; i < text.length; i++) {
        runStarts.add(piece.pos + i);
      }
      runText.write(text);
    } else {
      flushRun();
    }
  }
  flushRun();

  // 2. Campos do Word: begin … instruction … separate [resultado] end.
  if (includeWordFields) {
    String? instruction;
    var depth = 0;
    int? resultFrom;
    String? resultName;
    final resultText = StringBuffer();
    for (final piece in pieces) {
      final insert = piece.node.type.name == 'opaqueInline'
          ? piece.node.attrs['insert']
          : null;
      final marker = insert is Map ? insert['fieldMarker'] : null;
      switch (marker) {
        case 'begin':
          depth++;
          if (depth == 1) {
            instruction = '';
            resultFrom = null;
            resultName = null;
          }
        case 'instruction':
          if (depth == 1) {
            instruction =
                '${instruction ?? ''}${_instructionText('${insert!['officeXml'] ?? ''}')}';
          }
        case 'separate':
          if (depth == 1) {
            resultName = _mergeFieldName(instruction ?? '');
            resultFrom = piece.pos + piece.node.nodeSize;
            resultText.clear();
          }
        case 'end':
          if (depth == 1 && resultName != null && resultFrom != null) {
            found.add(OfficeTemplateField(
              name: resultName,
              from: resultFrom,
              to: piece.pos,
              kind: OfficeTemplateFieldKind.wordField,
              text: resultText.toString(),
            ));
          }
          if (depth > 0) depth--;
          if (depth == 0) {
            resultName = null;
            resultFrom = null;
          }
        default:
          if (resultName != null && depth == 1 && piece.node.isText) {
            resultText.write(piece.node.text);
          }
      }
    }
  }

  found.sort((a, b) => a.from.compareTo(b.from));
  // Um marcador de texto DENTRO do resultado de um campo é o próprio
  // resultado (`«orgao»` exibido pelo MERGEFIELD): o campo vence.
  for (final field in found) {
    final overlapsField = field.kind == OfficeTemplateFieldKind.placeholder &&
        found.any((other) =>
            other.kind == OfficeTemplateFieldKind.wordField &&
            field.from >= other.from &&
            field.to <= other.to);
    if (!overlapsField) out.add(field);
  }
}

final RegExp _instrTextContent =
    RegExp(r'<w:instrText\b[^>]*>([\s\S]*?)</w:instrText>');

String _instructionText(String xml) {
  final buffer = StringBuffer();
  for (final match in _instrTextContent.allMatches(xml)) {
    buffer.write(match.group(1)!
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&'));
  }
  return buffer.isEmpty ? xml : buffer.toString();
}

final RegExp _mergeField = RegExp(
    r'^\s*(MERGEFIELD|DOCVARIABLE)\s+("([^"]+)"|(\S+))',
    caseSensitive: false);

String? _mergeFieldName(String instruction) {
  final match = _mergeField.firstMatch(instruction);
  if (match == null) return null;
  return match.group(3) ?? match.group(4);
}
