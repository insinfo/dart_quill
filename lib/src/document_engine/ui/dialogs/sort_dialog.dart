library;

import '../controller.dart';
import '../sort_text.dart';
import 'dialog.dart';

void openSortDialog(OfficeWordController c) {
  c.syncSelection();
  final range = officeSortRange(c.activeView.state);
  var separator = '\t', locale = 'pt-BR';
  var caseSensitive = false;
  final values = <String, String>{
    'field0': 'Parágrafos',
    'field1': '(nenhum)',
    'field2': '(nenhum)',
    'header': 'false',
    'noHeader': 'true',
    for (var i = 0; i < 3; i++) ...{
      'type$i': i == 0 && range.blocks.isNotEmpty
          ? _typeLabel(
              officeGuessSortType(range.blocks.first.textContent, locale))
          : 'Texto',
      'ascending$i': 'true',
      'descending$i': 'false',
    },
  };
  late void Function() openMain;
  void openOptions() {
    var committed = false;
    final options = OfficeDialog(
        controller: c,
        title: 'Opções de Classificação',
        fields: [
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
          separator = switch (v['delimiter']) {
            'Tabulações' => '\t',
            'Vírgulas' => ',',
            _ => v['other']!
          };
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
    final choices = ['Parágrafos', if (maxFields > 1) ...fields];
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
    }

    void refresh() {
      final hasFields = dialog.fieldValue('field0') != 'Parágrafos';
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
        title: 'Classificar Texto',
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
              value: values['noHeader']!),
          OfficeDialogField(
              key: 'header',
              label: 'Com linha de cabeçalho',
              kind: 'radio',
              radioGroup: 'sortHeader',
              value: values['header']!),
          const OfficeDialogField(
              key: 'options', label: 'Opções…', kind: 'button'),
        ],
        onFieldChanged: (_) => refresh(),
        onAction: (_) {
          capture();
          dialog.close(cancelled: false);
          openOptions();
        },
        validate: (_) =>
            range.error ??
            (range.blocks.length < 2
                ? 'Selecione pelo menos dois parágrafos para classificar.'
                : null),
        onApply: (v) {
          final keys = <OfficeSortKey>[];
          for (var i = 0; i < 3; i++) {
            if (i > 0 &&
                (v['field0'] == 'Parágrafos' || v['field$i'] == '(nenhum)'))
              break;
            final field = v['field$i']!;
            keys.add(OfficeSortKey(
                field: field == 'Parágrafos'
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
                  separator: separator,
                  caseSensitive: caseSensitive,
                  locale: locale));
        });
    dialog.open();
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
