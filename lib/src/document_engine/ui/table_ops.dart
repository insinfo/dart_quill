/// Operações estruturais de tabela — funções PURAS sobre o estado.
///
/// Separadas da UI de propósito: a aba contextual e uma futura quickbar
/// flutuante chamam as MESMAS funções, e elas são testáveis sem montar
/// chrome nenhum.
library;

import '../history/history.dart' show closeHistory;

import '../model/index.dart';
import '../office/table_style.dart';
import '../office/table_defaults.dart';
import '../office/table_width.dart';
import '../office/style_catalog.dart';
import '../state/index.dart';
import 'table_map.dart';
import 'table_cell_split.dart';
export 'table_cell_split.dart';

/// A profundidade da tabela que contém a seleção, ou null.
int? tableDepthOf(EditorState state) {
  final resolved = state.selection.fromRes;
  for (var depth = resolved.depth; depth > 0; depth--) {
    if (resolved.node(depth).type.name == 'table') return depth;
  }
  return null;
}

// -- seleção retangular de células -------------------------------------------

/// Seleciona o retângulo de células entre as posições [anchorPos] e
/// [headPos] (posições quaisquer DENTRO das duas células).
///
/// Devolve false quando as duas posições não estão na MESMA tabela — uma
/// seleção que atravessa tabelas não tem retângulo, e tentar inventá-lo
/// produziria operações estruturais sobre a árvore errada.
bool selectCellRange(
  EditorState state,
  void Function(Transaction) dispatch,
  int anchorPos,
  int headPos,
) {
  final map = OfficeTableMap.at(state.doc, anchorPos);
  if (map == null) return false;
  final headMap = OfficeTableMap.at(state.doc, headPos);
  if (headMap == null || headMap.tablePos != map.tablePos) return false;

  final anchorCell = map.cellAt(anchorPos);
  final headCell = map.cellAt(headPos);
  if (anchorCell == null || headCell == null) return false;

  final rectangle = map.rectangleBetween(anchorCell, headCell);
  final cells = map.cellsIn(
    fromRow: rectangle.fromRow,
    toRow: rectangle.toRow,
    fromColumn: rectangle.fromColumn,
    toColumn: rectangle.toColumn,
  );
  if (cells.isEmpty) return false;
  dispatch(state.tr
    ..setSelection(CellSelection.create(
      state.doc,
      anchorCell.pos,
      headCell.pos,
      [for (final cell in cells) cell.pos],
    )));
  return true;
}

/// Seleciona a LINHA inteira que contém a seleção.
bool selectTableRow(EditorState state, void Function(Transaction) dispatch) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final cell = map?.cellAt(state.selection.from);
  if (map == null || cell == null || map.columns == 0) return false;
  final first = map.cellCovering(cell.row, 0);
  final last = map.cellCovering(cell.row, map.columns - 1);
  if (first == null || last == null) return false;
  return selectCellRange(state, dispatch, first.pos + 1, last.pos + 1);
}

/// Seleciona a COLUNA inteira que contém a seleção.
bool selectTableColumn(EditorState state, void Function(Transaction) dispatch) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final cell = map?.cellAt(state.selection.from);
  if (map == null || cell == null || map.rows == 0) return false;
  final first = map.cellCovering(0, cell.column);
  final last = map.cellCovering(map.rows - 1, cell.column);
  if (first == null || last == null) return false;
  return selectCellRange(state, dispatch, first.pos + 1, last.pos + 1);
}

/// Seleciona a TABELA inteira (o que a âncora ⊞ faz no Word).
bool selectWholeTable(EditorState state, void Function(Transaction) dispatch) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null || map.rows == 0 || map.columns == 0) return false;
  final first = map.cellCovering(0, 0);
  final last = map.cellCovering(map.rows - 1, map.columns - 1);
  if (first == null || last == null) return false;
  return selectCellRange(state, dispatch, first.pos + 1, last.pos + 1);
}

/// Copies every selected cell as a closed table, preserving row/cell metadata
/// and only the selected column widths. A CellSelection's first range alone
/// is not its clipboard content.
Slice? selectedCellsSlice(EditorState state) {
  final selection = state.selection;
  if (selection is! CellSelection) return null;
  final scope = tableFormatScope(state);
  if (scope == null || scope.cells.isEmpty) return null;
  final selected = selection.cellPositions.toSet();
  final rows = <PMNode>[];
  for (var r = 0; r < scope.map.rows; r++) {
    final cells = scope.map.cells
        .where((c) => c.row == r && selected.contains(c.pos)).toList();
    if (cells.isNotEmpty) {
      rows.add(scope.map.table.child(r).copy(
          Fragment.from([for (final c in cells) c.node])));
    }
  }
  var left = scope.map.columns, right = 0;
  for (final cell in scope.cells) {
    if (cell.column < left) left = cell.column;
    if (cell.columnEnd > right) right = cell.columnEnd;
  }
  final attrs = {...scope.map.table.attrs};
  final widths = attrs['colWidths'];
  if (widths is List && widths.length >= right) {
    attrs['colWidths'] = widths.sublist(left, right);
  }
  return Slice(Fragment.from(state.schema.node('table', attrs,
      Fragment.from(rows))), 0, 0);
}

/// Paste a rectangular table into a structural cell selection. Word inserts
/// rows before a full-row selection, but fills a matching selected column or
/// interior rectangle cell by cell. A single-cell destination retains normal
/// nested-table paste semantics.
Transaction? pasteSelectedTableCells(EditorState state, Slice slice) {
  final selection = state.selection;
  if (selection is! CellSelection || selection.cellPositions.length < 2 ||
      slice.content.childCount == 0) return null;
  final tableSource = slice.content.childCount == 1 &&
      slice.content.child(0).type.name == 'table';
  final sourceNode = tableSource ? slice.content.child(0)
      : _textCellMatrix(state.schema, slice.content);
  if (sourceNode == null) return null;
  final scope = tableFormatScope(state);
  if (scope == null || scope.cells.isEmpty) return null;
  final table = scope.map;
  final source = OfficeTableMap.of(state.schema.topNodeType.create(null,
      Fragment.from(sourceNode)), 0);
  bool simple(OfficeTableCell c) => c.columnSpan == 1 && c.rowSpan == 1 &&
      !c.isMergeContinuation;
  if (source.cells.isEmpty || !source.cells.every(simple) ||
      !scope.cells.every(simple)) return null;
  final top = scope.cells.map((c) => c.row).reduce((a, b) => a < b ? a : b);
  final bottom = scope.cells.map((c) => c.rowEnd).reduce((a, b) => a > b ? a : b);
  final left = scope.cells.map((c) => c.column).reduce((a, b) => a < b ? a : b);
  final right = scope.cells.map((c) => c.columnEnd).reduce((a, b) => a > b ? a : b);
  if (scope.cells.length != (bottom - top) * (right - left) ||
      source.cells.length != source.rows * source.columns) return null;
  final tr = closeHistory(state.tr);
  if (tableSource && left == 0 && right == table.columns &&
      source.columns == table.columns && table.cells.every(simple)) {
    final at = tableRowPositions(table)[top];
    tr.insert(at, source.table.content);
    // Keep the inserted rows selected, with their new document positions.
    final updated = OfficeTableMap.of(tr.doc, table.tablePos);
    final inserted = updated.cellsIn(fromRow: top, toRow: top + source.rows - 1,
        fromColumn: 0, toColumn: table.columns - 1);
    tr.setSelection(CellSelection.create(tr.doc, inserted.first.pos,
        inserted.last.pos, [for (final cell in inserted) cell.pos]));
    return tr;
  }
  // Full-row insertion with a different column grid requires a separate
  // structural operation. Keep it out of the cell-fill path.
  if (tableSource && left == 0 && right == table.columns &&
      table.columns % source.columns != 0) return null;
  // Word repeats a smaller source even when the selection is not an exact
  // multiple (A/B into three cells becomes A/B/A). A larger source is clipped
  // to the selected destination; it must not create a nested table or clear
  // the remaining cells through Selection.replace's generic fallback.
  // Replacing only cell contents keeps the destination grid, borders, and
  // dimensions intact. Paragraph/run formatting travels with the content.
  for (final cell in scope.cells.reversed) {
    final incoming = source.cellCovering((cell.row - top) % source.rows,
        (cell.column - left) % source.columns)!;
    tr.replaceWith(cell.pos + 1, cell.pos + cell.node.nodeSize - 1,
        incoming.node.content);
  }
  final updated = OfficeTableMap.of(tr.doc, table.tablePos);
  final filled = updated.cellsIn(fromRow: top, toRow: bottom - 1,
      fromColumn: left, toColumn: right - 1);
  tr.setSelection(CellSelection.create(tr.doc, filled.first.pos,
      filled.last.pos, [for (final cell in filled) cell.pos]));
  return tr;
}

/// Clipboard text uses paragraphs as rows and tabs as columns. Keep each
/// run's marks while splitting; hard breaks within a paragraph stay in-cell.
PMNode? _textCellMatrix(Schema schema, Fragment content) {
  if (content.content.any((node) => !node.isTextblock)) return null;
  final rows = <List<PMNode>>[];
  var width = 0;
  for (final block in content.content) {
    final cells = <PMNode>[];
    var inline = <PMNode>[];
    void finish() {
      cells.add(schema.node('tableCell', null,
          Fragment.from(block.copy(Fragment.from(inline)))));
      inline = [];
    }
    for (final node in block.children) {
      if (node.type.name == 'tab') {
        finish();
      } else if (node.isText) {
        final parts = node.text!.split('\t');
        for (var i = 0; i < parts.length; i++) {
          if (i > 0) finish();
          if (parts[i].isNotEmpty) inline.add(schema.text(parts[i], node.marks));
        }
      } else {
        inline.add(node);
      }
    }
    finish();
    rows.add(cells);
    if (cells.length > width) width = cells.length;
  }
  if (rows.isEmpty) return null;
  return schema.node('table', null, Fragment.from([
    for (final cells in rows) schema.node('tableRow', null, Fragment.from([
      ...cells,
      for (var i = cells.length; i < width; i++) _emptyCell(schema),
    ])),
  ]));
}

/// Cut whole rows/columns structurally, as Word does. An interior rectangle
/// clears all its cells; it must never silently cut only its first cell.
Transaction cutSelectionTransaction(EditorState state) {
  final tr = closeHistory(state.tr);
  final selection = state.selection;
  if (selection is! CellSelection) return tr..deleteSelection();
  final scope = tableFormatScope(state);
  if (scope == null || scope.cells.isEmpty) return tr;
  final map = scope.map;
  final selected = selection.cellPositions.toSet();
  if (map.cells.every((c) => selected.contains(c.pos))) {
    return tr..delete(map.tablePos, map.tablePos + map.table.nodeSize);
  }
  final selectedRows = scope.cells.map((c) => c.row).toSet();
  final fullRows = map.cells.where((c) => selectedRows.contains(c.row))
      .every((c) => selected.contains(c.pos));
  // Vertical merges crossing a row boundary need a separate structural
  // operation. Clearing is lossless and preserves their existing grid.
  final simpleRows = map.cells.every((c) => c.rowSpan == 1 &&
      !c.isMergeContinuation);
  final left = scope.cells.map((c) => c.column).reduce((a, b) => a < b ? a : b);
  final right = scope.cells.map((c) => c.columnEnd).reduce((a, b) => a > b ? a : b);
  final fullColumns = List.generate(map.rows, (r) => r).every((r) {
    for (var col = left; col < right; col++) {
      final cell = map.cellCovering(r, col);
      if (cell == null || !selected.contains(cell.pos)) return false;
    }
    return true;
  });
  if (fullRows && simpleRows || fullColumns) {
    final rows = <PMNode>[];
    for (var r = 0; r < map.rows; r++) {
      if (fullRows && simpleRows) {
        if (!selectedRows.contains(r)) rows.add(map.table.child(r));
      } else {
        rows.add(map.table.child(r).copy(Fragment.from([
          for (final c in map.cells)
            if (c.row == r && !selected.contains(c.pos)) c.node,
        ])));
      }
    }
    final attrs = {...map.table.attrs};
    final widths = attrs['colWidths'];
    if (!(fullRows && simpleRows) && widths is List && widths.length >= right) {
      attrs['colWidths'] = [...widths.take(left), ...widths.skip(right)];
    }
    tr.replaceWith(map.tablePos, map.tablePos + map.table.nodeSize,
        state.schema.node('table', attrs, Fragment.from(rows)));
    tr.setSelection(Selection.near(tr.doc.resolve(map.tablePos + 1)));
    return tr;
  }
  return tr..deleteSelection();
}

// -- mesclar e dividir --------------------------------------------------------

/// Mescla as células da seleção retangular numa só.
///
/// O conteúdo das células absorvidas é CONCATENADO na primeira, e não
/// descartado — perder texto silenciosamente numa mesclagem é o pior
/// resultado possível dessa operação. As absorvidas somem da árvore
/// (estratégia do Quill), e a sobrevivente ganha `colspan`/`rowspan`.
bool mergeSelectedCells(
  EditorState state,
  void Function(Transaction) dispatch,
) {
  final selection = state.selection;
  if (selection is! CellSelection || selection.cellPositions.length < 2) {
    return false;
  }
  final map = OfficeTableMap.at(state.doc, selection.anchorCellPos);
  if (map == null) return false;

  final cells = [
    for (final pos in selection.cellPositions)
      if (map.cellAt(pos + 1) != null) map.cellAt(pos + 1)!,
  ];
  if (cells.length < 2) return false;

  var top = cells.first.row, bottom = cells.first.rowEnd;
  var left = cells.first.column, right = cells.first.columnEnd;
  for (final cell in cells) {
    if (cell.row < top) top = cell.row;
    if (cell.rowEnd > bottom) bottom = cell.rowEnd;
    if (cell.column < left) left = cell.column;
    if (cell.columnEnd > right) right = cell.columnEnd;
  }

  // A primeira em ordem de documento sobrevive.
  final survivor = cells.first;
  final absorbed = cells.skip(1).toList();

  final blocks = <PMNode>[...survivor.node.children];
  for (final cell in absorbed) {
    for (final block in cell.node.children) {
      // Parágrafos vazios das células absorvidas não viram linhas em branco
      // na sobrevivente.
      if (block.isTextblock && block.content.size == 0) continue;
      blocks.add(block);
    }
  }
  if (blocks.isEmpty) blocks.add(state.schema.node('paragraph'));

  final merged = state.schema.node(
    'tableCell',
    {
      ...survivor.node.attrs,
      'cell': {
        ..._mapOf(survivor.node.attrs['cell']),
        'colspan': right - left,
        'rowspan': bottom - top,
      }..removeWhere((key, value) => key == 'vMerge'),
    },
    Fragment.from(blocks),
  );

  final tr = state.tr;
  // Em ordem DECRESCENTE: apagar uma célula não desloca as anteriores.
  for (final cell in absorbed.reversed) {
    tr.delete(cell.pos, cell.pos + cell.node.nodeSize);
  }
  tr.replaceRangeWith(
      survivor.pos, survivor.pos + survivor.node.nodeSize, merged);
  tr.setSelection(TextSelection.create(tr.doc, survivor.pos + 2));
  dispatch(tr);
  return true;
}

/// Separa a tabela antes da primeira linha selecionada e deixa o cursor
/// no parágrafo separador. Na primeira linha, insere apenas o parágrafo.
bool splitTable(EditorState state, void Function(Transaction) dispatch) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final current = map?.cellAt(state.selection.from);
  if (map == null || current == null) return false;
  final splitRow = current.rowIndex;
  final before = <PMNode>[];
  final after = <PMNode>[];
  final crossing = map.cells.where((cell) =>
      cell.row < splitRow && cell.rowEnd > splitRow).toList();

  for (var r = 0; r < map.table.childCount; r++) {
    final row = map.table.child(r);
    final cells = <({int column, PMNode node})>[];
    for (final cell in map.cells.where((cell) => cell.rowIndex == r)) {
      var node = cell.node;
      if (crossing.contains(cell)) {
        node = node.type.create({...node.attrs, 'cell': {
          ..._mapOf(node.attrs['cell']), 'rowspan': splitRow - cell.row,
        }}, node.content, node.marks);
      } else if (r == splitRow && cell.isMergeContinuation) {
        // A continuação OOXML passa a iniciar a mesclagem da nova tabela.
        node = node.type.create({...node.attrs,
          'cell': {..._mapOf(node.attrs['cell']), 'vMerge': 'restart'},
          'word': {..._mapOf(node.attrs['word']), 'vMerge': 'restart'},
        }, node.content, node.marks);
      }
      cells.add((column: cell.column, node: node));
    }
    if (r == splitRow) {
      for (final cell in crossing) {
        // Rowspan omite as células cobertas. Materialize a metade inferior
        // sem duplicar o texto, que continua na metade superior.
        cells.add((column: cell.column, node: cell.node.type.create({
          ...cell.node.attrs, 'id': null, 'cellId': null,
          'cell': {..._mapOf(cell.node.attrs['cell']),
            'rowspan': cell.rowEnd - splitRow}..remove('vMerge'),
          'word': _mapOf(cell.node.attrs['word'])
            ..remove('vMerge')..remove('sourceCellIndex')..remove('sourceSignature'),
        }, Fragment.from(state.schema.node('paragraph')))));
      }
    }
    cells.sort((a, b) => a.column.compareTo(b.column));
    final rebuilt = row.copy(Fragment.from([for (final cell in cells) cell.node]));
    (r < splitRow ? before : after).add(rebuilt);
  }
  final paragraph = state.schema.node('paragraph');
  final first = before.isEmpty ? null : map.table.copy(Fragment.from(before));
  final second = map.table.type.create({
    ...map.table.attrs,
    if (first != null) 'id': null,
  }, Fragment.from(after), map.table.marks);
  final tr = closeHistory(state.tr);
  tr.replaceWith(map.tablePos, map.tablePos + map.table.nodeSize,
      Fragment.from([if (first != null) first, paragraph, second]));
  tr.setSelection(TextSelection.create(
      tr.doc, map.tablePos + (first?.nodeSize ?? 0) + 1));
  dispatch(tr.scrollIntoView());
  return true;
}

/// Divide a célula mesclada da seleção de volta em células simples.
bool splitSelectedCell(
  EditorState state,
  void Function(Transaction) dispatch,
) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  final cell = map?.cellAt(state.selection.from);
  if (map == null || cell == null) return false;
  if (cell.columnSpan <= 1 && cell.rowSpan <= 1) return false;

  return splitTableCells(state, dispatch,
      columns: cell.columnSpan, rows: cell.rowSpan);
}

/// Grava a largura da coluna [columnIndex] em twips.
///
/// A largura vive em dois lugares que precisam concordar: `colWidths` da
/// tabela (a grade declarada, `w:tblGrid`) e o `width` de cada célula
/// daquela coluna. Escrever só um deles faz o Word e a nossa projeção
/// discordarem sobre a largura real.
///
/// [projectedWidths] são as larguras que o compositor resolveu (o chrome as
/// obtém de `table_geometry.officeTableColumnWidths`). Elas completam as
/// colunas que a tabela NÃO declara: sem elas a grade sairia com zeros, e o
/// compositor descarta entradas não positivas — o que empurraria a largura
/// gravada para a coluna errada.
/// [availableTwips] is the containing cell/page width. When supplied, manual
/// resizing retains percentage table widths; otherwise it records an absolute
/// preferred width. Neither path turns AutoFit into fixed layout.
bool setTableColumnWidth(
  EditorState state,
  void Function(Transaction) dispatch, {
  required int tablePos,
  required int columnIndex,
  required int widthTwips,
  List<int> projectedWidths = const [],
  int? availableTwips,
}) {
  if (widthTwips <= 0) return false;
  final map = OfficeTableMap.of(state.doc, tablePos);
  if (columnIndex < 0 || columnIndex >= map.columns) return false;

  final tr = state.tr;
  // Células da coluna, em ordem decrescente: setNodeMarkup não muda
  // tamanhos, mas manter a ordem evita surpresa se algum passo passar a
  // mudar.
  final columnCells = [
    for (final cell in map.cells)
      if (cell.column == columnIndex && cell.columnSpan == 1) cell,
  ].reversed;
  for (final cell in columnCells) {
    tr.setNodeMarkup(
        cell.pos, null, _cellAttrsWithWidth(cell.node, widthTwips));
  }

  final widths = _declaredColumnWidths(map, projectedWidths);
  widths[columnIndex] = widthTwips;
  tr.setNodeMarkup(tablePos, null, {
    ...map.table.attrs,
    'colWidths': widths,
    ..._manualTableWidthAttrs(map.table, widths, availableTwips: availableTwips),
  });
  dispatch(tr);
  return true;
}

/// Grava a grade INTEIRA de uma vez.
///
/// É o caminho de tudo que mexe em mais de uma coluna (distribuir e
/// AutoAjuste): a alternativa — chamar [setTableColumnWidth] em laço —
/// produziria uma transação por coluna e um Ctrl+Z por coluna, quando o
/// usuário pediu uma operação só. Vale a mesma regra dos dois lugares:
/// `colWidths` (a grade declarada) e o `width` de cada célula simples.
bool applyTableColumnWidths(
  EditorState state,
  void Function(Transaction) dispatch,
  OfficeTableMap map,
  List<int> widths,
) {
  if (widths.length != map.columns || widths.any((width) => width <= 0)) {
    return false;
  }
  final tr = state.tr;
  for (final cell in map.cells.reversed) {
    if (cell.columnSpan != 1) continue;
    tr.setNodeMarkup(
        cell.pos, null, _cellAttrsWithWidth(cell.node, widths[cell.column]));
  }
  tr.setNodeMarkup(map.tablePos, null, {
    ...map.table.attrs,
    'colWidths': widths,
    ..._fixedAutoFitAttrs(map.table, widths, force: true),
  });
  dispatch(tr);
  return true;
}

bool _dynamicTableWidth(PMNode table) {
  final word = table.attrs['word'];
  return word is Map &&
      (word['layout'] != 'fixed' ||
          (word['width'] is Map && word['width']['type'] == 'pct'));
}

// Moving a column changes its preferred size, not the table's AutoFit mode.
// Word still protects unbroken words after a manual ruler adjustment.
Map<String, dynamic> _manualTableWidthAttrs(PMNode table, List<int> widths,
    {int? availableTwips}) {
  final word = table.attrs['word'];
  if (word is! Map || word['layout'] == 'fixed') {
    return _fixedAutoFitAttrs(table, widths);
  }
  final total = widths.fold<int>(0, (sum, width) => sum + width);
  final percent = word['width'] is Map && word['width']['type'] == 'pct' &&
      availableTwips != null && availableTwips > 0;
  return {
    'word': {
      ...Map<String, dynamic>.from(word),
      'layout': 'autofit',
      'width': {
        'type': percent ? 'pct' : 'dxa',
        'value': percent ? (total * 5000 / availableTwips).round() : total,
      },
    },
  };
}

Map<String, dynamic> _fixedAutoFitAttrs(PMNode table, List<int> widths,
    {bool force = false}) {
  if (!force && !_dynamicTableWidth(table)) return const {};
  return {
    'word': {
      ..._autoFitWord(table),
      'layout': 'fixed',
      'width': {
        'type': 'dxa',
        'value': widths.fold<int>(0, (sum, width) => sum + width)
      },
    }
  };
}

/// Modos de ajuste da grade da tabela.
enum OfficeTableAutoFit {
  /// Recompõe a grade a partir das medidas do conteúdo a cada edição.
  content,

  /// Estica a grade até ocupar a largura útil, preservando a PROPORÇÃO entre
  /// as colunas — o "AutoAjuste à Janela".
  window,

  /// Congela na tabela a grade que está na tela.
  fixed,
}

/// Aplica o AutoAjuste sobre [currentWidths], que são as larguras REALMENTE
/// projetadas (vindas do `PageGraph`, ver `table_geometry.dart`).
///
/// As larguras vêm de fora porque só a projeção conhece a grade resolvida:
/// uma tabela sem `w:tblGrid` completo tem colunas que o compositor preenche
/// com a sobra da página, e uma tabela mais larga que a área útil é escalada
/// por ele. Partir dos atributos crus daria um "à janela" que ajusta uma
/// largura que ninguém vê.
bool setTableAutoFit(
  EditorState state,
  void Function(Transaction) dispatch, {
  required OfficeTableAutoFit mode,
  required List<int> currentWidths,
  required int availableTwips,
}) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null || map.columns == 0) return false;
  if (currentWidths.length != map.columns) return false;
  if (currentWidths.any((width) => width <= 0)) return false;

  if (mode == OfficeTableAutoFit.content) {
    final word = _autoFitWord(map.table);
    word['layout'] = 'autofit';
    word['width'] = {'type': 'auto', 'value': 0};
    dispatch(state.tr
      ..setNodeMarkup(map.tablePos, null, {...map.table.attrs, 'word': word}));
    return true;
  }

  if (mode == OfficeTableAutoFit.fixed) {
    return applyTableColumnWidths(state, dispatch, map, currentWidths);
  }
  if (availableTwips <= 0) return false;

  final total = currentWidths.fold<int>(0, (sum, width) => sum + width);
  if (total <= 0) return false;
  final widths = [
    for (final width in currentWidths) (width * availableTwips / total).round(),
  ];
  // A sobra do arredondamento vai para a última coluna, senão a borda
  // direita da tabela pararia um ou dois twips antes da margem.
  final scaled = widths.fold<int>(0, (sum, width) => sum + width);
  widths[widths.length - 1] += availableTwips - scaled;
  if (widths.any((width) => width <= 0)) return false;
  return applyTableColumnWidths(state, (tr) {
    final word = _autoFitWord(map.table)
      ..['layout'] = 'autofit'
      ..['width'] = {'type': 'pct', 'value': 5000};
    tr.setNodeMarkup(map.tablePos, null, {
      ...tr.doc.nodeAt(map.tablePos)!.attrs,
      'word': word,
    });
    dispatch(tr);
  }, map, widths);
}

Map<String, dynamic> _autoFitWord(PMNode table) =>
    officeTableWordProperties(table.attrs['word']);

// -- formatação de célula -----------------------------------------------------

/// As células ALVO de uma formatação, com o mapa da tabela delas.
///
/// Com uma [CellSelection] são todas as do retângulo; sem ela, a célula do
/// cursor — exatamente a regra do Word, onde "sombrear" sem seleção pinta a
/// célula em que se está digitando. Não existe um terceiro caso: a seleção
/// CRUA entre células é bloqueada pela view justamente para não haver um
/// alvo ambíguo aqui.
({OfficeTableMap map, List<OfficeTableCell> cells})? tableFormatScope(
    EditorState state) {
  final selection = state.selection;
  final map = OfficeTableMap.at(state.doc, selection.from);
  if (map == null) return null;
  if (selection is CellSelection) {
    final cells = <OfficeTableCell>[
      for (final pos in selection.cellPositions)
        if (map.cellAt(pos + 1) != null) map.cellAt(pos + 1)!,
    ];
    if (cells.isNotEmpty) return (map: map, cells: cells);
  }
  final cell = map.cellAt(selection.from);
  return cell == null ? null : (map: map, cells: [cell]);
}

/// As opções de borda do grupo Bordas do Word.
///
/// `outside`/`inside` são relativas ao RETÂNGULO da seleção, não à tabela:
/// selecionar quatro células e pedir "externas" contorna o bloco escolhido,
/// que é o que o usuário vê selecionado.
enum OfficeCellBorders { all, none, outside, inside, top, bottom, left, right }

/// Uma aresta visível de 1/2 pt — o padrão do Word (`w:sz` em oitavos de
/// ponto). A cor `auto` deixa o tema decidir; o compositor a resolve como
/// preto.
const Map<String, dynamic> officeVisibleCellBorder = {
  'val': 'single',
  'sizeEighths': 4,
  'color': 'auto',
};

/// Ausência EXPLÍCITA de aresta. Não é o mesmo que omitir a chave: omitir
/// faz a célula herdar a borda da tabela (`tblBorders`), enquanto `nil`
/// apaga a aresta naquela célula — a diferença entre "não opinei" e "não
/// quero", que é o que "Sem Bordas" precisa dizer.
const Map<String, dynamic> officeNoCellBorder = {'val': 'nil'};

/// Aplica bordas nas células do escopo ([tableFormatScope]).
///
/// Grava em `attrs['word']['borders']`, o MESMO mapa que o compositor lê
/// (`layout_composer._resolvedCellBorder`) e que a exportação devolve para
/// `w:tcBorders`. As arestas não mencionadas ficam intactas: pedir "borda
/// superior" não apaga o resto, como no Word.
bool setCellBorders(
  EditorState state,
  void Function(Transaction) dispatch,
  OfficeCellBorders which, {
  Map<String, dynamic> border = officeVisibleCellBorder,
}) {
  final scope = tableFormatScope(state);
  if (scope == null) return false;
  final cells = scope.cells;

  var top = cells.first.row, bottom = cells.first.rowEnd;
  var left = cells.first.column, right = cells.first.columnEnd;
  for (final cell in cells) {
    if (cell.row < top) top = cell.row;
    if (cell.rowEnd > bottom) bottom = cell.rowEnd;
    if (cell.column < left) left = cell.column;
    if (cell.columnEnd > right) right = cell.columnEnd;
  }

  final tr = state.tr;
  var changed = false;
  // Ordem decrescente pela mesma razão das outras operações: nenhum passo
  // anterior desloca as posições dos seguintes.
  for (final cell in cells.reversed) {
    final onTop = cell.row == top;
    final onBottom = cell.rowEnd == bottom;
    final onLeft = cell.column == left;
    final onRight = cell.columnEnd == right;
    final sides = <String, dynamic>{};
    void set(String side, Map<String, dynamic> border) => sides[side] = border;

    switch (which) {
      case OfficeCellBorders.all:
        for (final side in const ['top', 'bottom', 'left', 'right']) {
          set(side, Map<String, dynamic>.from(border));
        }
      case OfficeCellBorders.none:
        for (final side in const ['top', 'bottom', 'left', 'right']) {
          set(side, officeNoCellBorder);
        }
      case OfficeCellBorders.outside:
        if (onTop) set('top', Map<String, dynamic>.from(border));
        if (onBottom) set('bottom', Map<String, dynamic>.from(border));
        if (onLeft) set('left', Map<String, dynamic>.from(border));
        if (onRight) set('right', Map<String, dynamic>.from(border));
      case OfficeCellBorders.inside:
        if (!onTop) set('top', Map<String, dynamic>.from(border));
        if (!onBottom) set('bottom', Map<String, dynamic>.from(border));
        if (!onLeft) set('left', Map<String, dynamic>.from(border));
        if (!onRight) set('right', Map<String, dynamic>.from(border));
      case OfficeCellBorders.top:
        if (onTop) set('top', Map<String, dynamic>.from(border));
      case OfficeCellBorders.bottom:
        if (onBottom) set('bottom', Map<String, dynamic>.from(border));
      case OfficeCellBorders.left:
        if (onLeft) set('left', Map<String, dynamic>.from(border));
      case OfficeCellBorders.right:
        if (onRight) set('right', Map<String, dynamic>.from(border));
    }
    if (sides.isEmpty) continue;

    final word = _mapOf(cell.node.attrs['word']);
    tr.setNodeMarkup(cell.pos, null, {
      ...cell.node.attrs,
      'word': {
        ...word,
        'borders': {..._mapOf(word['borders']), ...sides},
      },
    });
    changed = true;
  }
  if (!changed) return false;
  _preserveCellSelection(state, tr);
  dispatch(tr);
  return true;
}

/// Attribute-only patches preserve cell positions and topology. Their
/// ReplaceAround steps nevertheless map the opening token as deleted, so the
/// generic selection mapping falls back to a caret. Restore the rectangle
/// explicitly for these operations, never for structural table changes.
void _preserveCellSelection(EditorState state, Transaction tr) {
  final selection = state.selection;
  if (selection is CellSelection) {
    tr.setSelection(CellSelection.create(tr.doc, selection.anchorCellPos,
        selection.headCellPos, selection.cellPositions));
  }
}

/// Sombreia as células do escopo. [color] em `#rrggbb`; null aplica
/// transparência explícita, inclusive sobre um estilo de tabela herdado.
///
/// Grava nos DOIS lugares que precisam concordar, como a largura de coluna:
/// `attrs['cell']['background']` (o caminho direto do compositor) e
/// `attrs['word']['shading']` (o que vira `w:shd` na exportação). O OOXML
/// quer o hexa SEM `#`, então só o mapa `cell` carrega o prefixo.
bool setCellShading(
  EditorState state,
  void Function(Transaction) dispatch,
  String? color,
) {
  final scope = tableFormatScope(state);
  if (scope == null) return false;
  final fill = color == null
      ? null
      : (color.startsWith('#') ? color.substring(1) : color).toUpperCase();

  final tr = closeHistory(state.tr);
  for (final cell in scope.cells.reversed) {
    final presentation = _mapOf(cell.node.attrs['cell']);
    final word = _mapOf(cell.node.attrs['word']);
    // Word's "Sem cores" writes clear/auto/auto. Removing shd would
    // restore the table style's fill. An explicit transparent presentation
    // also overrides legacy CSS backgrounds on pasted/Delta cells.
    presentation['background'] = color ?? 'transparent';
    word['shading'] = {
      'val': 'clear', 'color': 'auto', 'fill': fill ?? 'auto',
    };
    tr.setNodeMarkup(cell.pos, null, {
      ...cell.node.attrs,
      'cell': presentation,
      'word': word,
    });
  }
  _preserveCellSelection(state, tr);
  dispatch(tr);
  return true;
}

// -- edição em BLOCO: um patch, uma transação --------------------------------

/// Acumula mudanças de ATRIBUTO de vários nós para saírem numa transação só.
///
/// Existe por uma armadilha concreta: `setNodeMarkup` chamado duas vezes
/// sobre o MESMO nó na mesma transação parte, das duas vezes, dos atributos
/// ORIGINAIS — a segunda chamada apaga o que a primeira gravou. O diálogo
/// Propriedades da Tabela mexe em largura, alinhamento e margens da mesma
/// célula de uma vez; sem acumular, duas das três se perderiam.
///
/// E a transação única é o contrato do diálogo: um Ctrl+Z desfaz o OK
/// inteiro, não a última caixinha tocada.
class _TablePatch {
  final Map<int, Map<String, dynamic>> _nodes = {};
  final Set<(int, String)> _copied = {};

  Map<String, dynamic> attrsOf(int pos, PMNode node) =>
      _nodes.putIfAbsent(pos, () => {...node.attrs});

  /// O sub-mapa [key] dos atributos do nó, já COPIADO: os mapas que vêm do
  /// documento são compartilhados com a árvore antiga e mutá-los no lugar
  /// corromperia o estado anterior (e com ele o undo).
  Map<String, dynamic> mapOf(int pos, PMNode node, String key) {
    final attrs = attrsOf(pos, node);
    if (_copied.add((pos, key))) {
      final copy = key == 'word' && node.type.name == 'table'
          ? officeTableWordProperties(attrs[key])
          : _mapOf(attrs[key]);
      attrs[key] = copy;
      return copy;
    }
    return attrs[key] as Map<String, dynamic>;
  }

  bool commit(EditorState state, void Function(Transaction) dispatch) {
    if (_nodes.isEmpty) return false;
    final tr = state.tr;
    final positions = _nodes.keys.toList()..sort();
    // Ordem decrescente, como no resto do arquivo: nenhum passo anterior
    // desloca as posições dos seguintes.
    for (final pos in positions.reversed) {
      tr.setNodeMarkup(pos, null, _nodes[pos]!);
    }
    _preserveCellSelection(state, tr);
    dispatch(tr);
    return true;
  }
}

/// Um sub-mapa aninhado (`word.margins`), copiado antes de ser escrito.
Map<String, dynamic> _nested(Map<String, dynamic> parent, String key) {
  final copy = _mapOf(parent[key]);
  parent[key] = copy;
  return copy;
}

/// `{top: 108, …}` no dialeto `{value, type}` do OOXML.
Map<String, dynamic> _marginSides(Map<String, int> sides) => {
      for (final entry in sides.entries)
        entry.key: {'value': entry.value, 'type': 'dxa'},
    };

void _patchCellWidth(_TablePatch patch, OfficeTableCell cell, int widthTwips) {
  patch.mapOf(cell.pos, cell.node, 'cell')['width'] = widthTwips;
  patch.mapOf(cell.pos, cell.node, 'word')['width'] = {
    'value': widthTwips,
    'type': 'dxa',
  };
}

void _patchCellVerticalAlign(
    _TablePatch patch, OfficeTableCell cell, String value) {
  patch.mapOf(cell.pos, cell.node, 'cell')['verticalAlign'] = value;
  patch.mapOf(cell.pos, cell.node, 'word')['vAlign'] = value;
}

void _patchCellMargins(
    _TablePatch patch, OfficeTableCell cell, Map<String, int> sides) {
  final word = patch.mapOf(cell.pos, cell.node, 'word');
  _nested(word, 'margins').addAll(_marginSides(sides));
}

/// Resolves column percentages against the table width while preserving its
/// total. Returns null if the preferences leave no space for another column.
List<int>? tableColumnWidthsWithPercentages(
    List<int> current, Map<int, int> percentages, {int? tableWidth}) {
  if (current.isEmpty || current.any((width) => width <= 0) ||
      percentages.entries.any((entry) => entry.key < 0 ||
          entry.key >= current.length || entry.value <= 0)) return null;
  final widths = List<int>.from(current);
  final total = tableWidth ?? widths.fold<int>(0, (sum, width) => sum + width);
  for (final entry in percentages.entries) {
    widths[entry.key] = (total * entry.value / 5000).round();
  }
  var balanceColumn = widths.length - 1;
  if (percentages.containsKey(balanceColumn) && percentages.length < widths.length) {
    while (balanceColumn > 0 && percentages.containsKey(balanceColumn)) balanceColumn--;
  }
  widths[balanceColumn] += total - widths.fold<int>(0, (sum, width) => sum + width);
  return widths.any((width) => width <= 0) ? null : widths;
}

/// Distributes the remaining table width among columns whose preference was
/// cleared, after honoring the other columns' absolute/relative preferences.
List<int>? tableColumnWidthsWithoutPreferences(List<int> current,
    Map<int, Map<String, dynamic>> preferences, Set<int> cleared) {
  if (current.isEmpty || current.any((width) => width <= 0) ||
      cleared.any((column) => column < 0 || column >= current.length)) return null;
  final widths = List<int>.from(current);
  if (cleared.isEmpty) return widths;
  final total = current.fold<int>(0, (sum, width) => sum + width);
  var remaining = total;
  for (var column = 0; column < widths.length; column++) {
    if (cleared.contains(column)) continue;
    final preference = preferences[column];
    final value = preference?['value'];
    if (value is num && value.isFinite && value > 0) {
      if (preference?['type'] == 'pct') widths[column] = (total * value / 5000).round();
      if (preference?['type'] == 'dxa') widths[column] = value.round();
    }
    remaining -= widths[column];
  }
  if (remaining < cleared.length) return null;
  final columns = cleared.toList()..sort();
  final weight = columns.fold<int>(0, (sum, column) => sum + current[column]);
  var allocated = 0;
  var cumulative = 0;
  for (final column in columns) {
    cumulative += current[column];
    final boundary = (remaining * cumulative / weight).round();
    widths[column] = boundary - allocated;
    allocated = boundary;
  }
  return widths.any((width) => width <= 0) ? null : widths;
}

/// Aplica de uma vez tudo que o diálogo Propriedades da Tabela oferece.
///
/// Cada parâmetro nulo é "não opinei" e o nó correspondente nem é tocado.
/// Todos eles são propriedades que o COMPOSITOR lê — nenhuma existe aqui só
/// para completar o diálogo:
///
/// * [tableAlignment]/[tableIndentTwips] → `w:jc`/`w:tblInd` da tabela;
/// * [tableCellMargins] → `w:tblCellMar` (`layout_composer.dart:3520-3532`);
/// * [rowHeightTwips]/[rowHeightRule] → `w:trHeight` (`:3548-3549`);
/// * [rowCantSplit] → `w:cantSplit` (`:3550`, honrado em `_splitTableRow`);
/// * [repeatHeaderRows] → `w:tblHeader` (`:3551`, repetido em `:994-1035`);
/// * [columnWidthTwips] → `w:tblGrid` + `w:tcW` (`:3639`);
/// * [cellWidthTwips] → `w:tcW` da célula;
/// * [cellVerticalAlign] → `w:vAlign` (`:3579`);
/// * [cellMargins] → `w:tcMar` (`:3560, 3584-3591`).
///
/// [projectedColumnWidths] tem o mesmo papel que em [setTableColumnWidth]:
/// completar a grade das colunas que a tabela não declara.
/// [columnWidthsTwips] aplica um lote indexado por coluna, preservando uma
/// largura total preferencial já definida, como a navegação do diálogo Word.
/// [columnWidthPercentages] usa unidades de 1/50% (OOXML), relativas à tabela,
/// e mantém essa preferência independente da largura renderizada.
/// [automaticColumnWidths] limpa a preferência das colunas indicadas. O valor
/// opcional conserva o fallback em twips mostrado ao revisitar a coluna no
/// diálogo; null materializa a nova largura resolvida, como o Word.
bool applyTableProperties(
  EditorState state,
  void Function(Transaction) dispatch, {
  Map<String, int>? tableCellMargins,
  String? tableAlignment,
  Map<String, dynamic>? tablePreferredWidth,
  int? tableIndentTwips,
  int? rowHeightTwips,
  String? rowHeightRule,
  bool? rowCantSplit,
  bool? repeatHeaderRows,
  int? columnWidthTwips,
  Map<int, int>? columnWidthsTwips,
  Map<int, int>? columnWidthPercentages,
  Map<int, int?>? automaticColumnWidths,
  int? cellWidthTwips,
  String? cellVerticalAlign,
  Map<String, int>? cellMargins,
  List<int> projectedColumnWidths = const [],
  int? availableTwips,
}) {
  final scope = tableFormatScope(state);
  if (scope == null) return false;
  final map = scope.map;
  final patch = _TablePatch();
  final automatic = automaticColumnWidths ?? const <int, int?>{};
  if (automatic.entries.any((entry) => entry.key < 0 || entry.key >= map.columns ||
      (entry.value != null && entry.value! <= 0))) return false;

  final columnChanges = <int, int>{
    ...?columnWidthsTwips,
    if (columnWidthTwips != null) scope.cells.first.column: columnWidthTwips,
  };
  final originalWord = map.table.attrs['word'];
  final originalWidth = originalWord is Map ? originalWord['width'] : null;
  final percentChanges = columnWidthPercentages ?? const <int, int>{};
  if (percentChanges.entries.any((entry) => entry.key < 0 ||
      entry.key >= map.columns || entry.value <= 0)) return false;
  final retainedWidth = ((columnWidthsTwips != null && columnChanges.isNotEmpty) ||
          percentChanges.isNotEmpty) &&
      originalWidth is Map && const ['dxa', 'pct'].contains(originalWidth['type']) &&
      originalWidth['value'] is int && originalWidth['value'] > 0;
  final preferredWidth = tablePreferredWidth ??
      (retainedWidth ? Map<String, dynamic>.from(originalWidth) : null);
  if (preferredWidth != null) {
    final type = preferredWidth['type'];
    final value = preferredWidth['value'];
    if (!const ['auto', 'dxa', 'pct'].contains(type) || value is! int ||
        (type != 'auto' && value <= 0)) return false;
    if (type == 'pct' && (availableTwips == null || availableTwips <= 0)) return false;
  }
  List<int>? changedWidths;

  if (tableAlignment != null) {
    if (!const ['left', 'center', 'right'].contains(tableAlignment)) return false;
    patch.mapOf(map.tablePos, map.table, 'word')['jc'] = tableAlignment;
  }
  if (tableIndentTwips != null) {
    patch.mapOf(map.tablePos, map.table, 'word')['indentTwips'] = tableIndentTwips;
  }

  if (tableCellMargins != null && tableCellMargins.isNotEmpty) {
    if (tableCellMargins.values.any((value) => value < 0)) return false;
    final word = patch.mapOf(map.tablePos, map.table, 'word');
    _nested(word, 'cellMargins').addAll(_marginSides(tableCellMargins));
  }

  if (columnChanges.isNotEmpty) {
    if (columnChanges.entries.any((entry) => entry.key < 0 ||
        entry.key >= map.columns || entry.value <= 0)) return false;
    final widths = _declaredColumnWidths(map, projectedColumnWidths);
    if (columnWidthsTwips != null) {
      // Properties edits target declared preferences; the rendered grid can
      // already have been scaled by the table's independent total width.
      for (final cell in map.cells) {
        if (cell.columnSpan != 1) continue;
        final word = cell.node.attrs['word'];
        final width = word is Map ? word['width'] : null;
        if (width is Map && width['type'] == 'dxa' &&
            width['value'] is num && width['value'] > 0) {
          widths[cell.column] = (width['value'] as num).round();
        }
      }
    }
    for (final entry in columnChanges.entries) widths[entry.key] = entry.value;
    changedWidths = widths;
    patch.attrsOf(map.tablePos, map.table)['colWidths'] = widths;
    final manual = _manualTableWidthAttrs(map.table, widths,
        availableTwips: availableTwips);
    if (preferredWidth == null && manual['word'] is Map) {
      final word = manual['word'] as Map;
      patch.mapOf(map.tablePos, map.table, 'word').addAll({
        'layout': word['layout'], 'width': word['width'],
      });
    }
    // Só as células DAQUELA coluna: reescrever o `w:tcW` das outras
    // inventaria uma largura declarada onde a tabela não tinha nenhuma.
    for (final cell in map.cells) {
      final width = columnChanges[cell.column];
      if (cell.columnSpan == 1 && width != null) {
        _patchCellWidth(patch, cell, width);
      }
    }
  }

  if (percentChanges.isNotEmpty) {
    // Column percentages refer to the table, not its containing page/cell.
    // Word keeps the total and takes the difference from the rightmost column.
    final widths = changedWidths ?? _declaredColumnWidths(map, projectedColumnWidths);
    if (widths.any((width) => width <= 0)) return false;
    var total = widths.fold<int>(0, (sum, width) => sum + width);
    if (preferredWidth?['type'] == 'dxa') total = preferredWidth!['value'] as int;
    if (preferredWidth?['type'] == 'pct' && availableTwips != null) {
      total = (availableTwips * (preferredWidth!['value'] as num) / 5000).round();
    }
    final resolved = tableColumnWidthsWithPercentages(widths, percentChanges, tableWidth: total);
    if (resolved == null) return false;
    changedWidths = resolved;
    patch.attrsOf(map.tablePos, map.table)['colWidths'] = resolved;
    for (final cell in map.cells) {
      final value = percentChanges[cell.column];
      if (cell.columnSpan != 1 || value == null) continue;
      patch.mapOf(cell.pos, cell.node, 'cell').remove('width');
      patch.mapOf(cell.pos, cell.node, 'word')['width'] = {'type': 'pct', 'value': value};
    }
  }

  if (preferredWidth != null) {
    final type = preferredWidth['type'];
    final value = preferredWidth['value'] as int;
    final current = changedWidths ?? (projectedColumnWidths.length == map.columns &&
            projectedColumnWidths.every((width) => width > 0)
        ? projectedColumnWidths : _declaredColumnWidths(map, projectedColumnWidths));
    if (current.isEmpty || current.any((width) => width <= 0)) return false;
    final total = current.fold<int>(0, (sum, width) => sum + width);
    final target = type == 'auto' ? total : type == 'pct'
        ? (availableTwips! * value / 5000).round() : value;
    final widths = [for (final width in current) (width * target / total).round()];
    widths[widths.length - 1] += target - widths.fold<int>(0, (sum, width) => sum + width);
    if (widths.any((width) => width <= 0)) return false;
    changedWidths = widths;
    patch.attrsOf(map.tablePos, map.table)['colWidths'] = widths;
    // Keep AutoFit/fixed untouched. The preferred width is independent of it.
    patch.mapOf(map.tablePos, map.table, 'word')['width'] =
        {'type': type, 'value': type == 'auto' ? 0 : value};
    // A table preference resizes the grid, not the independent tcW preferences.
    // Delta has implicit cell widths; materialize their original values before
    // changing the grid so exporting it behaves like editing that table in Word.
    if (map.table.attrs['word'] is! Map) {
      for (final cell in map.cells) {
        final attrs = patch.attrsOf(cell.pos, cell.node);
        final word = attrs['word'];
        if (word is Map && word['width'] is Map) continue;
        final end = (cell.column + cell.columnSpan).clamp(0, current.length);
        _patchCellWidth(patch, cell, current.sublist(cell.column, end)
            .fold<int>(0, (sum, width) => sum + width));
      }
    }
  }

  if (automatic.isNotEmpty) {
    final attrs = patch.attrsOf(map.tablePos, map.table);
    final current = changedWidths ??
        (projectedColumnWidths.length == map.columns ? projectedColumnWidths :
            _declaredColumnWidths(map, projectedColumnWidths));
    final preferences = <int, Map<String, dynamic>>{};
    for (final cell in map.cells) {
      if (cell.columnSpan != 1 || preferences.containsKey(cell.column)) continue;
      final attrs = patch._nodes[cell.pos] ?? cell.node.attrs;
      final word = attrs['word'];
      final width = word is Map ? word['width'] : null;
      if (width is Map) preferences[cell.column] = Map<String, dynamic>.from(width);
    }
    final widths = tableColumnWidthsWithoutPreferences(current, preferences, automatic.keys.toSet());
    if (widths == null) return false;
    attrs['colWidths'] = widths;
    for (final cell in map.cells) {
      if (cell.columnSpan != 1 || !automatic.containsKey(cell.column)) continue;
      // Word materializes the resolved width as dxa. Revisiting the column in
      // the dialog can retain its displayed dxa fallback independently of grid.
      _patchCellWidth(patch, cell, automatic[cell.column] ?? widths[cell.column]);
    }
  }

  if (rowHeightTwips != null || rowCantSplit != null) {
    if (rowHeightTwips != null && rowHeightTwips < 0) return false;
    for (final pos in selectedRowPositions(state)) {
      final row = state.doc.nodeAt(pos);
      if (row == null) continue;
      final word = patch.mapOf(pos, row, 'word');
      if (rowHeightTwips != null) {
        // Altura zero é como o Word diz "automática": a chave tem de SUMIR,
        // senão o compositor leria um piso de 0 twips e a linha continuaria
        // presa à regra antiga.
        if (rowHeightTwips == 0) {
          word.remove('heightTwips');
          word.remove('heightRule');
        } else {
          word['heightTwips'] = rowHeightTwips;
          word['heightRule'] = rowHeightRule ?? 'atLeast';
        }
      }
      if (rowCantSplit != null) word['cantSplit'] = rowCantSplit;
    }
  }

  // Nada a decidir aqui quando não há o que mudar: o patch continua vazio e
  // o commit devolve false sozinho.
  if (repeatHeaderRows != null) {
    _patchHeaderRows(patch, state, scope, repeat: repeatHeaderRows);
  }

  if (cellWidthTwips != null) {
    if (cellWidthTwips <= 0) return false;
    for (final cell in scope.cells) {
      _patchCellWidth(patch, cell, cellWidthTwips);
    }
  }
  if (cellVerticalAlign != null) {
    for (final cell in scope.cells) {
      _patchCellVerticalAlign(patch, cell, cellVerticalAlign);
    }
  }
  if (cellMargins != null && cellMargins.isNotEmpty) {
    if (cellMargins.values.any((value) => value < 0)) return false;
    for (final cell in scope.cells) {
      _patchCellMargins(patch, cell, cellMargins);
    }
  }

  // Each confirmation is one undo action, even when dialogs are used quickly.
  return patch.commit(state, (tr) => dispatch(closeHistory(tr)));
}

/// A grade declarada da tabela, completada até [OfficeTableMap.columns] com
/// as larguras PROJETADAS.
///
/// Zero fica só quando não há nem declaração nem projeção — aí não existe
/// número honesto para a coluna, e inventar um mudaria a tabela num lugar
/// que o usuário não tocou.
List<int> _declaredColumnWidths(OfficeTableMap map, List<int> projected) {
  if (_dynamicTableWidth(map.table) &&
      projected.length == map.columns &&
      projected.every((width) => width > 0)) return List<int>.from(projected);
  final widths = <int>[];
  final declared = map.table.attrs['colWidths'];
  if (declared is List) {
    for (final value in declared) {
      widths.add(officeColumnWidthTwips(value) ?? 0);
    }
  }
  while (widths.length < map.columns) {
    widths.add(0);
  }
  final result = widths.take(map.columns).toList();
  for (var c = 0; c < result.length; c++) {
    if (result[c] <= 0 && c < projected.length && projected[c] > 0) {
      result[c] = projected[c];
    }
  }
  return result;
}

/// Marca/desmarca a corrida inicial de linhas de cabeçalho. Devolve false
/// quando não havia o que mudar.
bool _patchHeaderRows(
  _TablePatch patch,
  EditorState state,
  ({OfficeTableMap map, List<OfficeTableCell> cells}) scope, {
  required bool repeat,
}) {
  final map = scope.map;
  var first = map.rows;
  var last = 0;
  for (final cell in scope.cells) {
    if (cell.row < first) first = cell.row;
    if (cell.rowEnd - 1 > last) last = cell.rowEnd - 1;
  }
  // Só a corrida INICIAL conta para o compositor: uma seleção que não alcança
  // a primeira linha gravaria um atributo que nunca vira pixel.
  if (first != 0) return false;

  final positions = tableRowPositions(map);
  if (positions.isEmpty) return false;
  // Ao desligar, a corrida atual pode ser mais longa que a seleção; deixar
  // metade dela marcada manteria o cabeçalho se repetindo.
  final existing = tableHeaderRowCount(map) - 1;
  final upTo = repeat ? last : (existing > last ? existing : last);
  if (upTo < 0 || upTo >= positions.length) return false;

  var changed = false;
  for (var index = 0; index <= upTo; index++) {
    final pos = positions[index];
    final row = state.doc.nodeAt(pos);
    if (row == null) continue;
    // A leitura vem do DOCUMENTO, antes de tocar no patch: registrar o nó
    // para depois descobrir que ele já estava certo produziria uma transação
    // que não muda nada (e um passo de undo vazio).
    if ((_mapOf(row.attrs['word'])['tblHeader'] == true) == repeat) continue;
    final word = patch.mapOf(pos, row, 'word');
    if (repeat) {
      word['tblHeader'] = true;
    } else {
      word.remove('tblHeader');
    }
    changed = true;
  }
  return changed;
}

// -- propriedades de célula, linha e cabeçalho --------------------------------

/// Alinhamento vertical do conteúdo das células do escopo.
///
/// [align] aceita `top`, `center` (ou `middle`) e `bottom`. Grava em
/// `attrs['cell']['verticalAlign']` — o primeiro lugar que o compositor
/// consulta — e em `attrs['word']['vAlign']`, que é o `w:vAlign` da
/// exportação.
bool setCellVerticalAlign(
  EditorState state,
  void Function(Transaction) dispatch,
  String align,
) {
  final value = switch (align.trim().toLowerCase()) {
    'top' => 'top',
    'center' || 'middle' => 'center',
    'bottom' => 'bottom',
    _ => null,
  };
  if (value == null) return false;
  return applyTableProperties(state, dispatch, cellVerticalAlign: value);
}

/// Apply the cell flow direction as one undoable formatting operation.
bool setCellTextDirection(EditorState state,
    void Function(Transaction) dispatch, String direction) {
  if (!const ['lrTb', 'tbRl', 'btLr'].contains(direction)) return false;
  final scope = tableFormatScope(state);
  if (scope == null) return false;
  final patch = _TablePatch();
  for (final cell in scope.cells) {
    patch.mapOf(cell.pos, cell.node, 'word')['textDirection'] = direction;
  }
  return patch.commit(state, (tr) => dispatch(closeHistory(tr)));
}

/// Translate physical cell positions into the local axes of rotated text.
(String, String) cellLogicalAlignment(String vertical, String horizontal, dynamic direction) {
  if (direction == 'tbRl') return (
    {'left': 'bottom', 'center': 'center', 'right': 'top'}[horizontal]!,
    {'top': 'left', 'center': 'center', 'bottom': 'right'}[vertical]!);
  if (direction == 'btLr') return (
    {'left': 'top', 'center': 'center', 'right': 'bottom'}[horizontal]!,
    {'top': 'right', 'center': 'center', 'bottom': 'left'}[vertical]!);
  return (vertical, horizontal);
}

/// Word's nine cell positions set vertical cell alignment and paragraph
/// alignment together. Patch all selected cells in one history event, retaining
/// paragraph styles/marks and the structural selection for repeated commands.
bool setCellContentAlignment(EditorState state,
    void Function(Transaction) dispatch, String vertical, String horizontal) {
  if (!['top', 'center', 'bottom'].contains(vertical) ||
      !['left', 'center', 'right'].contains(horizontal)) return false;
  final scope = tableFormatScope(state);
  if (scope == null) return false;
  final patch = _TablePatch();
  for (final cell in scope.cells) {
    final word = cell.node.attrs['word'];
    final (localVertical, localHorizontal) = cellLogicalAlignment(vertical, horizontal,
        word is Map ? word['textDirection'] : null);
    _patchCellVerticalAlign(patch, cell, localVertical);
    cell.node.descendants((node, offset, parent, index) {
      if (!node.isTextblock) return true;
      final pos = cell.pos + 1 + offset;
      patch.attrsOf(pos, node)['align'] = localHorizontal;
      patch.mapOf(pos, node, 'style')['align'] = localHorizontal;
      return false;
    });
  }
  return patch.commit(state, (tr) => dispatch(closeHistory(tr)));
}

/// As posições dos nós `tableRow` alcançados pelo escopo da seleção.
List<int> selectedRowPositions(EditorState state) {
  final scope = tableFormatScope(state);
  if (scope == null) return const [];
  final rows = <int>{for (final cell in scope.cells) cell.rowIndex};
  final positions = tableRowPositions(scope.map);
  return [
    for (final index in rows)
      if (index >= 0 && index < positions.length) positions[index],
  ]..sort();
}

/// Altura e quebra das linhas do escopo (`w:trHeight`, `w:cantSplit`).
bool setRowProperties(
  EditorState state,
  void Function(Transaction) dispatch, {
  int? heightTwips,
  String? heightRule,
  bool? cantSplit,
}) =>
    applyTableProperties(
      state,
      dispatch,
      rowHeightTwips: heightTwips,
      rowHeightRule: heightRule,
      rowCantSplit: cantSplit,
    );

/// Redimensiona a linha apontada pela régua sem alterar a seleção de texto.
bool setTableRowHeight(
  EditorState state,
  void Function(Transaction) dispatch, {
  required int rowPos,
  required int heightTwips,
  String heightRule = 'atLeast',
}) {
  final row = state.doc.nodeAt(rowPos);
  if (row?.type.name != 'tableRow' || heightTwips <= 0) return false;
  if (heightRule != 'atLeast' && heightRule != 'exact') return false;
  final word = _mapOf(row!.attrs['word']);
  if (word['heightTwips'] == heightTwips && word['heightRule'] == heightRule) {
    return false;
  }
  dispatch(closeHistory(state.tr)
    ..setNodeMarkup(rowPos, null, {
      ...row.attrs,
      'word': {...word, 'heightTwips': heightTwips, 'heightRule': heightRule},
    }));
  return true;
}

/// Quantas linhas do TOPO da tabela se repetem como cabeçalho.
///
/// O compositor conta a CORRIDA INICIAL de linhas com `tblHeader`
/// (`layout_composer.dart:994-996`): marcar a terceira linha sem marcar as
/// duas primeiras não repete nada. Toda a UI de cabeçalho parte deste número.
int tableHeaderRowCount(OfficeTableMap map) {
  var count = 0;
  for (var r = 0; r < map.table.childCount; r++) {
    final row = map.table.child(r);
    if (row.type.name != 'tableRow') continue;
    if (_mapOf(row.attrs['word'])['tblHeader'] != true) break;
    count++;
  }
  return count;
}

/// A seleção está dentro da faixa de cabeçalho repetido?
bool tableHeaderRowsActive(EditorState state) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null) return false;
  final count = tableHeaderRowCount(map);
  if (count == 0) return false;
  final scope = tableFormatScope(state);
  if (scope == null) return false;
  return scope.cells.any((cell) => cell.row < count);
}

/// Liga/desliga "repetir linha de cabeçalho" (`w:tblHeader`).
///
/// Ligar marca da PRIMEIRA linha até a última linha selecionada, e desligar
/// limpa a corrida inteira — ver [_patchHeaderRows] para o porquê. A operação
/// FALHA quando a seleção não alcança a primeira linha, que é exatamente
/// quando o Word desabilita o botão.
bool setTableHeaderRows(
  EditorState state,
  void Function(Transaction) dispatch, {
  required bool repeat,
}) =>
    applyTableProperties(state, dispatch, repeatHeaderRows: repeat);

// -- distribuir ---------------------------------------------------------------

/// As posições dos nós `tableRow` de [map], em ordem de documento.
///
/// O mapa de grade indexa CÉLULAS; quem precisa gravar em `w:trPr` (altura
/// de linha) precisa da posição da própria linha, que só sai percorrendo os
/// filhos da tabela.
List<int> tableRowPositions(OfficeTableMap map) {
  final positions = <int>[];
  var offset = map.tablePos + 1;
  for (var r = 0; r < map.table.childCount; r++) {
    final row = map.table.child(r);
    if (row.type.name == 'tableRow') positions.add(offset);
    offset += row.nodeSize;
  }
  return positions;
}

/// Iguala a largura das colunas da tabela da seleção.
///
/// [projectedWidths] preserva o tamanho visível mesmo quando a grade declarada
/// excede a célula externa. Sem projeção, usa a grade declarada ou, se ela
/// estiver incompleta, [totalWidthTwips].
bool distributeTableColumns(
  EditorState state,
  void Function(Transaction) dispatch, {
  int? totalWidthTwips,
  List<int> projectedWidths = const [],
}) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null || map.columns == 0) return false;

  final declared = <int>[];
  final raw = map.table.attrs['colWidths'];
  if (raw is List) {
    for (final value in raw) {
      final width = value is num ? value.toInt() : int.tryParse('$value');
      if (width != null && width > 0) declared.add(width);
    }
  }
  final hasProjection = projectedWidths.length == map.columns &&
      projectedWidths.every((width) => width > 0);
  final total = hasProjection
      ? projectedWidths.fold<int>(0, (sum, width) => sum + width)
      : declared.length >= map.columns
          ? declared.take(map.columns).fold<int>(0, (sum, w) => sum + w)
          : (totalWidthTwips ?? 0);
  if (total <= 0) return false;

  final each = total ~/ map.columns;
  if (each <= 0) return false;
  final widths = [
    for (var c = 0; c < map.columns; c++)
      c == map.columns - 1 ? total - each * (map.columns - 1) : each,
  ];

  // Mesma regra de `setTableColumnWidth`: a grade e o `width` das células
  // simples têm de concordar, senão a projeção e o Word discordam.
  return applyTableColumnWidths(state, dispatch, map, widths);
}

/// Iguala a altura das linhas da tabela da seleção em [heightTwips].
///
/// A regra gravada é `atLeast`, não `exact`: no Word, distribuir linhas não
/// pode fazer texto sumir — uma linha cujo conteúdo não caiba na altura
/// distribuída continua crescendo. `exact` cortaria o conteúdo em silêncio.
///
/// A altura vem de FORA porque só a projeção sabe a altura real das linhas
/// de uma tabela cujo `w:trHeight` não é declarado (o caso comum); calcular
/// isso aqui exigiria compor o documento dentro de uma operação de modelo.
bool distributeTableRows(
  EditorState state,
  void Function(Transaction) dispatch, {
  required int heightTwips,
}) {
  if (heightTwips <= 0) return false;
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null) return false;
  final positions = tableRowPositions(map);
  if (positions.isEmpty) return false;

  final tr = state.tr;
  for (final pos in positions.reversed) {
    final row = state.doc.nodeAt(pos);
    if (row == null) continue;
    tr.setNodeMarkup(pos, null, {
      ...row.attrs,
      'word': {
        ..._mapOf(row.attrs['word']),
        'heightTwips': heightTwips,
        'heightRule': 'atLeast',
      },
    });
  }
  dispatch(tr);
  return true;
}

/// Os attrs de uma célula com a largura gravada nos DOIS lugares que o Word
/// consulta.
///
/// `cell.width` é o que a NOSSA projeção usa; `word.width` é o `w:tcW`, que
/// a exportação reserializa (`docx_codec._tableCellPropertiesToJson`). Numa
/// tabela IMPORTADA o `tcW` antigo sobrevive no XML, e o Word costuma
/// preferi-lo à grade nova — atualizar só um dos dois faz a coluna
/// redimensionada voltar ao tamanho velho ao abrir no Word.
Map<String, dynamic> _cellAttrsWithWidth(PMNode cell, int widthTwips) {
  final word = _mapOf(cell.attrs['word']);
  return {
    ...cell.attrs,
    'cell': {
      ..._mapOf(cell.attrs['cell']),
      'width': widthTwips,
    },
    'word': {
      ...word,
      'width': {'value': widthTwips, 'type': 'dxa'},
    },
  };
}

Map<String, dynamic> _mapOf(Object? value) => value is Map
    ? Map<String, dynamic>.from(value.cast<String, dynamic>())
    : <String, dynamic>{};

/// Switch the table's style identity; retain direct cell/run properties and
/// appearance flags. The typography plugin reprojects inherited text in undo.
bool setTableStyle(EditorState state, void Function(Transaction) dispatch,
    OfficeStyleCatalog catalog, String id) {
  final presentation = catalog.tablePresentation(id);
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null || presentation == null) return false;
  final word = _mapOf(map.table.attrs['word']);
  if (word['styleId'] == id && compareDeep(word['stylePresentation'], presentation)) return false;
  final tr = closeHistory(state.tr)..setNodeAttribute(map.tablePos, 'word', {
    ...word,
    'styleId': id,
    'stylePresentation': presentation,
    'textStyleContext': word['textStyleContext'] ?? catalog.tableTextContext,
  });
  _preserveCellSelection(state, tr);
  dispatch(tr);
  return true;
}

/// Apply a table-wide appearance option without changing direct cell/row
/// formatting or the print-header setting. One toggle is one undo event.
bool setTableStyleOption(EditorState state, void Function(Transaction) dispatch,
    OfficeTableStyleOption option, bool enabled) {
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null) return false;
  final word = _mapOf(map.table.attrs['word']);
  final xml = word['tableLookXml'] as String?;
  if (OfficeTableStyle(const {}, xml).optionEnabled(option) == enabled) return false;
  final tr = closeHistory(state.tr)
    ..setNodeAttribute(map.tablePos, 'word', {
      ...word,
      'tableLookXml': OfficeTableStyle.withOption(xml, option, enabled),
    });
  _preserveCellSelection(state, tr);
  dispatch(tr);
  return true;
}

PMNode _emptyCell(Schema schema) =>
    schema.node('tableCell', null, Fragment.from([schema.node('paragraph')]));

Map<String, dynamic>? _newRowHeightAttrs(PMNode source) {
  final word = _mapOf(source.attrs['word']);
  final height = <String, dynamic>{
    for (final key in ['heightTwips', 'heightRule'])
      if (word.containsKey(key)) key: word[key],
  };
  return height.isEmpty ? null : {'word': height};
}

/// Insere uma linha acima/abaixo da linha da seleção.
void tableInsertRow(
  EditorState state,
  void Function(Transaction) dispatch,
  Schema schema, {
  required bool above,
}) {
  final depth = tableDepthOf(state);
  if (depth == null) return;
  final resolved = state.selection.fromRes;
  final row = resolved.node(depth + 1);
  // A new row inherits the reference row's explicit height, not its identity
  // or source XML. Word also selects the inserted row for the next action.
  final newRow = schema.node(
      'tableRow',
      _newRowHeightAttrs(row),
      Fragment.from(
          [for (var c = 0; c < row.childCount; c++) _emptyCell(schema)]));
  final pos = above ? resolved.before(depth + 1) : resolved.after(depth + 1);
  final tr = state.tr..insert(pos, newRow);
  final positions = <int>[];
  newRow.content.forEach((cell, offset, index) => positions.add(pos + 1 + offset));
  tr.setSelection(CellSelection.create(
      tr.doc, positions.first, positions.last, positions));
  dispatch(tr.scrollIntoView());
}

/// Tab na última célula: acrescenta uma linha e entra na primeira célula,
/// numa única transação. Preserva larguras e spans horizontais da última
/// linha visual; mesclas verticais terminam na linha original.
bool tableAppendRow(EditorState state, void Function(Transaction) dispatch,
    {required int tablePos}) {
  final map = OfficeTableMap.of(state.doc, tablePos);
  if (map.rows == 0 || map.columns == 0) return false;
  final schema = state.schema;
  final cells = <PMNode>[];
  var column = 0;
  while (column < map.columns) {
    final source = map.cellCovering(map.rows - 1, column);
    if (source == null) {
      cells.add(_emptyCell(schema));
      column++;
      continue;
    }
    final attrs = {...source.node.attrs, 'id': null, 'cellId': null};
    for (final key in ['cell', 'word']) {
      final properties = _mapOf(attrs[key]);
      properties.remove('rowspan');
      properties.remove('vMerge');
      properties.remove('sourceSignature');
      properties.remove('sourceCellIndex');
      attrs[key] = properties;
    }
    cells.add(schema.node(
        'tableCell', attrs, Fragment.from([schema.node('paragraph')])));
    column += source.columnSpan;
  }
  final position = tablePos + map.table.nodeSize - 1;
  final row = schema.node('tableRow',
      _newRowHeightAttrs(map.table.lastChild!), Fragment.from(cells));
  final tr = state.tr..insert(position, row);
  tr.setSelection(TextSelection.create(tr.doc, position + 3));
  dispatch(tr.scrollIntoView());
  return true;
}

/// Exclui a linha da seleção; a última linha exclui a tabela inteira.
void tableDeleteRow(
  EditorState state,
  void Function(Transaction) dispatch,
) {
  final depth = tableDepthOf(state);
  if (depth == null) return;
  final resolved = state.selection.fromRes;
  if (resolved.node(depth).childCount <= 1) {
    tableDelete(state, dispatch);
    return;
  }
  dispatch(
      state.tr..delete(resolved.before(depth + 1), resolved.after(depth + 1)));
}

/// Insere uma coluna à esquerda/direita da coluna da seleção, em TODAS as
/// linhas.
///
/// As posições são calculadas no documento ATUAL e aplicadas em ordem
/// DECRESCENTE: cada inserção anterior não desloca as seguintes.
void tableInsertColumn(
  EditorState state,
  void Function(Transaction) dispatch,
  Schema schema, {
  required bool before,
}) {
  final depth = tableDepthOf(state);
  if (depth == null) return;
  final resolved = state.selection.fromRes;
  final table = resolved.node(depth);
  final colIndex = resolved.index(depth + 1);
  final tableStart = resolved.start(depth);

  final insertions = <int>[];
  var rowOffset = tableStart;
  for (var r = 0; r < table.childCount; r++) {
    final row = table.child(r);
    var cellOffset = rowOffset + 1;
    for (var c = 0; c < row.childCount; c++) {
      if (c == colIndex) {
        insertions
            .add(before ? cellOffset : cellOffset + row.child(c).nodeSize);
        break;
      }
      cellOffset += row.child(c).nodeSize;
    }
    rowOffset += row.nodeSize;
  }
  final tr = state.tr;
  for (final pos in insertions.reversed) {
    tr.insert(pos, _emptyCell(schema));
  }
  dispatch(tr);
}

/// Exclui a coluna da seleção; a última coluna exclui a tabela inteira.
void tableDeleteColumn(
  EditorState state,
  void Function(Transaction) dispatch,
) {
  final depth = tableDepthOf(state);
  if (depth == null) return;
  final resolved = state.selection.fromRes;
  final table = resolved.node(depth);
  if (table.child(0).childCount <= 1) {
    tableDelete(state, dispatch);
    return;
  }
  final colIndex = resolved.index(depth + 1);
  final tableStart = resolved.start(depth);

  final ranges = <(int, int)>[];
  var rowOffset = tableStart;
  for (var r = 0; r < table.childCount; r++) {
    final row = table.child(r);
    var cellOffset = rowOffset + 1;
    for (var c = 0; c < row.childCount; c++) {
      final size = row.child(c).nodeSize;
      if (c == colIndex) {
        ranges.add((cellOffset, cellOffset + size));
        break;
      }
      cellOffset += size;
    }
    rowOffset += row.nodeSize;
  }
  final tr = state.tr;
  for (final (start, end) in ranges.reversed) {
    tr.delete(start, end);
  }
  dispatch(tr);
}

/// Exclui a tabela inteira.
void tableDelete(
  EditorState state,
  void Function(Transaction) dispatch,
) {
  final depth = tableDepthOf(state);
  if (depth == null) return;
  final resolved = state.selection.fromRes;
  dispatch(state.tr..delete(resolved.before(depth), resolved.after(depth)));
}
