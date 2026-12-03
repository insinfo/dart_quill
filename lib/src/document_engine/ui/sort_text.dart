library;

import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../state/index.dart';
import 'controller.dart';
import 'table_map.dart';
import 'sort_text_compare_stub.dart'
    if (dart.library.js_interop) 'sort_text_compare_web.dart';

enum OfficeSortType { text, number, date }

class OfficeSortKey {
  const OfficeSortKey(
      {this.field = 0,
      this.type = OfficeSortType.text,
      this.descending = false});

  /// 0: whole paragraph; 1 and above: separated fields or table columns.
  final int field;
  final OfficeSortType type;
  final bool descending;
}

class OfficeSortOptions {
  const OfficeSortOptions(
      {this.keys = const [OfficeSortKey()],
      this.header = false,
      this.onlyColumns = false,
      this.separator = '\t',
      this.caseSensitive = false,
      this.locale = 'pt-BR'});
  final List<OfficeSortKey> keys;
  final bool header, caseSensitive, onlyColumns;
  final String separator, locale;
}

class OfficeSortRange {
  const OfficeSortRange(this.from, this.to, this.blocks,
      {this.error,
      this.table,
      this.firstRow = 0,
      this.columnFrom,
      this.columnTo});
  final int from, to;
  final List<PMNode> blocks;
  final String? error;
  final OfficeTableMap? table;
  final int firstRow;

  /// Half-open column interval of a rectangular partial-width cell selection.
  final int? columnFrom, columnTo;
  bool get canSortColumns => columnFrom != null && columnTo != null;
}

/// A selection sorts its complete paragraphs. With a caret, Word sorts the
/// current story. Tables require row sorting, never flattening their text.
OfficeSortRange officeSortRange(EditorState state) {
  final selection = state.selection;
  final table =
      selection is NodeSelection && selection.node.type.name == 'table'
          ? OfficeTableMap.of(state.doc, selection.from)
          : OfficeTableMap.at(state.doc, selection.from);
  if (table != null &&
      (selection is NodeSelection ||
          selection is CellSelection ||
          OfficeTableMap.at(state.doc, selection.to)?.tablePos ==
              table.tablePos)) {
    var firstRow = 0, lastRow = table.rows;
    final cells = selection is CellSelection
        ? table.cells
            .where((cell) => selection.cellPositions.contains(cell.pos))
            .toList()
        : !selection.empty && selection is TextSelection
            ? table.cells
                .where((cell) =>
                    cell.pos < selection.to &&
                    cell.pos + cell.node.nodeSize > selection.from)
                .toList()
            : <OfficeTableCell>[];
    if (cells.length > 1) {
      firstRow = cells.first.row;
      lastRow = cells.last.rowEnd.clamp(firstRow + 1, table.rows);
    }
    int? columnFrom, columnTo;
    if (selection is CellSelection && cells.length > 1) {
      final left =
          cells.map((cell) => cell.column).reduce((a, b) => a < b ? a : b);
      final right =
          cells.map((cell) => cell.columnEnd).reduce((a, b) => a > b ? a : b);
      if (right - left < table.columns &&
          cells.length == (lastRow - firstRow) * (right - left) &&
          cells.every((cell) => cell.rowSpan == 1 && cell.columnSpan == 1)) {
        columnFrom = left;
        columnTo = right;
      }
    }
    var from = table.tablePos + 1;
    for (var i = 0; i < firstRow; i++) from += table.table.child(i).nodeSize;
    final rows = [
      for (var i = firstRow; i < lastRow; i++) table.table.child(i)
    ];
    final merged = table.cells.any((cell) =>
        cell.rowSpan > 1 || cell.columnSpan > 1 || cell.isMergeContinuation);
    final irregular = table.cells.length != table.rows * table.columns ||
        table.cells.any((cell) => cell.column != cell.cellIndex);
    return OfficeSortRange(
        from, from + rows.fold<int>(0, (n, row) => n + row.nodeSize), rows,
        table: table,
        firstRow: firstRow,
        columnFrom: columnFrom,
        columnTo: columnTo,
        error: merged
            ? 'Não é possível classificar uma tabela que contém células mescladas.'
            : irregular
                ? 'Não é possível classificar uma tabela com linhas de tamanhos diferentes.'
                : null);
  }
  final blocks = <PMNode>[];
  var from = -1, to = 0;
  final first = selection.empty ? 0 : selection.fromRes.index(0);
  var last =
      selection.empty ? state.doc.childCount : selection.toRes.index(0) + 1;
  if (!selection.empty &&
      selection.toRes.depth > 0 &&
      selection.toRes.parentOffset == 0 &&
      selection.to > selection.from) last--;
  last = last.clamp(first + 1, state.doc.childCount);
  var pos = 0;
  for (var i = 0; i < state.doc.childCount; i++) {
    final node = state.doc.child(i);
    if (i >= first && i < last) {
      if (from < 0) from = pos;
      blocks.add(node);
      to = pos + node.nodeSize;
    }
    pos += node.nodeSize;
  }
  final unsupported = blocks.any((node) =>
      !node.isTextblock ||
      node.attrs['style'] is Map &&
          (node.attrs['style'] as Map)['sectionBreak'] == true);
  return OfficeSortRange(from < 0 ? 0 : from, to, blocks,
      error: unsupported
          ? 'Selecione somente parágrafos de texto, sem tabelas ou quebras de seção.'
          : null);
}

num? officeSortNumber(String text, String locale) {
  final match = RegExp(r'[-+]?\d[\d.,]*').firstMatch(text.trim());
  if (match == null) return null;
  var value = match.group(0)!;
  if (locale.startsWith('pt')) {
    value = value.replaceAll('.', '').replaceAll(',', '.');
  } else {
    value = value.replaceAll(',', '');
  }
  return num.tryParse(value);
}

DateTime? officeSortDate(String text, String locale) {
  final value = text.trim();
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(value);
  final local =
      RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2}|\d{4})$').firstMatch(value);
  if (iso == null && local == null) return null;
  final parts = [
    for (var i = 1; i <= 3; i++) int.parse((iso ?? local)!.group(i)!)
  ];
  var year = iso != null ? parts[0] : parts[2];
  if (year < 100) year += year < 30 ? 2000 : 1900;
  final month = iso != null
      ? parts[1]
      : locale == 'en-US'
          ? parts[0]
          : parts[1];
  final day = iso != null
      ? parts[2]
      : locale == 'en-US'
          ? parts[1]
          : parts[0];
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day
      ? date
      : null;
}

OfficeSortType officeGuessSortType(String text, String locale) {
  if (officeSortDate(text, locale) != null) return OfficeSortType.date;
  if (RegExp(r'^\s*[-+]?\d[\d.,]*\s*$').hasMatch(text))
    return OfficeSortType.number;
  return OfficeSortType.text;
}

/// Sorts paragraphs or complete table rows without rebuilding their contents.
List<PMNode> officeSortedParagraphs(
    List<PMNode> blocks, OfficeSortOptions options) {
  final compareText =
      officeTextComparator(options.locale, options.caseSensitive);
  final offset = options.header && blocks.isNotEmpty ? 1 : 0;
  final rows = [
    for (var i = offset; i < blocks.length; i++) (index: i, node: blocks[i])
  ];
  String value(PMNode node, OfficeSortKey key) {
    if (node.type.name == 'tableRow') {
      final column = key.field - 1;
      if (column < 0 || column >= node.childCount) return '';
      final cell = node.child(column);
      return cell
          .textBetween(0, cell.content.size, blockSeparator: '\n')
          .trim();
    }
    final text = node.textContent;
    if (key.field == 0) return text.trim();
    final fields = text.split(options.separator);
    return key.field <= fields.length ? fields[key.field - 1].trim() : '';
  }

  int nullable(num? a, num? b) => a == null
      ? (b == null ? 0 : -1)
      : b == null
          ? 1
          : a.compareTo(b);
  rows.sort((a, b) {
    for (final key in options.keys) {
      final left = value(a.node, key), right = value(b.node, key);
      final order = switch (key.type) {
        OfficeSortType.text => compareText(left, right),
        OfficeSortType.number => nullable(
            officeSortNumber(left, options.locale),
            officeSortNumber(right, options.locale)),
        OfficeSortType.date => nullable(
            officeSortDate(left, options.locale)?.millisecondsSinceEpoch,
            officeSortDate(right, options.locale)?.millisecondsSinceEpoch),
      };
      if (order != 0) return key.descending ? -order : order;
    }
    return a.index.compareTo(b.index); // equal keys retain their original order
  });
  return [if (offset == 1) blocks.first, ...rows.map((row) => row.node)];
}

/// With "column only", reorder selected cells as a rectangular strip; row
/// properties and every cell outside the strip remain at their original place.
List<PMNode> officeSortedRangeBlocks(
    OfficeSortRange range, OfficeSortOptions options) {
  if (range.error != null || options.onlyColumns && !range.canSortColumns)
    return range.blocks;
  final ordered = officeSortedParagraphs(range.blocks, options);
  if (!options.onlyColumns || !range.canSortColumns) return ordered;
  return [
    for (var i = 0; i < ordered.length; i++)
      identical(ordered[i], range.blocks[i])
          ? range.blocks[i]
          : range.blocks[i].copy(Fragment.from([
              for (var column = 0;
                  column < range.blocks[i].childCount;
                  column++)
                column >= range.columnFrom! && column < range.columnTo!
                    ? ordered[i].child(column)
                    : range.blocks[i].child(column),
            ])),
  ];
}

void applyOfficeSort(
    OfficeWordController c, OfficeSortRange range, OfficeSortOptions options) {
  if (range.error != null || range.blocks.length < 2) return;
  final ordered = officeSortedRangeBlocks(range, options);
  if (List.generate(
          ordered.length, (i) => identical(ordered[i], range.blocks[i]))
      .every((same) => same)) return;
  c.dispatch(closeHistory(c.activeView.state.tr));
  final tr = c.activeView.state.tr;
  tr.replaceWith(range.from, range.to, Fragment.from(ordered));
  if (range.table != null) {
    final table = OfficeTableMap.of(tr.doc, range.table!.tablePos);
    final cells = table.cells
        .where((cell) =>
            cell.row >= range.firstRow &&
            cell.row < range.firstRow + range.blocks.length &&
            (!range.canSortColumns ||
                cell.column >= range.columnFrom! &&
                    cell.column < range.columnTo!))
        .toList();
    tr.setSelection(CellSelection.create(tr.doc, cells.first.pos,
        cells.last.pos, cells.map((cell) => cell.pos).toList()));
  } else {
    tr.setSelection(TextSelection.create(tr.doc, range.from + 1, range.to - 1));
  }
  c.dispatch(tr);
  c.dispatch(closeHistory(c.activeView.state.tr));
}
