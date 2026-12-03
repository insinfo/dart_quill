import '../controller.dart';
import '../table_formula.dart';
import 'dialog.dart';

void openTableFormulaDialog(OfficeWordController c) {
  c.syncSelection();
  final state = c.activeView.state;
  final existing = officeCurrentFormula(state);
  late OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: c,
    title: 'Fórmula',
    fields: [
      OfficeDialogField(
          key: 'formula',
          label: 'Fórmula',
          kind: 'text',
          value: existing?.expression ?? officeSuggestedFormula(state)),
      OfficeDialogField(
          key: 'format',
          label: 'Formato do número',
          kind: 'combo',
          value: existing?.numberFormat ?? '',
          options: officeFormulaFormats),
      const OfficeDialogField(
          key: 'function',
          label: 'Colar função',
          kind: 'select',
          options: ['', ...officeFormulaFunctions]),
    ],
    onFieldChanged: (key) {
      if (key != 'function') return;
      final function = dialog.fieldValue(key) ?? '';
      if (function.isEmpty) return;
      dialog.insertFieldText('formula', '$function()',
          caretBack: 1, prefix: '=');
      dialog.setFieldValue('function', '');
    },
    validate: (values) {
      try {
        officeFormatFormula(
            officeEvaluateFormula(
                state.doc, state.selection.from, values['formula']!),
            values['format']!);
        return null;
      } on FormatException catch (error) {
        return error.message;
      }
    },
    onApply: (values) =>
        applyOfficeFormula(c, values['formula']!.trim(), values['format']!),
  );
  dialog.open();
}
