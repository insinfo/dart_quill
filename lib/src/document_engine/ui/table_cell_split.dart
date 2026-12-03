import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../state/index.dart';
import 'table_map.dart';

class _SplitRect {
  _SplitRect(this.node, this.left, this.right, this.top, this.bottom);
  final PMNode node;
  final int left, right, top;
  int bottom;
}

/// Divides the selected rectangle, refining the shared grid without resizing
/// neighboring cells. Both omitted rowspan slots and OOXML continuations are
/// normalized to rectangles, then emitted as explicit vMerge rows for DOCX.
bool splitTableCells(
  EditorState state,
  void Function(Transaction) dispatch, {
  required int columns,
  required int rows,
  bool mergeFirst = true,
  List<int> projectedWidths = const [],
}) {
  if (columns < 1 || columns > 63 || rows < 1 || rows > 63) return false;
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final current = map?.cellAt(state.selection.from);
  if (map == null || current == null) return false;
  final rects = <_SplitRect>[];
  final owners = <int, _SplitRect>{};
  for (final cell in map.cells) {
    _SplitRect? owner;
    if (cell.isMergeContinuation) {
      for (final candidate in rects.reversed) {
        if (candidate.left == cell.column &&
            candidate.right == cell.columnEnd &&
            candidate.bottom == cell.row) {
          owner = candidate;
          owner.bottom = cell.row + 1;
          break;
        }
      }
    }
    owner ??= _SplitRect(
        cell.node, cell.column, cell.columnEnd, cell.row, cell.rowEnd);
    if (!rects.contains(owner)) rects.add(owner);
    owners[cell.pos] = owner;
  }
  final selection = state.selection;
  final selected = selection is CellSelection
      ? {
          for (final pos in selection.cellPositions)
            if (owners[pos] != null) owners[pos]!
        }
      : {owners[current.pos]!};
  if (selected.isEmpty) return false;
  var targets = selected.toList()
    ..sort((a, b) =>
        a.top != b.top ? a.top.compareTo(b.top) : a.left.compareTo(b.left));
  if (mergeFirst && targets.length > 1) {
    var l = targets.first.left, r = targets.first.right;
    var t = targets.first.top, b = targets.first.bottom;
    for (final item in targets) {
      if (item.left < l) l = item.left;
      if (item.right > r) r = item.right;
      if (item.top < t) t = item.top;
      if (item.bottom > b) b = item.bottom;
    }
    // Never absorb a partially selected merged cell or an unselected hole.
    if (rects.any((item) =>
        item.left < r &&
        item.right > l &&
        item.top < b &&
        item.bottom > t &&
        !selected.contains(item))) return false;
    final blocks = [for (final item in targets) ...item.node.children];
    targets = [
      _SplitRect(targets.first.node.copy(Fragment.from(blocks)), l, r, t, b)
    ];
  }
  final declared = map.table.attrs['colWidths'];
  final widths = [
    for (var c = 0; c < map.columns; c++)
      if (c < projectedWidths.length && projectedWidths[c] > 0)
        projectedWidths[c]
      else if (declared is List &&
          c < declared.length &&
          declared[c] is num &&
          declared[c] > 0)
        (declared[c] as num).round()
      else
        1440
  ];
  final x = <int>[0];
  for (final width in widths) x.add(x.last + width);
  final xs = x.toSet();
  final ys = {for (var r = 0; r <= map.rows; r++) r * rows};
  for (final target in targets) {
    final start = x[target.left], width = x[target.right] - start;
    if (width < columns) return false;
    for (var c = 1; c < columns; c++)
      xs.add(start + (width * c / columns).round());
    for (var r = 1; r < rows; r++)
      ys.add(target.top * rows + (target.bottom - target.top) * r);
  }
  final gridX = xs.toList()..sort();
  final gridY = ys.toList()..sort();
  final output = <_SplitRect>[];
  for (final rect in rects.where((rect) => !selected.contains(rect))) {
    output.add(_SplitRect(rect.node, x[rect.left], x[rect.right],
        rect.top * rows, rect.bottom * rows));
  }
  final selectedRects = <_SplitRect>[];
  for (final target in targets) {
    final left = x[target.left], width = x[target.right] - left;
    final height = target.bottom - target.top;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        final first = r == 0 && c == 0;
        final blocks = target.node.children.toList();
        final base = blocks.length ~/ columns;
        final extra = blocks.length % columns;
        final start = c * base + (c < extra ? c : extra);
        final count = base + (c < extra ? 1 : 0);
        final content = r == 0 && count > 0
            ? Fragment.from(blocks.sublist(start, start + count))
            : Fragment.from(state.schema.node('paragraph'));
        final node = target.node.type.create({
          ...target.node.attrs,
          if (!first) 'id': null,
          if (!first) 'cellId': null,
        }, content);
        final rect = _SplitRect(
            node,
            left + (width * c / columns).round(),
            left + (width * (c + 1) / columns).round(),
            target.top * rows + height * r,
            target.top * rows + height * (r + 1));
        selectedRects.add(rect);
        output.add(rect);
      }
    }
  }
  final newRows = <PMNode>[];
  final selectionOffsets = <int>[];
  var rowOffset = 1;
  for (var r = 0; r < gridY.length - 1; r++) {
    final top = gridY[r], bottom = gridY[r + 1];
    final active = output
        .where((rect) => rect.top <= top && rect.bottom >= bottom)
        .toList()
      ..sort((a, b) => a.left.compareTo(b.left));
    final cells = <PMNode>[];
    var cellOffset = rowOffset + 1;
    for (final rect in active) {
      final first = rect.top == top;
      final span = gridX.indexOf(rect.right) - gridX.indexOf(rect.left);
      final continued = rect.bottom > bottom;
      final presentation = _map(rect.node.attrs['cell'])
        ..remove('rowspan')
        ..remove('vMerge')
        ..remove('colspan');
      final word = _map(rect.node.attrs['word'])
        ..remove('vMerge')
        ..remove('gridSpan')
        ..remove('sourceSignature');
      if (span > 1) {
        presentation['colspan'] = span;
        word['gridSpan'] = span;
      }
      if (!first || continued) {
        presentation['vMerge'] = first ? 'restart' : 'continue';
        word['vMerge'] = first ? 'restart' : 'continue';
      }
      final width = rect.right - rect.left;
      presentation['widthTwips'] = width;
      word['width'] = {'type': 'dxa', 'value': width};
      final node = rect.node.type.create(
          {
            ...rect.node.attrs,
            if (!first) 'id': null,
            if (!first) 'cellId': null,
            'cell': presentation,
            'word': word,
          },
          first
              ? rect.node.content
              : Fragment.from(state.schema.node('paragraph')));
      cells.add(node);
      if (first && selectedRects.contains(rect))
        selectionOffsets.add(cellOffset);
      cellOffset += node.nodeSize;
    }
    final sourceIndex = top ~/ rows;
    final source = map.table.child(sourceIndex);
    final rowWord = _map(source.attrs['word']);
    final height = rowWord['heightTwips'];
    if (height is num && bottom - top < rows) {
      rowWord['heightTwips'] =
          (height * (bottom % rows == 0 ? rows : bottom % rows) / rows)
                  .round() -
              (height * (top % rows) / rows).round();
    }
    final row = source.type.create({
      ...source.attrs,
      if (source.attrs['word'] != null) 'word': rowWord,
      if (top % rows != 0) 'id': null,
      if (top % rows != 0) 'rowId': null,
    }, Fragment.from(cells));
    newRows.add(row);
    rowOffset += row.nodeSize;
  }
  final table = map.table.type.create({
    ...map.table.attrs,
    'colWidths': [
      for (var c = 0; c < gridX.length - 1; c++) gridX[c + 1] - gridX[c]
    ],
    'word': {
      ..._map(map.table.attrs['word']),
      if (map.table.attrs['word'] == null)
        'cellMargins': {
          for (final edge in ['top', 'bottom', 'left', 'right'])
            edge: {'type': 'dxa', 'value': 60}
        },
      'layout': 'fixed',
      'width': {'type': 'dxa', 'value': x.last}
    },
  }, Fragment.from(newRows));
  final tr = closeHistory(state.tr)
    ..replaceWith(map.tablePos, map.tablePos + map.table.nodeSize, table);
  final positions = [
    for (final offset in selectionOffsets) map.tablePos + offset
  ];
  tr.setSelection(
      CellSelection.create(tr.doc, positions.first, positions.last, positions));
  dispatch(tr.scrollIntoView());
  return true;
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
