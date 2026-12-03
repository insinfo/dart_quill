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
  final multiple =
      selection is CellSelection && selection.cellPositions.length > 1;
  final widths = officeTableColumnWidths(view.pageGraph, map.tablePos,
      columns: map.columns);
  OfficeDialog(
    controller: controller,
    title: 'Dividir células',
    initialField: 'splitColumns',
    fields: [
      const OfficeDialogField(
          key: 'splitColumns',
          label: 'Número de colunas',
          kind: 'number',
          value: '2',
          min: '1',
          max: '63',
          step: '1'),
      const OfficeDialogField(
          key: 'splitRows',
          label: 'Número de linhas',
          kind: 'number',
          value: '1',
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
  ).open();
}
