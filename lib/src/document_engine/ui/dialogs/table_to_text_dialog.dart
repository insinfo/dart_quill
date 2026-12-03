import 'package:characters/characters.dart';
import '../../history/history.dart' show closeHistory;
import '../controller.dart';
import '../table_map.dart';
import '../table_to_text.dart';
import 'dialog.dart';

void openTableToTextDialog(OfficeWordController controller) {
  final map = OfficeTableMap.at(controller.activeView.state.doc,
      controller.activeView.state.selection.from);
  if (map == null) return;
  var nested = false;
  map.table.descendants((node, pos, parent, index) {
    if (node.type.name == 'table') nested = true;
    return true;
  });
  late final OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: controller,
    title: 'Converter tabela em texto',
    initialField: 'convertOtherText',
    fields: [
      for (final (key, label) in const [
        ('convertParagraphs', 'Marcas de Parágrafo'),
        ('convertTabs', 'Tabulações'),
        ('convertCommas', 'Vírgulas'),
        ('convertOther', 'Outro'),
      ])
        OfficeDialogField(
            key: key,
            label: label,
            kind: 'radio',
            radioGroup: 'tableTextSeparator',
            value: '${key == 'convertTabs'}'),
      const OfficeDialogField(
          key: 'convertOtherText',
          label: 'Outro caractere',
          kind: 'text',
          value: '-'),
      OfficeDialogField(
          key: 'convertNested',
          label: 'Converter tabelas aninhadas',
          kind: 'check',
          value: 'true',
          disabled: !nested),
    ],
    onFieldChanged: (key) {
      if (key == 'convertOtherText')
        dialog.setFieldValue('convertOther', 'true');
    },
    validate: (values) => values['convertOther'] == 'true' &&
            (values['convertOtherText'] ?? '').characters.length != 1
        ? 'Informe um único caractere separador.'
        : null,
    onApply: (values) {
      // The pt-BR Word installation labels this choice Vírgulas, but emits
      // the regional list separator followed by a space: semicolon + space.
      final separator = values['convertParagraphs'] == 'true'
          ? null
          : values['convertCommas'] == 'true'
              ? '; '
              : values['convertOther'] == 'true'
                  ? values['convertOtherText']!
                  : '\t';
      if (convertTableToText(controller.activeView.state, controller.dispatch,
          separator: separator,
          convertNested: values['convertNested'] == 'true')) {
        controller.dispatch(closeHistory(controller.activeView.state.tr));
      }
    },
  );
  dialog.open();
}
