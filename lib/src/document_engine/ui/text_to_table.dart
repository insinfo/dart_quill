import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../state/index.dart';

/// Selected sibling text blocks. A partial selection keeps the surrounding
/// text outside the table; crossing a table/list boundary is not convertible.
List<PMNode>? textToTableBlocks(EditorState state) {
  if (state.selection.empty ||
      (state.selection is! TextSelection && state.selection is! AllSelection)) {
    return null;
  }
  final blocks = <PMNode>[];
  int? container;
  var invalid = false;
  state.doc.nodesBetween(state.selection.from, state.selection.to,
      (node, pos, parent, index) {
    if (!node.isTextblock) {
      if (node.isLeaf ||
          (state.selection.from <= pos &&
              state.selection.to >= pos + node.nodeSize)) invalid = true;
      return true;
    }
    final parentStart = state.doc.resolve(pos).start();
    if (container != null && container != parentStart) invalid = true;
    container ??= parentStart;
    final start = (state.selection.from - pos - 1).clamp(0, node.content.size);
    final end = (state.selection.to - pos - 1).clamp(0, node.content.size);
    if (end > start || (node.content.size == 0 && pos < state.selection.to)) {
      blocks.add(node.copy(node.content.cut(start, end)));
    }
    return false;
  });
  return invalid || blocks.isEmpty ? null : blocks;
}

/// Separators are removed from the inline fragments, without flattening marks,
/// inline objects, or paragraph formatting. Null means paragraph boundaries.
List<List<PMNode>> textToTableLines(List<PMNode> blocks, String? separator) {
  if (separator == null) return [blocks];
  if (separator.isEmpty) throw ArgumentError.value(separator, 'separator');
  return [
    for (final block in blocks) _splitBlock(block, separator),
  ];
}

List<PMNode> _splitBlock(PMNode block, String separator) {
  final cells = <PMNode>[];
  // textBetween needs placeholders for atoms so offsets remain PM offsets.
  final text = block.textBetween(0, block.content.size,
      leafText: (node) => '\uFFFC' * node.nodeSize);
  var from = 0;
  var at = text.indexOf(separator);
  while (at >= 0) {
    cells.add(block.copy(block.content.cut(from, at)));
    from = at + separator.length;
    at = text.indexOf(separator, from);
  }
  cells.add(block.copy(block.content.cut(from)));
  return cells;
}

int textToTableRowCount(List<PMNode> blocks, String? separator, int columns) =>
    textToTableLines(blocks, separator)
        .fold(0, (sum, line) => sum + (line.length + columns - 1) ~/ columns);

/// Converts selected text in one undoable edit. Each paragraph starts a new
/// row for character separators, even if the preceding row is incomplete.
bool convertTextToTable(EditorState state, void Function(Transaction) dispatch,
    {String? separator = '\t',
    required int columns,
    String autoFit = 'fixed',
    int availableTwips = 9360,
    int? columnWidthTwips}) {
  final blocks = textToTableBlocks(state);
  if (blocks == null ||
      columns < 1 ||
      columns > 63 ||
      separator == '' ||
      availableTwips <= 0 ||
      (columnWidthTwips != null && columnWidthTwips <= 0) ||
      !['fixed', 'content', 'window'].contains(autoFit)) return false;
  final schema = state.schema;
  final widths = [
    for (var col = 0; col < columns; col++)
      columnWidthTwips ??
          ((col + 1) * availableTwips ~/ columns -
              col * availableTwips ~/ columns),
  ];
  final fixed = autoFit == 'fixed';
  final rows = <PMNode>[];
  for (final line in textToTableLines(blocks, separator)) {
    for (var start = 0; start < line.length; start += columns) {
      rows.add(schema.node(
          'tableRow',
          null,
          Fragment.from([
            for (var col = 0; col < columns; col++)
              schema.node(
                  'tableCell',
                  {
                    if (fixed) 'cell': {'width': widths[col]},
                    if (fixed)
                      'word': {
                        'width': {'type': 'dxa', 'value': widths[col]}
                      },
                  },
                  Fragment.from(start + col < line.length
                      ? line[start + col]
                      : schema.node('paragraph'))),
          ])));
    }
  }
  final table = schema.node(
      'table',
      {
        if (fixed) 'colWidths': widths,
        'word': {
          'layout': fixed ? 'fixed' : 'autofit',
          'width': {
            'type': fixed
                ? 'dxa'
                : autoFit == 'window'
                    ? 'pct'
                    : 'auto',
            'value': fixed
                ? widths.reduce((a, b) => a + b)
                : autoFit == 'window'
                    ? 5000
                    : 0,
          },
          'cellMargins': {
            for (final side in ['top', 'bottom', 'left', 'right'])
              side: {'type': 'dxa', 'value': 60},
          },
          'borders': {
            for (final side in [
              'top',
              'bottom',
              'left',
              'right',
              'insideH',
              'insideV'
            ])
              side: {'val': 'single', 'sizeEighths': 4, 'color': '000000'},
          },
        },
      },
      Fragment.from(rows));
  final tr = closeHistory(state.tr)..replaceSelectionWith(table, false);
  int? tablePos;
  tr.doc.descendants((node, pos, parent, index) {
    if (identical(node, table)) tablePos = pos;
    return tablePos == null;
  });
  if (tablePos != null) {
    final cells = <int>[];
    table.descendants((node, pos, parent, index) {
      if (node.type.name == 'tableCell') cells.add(tablePos! + 1 + pos);
      return node.type.name != 'tableCell';
    });
    tr.setSelection(
        CellSelection.create(tr.doc, cells.first, cells.last, cells));
  }
  dispatch(tr.scrollIntoView());
  return true;
}
