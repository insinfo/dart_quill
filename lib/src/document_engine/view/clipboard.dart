/// Clipboard do modo avançado — recortar, copiar e colar pelo MODELO.
///
/// Duas rotas deliberadamente diferentes:
///
/// * **interna** — o HTML que copiamos carrega o `Slice` serializado num
///   atributo. Colar de volta reconstrói a árvore EXATA, com marcas,
///   atributos e as bordas abertas do recorte. É o único jeito de copiar
///   meio parágrafo e colar meio parágrafo sem inventar estrutura.
/// * **externa** — HTML de outro programa é interpretado contra o schema,
///   e texto puro vira parágrafos. Aqui há perda por definição, e o que
///   não sabemos representar é DESCARTADO em vez de virar lixo estrutural.
///
/// O parsing usa `package:html` (já na allowlist) em vez do DOM do browser:
/// é o mesmo resultado em VM e em Chrome, então a mesma suíte cobre os dois
/// — e colar não depende de montar nada na projeção.
library;

import 'dart:convert';

import 'package:html/dom.dart' as h;
import 'package:html/parser.dart' as html_parser;

import '../../converters/html/from_html/parser/internal/raw_css_colors.dart';
import '../model/index.dart';
import '../office/text_box_identity.dart';
import '../office/run_formatting.dart';
import '../office/list_counter.dart';
import '../office/numbering.dart';

/// O atributo que carrega o recorte serializado no HTML copiado.
const String officeSliceAttribute = 'data-dq-office-slice';

/// O que vai para a área de transferência.
class OfficeClipboardPayload {
  const OfficeClipboardPayload({required this.text, required this.html});

  final String text;
  final String html;
}

class OfficeClipboard {
  const OfficeClipboard();

  // -- modelo → área de transferência ---------------------------------------

  OfficeClipboardPayload serialize(Slice slice,
      {String? defaultFontFamily, double? defaultFontSizePt}) {
    final text = _plainFragment(slice.content);
    final buffer = StringBuffer()
      ..write('<div $officeSliceAttribute="')
      ..write(_escapeAttribute(jsonEncode(slice.toJSON())))
      ..write('"');
    final defaults = _fontCss(defaultFontFamily, defaultFontSizePt);
    if (defaults.isNotEmpty)
      buffer.write(' style="${_escapeAttribute(defaults.join(';'))}"');
    buffer.write('>');
    _writeFragment(buffer, slice.content, defaultFontFamily, defaultFontSizePt);
    buffer.write('</div>');
    return OfficeClipboardPayload(text: text, html: buffer.toString());
  }

  void _writeNode(StringBuffer buffer, PMNode node,
      [String? defaultFontFamily, double? defaultFontSizePt]) {
    if (node.isText) {
      _writeText(buffer, node);
      return;
    }
    if (node.type.name == 'hardBreak') {
      buffer.write('<br>');
      return;
    }
    if (node.type.name == 'table') {
      _writeTable(buffer, node, defaultFontFamily, defaultFontSizePt);
      return;
    }
    final tag = _blockTag(node);
    final raw = node.attrs['style'];
    final styles = _fontCss(
        raw is Map ? raw['family'] ?? defaultFontFamily : defaultFontFamily,
        raw is Map ? raw['sizePt'] ?? defaultFontSizePt : defaultFontSizePt);
    final align =
        raw is Map ? raw['align'] ?? node.attrs['align'] : node.attrs['align'];
    if (const ['left', 'center', 'right', 'justify'].contains(align)) {
      styles.add('text-align:$align');
    }
    buffer.write(
        '<$tag${styles.isEmpty ? '' : ' style="${_escapeAttribute(styles.join(';'))}"'}>');
    _writeFragment(buffer, node.content, defaultFontFamily, defaultFontSizePt);
    buffer.write('</$tag>');
  }

  static String _listFormat(PMNode node) {
    final raw = _properties(node, 'style')['numFmt'];
    if (raw is List && raw.isNotEmpty) {
      return '${raw[OfficeListCounter.level(node).clamp(0, raw.length - 1)]}';
    }
    return raw is String ? raw : 'decimal';
  }

  void _writeFragment(StringBuffer buffer, Fragment fragment,
      [String? family, double? size]) {
    final nodes = fragment.content;
    var index = 0;
    int writeList(int start, int level) {
      final first = nodes[start];
      final ordered = first.attrs['kind'] == 'ordered';
      final format = _listFormat(first);
      final tag = ordered ? 'ol' : 'ul';
      final type = switch (format) {
        'lowerLetter' => 'a',
        'upperLetter' => 'A',
        'lowerRoman' => 'i',
        'upperRoman' => 'I',
        _ => '1',
      };
      buffer.write(ordered ? '<ol type="$type">' : '<ul>');
      var i = start;
      while (i < nodes.length &&
          nodes[i].type.name == 'listItem' &&
          OfficeListCounter.level(nodes[i]) == level &&
          (nodes[i].attrs['kind'] == 'ordered') == ordered &&
          _listFormat(nodes[i]) == format) {
        final item = StringBuffer();
        _writeNode(item, nodes[i], family, size);
        final html = item.toString();
        buffer.write(html.substring(0, html.length - '</li>'.length));
        i++;
        while (i < nodes.length &&
            nodes[i].type.name == 'listItem' &&
            OfficeListCounter.level(nodes[i]) > level) {
          i = writeList(i, OfficeListCounter.level(nodes[i]));
        }
        buffer.write('</li>');
      }
      buffer.write('</$tag>');
      return i;
    }

    while (index < nodes.length) {
      if (nodes[index].type.name == 'listItem') {
        index = writeList(index, OfficeListCounter.level(nodes[index]));
      } else {
        _writeNode(buffer, nodes[index++], family, size);
      }
    }
  }

  void _parseList(h.Element list, Schema schema, List<PMNode> blocks,
      List<Mark> marks, String? align,
      [int level = 0]) {
    final ordered = list.localName == 'ol';
    final css = _declarations(list.attributes['style']);
    final format = switch (css['list-style-type'] ?? list.attributes['type']) {
      'lower-alpha' || 'lower-latin' || 'a' => 'lowerLetter',
      'upper-alpha' || 'upper-latin' || 'A' => 'upperLetter',
      'lower-roman' || 'i' => 'lowerRoman',
      'upper-roman' || 'I' => 'upperRoman',
      _ => 'decimal',
    };
    for (final item in list.children.where((e) => e.localName == 'li')) {
      final itemMarks = _marksFor('li', item, schema, marks);
      final itemAlign = _alignmentFor(item, align);
      final own = item.clone(true);
      for (final nested in own.querySelectorAll('ol,ul')) nested.remove();
      final ownBlocks = <PMNode>[];
      _collectBlocks(own, schema, ownBlocks, itemMarks, itemAlign);
      final inline = <PMNode>[];
      for (final block in ownBlocks.where((n) => n.isTextblock)) {
        if (inline.isNotEmpty && schema.nodes['hardBreak'] != null) {
          inline.add(schema.node('hardBreak'));
        }
        inline.addAll(block.content.content);
      }
      blocks.add(schema.node(
          'listItem',
          {
            'kind': ordered ? 'ordered' : 'bullet',
            'indent': level.clamp(0, 8),
            if (itemAlign != null) 'align': itemAlign,
            if (ordered) 'style': {'numFmt': format, 'lvlText': '%1.'},
          },
          Fragment.from(inline)));
      blocks.addAll(ownBlocks.where((n) => !n.isTextblock));
      for (final nested in item.querySelectorAll('ol,ul')) {
        // Only direct descendant lists in this item's content, not lists
        // owned by a nested li (those are handled by its recursive call).
        var parent = nested.parent;
        var belongs = true;
        while (parent != null && parent != item) {
          if (parent.localName == 'li' ||
              parent.localName == 'ol' ||
              parent.localName == 'ul') {
            belongs = false;
            break;
          }
          parent = parent.parent;
        }
        if (belongs)
          _parseList(
              nested,
              schema,
              blocks,
              _marksFor(nested.localName!, nested, schema, itemMarks),
              _alignmentFor(nested, itemAlign),
              level + 1);
      }
    }
  }

  static int _span(dynamic value) =>
      (int.tryParse('$value') ?? 1).clamp(1, 1000);

  static Map _properties(PMNode node, String name) =>
      node.attrs[name] is Map ? node.attrs[name] as Map : const {};

  /// Resolve both omitted HTML rowspan slots and explicit OOXML vMerge
  /// continuations before emitting HTML. Never emit a duplicate merged cell.
  static List<List<_ClipboardTableCell>> _tableGrid(PMNode table) {
    final rows = <List<_ClipboardTableCell>>[];
    final occupied = <int, Set<int>>{};
    final active = <int, _ClipboardTableCell>{};
    for (var r = 0; r < table.childCount; r++) {
      final cells = <_ClipboardTableCell>[];
      var column = 0;
      for (final node in table.child(r).children) {
        final cell = _properties(node, 'cell');
        final word = _properties(node, 'word');
        final merge = '${cell['vMerge'] ?? word['vMerge'] ?? ''}'.toLowerCase();
        while (occupied[r]?.contains(column) ?? false) {
          column++;
        }
        final cols = _span(cell['colspan'] ?? word['gridSpan']);
        final owner = active[column];
        if (merge == 'continue' &&
            owner != null &&
            owner.columns == cols &&
            owner.row + owner.rows == r) {
          owner.rows = r - owner.row + 1;
        } else {
          final count = _span(cell['rowspan']).clamp(1, table.childCount - r);
          final entry = _ClipboardTableCell(node, r, column, cols, count);
          cells.add(entry);
          for (var c = column; c < column + cols; c++) {
            active.remove(c);
          }
          if (merge == 'restart') active[column] = entry;
          if (count > 1) {
            for (var rr = r + 1; rr < r + count; rr++) {
              occupied
                  .putIfAbsent(rr, () => {})
                  .addAll(List.generate(cols, (i) => column + i));
            }
          }
        }
        column += cols;
      }
      rows.add(cells);
    }
    return rows;
  }

  String _plainFragment(Fragment fragment) {
    final out = StringBuffer();
    var first = true;
    final counter = OfficeListCounter();
    for (final node in fragment.content) {
      if (node.isBlock && !first) out.write('\n');
      final ordinal = counter.next(node);
      if (node.type.name == 'listItem') {
        out.write('\t' * OfficeListCounter.level(node));
        final resolvedMarker = _properties(node, 'style')['marker'];
        out.write(resolvedMarker is String
            ? resolvedMarker
            : node.attrs['kind'] == 'ordered'
                ? '${OfficeNumberingCounter.formatNumber(ordinal, _listFormat(node))}. '
                : '• ');
      }
      if (node.isText) {
        out.write(node.text);
      } else if (node.type.name == 'hardBreak') {
        out.write('\n');
      } else if (node.type.name == 'table') {
        final rows = _tableGrid(node);
        var columns = 0;
        for (final row in rows) {
          for (final cell in row) {
            if (cell.column + cell.columns > columns)
              columns = cell.column + cell.columns;
          }
        }
        out.write(rows.map((row) {
          final values = List.filled(columns, '');
          for (final cell in row) {
            values[cell.column] = _plainFragment(cell.node.content);
          }
          return values.join('\t');
        }).join('\n'));
      } else {
        out.write(_plainFragment(node.content));
      }
      first = false;
    }
    return out.toString();
  }

  static Map<String, String> _declarations(String? style) {
    final result = <String, String>{};
    for (final declaration in (style ?? '').split(';')) {
      final colon = declaration.indexOf(':');
      if (colon > 0)
        result[declaration.substring(0, colon).trim().toLowerCase()] =
            declaration.substring(colon + 1).trim();
    }
    return result;
  }

  void _writeTable(StringBuffer buffer, PMNode table, String? defaultFontFamily,
      double? defaultFontSizePt) {
    final border = '${_properties(table, 'anchor')['border'] ?? 1}';
    final word = _properties(table, 'word');
    final preferredWidth = word['width'];
    final contentFit = word['layout'] == 'autofit' &&
        preferredWidth is Map && preferredWidth['type'] == 'auto';
    final percent = preferredWidth is Map && preferredWidth['type'] == 'pct' &&
        preferredWidth['value'] is num ? (preferredWidth['value'] as num) / 50 : null;
    final rawWidths = contentFit ? null : table.attrs['colWidths'];
    final widths =
        rawWidths is List ? rawWidths.map(_columnPoints).toList() : <double?>[];
    final total = widths.isNotEmpty && widths.every((w) => w != null && w > 0)
        ? widths.fold<double>(0, (sum, w) => sum + w!)
        : null;
    buffer.write('<table border="${border == '0' ? '0' : '1'}" '
        'style="border-collapse:collapse;width:${percent != null ? '$percent%' : contentFit ? 'auto' : total == null ? '100%' : '${total}pt'}">');
    if (widths.isNotEmpty) {
      buffer.write('<colgroup>');
      for (final pt in widths) {
        buffer.write(pt == null ? '<col>' : '<col style="width:${pt}pt">');
      }
      buffer.write('</colgroup>');
    }
    for (final (r, row) in _tableGrid(table).indexed) {
      final rowWord = _properties(table.child(r), 'word');
      final height = rowWord['heightTwips'];
      final rowStyle = height is num && height.isFinite && height > 0
          ? ' style="height:${height / 20}pt${rowWord['heightRule'] == 'exact' ? ';mso-height-rule:exactly' : ''}"'
          : '';
      buffer.write('<tr$rowStyle>');
      for (final entry in row) {
        final node = entry.node;
        final props = _properties(node, 'cell');
        final css = _declarations(props['style']?.toString());
        final background = _color(props['backgroundColor'] ??
            props['background'] ??
            css['background-color']);
        final align = props['verticalAlign'] ??
            props['vertical-align'] ??
            _properties(node, 'word')['vAlign'] ??
            css['vertical-align'] ??
            'top';
        final cellWidth =
            total != null && entry.column + entry.columns <= widths.length
                ? widths
                    .sublist(entry.column, entry.column + entry.columns)
                    .fold<double>(0, (sum, w) => sum + w!)
                : null;
        final styles = <String>[
          if (cellWidth != null) 'width:${cellWidth}pt',
          if (background != null && background != 'null')
            'background-color:$background',
          if (const ['top', 'middle', 'center', 'bottom'].contains(align))
            'vertical-align:${align == 'center' ? 'middle' : align}',
        ];
        final tag = node.attrs['tag'] == 'th' ? 'th' : 'td';
        buffer.write(
            '<$tag${cellWidth == null ? '' : ' width="${(cellWidth * 4 / 3).round()}"'}${entry.columns > 1 ? ' colspan="${entry.columns}"' : ''}${entry.rows > 1 ? ' rowspan="${entry.rows}"' : ''}${styles.isEmpty ? '' : ' style="${_escapeAttribute(styles.join(';'))}"'}>');
        _writeFragment(
            buffer, node.content, defaultFontFamily, defaultFontSizePt);
        buffer.write('</$tag>');
      }
      buffer.write('</tr>');
    }
    buffer.write('</table>');
  }

  static double? _columnPoints(dynamic value) {
    if (value is num) return value > 0 && value.isFinite ? value / 20 : null;
    if (value is! Map) return null;
    final twips = value['widthTwips'] ??
        (value['unit'] == 'twips' ? value['width'] : null);
    if (twips != null) {
      final n = double.tryParse('$twips');
      return n != null && n.isFinite && n > 0 ? n / 20 : null;
    }
    return _htmlPoints('${value['width'] ?? ''}');
  }

  static double? _htmlPoints(String value) {
    final match =
        RegExp(r'^([\d.]+)\s*(pt|px|in|cm|mm)?$', caseSensitive: false)
            .firstMatch(value.trim());
    if (match == null) return null;
    final number = double.tryParse(match[1]!);
    if (number == null || !number.isFinite || number <= 0) return null;
    return number *
        switch (match[2]?.toLowerCase()) {
          'pt' => 1.0,
          'in' => 72.0,
          'cm' => 72 / 2.54,
          'mm' => 72 / 25.4,
          _ => 0.75,
        };
  }

  // CSS row height is a minimum; Word's mso-height-rule:exactly opts into
  // clipping. A non-spanning cell's preferred height also constrains its row.
  static double? _htmlHeightPoints(h.Element element) {
    final css = _declarations(element.attributes['style']);
    final raw = css['height'] ?? element.attributes['height'] ?? '';
    final points = _htmlPoints(raw.replaceFirst(
        RegExp(r'\s*!important\s*$', caseSensitive: false), ''));
    return points != null && (points * 20).isFinite ? points : null;
  }

  // HTML cells inherit the row/row-group alignment and default to middle.
  // Stop at this table so an outer cell cannot affect a nested table.
  static String _htmlCellVerticalAlignment(h.Element cell) {
    for (h.Element? element = cell;
        element != null && element.localName != 'table';
        element = element.parent) {
      final css = _declarations(element.attributes['style']);
      final value = (css['vertical-align'] ?? element.attributes['valign'] ?? '')
          .replaceFirst(RegExp(r'\s*!important\s*$', caseSensitive: false), '')
          .trim().toLowerCase();
      if (value == 'middle' || value == 'center') return 'center';
      if (value == 'top' || value == 'bottom') return value;
    }
    return 'center';
  }

  PMNode? _parseTable(h.Element table, Schema schema, List<Mark> marks,
      String? inheritedAlign) {
    if (schema.nodes['table'] == null) return null;
    final rawTableWidth = (_declarations(table.attributes['style'])['width'] ??
        table.attributes['width'] ?? '').trim();
    final rawPercent = rawTableWidth.endsWith('%')
        ? double.tryParse(rawTableWidth.substring(0, rawTableWidth.length - 1)) : null;
    final percent = rawPercent != null && rawPercent.isFinite && (rawPercent * 50).isFinite && rawPercent * 50 >= 1
        ? (rawPercent * 50).round() : null;
    final preferredPoints = _htmlPoints(rawTableWidth);
    final preferred =
        preferredPoints == null ? null : (preferredPoints * 20).round();
    final cellWidths = <({int column, int span, int width})>[];
    final sourceRows = <h.Element>[];
    final rowGroupEnds = <int>[];
    for (final child in table.children) {
      if (child.localName == 'tr') {
        sourceRows.add(child);
        rowGroupEnds.add(-1);
      }
      if (const ['thead', 'tbody', 'tfoot'].contains(child.localName)) {
        final group = child.children.where((e) => e.localName == 'tr').toList();
        final end = sourceRows.length + group.length;
        sourceRows.addAll(group);
        rowGroupEnds.addAll(List.filled(group.length, end));
      }
    }
    final rows = <PMNode>[];
    final pending = <int, ({int until, int columns, Map<String, dynamic> word})>{};
    for (var r = 0; r < sourceRows.length; r++) {
      final row = sourceRows[r];
      var heightPoints = _htmlHeightPoints(row);
      final exactHeight = _declarations(row.attributes['style'])['mso-height-rule']
          ?.replaceFirst(RegExp(r'\s*!important\s*$', caseSensitive: false), '')
          .trim().toLowerCase() == 'exactly';
      final cells = <PMNode>[];
      var column = 0;
      void continuations() {
        while (pending[column] != null && pending[column]!.until > r) {
          final merge = pending[column]!;
          cells.add(schema.node(
              'tableCell',
              {
                'cell': {'colspan': merge.columns},
                'word': {...merge.word, 'vMerge': 'continue'}
              },
              Fragment.from([schema.node('paragraph')])));
          column += merge.columns;
        }
      }

      final rowMarks = _marksFor('tr', row, schema, marks);
      final rowAlign = _alignmentFor(row, inheritedAlign);
      for (final cell in row.children
          .where((e) => e.localName == 'td' || e.localName == 'th')) {
        continuations();
        final columns = _span(cell.attributes['colspan']);
        final rawRows = cell.attributes['rowspan'];
        final remaining =
            (rowGroupEnds[r] < 0 ? sourceRows.length : rowGroupEnds[r]) - r;
        final span =
            (rawRows == '0' ? remaining : _span(rawRows)).clamp(1, remaining);
        if (span == 1 && !exactHeight) {
          final cellHeight = _htmlHeightPoints(cell);
          if (cellHeight != null && (heightPoints == null || cellHeight > heightPoints)) {
            heightPoints = cellHeight;
          }
        }
        final blocks = <PMNode>[];
        final inherited = _marksFor(cell.localName!, cell, schema, rowMarks);
        _collectBlocks(
            cell, schema, blocks, inherited, _alignmentFor(cell, rowAlign));
        if (blocks.isEmpty)
          blocks.add(schema
              .node('paragraph', {'align': _alignmentFor(cell, rowAlign)}));
        final css = _declarations(cell.attributes['style']);
        final rawWidth = css['width'] ?? cell.attributes['width'] ?? '';
        final percent = rawWidth.trim().endsWith('%')
            ? double.tryParse(rawWidth.trim().replaceAll('%', ''))
            : null;
        final points = _htmlPoints(rawWidth);
        final width = points != null
            ? (points * 20).round()
            : percent != null && percent.isFinite && percent > 0 && preferred != null &&
                    (preferred * percent / 100).isFinite
                ? (preferred * percent / 100).round()
                : null;
        if (width != null && width > 0) {
          cellWidths.add((column: column, span: columns, width: width));
        }
        final background =
            _color(css['background-color'] ?? cell.attributes['bgcolor']);
        final vertical = _htmlCellVerticalAlignment(cell);
        final fill = _wordCellFill(background);
        final word = <String, dynamic>{
          if (columns > 1) 'gridSpan': columns,
          if (span > 1) 'vMerge': 'restart',
          if (fill != null) 'shading': {'val': 'clear', 'color': 'auto', 'fill': fill},
          'vAlign': vertical,
        };
        cells.add(schema.node(
            'tableCell',
            {
              'tag': cell.localName,
              'cell': {
                if (columns > 1) 'colspan': columns,
                if (background != null && background != 'null')
                  'backgroundColor': background,
                'verticalAlign': vertical,
              },
              if (word.isNotEmpty) 'word': word,
            },
            Fragment.from(blocks)));
        if (span > 1) pending[column] = (until: r + span, columns: columns, word: word);
        column += columns;
      }
      continuations();
      if (cells.isNotEmpty)
        rows.add(schema.node('tableRow', heightPoints == null ? null : {
          'word': {'heightTwips': (heightPoints * 20).round(),
            'heightRule': exactHeight ? 'exact' : 'atLeast'},
        }, Fragment.from(cells)));
    }
    if (rows.isEmpty) return null;
    final widths = <int>[];
    var validWidths = true;
    for (final child in table.children) {
      final columns = child.localName == 'colgroup'
          ? child.children
          : child.localName == 'col'
              ? [child]
              : <h.Element>[];
      for (final column in columns) {
        final pt = _htmlPoints(
            _declarations(column.attributes['style'])['width'] ??
                column.attributes['width'] ??
                '');
        if (pt == null) {
          validWidths = false;
          break;
        }
        widths.addAll(
            List.filled(_span(column.attributes['span']), (pt * 20).round()));
      }
    }
    var count = 0;
    for (final row in rows) {
      var n = 0;
      for (final cell in row.children) {
        n += _span(_properties(cell, 'cell')['colspan']);
      }
      if (n > count) count = n;
    }
    // A cell width is also a column constraint. Do not let the preferred table
    // width erase asymmetric td/th widths, or read widths from nested rows.
    if (count > 0) {
      final grid = List<int?>.filled(count, null);
      if (validWidths) {
        for (var i = 0; i < widths.length && i < count; i++)
          grid[i] = widths[i];
      }
      // Explicit col/colgroup widths take precedence over cell hints.
      final declared = validWidths ? widths.length : 0;
      for (final constraint in cellWidths.where((c) => c.span == 1)) {
        final c = constraint.column;
        if (c >= count || c < declared) continue;
        if (grid[c] == null || constraint.width > grid[c]!)
          grid[c] = constraint.width;
      }
      for (final constraint in cellWidths.where((c) => c.span > 1)) {
        final missing = <int>[];
        var used = 0;
        for (var c = constraint.column;
            c < constraint.column + constraint.span && c < count;
            c++) {
          if (grid[c] == null) {
            missing.add(c);
          } else {
            used += grid[c]!;
          }
        }
        final remaining = constraint.width - used;
        if (remaining < missing.length || missing.isEmpty) continue;
        for (var i = 0; i < missing.length; i++) {
          grid[missing[i]] = ((i + 1) * remaining / missing.length).round() -
              (i * remaining / missing.length).round();
        }
      }
      final missing = [
        for (var c = 0; c < count; c++)
          if (grid[c] == null) c
      ];
      if (preferred != null && missing.isNotEmpty) {
        final used = grid.fold<int>(0, (sum, width) => sum + (width ?? 0));
        final remaining = preferred - used;
        if (remaining >= missing.length) {
          for (var i = 0; i < missing.length; i++) {
            grid[missing[i]] = ((i + 1) * remaining / missing.length).round() -
                (i * remaining / missing.length).round();
          }
        }
      }
      if (grid.every((width) => width != null && width > 0)) {
        widths
          ..clear()
          ..addAll(grid.cast<int>());
        validWidths = true;
      }
    }
    final hasGrid = validWidths && widths.isNotEmpty;
    if (hasGrid) {
      for (var r = 0; r < rows.length; r++) {
        var column = 0;
        final cells = <PMNode>[];
        for (final cell in rows[r].children) {
          final span = _span(_properties(cell, 'cell')['colspan']);
          final end = (column + span).clamp(0, widths.length);
          final width = widths.sublist(column.clamp(0, widths.length), end)
              .fold<int>(0, (sum, value) => sum + value);
          cells.add(cell.type.create({...cell.attrs,
            'word': {..._properties(cell, 'word'),
              if (width > 0) 'width': {'type': 'dxa', 'value': width}},
          }, cell.content, cell.marks));
          column += span;
        }
        rows[r] = rows[r].copy(Fragment.from(cells));
      }
    }
    final border = table.attributes['border'] == '0' ? 'nil' : 'single';
    return schema.node(
        'table',
        {
          'word': {
            'layout': hasGrid && percent == null ? 'fixed' : 'autofit',
            'width': percent != null ? {'type': 'pct', 'value': percent}
                : hasGrid ? {'type': 'dxa',
                    'value': widths.fold<int>(0, (sum, value) => sum + value)}
                : {'type': 'auto', 'value': 0},
            'cellMargins': {for (final side in ['top', 'left', 'bottom', 'right'])
              side: {'type': 'dxa', 'value': 60}},
            'borders': {for (final side in ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'])
              side: {'val': border, 'sizeEighths': 6, 'color': '000000'}},
          },
          'anchor': {'border': table.attributes['border'] ?? '1'},
          if (validWidths && widths.isNotEmpty) 'colWidths': widths,
        },
        Fragment.from(rows));
  }

  void _writeText(StringBuffer buffer, PMNode node) {
    final open = <String>[];
    for (final mark in node.marks) {
      if (mark.type.name == 'opaqueAttrs' && mark.attrs['attrs'] is Map) {
        final flags = mark.attrs['attrs'] as Map;
        final styles = <String>[
          if (flags['wordBold'] == false) 'font-weight:normal',
          if (flags['wordItalic'] == false) 'font-style:normal',
          if (flags['wordUnderline'] == false && flags['wordStrike'] == false)
            'text-decoration:none',
        ];
        if (styles.isNotEmpty) {
          buffer.write('<span style="${styles.join(';')}">');
          open.add('span');
        }
        continue;
      }
      final styles = _markCss(mark);
      if (styles.isNotEmpty) {
        buffer.write('<span style="${_escapeAttribute(styles.join(';'))}">');
        open.add('span');
      }
      final tag = _markTag(mark);
      if (tag == null) continue;
      if (mark.type.name == 'link') {
        buffer.write('<a href="${_escapeAttribute('${mark.attrs['href']}')}">');
      } else {
        buffer.write('<$tag>');
      }
      open.add(tag);
    }
    buffer.write(_escapeText(node.text ?? ''));
    for (final tag in open.reversed) {
      buffer.write('</$tag>');
    }
  }

  static String _blockTag(PMNode node) => switch (node.type.name) {
        'heading' => 'h${node.attrs['level'] ?? 1}',
        'blockquote' => 'blockquote',
        'codeBlock' => 'pre',
        'listItem' => 'li',
        _ => 'p',
      };

  static String? _markTag(Mark mark) => switch (mark.type.name) {
        'bold' => 'strong',
        'italic' => 'em',
        'underline' => 'u',
        'strike' => 's',
        'code' => 'code',
        'link' => 'a',
        'script' => mark.attrs['value'] == 'sub'
            ? 'sub'
            : mark.attrs['value'] == 'super'
                ? 'sup'
                : null,
        _ => null,
      };

  // -- área de transferência → modelo ---------------------------------------

  /// Interpreta o que veio da área de transferência.
  ///
  /// Devolve null quando não há nada aproveitável — o chamador então não
  /// gera transação, em vez de inserir um bloco vazio.
  Slice? parse({String? html, String? text, required Schema schema}) {
    if (html != null && html.isNotEmpty) {
      final internal = _parseInternal(html, schema);
      if (internal != null) return internal;
      final external = _parseHtml(html, schema);
      if (external != null) return external;
    }
    if (text != null && text.isNotEmpty) return _parseText(text, schema);
    return null;
  }

  /// A rota sem perda: o recorte que nós mesmos serializamos.
  Slice? _parseInternal(String html, Schema schema) {
    final document = html_parser.parse(html);
    final holder = document.querySelector('[$officeSliceAttribute]');
    final raw = holder?.attributes[officeSliceAttribute];
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      void clearIdentity(dynamic value) {
        if (value is Map) {
          if (value['type'] == 'textBox' && value['attrs'] is Map) {
            (value['attrs'] as Map).remove(officeTextBoxId);
          }
          for (final child in value.values.toList()) clearIdentity(child);
        } else if (value is List) {
          for (final child in value) clearIdentity(child);
        }
      }

      clearIdentity(decoded);
      return Slice.fromJSON(schema, decoded);
    } catch (_) {
      // Recorte de outra versão do schema, ou corrompido pelo caminho: cai
      // para a interpretação de HTML em vez de falhar a colagem inteira.
      return null;
    }
  }

  Slice? _parseHtml(String html, Schema schema) {
    final body = html_parser.parse(html).body;
    if (body == null) return null;
    final blocks = <PMNode>[];
    _collectBlocks(body, schema, blocks, const []);
    if (blocks.isEmpty) return null;
    return _openSlice(blocks);
  }

  /// Percorre a árvore HTML acumulando BLOCOS.
  ///
  /// Um elemento inline encontrado solto (texto direto no body, um `<span>`
  /// no meio) vira parágrafo: colar sempre produz estrutura válida para o
  /// schema, nunca texto órfão que o editor não saberia posicionar.
  void _collectBlocks(
    h.Node node,
    Schema schema,
    List<PMNode> blocks,
    List<Mark> marks, [
    String? inheritedAlign,
  ]) {
    final pending = <PMNode>[];

    void flushInline() {
      if (pending.isEmpty) return;
      // CÓPIA: Fragment.from guarda a lista recebida, e limpar `pending`
      // esvaziaria o fragmento já construído (com o tamanho antigo).
      blocks.add(schema.node('paragraph', {'align': inheritedAlign},
          Fragment.from(List.of(pending))));
      pending.clear();
    }

    for (final child in node.nodes) {
      if (child is h.Text) {
        final text = child.text;
        if (text.trim().isEmpty && pending.isEmpty) continue;
        pending.add(schema.text(text, marks));
        continue;
      }
      if (child is! h.Element) continue;

      final tag = child.localName?.toLowerCase() ?? '';
      if (const {'script', 'style', 'template'}.contains(tag)) continue;
      if (tag == 'br') {
        final type = schema.nodes['hardBreak'];
        if (type != null) pending.add(type.create());
        continue;
      }
      final childMarks = _marksFor(tag, child, schema, marks);
      final childAlign = _alignmentFor(child, inheritedAlign);
      if (tag == 'ol' || tag == 'ul') {
        flushInline();
        _parseList(child, schema, blocks, childMarks, childAlign);
        continue;
      }
      if (tag == 'table') {
        flushInline();
        final table = _parseTable(child, schema, childMarks, childAlign);
        if (table != null) blocks.add(table);
        continue;
      }
      if (_inlineTags.contains(tag)) {
        pending.addAll(_inlineOf(child, schema, childMarks));
        continue;
      }

      final block = _blockNameFor(tag);
      if (block == null) {
        // Container desconhecido (div, section, table...): desce nele em vez
        // de descartar o conteúdo.
        flushInline();
        _collectBlocks(child, schema, blocks, childMarks, childAlign);
        continue;
      }

      flushInline();
      final inline = _inlineOf(child, schema, childMarks);
      if (inline.isEmpty && block != 'paragraph') continue;
      blocks.add(schema.node(
        block,
        {
          ...?_attrsFor(block, tag),
          if (childAlign != null) 'align': childAlign
        },
        Fragment.from(inline),
      ));
    }
    flushInline();
  }

  static String? _alignmentFor(h.Element element, String? inherited) {
    final css = _declarations(element.attributes['style']);
    final raw = (css['text-align'] ??
            (element.localName == 'table' ? null : element.attributes['align']))
        ?.replaceFirst(RegExp(r'\s*!important$', caseSensitive: false), '')
        .trim()
        .toLowerCase();
    if (const ['left', 'center', 'right', 'justify'].contains(raw)) return raw;
    if (raw == 'inherit' || raw == 'unset') return inherited;
    if (raw == 'initial') return 'left';
    return element.localName == 'th' ? 'center' : inherited;
  }

  List<PMNode> _inlineOf(h.Node node, Schema schema, List<Mark> marks) {
    final result = <PMNode>[];
    for (final child in node.nodes) {
      if (child is h.Text) {
        if (child.text.isEmpty) continue;
        result.add(schema.text(child.text, marks));
        continue;
      }
      if (child is! h.Element) continue;
      final tag = child.localName?.toLowerCase() ?? '';
      if (const {'script', 'style', 'template'}.contains(tag)) continue;
      if (tag == 'br') {
        final type = schema.nodes['hardBreak'];
        if (type != null) result.add(type.create());
        continue;
      }
      result.addAll(
          _inlineOf(child, schema, _marksFor(tag, child, schema, marks)));
    }
    return result;
  }

  static List<String> _fontCss(dynamic family, dynamic size) => [
        if (family is String && family.trim().isNotEmpty)
          'font-family:"${family.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll(RegExp(r'[\r\n\f]'), ' ')}"',
        if (_points(size) != null) 'font-size:${_points(size)}pt',
      ];

  /// OOXML shading requires six RGB hex digits, not a CSS color token.
  /// Transparent colors remain in the presentation map; Word's cell shading
  /// has no alpha channel, so do not silently turn transparency into opaque ink.
  static String? _wordCellFill(String? value) {
    if (value == null) return null;
    var color = value.trim().toLowerCase();
    color = colorNameToHexMap[color] ?? color;
    if (RegExp(r'^#[0-9a-f]{3}$').hasMatch(color)) {
      return color.substring(1).split('').map((c) => '$c$c').join().toUpperCase();
    }
    if (RegExp(r'^#[0-9a-f]{6}$').hasMatch(color)) {
      return color.substring(1).toUpperCase();
    }
    final match = RegExp(r'^rgba?\(([^)]+)\)$').firstMatch(color);
    if (match == null) return null;
    final values = match[1]!.split(',').map((s) => s.trim()).toList();
    if (values.length != 3 && values.length != 4) return null;
    if (values.length == 4 && double.tryParse(values[3]) != 1) return null;
    final channels = <int>[];
    for (final value in values.take(3)) {
      final percent = value.endsWith('%');
      final number = double.tryParse(percent ? value.substring(0, value.length - 1) : value);
      if (number == null || !number.isFinite) return null;
      channels.add((percent ? number * 255 / 100 : number).clamp(0, 255).round());
    }
    return channels.map((c) => c.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  }

  static String? _color(dynamic value) {
    final text = '$value'.trim();
    return RegExp(r'^(#[0-9a-fA-F]{3,8}|[a-zA-Z]+|rgba?\([\d.,%\s]+\))$', caseSensitive: false)
            .hasMatch(text)
        ? text
        : null;
  }

  static double? _points(dynamic value) {
    final match =
        RegExp(r'^([\d.]+)\s*(pt|px|in|cm|mm)?$', caseSensitive: false)
            .firstMatch('$value'.trim());
    if (match == null) return null;
    final number = double.tryParse(match[1]!);
    if (number == null || !number.isFinite || number <= 0) return null;
    return match[2]?.toLowerCase() == 'px' ? number * 0.75 : number;
  }

  static List<String> _markCss(Mark mark) {
    final value = mark.attrs['value'];
    switch (mark.type.name) {
      case 'color':
      case 'background':
        final color = _color(value);
        return color == null
            ? []
            : [
                '${mark.type.name == 'color' ? 'color' : 'background-color'}:$color'
              ];
      case 'font':
        if (value is! String || value.trim().isEmpty) return [];
        final family = value
            .replaceAll('\\', '\\\\')
            .replaceAll('"', '\\"')
            .replaceAll(RegExp(r'[\r\n\f]'), ' ');
        return ['font-family:"$family"'];
      case 'size':
        final size = _points(value);
        return size == null ? [] : ['font-size:${size}pt'];
      case 'letterSpacing':
        final twips = mark.attrs['twips'];
        return twips is num && twips.isFinite
            ? ['letter-spacing:${twips / 20}pt']
            : [];
      default:
        return [];
    }
  }

  static const _inlineTags = {
    'span',
    'font',
    'strong',
    'b',
    'em',
    'i',
    'u',
    's',
    'strike',
    'del',
    'code',
    'a',
    'sub',
    'sup',
    'mark'
  };

  static List<Mark> _marksFor(
      String tag, h.Element element, Schema schema, List<Mark> inherited) {
    var marks = List<Mark>.of(inherited);
    void set(String name, dynamic value) {
      final type = schema.marks[name];
      if (type == null) return;
      marks = type.removeFromSet(marks);
      if (value != null) marks = type.create({'value': value}).addToSet(marks);
    }

    if (tag == 'th' && schema.marks['bold'] != null) {
      marks = officeSetRunFlag(schema, marks, 'bold', true);
    }
    final semantic = _markFor(tag, element, schema);
    if (semantic != null) marks = semantic.addToSet(marks);
    if (tag == 'sub' || tag == 'sup')
      set('script', tag == 'sub' ? 'sub' : 'super');
    if (tag == 'mark') set('background', '#ffff00');
    if (tag == 'font') {
      final color = _color(element.attributes['color']);
      if (color != null && element.attributes.containsKey('color'))
        set('color', color);
      final face = element.attributes['face'];
      if (face != null) set('font', face);
    }
    final css = <String, String>{};
    for (final declaration in (element.attributes['style'] ?? '').split(';')) {
      final colon = declaration.indexOf(':');
      if (colon <= 0) continue;
      css[declaration.substring(0, colon).trim().toLowerCase()] = declaration
          .substring(colon + 1)
          .trim()
          .replaceFirst(RegExp(r'\s*!important$', caseSensitive: false), '');
    }
    final font = css['font-family'];
    if (font != null && font.isNotEmpty) {
      var family = font.split(',').first.trim();
      if ((family.startsWith('"') && family.endsWith('"')) ||
          (family.startsWith("'") && family.endsWith("'")))
        family = family.substring(1, family.length - 1);
      if (family.isNotEmpty) set('font', family);
    }
    final size = _points(css['font-size']);
    if (size != null) set('size', size.toString());
    for (final pair in [
      ('color', 'color'),
      ('background-color', 'background'),
      ('mso-highlight', 'background')
    ]) {
      final color = css[pair.$1];
      if (color == null || _color(color) == null) continue;
      set(pair.$2, color.toLowerCase() == 'transparent' ? null : color);
    }
    void flag(String name, bool value) {
      if (schema.marks[name] == null) return;
      marks = officeSetRunFlag(schema, marks, name, value);
    }

    final weight = css['font-weight']?.toLowerCase();
    if (weight == 'normal' || weight == '400') flag('bold', false);
    if (weight == 'bold' ||
        weight == 'bolder' ||
        (int.tryParse(weight ?? '') ?? 0) >= 600) flag('bold', true);
    final italic = css['font-style']?.toLowerCase();
    if (italic == 'normal') flag('italic', false);
    if (italic == 'italic' || italic == 'oblique') flag('italic', true);
    final decoration =
        (css['text-decoration-line'] ?? css['text-decoration'])?.toLowerCase();
    if (decoration != null) {
      if (decoration == 'none') {
        flag('underline', false);
        flag('strike', false);
      }
      if (decoration.contains('underline')) flag('underline', true);
      if (decoration.contains('line-through')) flag('strike', true);
    }
    final vertical = css['vertical-align']?.toLowerCase();
    if (vertical == 'sub' || vertical == 'super') set('script', vertical);
    if (vertical == 'baseline') set('script', null);
    final spacing = css['letter-spacing'];
    if (spacing != null) {
      final match = RegExp(r'^(-?[\d.]+)\s*(pt|px)$', caseSensitive: false)
          .firstMatch(spacing);
      final amount = match == null ? null : double.tryParse(match[1]!);
      final type = schema.marks['letterSpacing'];
      if (amount != null && amount.isFinite && type != null) {
        marks = type.create({
          'twips':
              (amount * (match![2]!.toLowerCase() == 'px' ? 15 : 20)).round()
        }).addToSet(marks);
      }
    }
    return marks;
  }

  static Mark? _markFor(String tag, h.Element element, Schema schema) {
    final name = switch (tag) {
      'strong' || 'b' => 'bold',
      'em' || 'i' => 'italic',
      'u' => 'underline',
      's' || 'strike' || 'del' => 'strike',
      'code' => 'code',
      'a' => 'link',
      _ => null,
    };
    if (name == null) return null;
    final type = schema.marks[name];
    if (type == null) return null;
    if (name == 'link') {
      final href = element.attributes['href'];
      if (href == null || href.isEmpty) return null;
      return type.create({'href': href});
    }
    return type.create();
  }

  static String? _blockNameFor(String tag) => switch (tag) {
        'p' => 'paragraph',
        'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6' => 'heading',
        'blockquote' => 'blockquote',
        'pre' => 'codeBlock',
        'li' => 'listItem',
        _ => null,
      };

  static Map<String, dynamic>? _attrsFor(String block, String tag) {
    if (block != 'heading') return null;
    return {'level': int.tryParse(tag.substring(1)) ?? 1};
  }

  Slice _parseText(String text, Schema schema) {
    final blocks = <PMNode>[];
    for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
      blocks.add(schema.node('paragraph', null,
          line.isEmpty ? Fragment.empty : Fragment.from([schema.text(line)])));
    }
    return _openSlice(blocks);
  }

  /// Abre as bordas quando todo o conteúdo é bloco de texto.
  ///
  /// É o que faz colar no MEIO de um parágrafo continuar o parágrafo em vez
  /// de parti-lo em dois: um recorte fechado carrega as fronteiras dos
  /// blocos junto, e o resultado seria "antes" + novo bloco + "depois". Com
  /// as bordas abertas, a primeira linha funde no bloco atual e a última
  /// funde com o que vinha depois — o comportamento do Word.
  static Slice _openSlice(List<PMNode> blocks) {
    final mergeable = blocks
        .every((block) => block.isTextblock && block.type.name != 'listItem');
    final fragment = Fragment.from(blocks);
    return mergeable ? Slice(fragment, 1, 1) : Slice(fragment, 0, 0);
  }

  // -- escaping --------------------------------------------------------------

  static String _escapeText(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _escapeAttribute(String value) =>
      _escapeText(value).replaceAll('"', '&quot;');
}

class _ClipboardTableCell {
  _ClipboardTableCell(
      this.node, this.row, this.column, this.columns, this.rows);
  final PMNode node;
  final int row;
  final int column;
  final int columns;
  int rows;
}
