import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../state/index.dart';
import 'table_map.dart';

/// Converts the current table, or complete selected rows, retaining rich blocks.
/// A null separator emits each cell's blocks as separate paragraphs.
bool convertTableToText(EditorState state, void Function(Transaction) dispatch,
    {String? separator = '\t', bool convertNested = true}) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null || (separator != null && separator.isEmpty)) return false;
  var fromRow = 0, toRow = map.rows;
  final selection = state.selection;
  if (selection is CellSelection) {
    final positions = selection.cellPositions.toSet();
    final cells =
        map.cells.where((cell) => positions.contains(cell.pos)).toList();
    if (cells.isNotEmpty) {
      final first =
          cells.map((cell) => cell.row).reduce((a, b) => a < b ? a : b);
      final last =
          cells.map((cell) => cell.rowEnd).reduce((a, b) => a > b ? a : b);
      if (map.cells
          .where((cell) => cell.row >= first && cell.row < last)
          .every((cell) => positions.contains(cell.pos))) {
        fromRow = first;
        toRow = last;
      }
    }
  }
  PMNode segment(int start, int end) {
    final rows = <PMNode>[];
    for (var r = start; r < end; r++) {
      final cells = <({int column, PMNode node})>[];
      for (final cell in map.cells) {
        if (cell.row != r &&
            !(r == start && cell.row < start && cell.rowEnd > start)) continue;
        final carried = cell.row < start;
        var presentation = _map(cell.node.attrs['cell']);
        var word = _map(cell.node.attrs['word']);
        if (cell.rowSpan > 1) {
          presentation['rowspan'] = (cell.rowEnd < end ? cell.rowEnd : end) - r;
        }
        if (r == start && cell.isMergeContinuation) {
          presentation['vMerge'] = 'restart';
          word['vMerge'] = 'restart';
        }
        cells.add((
          column: cell.column,
          node: cell.node.type.create(
              {
                ...cell.node.attrs,
                if (carried) 'id': null,
                if (carried) 'cellId': null,
                'cell': presentation,
                if (cell.node.attrs['word'] != null) 'word': word,
              },
              carried
                  ? Fragment.from(state.schema.node('paragraph'))
                  : cell.node.content,
              cell.node.marks)
        ));
      }
      cells.sort((a, b) => a.column.compareTo(b.column));
      rows.add(map.table
          .child(r)
          .copy(Fragment.from([for (final cell in cells) cell.node])));
    }
    return map.table.type.create({
      ...map.table.attrs,
      if (start > 0) 'id': null,
    }, Fragment.from(rows), map.table.marks);
  }

  List<PMNode> flatten(PMNode table) {
    final output = <PMNode>[];
    for (final row in table.children) {
      final line = <PMNode>[];
      var firstCell = true;
      for (final cell in row.children) {
        final blocks = <PMNode>[];
        for (final block in cell.children) {
          blocks.addAll(block.type.name == 'table' && convertNested
              ? flatten(block)
              : [block]);
        }
        if (blocks.isEmpty) blocks.add(state.schema.node('paragraph'));
        if (!firstCell && separator != null) {
          final delimiter = state.schema.text(separator);
          if (line.isEmpty || !line.last.isTextblock)
            line.add(state.schema.node('paragraph'));
          final tail = line.removeLast();
          var inline = tail.content.append(Fragment.from(delimiter));
          if (blocks.first.isTextblock)
            inline = inline.append(blocks.removeAt(0).content);
          line.add(tail.copy(inline));
        }
        line.addAll(blocks);
        firstCell = false;
      }
      if (line.isEmpty) line.add(state.schema.node('paragraph'));
      output.addAll(line);
    }
    return output;
  }

  final before = fromRow > 0 ? segment(0, fromRow) : null;
  final after = toRow < map.rows ? segment(toRow, map.rows) : null;
  final text = flatten(segment(fromRow, toRow));
  if (text.isEmpty) return false;
  final tr = closeHistory(state.tr)
    ..replaceWith(
        map.tablePos,
        map.tablePos + map.table.nodeSize,
        Fragment.from(
            [if (before != null) before, ...text, if (after != null) after]));
  final from = map.tablePos + (before?.nodeSize ?? 0);
  final to = from + text.fold<int>(0, (sum, node) => sum + node.nodeSize);
  tr.setSelection(
      TextSelection.between(tr.doc.resolve(from), tr.doc.resolve(to)));
  dispatch(tr.scrollIntoView());
  return true;
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
