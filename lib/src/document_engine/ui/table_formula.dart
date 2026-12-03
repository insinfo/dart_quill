import 'dart:math' as math;

import '../../office/ce_xml.dart';
import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../state/index.dart';
import 'controller.dart';
import 'table_map.dart';

const officeFormulaFunctions = [
  'ABS',
  'AND',
  'AVERAGE',
  'COUNT',
  'DEFINED',
  'FALSE',
  'IF',
  'INT',
  'MAX',
  'MIN',
  'MOD',
  'NOT',
  'OR',
  'PRODUCT',
  'ROUND',
  'SIGN',
  'SUM',
  'TRUE',
];
const officeFormulaFormats = [
  '',
  '#.##0',
  '#.##0,00',
  '0',
  '0,00',
  '0,00%',
  '0%',
  r'R$ #.##0,00;(R$ #.##0,00)'
];

class OfficeFormulaField {
  const OfficeFormulaField(this.from, this.to, this.resultFrom, this.resultTo,
      this.expression, this.numberFormat);
  final int from, to, resultFrom, resultTo;
  final String expression, numberFormat;
}

List<OfficeFormulaField> officeFormulaFields(PMNode doc) {
  final fields = <OfficeFormulaField>[];
  doc.descendants((block, pos, parent, index) {
    if (!block.isTextblock) return true;
    final stack = <({int from, StringBuffer code})>[];
    final separators = <int>[];
    block.content.forEach((node, offset, _) {
      final insert =
          node.type.name == 'opaqueInline' ? node.attrs['insert'] : null;
      if (insert is! Map) return;
      final at = pos + 1 + offset;
      switch (insert['fieldMarker']) {
        case 'begin':
          stack.add((from: at, code: StringBuffer()));
          separators.add(-1);
        case 'instruction':
          if (stack.isNotEmpty) {
            try {
              stack.last.code.write(
                  XmlDocument.parse('${insert['officeXml']}').rootElement.text);
            } catch (_) {/* An unrecognized field stays untouched. */}
          }
        case 'separate':
          if (separators.isNotEmpty)
            separators[separators.length - 1] = at + node.nodeSize;
        case 'end':
          if (stack.isEmpty) return;
          final entry = stack.removeLast();
          final result = separators.removeLast();
          final code = entry.code.toString().trim();
          if (!code.startsWith('=') || result < 0) return;
          final format =
              RegExp(r'\\#\s*"([^"]*)"').firstMatch(code)?.group(1) ?? '';
          fields.add(OfficeFormulaField(entry.from, at + node.nodeSize, result,
              at, code.split('\\').first.trim(), format));
      }
    });
    return false;
  });
  return fields;
}

OfficeFormulaField? officeCurrentFormula(EditorState state) {
  for (final field in officeFormulaFields(state.doc)) {
    if (state.selection.from <= field.to && state.selection.to >= field.from)
      return field;
  }
  return null;
}

num? _cellNumber(String value) {
  var text =
      value.trim().replaceAll(RegExp(r'[\s\u00a0]'), '').replaceAll(r'R$', '');
  final percent = text.endsWith('%');
  if (percent) text = text.substring(0, text.length - 1);
  if (text.contains(','))
    text = text.replaceAll('.', '').replaceAll(',', '.');
  else if (RegExp(r'^[-+]?\d{1,3}(\.\d{3})+$').hasMatch(text))
    text = text.replaceAll('.', '');
  final number = num.tryParse(text);
  return number == null || !number.isFinite
      ? null
      : percent
          ? number / 100
          : number.toDouble();
}

String officeSuggestedFormula(EditorState state) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final cell = map?.cellAt(state.selection.from);
  if (map == null || cell == null) return '=';
  bool numeric(int row, int column) =>
      _cellNumber(map.cellCovering(row, column)?.node.textContent ?? '') !=
      null;
  if (numeric(cell.row - 1, cell.column)) return '=SUM(ABOVE)';
  if (numeric(cell.row, cell.column - 1)) return '=SUM(LEFT)';
  return '=SUM(ABOVE)';
}

/// Parses a small arithmetic language, never executable JavaScript/Dart.
/// Values in referenced formula cells are evaluated recursively with cycle checks.
num officeEvaluateFormula(PMNode doc, int position, String expression,
    {Set<int>? visiting}) {
  final map = OfficeTableMap.at(doc, position);
  final current = map?.cellAt(position);
  if (map == null || current == null)
    throw const FormatException('Selecione uma célula da tabela.');
  final active = visiting ?? <int>{};
  if (!active.add(current.pos))
    throw const FormatException('Referência circular na fórmula.');
  try {
    final fields = officeFormulaFields(doc);
    List<num> values(Iterable<OfficeTableCell> cells) {
      final result = <num>[];
      final seen = <int>{};
      for (final cell in cells) {
        if (cell.pos == current.pos || !seen.add(cell.pos)) continue;
        final nested = fields
            .where((f) =>
                f.from > cell.pos && f.to < cell.pos + cell.node.nodeSize)
            .toList();
        final value = nested.length == 1
            ? officeEvaluateFormula(
                doc, nested.single.from, nested.single.expression,
                visiting: active)
            : _cellNumber(cell.node.textContent);
        if (value != null) result.add(value);
      }
      return result;
    }

    List<num> reference(String name) {
      final direction = {'ABOVE', 'BELOW', 'LEFT', 'RIGHT'};
      if (direction.contains(name)) {
        final cells = <OfficeTableCell>[];
        var row = current.row, column = current.column;
        final dr = name == 'ABOVE'
            ? -1
            : name == 'BELOW'
                ? 1
                : 0;
        final dc = name == 'LEFT'
            ? -1
            : name == 'RIGHT'
                ? 1
                : 0;
        while (true) {
          row += dr;
          column += dc;
          final cell = map.cellCovering(row, column);
          if (cell == null) break;
          final word = map.table.child(cell.row).attrs['word'];
          if (word is Map && word['tblHeader'] == true) continue;
          if (cell.node.textContent.trim().isEmpty) break;
          cells.add(cell);
        }
        return values(cells);
      }
      // Only existing cells participate, even when a reference extends beyond
      // the table. Clamp addresses while parsing to avoid integer overflow on
      // very large row/column names; no absent cells need to be materialized.
      int rowIndex(String digits) =>
          math.min(int.tryParse(digits) ?? map.rows + 1, map.rows + 1) - 1;
      int columnIndex(String letters) {
        var col = 0;
        for (final ch in letters.codeUnits) {
          col = math.min(map.columns + 1, col * 26 + ch - 64);
        }
        return col - 1;
      }

      final parts = name.split(':');
      if (parts.length == 2 &&
          parts.every((part) => RegExp(r'^[A-Z]+$').hasMatch(part))) {
        return values(map.cellsIn(
            fromRow: 0,
            toRow: map.rows - 1,
            fromColumn: columnIndex(parts.first),
            toColumn: columnIndex(parts.last)));
      }
      if (parts.length == 2 &&
          parts.every((part) => RegExp(r'^[1-9]\d*$').hasMatch(part))) {
        return values(map.cellsIn(
            fromRow: rowIndex(parts.first),
            toRow: rowIndex(parts.last),
            fromColumn: 0,
            toColumn: map.columns - 1));
      }
      (int, int) address(String token) {
        final a1 = RegExp(r'^([A-Z]+)([1-9]\d*)$').firstMatch(token);
        final rc = RegExp(r'^R([1-9]\d*)C([1-9]\d*)$').firstMatch(token);
        if (rc != null) {
          return (
            rowIndex(rc.group(1)!),
            math.min(int.tryParse(rc.group(2)!) ?? map.columns + 1,
                    map.columns + 1) -
                1
          );
        }
        if (a1 == null) {
          throw FormatException('Referência não reconhecida: $token');
        }
        // C1 means column C / row 1 in Word's A1 convention, not column 1.
        return (rowIndex(a1.group(2)!), columnIndex(a1.group(1)!));
      }

      final (r1, c1) = address(parts.first);
      final (r2, c2) = address(parts.last);
      return values(
          map.cellsIn(fromRow: r1, toRow: r2, fromColumn: c1, toColumn: c2));
    }

    final result = _FormulaParser(expression, reference).parse();
    if (!result.isFinite)
      throw const FormatException(
          'O resultado da fórmula não é um número finito.');
    return result;
  } finally {
    active.remove(current.pos);
  }
}

typedef _Eval = List<num> Function();

class _FormulaParser {
  _FormulaParser(String expression, this.reference) {
    final text = expression.trim();
    if (text.length > 4096) throw const FormatException('Fórmula muito longa.');
    if (!text.startsWith('='))
      throw const FormatException('A fórmula deve começar com =.');
    final pattern = RegExp(
        r'\s*(\d+(?:[.,]\d+)?|[A-Za-z][A-Za-z0-9_]*|<=|>=|<>|[+*/^()=<>:;,%-])');
    var pos = 1;
    while (pos < text.length) {
      final match = pattern.matchAsPrefix(text, pos);
      if (match == null)
        throw const FormatException('Sintaxe inválida na fórmula.');
      tokens.add(match.group(1)!.toUpperCase());
      pos = match.end;
      if (tokens.length > 512)
        throw const FormatException('Fórmula muito longa.');
    }
  }
  final List<num> Function(String) reference;
  final tokens = <String>[];
  int index = 0, depth = 0;
  String get peek => index < tokens.length ? tokens[index] : '';
  bool take(String token) {
    if (peek != token) return false;
    index++;
    return true;
  }

  void require(String token) {
    if (!take(token)) throw FormatException('Esperado $token na fórmula.');
  }

  num scalar(_Eval value) {
    final values = value();
    if (values.length != 1)
      throw const FormatException(
          'Use uma função para calcular um intervalo de células.');
    if (!values.single.isFinite)
      throw const FormatException('O resultado não é um número finito.');
    return values.single;
  }

  num parse() {
    final expr = comparison();
    if (peek.isNotEmpty)
      throw const FormatException('Sintaxe inválida na fórmula.');
    return scalar(expr);
  }

  _Eval comparison() {
    var left = add();
    while (['=', '<>', '<', '>', '<=', '>='].contains(peek)) {
      final op = tokens[index++], a = left, b = add();
      left = () {
        final x = scalar(a), y = scalar(b);
        return [
          switch (op) {
            '=' => x == y ? 1 : 0,
            '<>' => x != y ? 1 : 0,
            '<' => x < y ? 1 : 0,
            '>' => x > y ? 1 : 0,
            '<=' => x <= y ? 1 : 0,
            _ => x >= y ? 1 : 0,
          }
        ];
      };
    }
    return left;
  }

  _Eval add() {
    var left = multiply();
    while (peek == '+' || peek == '-') {
      final op = tokens[index++], a = left, b = multiply();
      left = () => [op == '+' ? scalar(a) + scalar(b) : scalar(a) - scalar(b)];
    }
    return left;
  }

  _Eval multiply() {
    var left = unary();
    while (peek == '*' || peek == '/') {
      final op = tokens[index++], a = left, b = unary();
      left = () {
        final x = scalar(a), y = scalar(b);
        if (op == '/' && y == 0)
          throw const FormatException('Divisão por zero.');
        return [op == '*' ? x * y : x / y];
      };
    }
    return left;
  }

  _Eval unary() {
    if (++depth > 64) throw const FormatException('Fórmula muito complexa.');
    try {
      if (take('+')) return unary();
      if (take('-')) {
        final arg = unary();
        return () => [-scalar(arg)];
      }
      var left = atom();
      if (take('^')) {
        final a = left, b = unary();
        left = () => [math.pow(scalar(a).toDouble(), scalar(b))];
      }
      if (take('%')) {
        final a = left;
        left = () => [scalar(a) / 100];
      }
      return left;
    } finally {
      depth--;
    }
  }

  _Eval atom() {
    if (take('(')) {
      final value = comparison();
      require(')');
      return value;
    }
    if (peek.isEmpty) throw const FormatException('Fórmula incompleta.');
    final token = tokens[index++];
    // A whole-row range starts with a number, so recognize ':' before
    // interpreting that token as a numeric constant.
    if (take(':')) {
      if (peek.isEmpty) throw const FormatException('Intervalo incompleto.');
      final ref = '$token:${tokens[index++]}';
      return () => reference(ref);
    }
    final number = num.tryParse(token.replaceAll(',', '.'));
    if (number != null) return () => [number.toDouble()];
    if (!RegExp(r'^[A-Z]').hasMatch(token))
      throw const FormatException('Sintaxe inválida na fórmula.');
    if (take('(')) {
      final args = <_Eval>[];
      if (!take(')')) {
        do {
          args.add(comparison());
        } while (take(';') || take(','));
        require(')');
      }
      return () => [function(token, args)];
    }
    if (token == 'TRUE' || token == 'FALSE')
      return () => [token == 'TRUE' ? 1 : 0];
    return () => reference(token);
  }

  num function(String name, List<_Eval> args) {
    void arity(int n) {
      if (args.length != n)
        throw FormatException('$name requer $n argumento(s).');
    }

    if (name == 'DEFINED') {
      arity(1);
      try {
        scalar(args[0]);
        return 1;
      } on FormatException {
        return 0;
      }
    }
    if (name == 'IF') {
      arity(3);
      return scalar(args[0]) != 0 ? scalar(args[1]) : scalar(args[2]);
    }
    if (name == 'TRUE' || name == 'FALSE') {
      arity(0);
      return name == 'TRUE' ? 1 : 0;
    }
    final values = [for (final arg in args) ...arg()];
    if (['SUM', 'COUNT', 'PRODUCT', 'AVERAGE', 'MIN', 'MAX', 'AND', 'OR']
        .contains(name)) {
      if (args.isEmpty) throw FormatException('$name requer argumentos.');
      if (name == 'SUM') return values.fold<num>(0, (a, b) => a + b);
      if (name == 'COUNT') return values.length;
      if (values.isEmpty)
        throw const FormatException('O intervalo não contém números.');
      return switch (name) {
        'PRODUCT' => values.fold<num>(1, (a, b) => a * b),
        'AVERAGE' => values.fold<num>(0, (a, b) => a + b) / values.length,
        'MIN' => values.reduce(math.min),
        'MAX' => values.reduce(math.max),
        'AND' => values.every((v) => v != 0) ? 1 : 0,
        _ => values.any((v) => v != 0) ? 1 : 0,
      };
    }
    if (['ABS', 'INT', 'SIGN', 'NOT'].contains(name)) {
      arity(1);
      final v = scalar(args[0]);
      return switch (name) {
        'ABS' => v.abs(),
        'INT' => v.floor(),
        'SIGN' => v.sign,
        _ => v == 0 ? 1 : 0
      };
    }
    if (name == 'MOD' || name == 'ROUND') {
      arity(2);
      final a = scalar(args[0]), b = scalar(args[1]);
      if (name == 'MOD') {
        if (b == 0) throw const FormatException('Divisão por zero.');
        return a % b;
      }
      if (b != b.truncate() || b.abs() > 15)
        throw const FormatException('Precisão de arredondamento inválida.');
      final factor = math.pow(10, b);
      if (!(a * factor).isFinite)
        throw const FormatException('Resultado fora do limite numérico.');
      return (a * factor).round() / factor;
    }
    throw FormatException('Função não reconhecida: $name');
  }
}

String officeFormatFormula(num value, String format) {
  if (!value.isFinite)
    throw const FormatException('Resultado fora do limite numérico.');
  if (format.isEmpty)
    return (value == value.truncateToDouble()
            ? value.toStringAsFixed(0)
            : value.toString())
        .replaceAll('.', ',');
  final sections = _numberPictureSections(format);
  final index = value < 0 && sections.length > 1
      ? 1
      : value == 0 && sections.length > 2
          ? 2
          : 0;
  // Validate every section, including those not selected by the current value.
  final pictures = sections.map(_NumberPicture.new).toList();
  return pictures[index].render(value, autoSign: index == 0);
}

List<String> _numberPictureSections(String format) {
  // These characters introduce field switches or unsupported SEQ pictures.
  if (format.length > 4096 || RegExp(r'["\\`]').hasMatch(format))
    throw const FormatException('Formato de número ainda não suportado.');
  final sections = <String>[];
  var quoted = false, start = 0;
  for (var i = 0; i < format.length; i++) {
    if (format[i] == "'") quoted = !quoted;
    if (format[i] == ';' && !quoted) {
      sections.add(format.substring(start, i));
      start = i + 1;
    }
  }
  sections.add(format.substring(start));
  if (quoted || sections.length > 3)
    throw const FormatException('Formato de número inválido.');
  return sections;
}

/// Word numeric pictures use regional decimal/group separators. Unlike Excel,
/// percent is literal and missing # digits occupy spaces, not zeroes.
class _NumberPicture {
  final tokens = <({String char, bool literal})>[];
  late final int first, last;
  late final String integerMask, fractionMask;
  late final bool decimal, grouped;

  _NumberPicture(String source) {
    var quoted = false;
    for (final char in source.split('')) {
      if (char == "'") {
        quoted = !quoted;
      } else {
        if (!quoted && char == 'x')
          throw const FormatException('O formato com x ainda não é suportado.');
        tokens.add((char: char, literal: quoted));
      }
    }
    bool numeric(({String char, bool literal}) t) =>
        !t.literal && '0#,.'.contains(t.char);
    first = tokens.indexWhere(numeric);
    last = tokens.lastIndexWhere(numeric);
    if (first < 0) {
      if (source.isNotEmpty && !source.contains("'"))
        throw const FormatException('Formato de número inválido.');
      integerMask = fractionMask = '';
      decimal = grouped = false;
      return;
    }
    final number = tokens.sublist(first, last + 1);
    if (number.any((t) => !numeric(t)))
      throw const FormatException('Formato de número ainda não suportado.');
    final mask = number.map((t) => t.char).join();
    if (!RegExp(r'^(?:[0#]+(?:\.[0#]+)*)?(?:,[0#]+)?$').hasMatch(mask))
      throw const FormatException('Formato de número inválido.');
    final parts = mask.split(',');
    integerMask = parts.first.replaceAll('.', '');
    fractionMask = parts.length == 2 ? parts.last : '';
    decimal = parts.length == 2;
    grouped = parts.first.contains('.');
    if (fractionMask.length > 20)
      throw const FormatException('Use no máximo 20 casas decimais.');
  }

  String render(num value, {required bool autoSign}) {
    String affix(Iterable<({String char, bool literal})> chars) =>
        chars.map((t) {
          if (!t.literal && (t.char == '+' || t.char == '-')) {
            if (value < 0) return '-';
            return t.char == '+' && value > 0 ? '+' : ' ';
          }
          return t.char;
        }).join();
    if (first < 0) return affix(tokens);
    // Decimal arithmetic avoids rounding 1.005 to 1.00 due to a binary double.
    final digits = _fixedFormulaDigits(value.abs(), fractionMask.length);
    var integer = digits.$1, fraction = digits.$2;
    final required = integerMask.length - integerMask.indexOf('0');
    final minimum = integerMask.contains('0') ? required : 0;
    if (integer == '0' && minimum == 0) integer = '';
    integer = integer.padLeft(minimum, '0');
    final padding = math.max(0, integerMask.length - integer.length);
    if (grouped)
      integer = integer.replaceAllMapped(
          RegExp(r'\d(?=(\d{3})+$)'), (m) => '${m[0]}.');
    var visibleFraction = fraction.length;
    while (visibleFraction > 0 &&
        fraction[visibleFraction - 1] == '0' &&
        fractionMask[visibleFraction - 1] == '#') {
      visibleFraction--;
    }
    fraction = fraction.substring(0, visibleFraction).padRight(fraction.length);
    final explicitSign =
        tokens.any((t) => !t.literal && (t.char == '-' || t.char == '+'));
    final sign = value < 0 && autoSign && !explicitSign ? '-' : '';
    return '${affix(tokens.take(first))}${' ' * padding}$sign$integer'
        '${decimal ? ',$fraction' : ''}${affix(tokens.skip(last + 1))}';
  }
}

(String, String) _fixedFormulaDigits(num value, int precision) {
  final parts = value.toString().toLowerCase().split('e');
  final mantissa = parts.first.split('.');
  final fraction = mantissa.length == 2 ? mantissa.last : '';
  var digits = BigInt.parse('${mantissa.first}$fraction');
  final shift = precision -
      fraction.length +
      (parts.length == 2 ? int.parse(parts.last) : 0);
  if (shift >= 0) {
    digits *= BigInt.from(10).pow(shift);
  } else {
    final divisor = BigInt.from(10).pow(-shift);
    digits = (digits + divisor ~/ BigInt.two) ~/ divisor;
  }
  final text = digits.toString().padLeft(precision + 1, '0');
  return (
    text.substring(0, text.length - precision),
    text.substring(text.length - precision)
  );
}

Fragment officeFormulaFragment(Schema schema, String expression, String format,
    String result, List<Mark> marks) {
  PMNode marker(String name, String xml, String kind) =>
      schema.nodes['opaqueInline']!.create({
        'insert': {
          'qname': name,
          'officeXml': xml,
          'runContent': true,
          'fieldMarker': kind,
          if (kind == 'separate') 'fieldCommand': '='
        },
      }, null, marks);
  final code = '$expression${format.isEmpty ? '' : ' \\# "$format"'}';
  return Fragment.from([
    marker('w:fldChar', '<w:fldChar w:fldCharType="begin"/>', 'begin'),
    marker(
        'w:instrText',
        '<w:instrText xml:space="preserve"> ${XmlEscape.text(code)} </w:instrText>',
        'instruction'),
    marker('w:fldChar', '<w:fldChar w:fldCharType="separate"/>', 'separate'),
    if (result.isNotEmpty) schema.text(result, marks),
    marker('w:fldChar', '<w:fldChar w:fldCharType="end"/>', 'end'),
  ]);
}

void applyOfficeFormula(
    OfficeWordController c, String expression, String format) {
  final state = c.activeView.state;
  final existing = officeCurrentFormula(state);
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final cell = map?.cellAt(state.selection.from);
  if (cell == null) return;
  final result = officeFormatFormula(
      officeEvaluateFormula(state.doc, cell.pos + 2, expression), format);
  final from = existing?.from ??
      (state.selection is CellSelection ? cell.pos + 2 : state.selection.from);
  final to = existing?.to ??
      (state.selection is CellSelection ? from : state.selection.to);
  final marks = existing != null
      ? state.doc.resolve(existing.resultFrom).marks()
      : state.storedMarks ?? state.selection.fromRes.marks();
  final fragment =
      officeFormulaFragment(state.schema, expression, format, result, marks);
  c.dispatch(closeHistory(state.tr));
  final tr = c.activeView.state.tr..replaceWith(from, to, fragment);
  tr.setSelection(
      TextSelection.create(tr.doc, from + 3, from + 3 + result.length));
  c.dispatch(tr);
  c.dispatch(closeHistory(c.activeView.state.tr));
}

bool updateOfficeFormulas(OfficeWordController c) {
  c.syncSelection();
  final state = c.activeView.state, selection = c.activeView.state.selection;
  final fields = officeFormulaFields(state.doc).where((field) {
    if (selection is CellSelection)
      return selection.cellPositions.any((pos) =>
          field.from > pos && field.to < pos + state.doc.nodeAt(pos)!.nodeSize);
    return field.from <= selection.to && field.to >= selection.from;
  }).toList();
  if (fields.isEmpty) return false;
  final replacements = <({OfficeFormulaField field, String text})>[];
  for (final field in fields) {
    String text;
    try {
      text = officeFormatFormula(
          officeEvaluateFormula(state.doc, field.from, field.expression),
          field.numberFormat);
    } on FormatException catch (e) {
      text = '!${e.message}';
    }
    if (state.doc.textBetween(field.resultFrom, field.resultTo) != text)
      replacements.add((field: field, text: text));
  }
  if (replacements.isEmpty) return true;
  c.dispatch(closeHistory(state.tr));
  final tr = c.activeView.state.tr;
  for (final change in replacements.reversed) {
    final f = change.field;
    tr.replaceWith(
        f.resultFrom,
        f.resultTo,
        change.text.isEmpty
            ? Fragment.empty
            : Fragment.from(state.schema
                .text(change.text, state.doc.resolve(f.resultFrom).marks())));
  }
  c.dispatch(tr);
  c.dispatch(closeHistory(c.activeView.state.tr));
  return true;
}
