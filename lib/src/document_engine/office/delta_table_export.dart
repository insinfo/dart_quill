import '../../converters/html/from_html/parser/colors.dart';
import '../model/index.dart';

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

int _span(dynamic value) {
  final number = value is num ? value.toInt() : int.tryParse('$value');
  return number != null && number > 0 ? number : 1;
}

int _columns(PMNode cell) => _span(_map(cell.attrs['cell'])['colspan'] ??
    _map(cell.attrs['word'])['gridSpan']);

/// Delta omits cells covered by a rowspan; Word requires explicit continuations.
/// Adapt a copy at the export boundary, leaving document positions and history intact.
PMNode officeTableWithExplicitMerges(PMNode table) {
  var hasRowspan = false;
  for (var r = 0; r < table.childCount; r++) {
    final row = table.child(r);
    for (var c = 0; c < row.childCount; c++) {
      final cell = row.child(c);
      final presentation = _map(cell.attrs['cell']);
      final merge =
          presentation['vMerge'] ?? _map(cell.attrs['word'])['vMerge'];
      // Like the compositor, native Word tables already use explicit slots.
      if (merge != null && '$merge'.isNotEmpty) return table;
      hasRowspan |= _span(presentation['rowspan']) > 1;
    }
  }
  if (!hasRowspan) return table;

  PMNode merged(PMNode cell, String merge, {bool empty = false}) {
    return cell.type.create(
        {
          ...cell.attrs,
          'cell': {..._map(cell.attrs['cell'])}..remove('rowspan'),
          'word': {..._map(cell.attrs['word']), 'vMerge': merge},
        },
        empty
            ? Fragment.from([table.type.schema.node('paragraph')])
            : cell.content,
        cell.marks);
  }

  final active = <int, ({PMNode cell, int end})>{};
  final rows = <PMNode>[];
  for (var r = 0; r < table.childCount; r++) {
    final row = table.child(r);
    active.removeWhere((_, entry) => entry.end < r);
    final positioned = <int, PMNode>{
      for (final entry in active.entries)
        entry.key: merged(entry.value.cell, 'continue', empty: true),
    };
    final occupied = <int>{
      for (final entry in active.entries)
        for (var col = entry.key;
            col < entry.key + _columns(entry.value.cell);
            col++)
          col,
    };
    final rowWord = _map(row.attrs['word']);
    var column = (rowWord['gridBefore'] as num?)?.toInt() ?? 0;
    for (var c = 0; c < row.childCount; c++) {
      final cell = row.child(c);
      final span = _columns(cell);
      while (List.generate(span, (i) => column + i).any(occupied.contains)) {
        column++;
      }
      final height = _span(_map(cell.attrs['cell'])['rowspan']);
      positioned[column] = height > 1 ? merged(cell, 'restart') : cell;
      if (height > 1) active[column] = (cell: cell, end: r + height - 1);
      column += span;
    }
    final cells = <PMNode>[];
    column = (rowWord['gridBefore'] as num?)?.toInt() ?? 0;
    for (final start in positioned.keys.toList()..sort()) {
      if (start > column) {
        // A wide cell may skip an occupied slot, leaving a gap in a sparse row.
        cells.add(table.type.schema.node(
            'tableCell',
            {
              'cell': {'colspan': start - column},
            },
            Fragment.from([table.type.schema.node('paragraph')])));
      }
      final cell = positioned[start]!;
      cells.add(cell);
      column = start + _columns(cell);
    }
    rows.add(row.copy(Fragment.from(cells)));
  }
  return table.copy(Fragment.from(rows));
}

String? _css(dynamic style, String property) {
  if (style is Map) return style[property]?.toString();
  if (style is! String) return null;
  for (final entry in style.split(';')) {
    final colon = entry.indexOf(':');
    if (colon >= 0 &&
        entry.substring(0, colon).trim().toLowerCase() == property) {
      return entry.substring(colon + 1).trim();
    }
  }
  return null;
}

/// Convert the opaque CSS colors supported by the editor to OOXML sRGB.
String? _fill(dynamic raw) {
  if (raw == null) return null;
  var value = '$raw'.trim().toLowerCase();
  if (['transparent', 'auto', 'none'].contains(value)) return 'auto';
  if (RegExp(r'^#?[0-9a-f]{3}$').hasMatch(value)) {
    value = value.replaceFirst('#', '');
    return value.split('').map((c) => '$c$c').join().toUpperCase();
  }
  if (RegExp(r'^#?[0-9a-f]{6}$').hasMatch(value)) {
    return value.replaceFirst('#', '').toUpperCase();
  }
  try {
    // The shared CSS converter emits ARGB for functional colors, RGB for names.
    final hex = colorToHex(value)?.replaceFirst('#', '').toUpperCase();
    if (hex?.length == 6) return hex;
    if (hex?.length == 8 && hex!.startsWith('FF')) return hex.substring(2);
    if (hex?.length == 8 && hex!.startsWith('00')) return 'auto';
  } on Object {
    // Unknown CSS values must never produce invalid DOCX color attributes.
  }
  return null;
}

/// Include Delta cell presentation without replacing unrelated Word metadata.
Map<String, dynamic>? officeCellWordProperties(PMNode cell) {
  final word = _map(cell.attrs['word']);
  final presentation = _map(cell.attrs['cell']);
  if (presentation['colspan'] != null) {
    word['gridSpan'] = _span(presentation['colspan']);
  }
  if (presentation['vMerge'] != null) word['vMerge'] = presentation['vMerge'];
  final align = presentation['verticalAlign'] ??
      presentation['vertical-align'] ??
      _css(presentation['style'], 'vertical-align');
  if (align != null) {
    final normalized = switch ('$align'.toLowerCase()) {
      'middle' || 'center' => 'center',
      'bottom' => 'bottom',
      'top' => 'top',
      _ => null,
    };
    if (normalized != null) word['vAlign'] = normalized;
  }
  final fill = _fill(presentation['background'] ??
      presentation['background-color'] ??
      _css(presentation['style'], 'background-color'));
  final shading = _map(word['shading']);
  if (fill != null &&
      '${shading['fill']}'.toUpperCase() != fill.toUpperCase()) {
    word['shading'] = {'val': 'clear', 'fill': fill};
  }
  return word.isEmpty ? null : word;
}
