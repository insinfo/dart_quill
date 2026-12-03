import '../../history/history.dart' show closeHistory;
import '../../state/index.dart' show CellSelection;
import '../controller.dart';
import '../table_cell_split.dart';
import '../table_geometry.dart';
import '../table_map.dart';
import 'dialog.dart';

void openSplitCellsDialog(OfficeWordController controller) {
  final view = controller.activeView;
  final map = OfficeTableMap.at(view.state.doc, view.state.selection.from);
  if (map == null) return;
  final selection = view.state.selection;
  final selected = selection is CellSelection
      ? map.cells
          .where((cell) => selection.cellPositions.contains(cell.pos))
          .toList()
      : <OfficeTableCell>[];
  // OOXML continuation nodes are not additional logical cells.
  final multiple =
      selected.where((cell) => !cell.isMergeContinuation).length > 1;
  var selectedColumns = 1, selectedRows = 1;
  if (multiple) {
    var left = map.columns, right = 0, top = map.rows, bottom = 0;
    for (final cell in selected) {
      if (cell.column < left) left = cell.column;
      if (cell.columnEnd > right) right = cell.columnEnd;
      if (cell.row < top) top = cell.row;
      if (cell.rowEnd > bottom) bottom = cell.rowEnd;
    }
    selectedColumns = right - left;
    selectedRows = bottom - top;
  }
  final mergedColumns = (selectedColumns * 2).clamp(1, 63);
  final mergedRows = selectedRows.clamp(1, 63);
  final widths = officeTableColumnWidths(view.pageGraph, map.tablePos,
      columns: map.columns);
  late final OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: controller,
    title: 'Dividir células',
    initialField: 'splitColumns',
    fields: [
      OfficeDialogField(
          key: 'splitColumns',
          label: 'Número de colunas',
          kind: 'number',
          value: '$mergedColumns',
          min: '1',
          max: '63',
          step: '1'),
      OfficeDialogField(
          key: 'splitRows',
          label: 'Número de linhas',
          kind: 'number',
          value: '$mergedRows',
          min: '1',
          max: '63',
          step: '1'),
      OfficeDialogField(
          key: 'mergeBeforeSplit',
          label: 'Mesclar células antes de dividir',
          kind: 'check',
          value: '$multiple',
          disabled: !multiple),
    ],
    onFieldChanged: (key) {
      if (key != 'mergeBeforeSplit') return;
      final merged = dialog.fieldValue(key) == 'true';
      // Word resets both quantities when this mode changes, including values
      // the user entered manually in the previous mode.
      dialog.setFieldValue('splitColumns', merged ? '$mergedColumns' : '2');
      dialog.setFieldValue('splitRows', merged ? '$mergedRows' : '1');
      dialog.setFieldDisabled('splitRows', !merged && selectedRows > 1);
    },
    validate: (values) {
      for (final key in ['splitColumns', 'splitRows']) {
        final count = int.tryParse(values[key] ?? '');
        if (count == null || count < 1 || count > 63) {
          return 'Informe um número inteiro entre 1 e 63.';
        }
      }
      return null;
    },
    onApply: (values) {
      if (splitTableCells(controller.activeView.state, controller.dispatch,
          columns: int.parse(values['splitColumns']!),
          rows: int.parse(values['splitRows']!),
          mergeFirst: values['mergeBeforeSplit'] == 'true',
          projectedWidths: widths)) {
        controller.dispatch(closeHistory(controller.activeView.state.tr));
      }
    },
  );
  dialog.open();
}
