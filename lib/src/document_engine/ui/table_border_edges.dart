import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../state/index.dart';
import 'table_map.dart';

/// Paints physical cell edges and both owners of shared grid boundaries.
/// Widths, text, topology and the current selection stay unchanged.
bool paintTableBorderEdges(
    EditorState state,
    void Function(Transaction) dispatch,
    Map<int, Set<String>> edges,
    Map<String, dynamic> border) {
  final patches = <int, Map<String, dynamic>>{};
  final nodes = <int, PMNode>{};
  void set(OfficeTableCell cell, String side) {
    nodes[cell.pos] = cell.node;
    (patches[cell.pos] ??= {})[side] = Map<String, dynamic>.from(border);
  }

  for (final entry in edges.entries) {
    if (entry.key < 0 ||
        entry.key >= state.doc.content.size ||
        state.doc.nodeAt(entry.key)?.type.name != 'tableCell') continue;
    final map = OfficeTableMap.at(state.doc, entry.key + 1);
    final cell = map?.cellAt(entry.key + 1);
    if (map == null || cell == null) continue;
    for (final side in entry.value) {
      if (!['top', 'bottom', 'left', 'right'].contains(side)) continue;
      set(cell, side);
      for (final other in map.cells) {
        if (other.pos == cell.pos) continue;
        final horizontalOverlap =
            other.column < cell.columnEnd && other.columnEnd > cell.column;
        final verticalOverlap =
            other.row < cell.rowEnd && other.rowEnd > cell.row;
        if (side == 'top' && horizontalOverlap && other.rowEnd == cell.row)
          set(other, 'bottom');
        if (side == 'bottom' && horizontalOverlap && other.row == cell.rowEnd)
          set(other, 'top');
        if (side == 'left' && verticalOverlap && other.columnEnd == cell.column)
          set(other, 'right');
        if (side == 'right' &&
            verticalOverlap &&
            other.column == cell.columnEnd) set(other, 'left');
      }
    }
  }
  if (patches.isEmpty) return false;
  final tr = closeHistory(state.tr);
  for (final entry in patches.entries) {
    final node = nodes[entry.key]!;
    final word = node.attrs['word'] is Map
        ? Map<String, dynamic>.from(node.attrs['word'])
        : <String, dynamic>{};
    final borders = word['borders'] is Map
        ? Map<String, dynamic>.from(word['borders'])
        : <String, dynamic>{};
    tr.setNodeMarkup(entry.key, null, {
      ...node.attrs,
      'word': {
        ...word,
        'borders': {...borders, ...entry.value}
      },
    });
  }
  final selection = state.selection;
  if (selection is CellSelection) {
    tr.setSelection(CellSelection.create(tr.doc, selection.anchorCellPos,
        selection.headCellPos, selection.cellPositions));
  }
  dispatch(tr);
  return true;
}
