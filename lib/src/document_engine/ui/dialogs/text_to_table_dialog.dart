import 'package:characters/characters.dart';
import '../../history/history.dart' show closeHistory;
import '../controller.dart';
import '../table_geometry.dart';
import '../table_map.dart';
import '../text_to_table.dart';
import 'dialog.dart';

void openTextToTableDialog(OfficeWordController controller) {
  controller.syncSelection();
  final view = controller.activeView;
  final blocks = textToTableBlocks(view.state);
  if (blocks == null) return;
  String? separator =
      blocks.any((p) => p.textContent.contains('\t')) ? '\t' : null;
  int suggestedColumns() => textToTableLines(blocks, separator)
      .map((line) => line.length)
      .reduce((a, b) => a > b ? a : b)
      .clamp(1, 63);
  var columns = separator == null ? 1 : suggestedColumns();
  late final OfficeDialog dialog;
  String? readSeparator() => dialog.fieldValue('textParagraphs') == 'true'
      ? null
      : dialog.fieldValue('textCommas') == 'true'
          ? ';'
          : dialog.fieldValue('textOther') == 'true'
              ? dialog.fieldValue('textOtherCharacter')
              : '\t';
  int? columnWidth(String? text) {
    final raw = (text ?? '').trim().toLowerCase();
    if (raw == 'automático' || raw == 'automatico') return null;
    final cm =
        double.tryParse(raw.replaceAll('cm', '').trim().replaceAll(',', '.'));
    return cm != null && cm.isFinite && cm > 0 && cm <= 55.87
        ? (cm * 1440 / 2.54).round()
        : -1;
  }

  dialog = OfficeDialog(
    controller: controller,
    title: 'Converter texto em tabela',
    initialField: 'textColumnWidth',
    fields: [
      OfficeDialogField(
          key: 'textColumns',
          label: 'Número de colunas',
          kind: 'number',
          value: '$columns',
          min: '1',
          max: '63',
          step: '1'),
      OfficeDialogField(
          key: 'textRows',
          label: 'Número de linhas',
          kind: 'number',
          value: '${textToTableRowCount(blocks, separator, columns)}',
          disabled: true),
      for (final (key, label) in const [
        ('textFixed', 'Largura inicial da coluna'),
        ('textContent', 'AutoAjustar ao conteúdo'),
        ('textWindow', 'AutoAjustar à janela'),
      ])
        OfficeDialogField(
            key: key,
            label: label,
            kind: 'radio',
            radioGroup: 'textTableFit',
            value: '${key == 'textFixed'}'),
      const OfficeDialogField(
          key: 'textColumnWidth',
          label: 'Largura da coluna (cm)',
          kind: 'text',
          value: 'Automático'),
      for (final (key, label) in const [
        ('textParagraphs', 'Parágrafo'),
        ('textCommas', 'Vírgulas'),
        ('textTabs', 'Tabulações'),
        ('textOther', 'Outro'),
      ])
        OfficeDialogField(
            key: key,
            label: label,
            kind: 'radio',
            radioGroup: 'textTableSeparator',
            value:
                '${key == (separator == null ? 'textParagraphs' : 'textTabs')}'),
      const OfficeDialogField(
          key: 'textOtherCharacter',
          label: 'Outro caractere',
          kind: 'text',
          value: '-'),
    ],
    onFieldChanged: (key) {
      if (key == 'textOtherCharacter')
        dialog.setFieldValue('textOther', 'true');
      if (key == 'textColumnWidth') dialog.setFieldValue('textFixed', 'true');
      if (['textFixed', 'textContent', 'textWindow'].contains(key)) {
        dialog.setFieldDisabled(
            'textColumnWidth', dialog.fieldValue('textFixed') != 'true');
      }
      final changed = readSeparator();
      if (changed != separator) {
        separator = changed;
        if (separator != '') {
          columns = separator == null ? 1 : suggestedColumns();
          dialog.setFieldValue('textColumns', '$columns');
        }
      }
      columns = int.tryParse(dialog.fieldValue('textColumns') ?? '') ?? 0;
      if (columns > 0 && separator != '')
        dialog.setFieldValue(
            'textRows', '${textToTableRowCount(blocks, separator, columns)}');
    },
    validate: (values) {
      final count = int.tryParse(values['textColumns'] ?? '');
      if (count == null || count < 1 || count > 63)
        return 'Informe um número de colunas entre 1 e 63.';
      if (values['textOther'] == 'true' &&
          (values['textOtherCharacter'] ?? '').characters.length != 1)
        return 'Informe um único caractere separador.';
      if (values['textFixed'] == 'true' &&
          columnWidth(values['textColumnWidth']) == -1) {
        return 'Informe Automático ou uma largura entre 0 e 55,87 cm.';
      }
      return null;
    },
    onApply: (values) {
      final map = OfficeTableMap.at(view.state.doc, view.state.selection.from);
      final cell = map?.cellAt(view.state.selection.from);
      final box =
          cell == null ? null : officeTableCellBox(view.pageGraph, cell.pos);
      var available = controller.pageSetup.columnWidthTwips;
      final pageIndex =
          view.pageGraph.positionMap.pageOf(view.state.selection.from);
      for (final page in view.pageGraph.pages) {
        if (page.index == pageIndex) available = page.setup.columnWidthTwips;
      }
      if (box != null) {
        available = box.widthTwips - box.marginLeftTwips - box.marginRightTwips;
      }
      if (convertTextToTable(view.state, controller.dispatch,
          separator: separator,
          columns: int.parse(values['textColumns']!),
          autoFit: values['textContent'] == 'true'
              ? 'content'
              : values['textWindow'] == 'true'
                  ? 'window'
                  : 'fixed',
          availableTwips: available,
          columnWidthTwips: values['textFixed'] == 'true'
              ? columnWidth(values['textColumnWidth'])
              : null)) {
        controller.dispatch(closeHistory(controller.activeView.state.tr));
      }
    },
  );
  dialog.open();
}
