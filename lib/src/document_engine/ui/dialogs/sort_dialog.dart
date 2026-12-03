library;

import '../controller.dart';
import '../sort_text.dart';
import 'dialog.dart';

void openSortDialog(OfficeWordController c) {
  c.syncSelection();
  final range = officeSortRange(c.activeView.state);
  final table = range.table;
  if (table != null && range.error != null) {
    OfficeDialog(
            controller: c,
            title: 'Classificar',
            fields: [
              OfficeDialogField(
                  key: 'message', label: range.error!, kind: 'statistic')
            ],
            closeOnly: true,
            closeLabel: 'OK',
            onApply: (_) {})
        .open();
    return;
  }
  final tableColumns = [range.columnFrom ?? 0, -1, -1];
  var separator = '\t', locale = 'pt-BR';
  var caseSensitive = false, onlyColumns = false;
  final values = <String, String>{
    'field0': 'Parágrafos',
    'field1': '(nenhum)',
    'field2': '(nenhum)',
    'header': '${table != null && range.firstRow == 0}',
    'noHeader': '${table == null || range.firstRow > 0}',
    for (var i = 0; i < 3; i++) ...{
      'type$i': i == 0 && range.blocks.isNotEmpty
          ? _typeLabel(officeGuessSortType(
              table == null
                  ? range.blocks.first.textContent
                  : range.blocks[range.firstRow == 0 && range.blocks.length > 1
                          ? 1
                          : 0]
                      .child(tableColumns[0])
                      .textContent,
              locale))
          : 'Texto',
      'ascending$i': 'true',
      'descending$i': 'false',
    },
  };
  String? reopenFocus;
  late void Function() openMain;
  void openOptions() {
    var committed = false;
    final options = OfficeDialog(
        controller: c,
        title: 'Opções de Classificação',
        fields: [
          if (table == null) ...[
            OfficeDialogField(
                key: 'delimiter',
                label: 'Separar campos em',
                kind: 'select',
                options: const ['Tabulações', 'Vírgulas', 'Outro'],
                value: separator == '\t'
                    ? 'Tabulações'
                    : separator == ','
                        ? 'Vírgulas'
                        : 'Outro'),
            OfficeDialogField(
                key: 'other',
                label: 'Outro',
                kind: 'text',
                value: separator == '\t' ? '-' : separator),
          ],
          if (table != null)
            OfficeDialogField(
                key: 'onlyColumns',
                label: 'Apenas coluna',
                kind: 'check',
                value: '$onlyColumns',
                disabled: !range.canSortColumns),
          OfficeDialogField(
              key: 'case',
              label: 'Diferenciar maiúsculas de minúsculas',
              kind: 'check',
              value: '$caseSensitive'),
          OfficeDialogField(
              key: 'language',
              label: 'Idioma da classificação',
              kind: 'select',
              options: const ['Português (Brasil)', 'Inglês (Estados Unidos)'],
              value: locale == 'pt-BR'
                  ? 'Português (Brasil)'
                  : 'Inglês (Estados Unidos)'),
        ],
        validate: (v) =>
            v['delimiter'] == 'Outro' && (v['other']?.runes.length != 1)
                ? 'Digite um único caractere para separar os campos.'
                : null,
        onCancel: () {
          if (!committed) openMain();
        },
        onApply: (v) {
          committed = true;
          if (table == null)
            separator = switch (v['delimiter']) {
              'Tabulações' => '\t',
              'Vírgulas' => ',',
              _ => v['other']!
            };
          onlyColumns = range.canSortColumns && v['onlyColumns'] == 'true';
          caseSensitive = v['case'] == 'true';
          locale = v['language'] == 'Português (Brasil)' ? 'pt-BR' : 'en-US';
          openMain();
        });
    options.open();
  }

  openMain = () {
    var maxFields = 1;
    for (final block in range.blocks) {
      final count = block.textContent.split(separator).length;
      if (count > maxFields) maxFields = count;
    }
    final fields = [for (var i = 1; i <= maxFields; i++) 'Campo $i'];
    final columns = [
      if (table != null)
        for (var col = 0; col < table.columns; col++)
          if (!onlyColumns || col >= range.columnFrom! && col < range.columnTo!)
            col
    ];
    final choices = table == null
        ? ['Parágrafos', if (maxFields > 1) ...fields]
        : [for (final col in columns) 'Coluna ${col + 1}'];
    if (table != null) {
      if (values['header'] == 'true' && range.blocks.isNotEmpty) {
        final names = [
          for (final cell in range.blocks.first.children)
            cell.textContent.trim()
        ];
        for (var i = 0; i < choices.length; i++) {
          final name = names[columns[i]];
          if (name.isNotEmpty &&
              names.where((n) => n == name).length == 1 &&
              name != '(nenhum)' &&
              !RegExp(r'^Coluna \d+$').hasMatch(name)) choices[i] = name;
        }
      }
      for (var i = 0; i < 3; i++) {
        if (!columns.contains(tableColumns[i])) {
          tableColumns[i] = i == 0 ? columns.first : -1;
          if (i == 0) {
            final sampleRow =
                values['header'] == 'true' && range.blocks.length > 1 ? 1 : 0;
            values['type0'] = _typeLabel(officeGuessSortType(
                range.blocks[sampleRow].child(tableColumns[0]).textContent,
                locale));
          }
        }
        values['field$i'] = tableColumns[i] < 0
            ? '(nenhum)'
            : choices[columns.indexOf(tableColumns[i])];
      }
    }
    for (var i = 0; i < 3; i++) {
      if (!choices.contains(values['field$i']) &&
          values['field$i'] != '(nenhum)') {
        values['field$i'] = i == 0 ? 'Parágrafos' : '(nenhum)';
      }
    }
    late OfficeDialog dialog;
    void capture() {
      for (final key in values.keys.toList()) {
        values[key] = dialog.fieldValue(key) ?? values[key]!;
      }
      if (table != null) {
        for (var i = 0; i < 3; i++) {
          final index = choices.indexOf(values['field$i']!);
          tableColumns[i] = index < 0 ? -1 : columns[index];
        }
      }
    }

    void refresh() {
      final hasFields =
          table != null || dialog.fieldValue('field0') != 'Parágrafos';
      for (var i = 1; i < 3; i++) {
        final enabled =
            hasFields && (i == 1 || dialog.fieldValue('field1') != '(nenhum)');
        for (final key in [
          'field$i',
          'type$i',
          'ascending$i',
          'descending$i'
        ]) {
          dialog.setFieldDisabled(key, !enabled);
        }
      }
    }

    dialog = OfficeDialog(
        controller: c,
        title: table == null ? 'Classificar Texto' : 'Classificar',
        initialField: reopenFocus,
        fields: [
          for (var i = 0; i < 3; i++) ...[
            OfficeDialogField(
                key: 'field$i',
                label: i == 0 ? 'Classificar por' : 'E depois por',
                kind: 'select',
                options: [if (i > 0) '(nenhum)', ...choices],
                value: values['field$i']!),
            OfficeDialogField(
                key: 'type$i',
                label: 'Tipo',
                kind: 'select',
                options: const ['Texto', 'Número', 'Data'],
                value: values['type$i']!),
            OfficeDialogField(
                key: 'ascending$i',
                label: 'Crescente',
                kind: 'radio',
                radioGroup: 'sort$i',
                value: values['ascending$i']!),
            OfficeDialogField(
                key: 'descending$i',
                label: 'Decrescente',
                kind: 'radio',
                radioGroup: 'sort$i',
                value: values['descending$i']!),
          ],
          OfficeDialogField(
              key: 'noHeader',
              label: 'Nenhuma linha de cabeçalho',
              kind: 'radio',
              radioGroup: 'sortHeader',
              value: values['noHeader']!,
              disabled: table != null && range.firstRow > 0),
          OfficeDialogField(
              key: 'header',
              label: 'Com linha de cabeçalho',
              kind: 'radio',
              radioGroup: 'sortHeader',
              value: values['header']!,
              disabled: table != null && range.firstRow > 0),
          const OfficeDialogField(
              key: 'options', label: 'Opções…', kind: 'button'),
        ],
        onFieldChanged: (key) {
          if (table != null && (key == 'header' || key == 'noHeader')) {
            capture();
            reopenFocus = key;
            dialog.close(cancelled: false);
            openMain();
            return;
          }
          if (table != null && key.startsWith('field')) {
            final column = choices.indexOf(dialog.fieldValue(key) ?? '');
            final row =
                dialog.fieldValue('header') == 'true' && range.blocks.length > 1
                    ? 1
                    : 0;
            if (column >= 0)
              dialog.setFieldValue(
                  'type${key.substring(5)}',
                  _typeLabel(officeGuessSortType(
                      range.blocks[row].child(columns[column]).textContent,
                      locale)));
          }
          refresh();
        },
        onAction: (_) {
          capture();
          dialog.close(cancelled: false);
          openOptions();
        },
        validate: (_) =>
            range.error ??
            (range.blocks.length < 2
                ? table == null
                    ? 'Selecione pelo menos dois parágrafos para classificar.'
                    : 'Selecione pelo menos duas linhas para classificar.'
                : null),
        onApply: (v) {
          final keys = <OfficeSortKey>[];
          for (var i = 0; i < 3; i++) {
            if (i > 0 &&
                ((table == null && v['field0'] == 'Parágrafos') ||
                    v['field$i'] == '(nenhum)')) break;
            final field = v['field$i']!;
            keys.add(OfficeSortKey(
                field: table != null
                    ? columns[choices.indexOf(field)] + 1
                    : field == 'Parágrafos'
                        ? 0
                        : int.parse(field.split(' ').last),
                type: switch (v['type$i']) {
                  'Número' => OfficeSortType.number,
                  'Data' => OfficeSortType.date,
                  _ => OfficeSortType.text
                },
                descending: v['descending$i'] == 'true'));
          }
          applyOfficeSort(
              c,
              range,
              OfficeSortOptions(
                  keys: keys,
                  header: v['header'] == 'true',
                  onlyColumns: onlyColumns,
                  separator: separator,
                  caseSensitive: caseSensitive,
                  locale: locale));
        });
    dialog.open();
    reopenFocus = null;
    c.hostElement
        .querySelector('[role="dialog"]')
        ?.classes
        .add('dq-office-sort-dialog');
    refresh();
  };
  openMain();
}

String _typeLabel(OfficeSortType type) => switch (type) {
      OfficeSortType.text => 'Texto',
      OfficeSortType.number => 'Número',
      OfficeSortType.date => 'Data',
    };
