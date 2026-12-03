/// O diálogo "Propriedades da Tabela" do Word, nas quatro abas dele:
/// Tabela, Linha, Coluna e Célula.
///
/// Quebra automática de texto ao redor da tabela ainda não é exposta neste
/// diálogo. A direção do texto é controlada pelo grupo Alinhamento da faixa;
/// a geometria local girada é compartilhada pelo compositor, DOM e PDF.
///
/// O que está aqui é honrado ponta a ponta; a lista com o `arquivo:linha` de
/// cada leitura está em `table_ops.applyTableProperties`.
///
/// Os valores iniciais vêm da PROJEÇÃO (o `PageGraph` recém-composto) sempre
/// que existe uma resolução em jogo — margens internas ou coluna sem preferência —
/// e do modelo para preferências declaradas de largura, altura da linha,
/// quebra e cabeçalho. Preferência e largura renderizada podem divergir
/// quando a largura total da tabela redimensiona a grade.
library;

import '../../layout/page_graph.dart';
import '../../office/table_style.dart';
import '../controller.dart';
import '../table_geometry.dart';
import '../table_map.dart';
import '../table_ops.dart' as ops;
import 'dialog.dart';

/// As abas, na ordem do Word.
const String officeTableTab = 'Tabela';
const String officeRowTab = 'Linha';
const String officeColumnTab = 'Coluna';
const String officeCellTab = 'Célula';

/// Abre o diálogo para a tabela da seleção. Sem tabela, não abre.
void openTablePropertiesDialog(
  OfficeWordController controller, {
  String? initialGroup,
}) {
  final state = controller.activeView.state;
  final scope = ops.tableFormatScope(state);
  if (scope == null) return;
  final map = scope.map;
  final cell = scope.cells.first;
  final tableWord = _effectiveTableWord(map);
  final alignment = switch (tableWord?['jc']) {
    'center' => 'Center',
    'right' || 'end' => 'Right',
    _ => 'Left',
  };
  final rawIndent = tableWord?['indentTwips'];
  final indent =
      rawIndent is num ? rawIndent.toInt() : int.tryParse('$rawIndent') ?? 0;
  final graph = controller.activeView.pageGraph;
  final box = officeTableCellBox(graph, cell.pos);
  final availableWidth = officeTableAvailableWidth(graph, map.tablePos);
  final rawWidth = tableWord?['width'];
  final preferredWidth = rawWidth is Map ? rawWidth : const {};
  final widthValue = preferredWidth['value'];
  final widthEnabled = const ['dxa', 'pct'].contains(preferredWidth['type']) &&
      widthValue is num && widthValue > 0;
  var widthUnit = preferredWidth['type'] == 'pct' ? 'Percentual' : 'Centímetros';

  var columnWidths =
      officeTableColumnWidths(graph, map.tablePos, columns: map.columns);
  final tableWidth = columnWidths.fold<int>(0, (sum, width) => sum + width);
  var currentColumn = cell.column;
  final initialColumnPreferences = <int, Map<String, dynamic>>{
    for (var column = 0; column < map.columns; column++)
      column: _preferredColumnPreference(map, column) ?? {
        'type': 'dxa',
        'value': column < columnWidths.length ? columnWidths[column] : 0,
      },
  };
  var columnUnit = initialColumnPreferences[currentColumn]!['type'] == 'pct'
      ? 'Percentual' : 'Centímetros';
  final draftColumnUnits = <int, String>{
    for (final entry in initialColumnPreferences.entries)
      entry.key: entry.value['type'] == 'pct' ? 'Percentual' : 'Centímetros',
  };
  int convertColumn(int value, String from, String to) {
    if (from == to || tableWidth <= 0) return value;
    return to == 'pct' ? (value * 5000 / tableWidth).round()
        : (value * tableWidth / 5000).round();
  }
  String columnText(int value, String unit) => unit == 'Percentual'
      ? (value / 50).toStringAsFixed(1) : _cm(value);
  final draftColumnNumbers = <int, int>{
    for (final entry in initialColumnPreferences.entries)
      entry.key: entry.value['value'] as int,
  };
  final initialColumnValues = <int, String>{
    for (final entry in draftColumnNumbers.entries) entry.key: columnText(entry.value, draftColumnUnits[entry.key]!),
  };
  final draftColumnValues = Map<int, String>.from(initialColumnValues);
  final editedColumns = <int>{};
  final automaticColumns = <int, int?>{};
  final clearedColumnDisplays = <int, int>{};
  var columnWidthEnabled = true;
  var convertedColumns = false;
  void storeColumn(String text) {
    if (!columnWidthEnabled) return;
    if (text != draftColumnValues[currentColumn]) {
      automaticColumns.remove(currentColumn);
      editedColumns.add(currentColumn);
      final number = double.tryParse(text.replaceAll(',', '.'));
      if (number != null && number.isFinite) {
        draftColumnNumbers[currentColumn] =
            (number * (columnUnit == 'Percentual' ? 50 : 567)).round();
      }
    }
    draftColumnValues[currentColumn] = text;
  }

  // A aba Linha mostra a PRIMEIRA linha da seleção; o OK aplica a todas
  // elas, como o Word faz com várias linhas selecionadas.
  final rowPositions = ops.selectedRowPositions(state);
  final row =
      rowPositions.isEmpty ? null : state.doc.nodeAt(rowPositions.first);
  final rowWord = row?.attrs['word'];
  final rowMap = rowWord is Map ? rowWord : const {};
  final heightTwips = rowMap['heightTwips'];
  var currentRow = cell.row;
  final rowHeightEnabled = heightTwips is num && heightTwips > 0;

  // A margem interna EFETIVA da célula é a que o compositor resolveu (tcMar
  // → tblCellMar → padrão), e é ela que o usuário vê. Sem projeção (documento
  // ainda não composto) o campo fica vazio em vez de inventar um número.
  String margin(int? twips) => twips == null ? '' : _cm(twips);

  // Repetição fica visível, mas desabilitada fora da primeira linha, como
  // no Word. O compositor honra a corrida INICIAL de `w:tblHeader`.
  final headerAvailable = scope.cells.any((cell) => cell.row == 0);

  final fields = <OfficeDialogField>[
    OfficeDialogField(
      key: 'tablePreferredWidthEnabled',
      label: 'Largura preferencial',
      kind: 'check',
      group: officeTableTab,
      value: widthEnabled ? 'true' : 'false',
    ),
    OfficeDialogField(
      key: 'tablePreferredWidth',
      label: 'Valor da largura preferencial',
      kind: 'number',
      group: officeTableTab,
      step: '0.1',
      min: '0',
      disabled: !widthEnabled,
      value: !widthEnabled ? '0' : widthUnit == 'Percentual'
          ? _decimal(widthValue / 50)
          : _cm(widthValue.round()),
    ),
    OfficeDialogField(
      key: 'tableWidthUnit',
      label: 'Medida em',
      kind: 'select',
      group: officeTableTab,
      options: const ['Centímetros', 'Percentual'],
      value: widthUnit,
      disabled: !widthEnabled,
    ),
    for (final (value, label) in const [
      ('Left', 'Esquerdo'),
      ('Center', 'Centralizar'),
      ('Right', 'Direita'),
    ])
      OfficeDialogField(
        key: 'tableAlign$value',
        label: label,
        kind: 'radio',
        radioGroup: 'tableAlignment',
        group: officeTableTab,
        value: alignment == value ? 'true' : 'false',
      ),
    OfficeDialogField(
      key: 'tableIndent',
      label: 'Recuar a partir da esquerda',
      kind: 'number',
      group: officeTableTab,
      step: '0.1',
      value: _cm(indent),
      hint: 'cm',
      disabled: alignment != 'Left',
    ),
    for (final (key, label) in const [
      ('tableMarginTop', 'Margem interna padrão: superior'),
      ('tableMarginBottom', 'Margem interna padrão: inferior'),
      ('tableMarginLeft', 'Margem interna padrão: esquerda'),
      ('tableMarginRight', 'Margem interna padrão: direita'),
    ])
      OfficeDialogField(
        key: key,
        label: label,
        kind: 'number',
        step: '0.05',
        min: '0',
        group: officeTableTab,
        value: margin(_tableMargin(map, key)),
        hint: 'cm — vale nas células que não declaram a sua',
      ),
    OfficeDialogField(
      key: 'currentRow', label: 'Linha', kind: 'statistic', group: officeRowTab,
      value: '${currentRow + 1} de ${map.rows}',
    ),
    OfficeDialogField(
      key: 'rowHeightEnabled', label: 'Especifique a altura', kind: 'check',
      group: officeRowTab, value: '$rowHeightEnabled',
    ),
    OfficeDialogField(
      key: 'rowHeight',
      label: 'Altura da linha',
      kind: 'text',
      step: '0.1',
      min: '0',
      group: officeRowTab,
      value: heightTwips is num ? _cm(heightTwips.toInt()) : '0',
      hint: 'cm',
      disabled: !rowHeightEnabled,
    ),
    OfficeDialogField(
      key: 'rowHeightRule',
      label: 'Regra da altura',
      kind: 'select',
      options: const ['Pelo menos', 'Exatamente'],
      group: officeRowTab,
      value: rowMap['heightRule'] == 'exact' ? 'Exatamente' : 'Pelo menos',
      disabled: !rowHeightEnabled,
      hint: '"Exatamente" corta o conteúdo que não couber, como no Word',
    ),
    OfficeDialogField(
      key: 'rowCantSplit',
      label: 'Permitir quebra da linha entre páginas',
      kind: 'check',
      group: officeRowTab,
      value: rowMap['cantSplit'] == true ? 'false' : 'true',
    ),
    OfficeDialogField(
        key: 'repeatHeader',
        label: 'Repetir como linha de cabeçalho em cada página',
        kind: 'check',
        group: officeRowTab,
        value: rowMap['tblHeader'] == true ? 'true' : 'false',
        disabled: !headerAvailable,
      ),
    const OfficeDialogField(
      key: 'previousRow', label: 'Linha Anterior', kind: 'button', group: officeRowTab,
    ),
    const OfficeDialogField(
      key: 'nextRow', label: 'Próxima Linha', kind: 'button', group: officeRowTab,
    ),
    OfficeDialogField(
      key: 'currentColumn',
      label: 'Coluna',
      kind: 'statistic',
      group: officeColumnTab,
      value: '${currentColumn + 1} de ${map.columns}',
    ),
    const OfficeDialogField(
      key: 'columnWidthEnabled',
      label: 'Largura preferencial',
      kind: 'check',
      group: officeColumnTab,
      value: 'true',
    ),
    OfficeDialogField(
      key: 'columnWidth',
      label: 'Largura da coluna',
      kind: 'number',
      step: '0.1',
      min: '0',
      group: officeColumnTab,
      value: draftColumnValues[currentColumn]!,
    ),
    OfficeDialogField(
      key: 'columnWidthUnit',
      label: 'Medida em',
      kind: 'select',
      group: officeColumnTab,
      options: const ['Centímetros', 'Percentual'],
      value: columnUnit,
    ),
    const OfficeDialogField(
      key: 'previousColumn', label: 'Coluna Anterior', kind: 'button', group: officeColumnTab,
    ),
    const OfficeDialogField(
      key: 'nextColumn', label: 'Próxima Coluna', kind: 'button', group: officeColumnTab,
    ),
    OfficeDialogField(
      key: 'cellWidth',
      label: 'Largura preferida da célula',
      kind: 'number',
      step: '0.1',
      min: '0',
      group: officeCellTab,
      value: box == null ? '' : _cm(box.widthTwips),
      hint: 'cm',
    ),
    OfficeDialogField(
      key: 'cellVerticalAlign',
      label: 'Alinhamento vertical',
      kind: 'select',
      options: const ['Superior', 'Centro', 'Inferior'],
      group: officeCellTab,
      value: switch (box?.verticalAlign) {
        TableCellVerticalAlign.center => 'Centro',
        TableCellVerticalAlign.bottom => 'Inferior',
        _ => 'Superior',
      },
    ),
    for (final (key, label, twips) in [
      ('cellMarginTop', 'Margem interna: superior', box?.marginTopTwips),
      ('cellMarginBottom', 'Margem interna: inferior', box?.marginBottomTwips),
      ('cellMarginLeft', 'Margem interna: esquerda', box?.marginLeftTwips),
      ('cellMarginRight', 'Margem interna: direita', box?.marginRightTwips),
    ])
      OfficeDialogField(
        key: key,
        label: label,
        kind: 'number',
        step: '0.05',
        min: '0',
        group: officeCellTab,
        value: margin(twips),
        hint: 'cm',
      ),
  ];
  final initial = {for (final field in fields) field.key: field.value};
  bool rowChanged(String key, Map<String, String> values) {
    final before = (initial[key] ?? '').replaceAll(',', '.');
    final after = (values[key] ?? '').replaceAll(',', '.');
    final number = double.tryParse(before);
    return number == null ? before != after : number != double.tryParse(after);
  }
  String? rowError(Map<String, String> values) {
    if (values['rowHeightEnabled'] != 'true') return null;
    final value = double.tryParse((values['rowHeight'] ?? '').replaceAll(',', '.'));
    return value == null || !value.isFinite || value < 0
        ? 'Informe uma altura válida, maior ou igual a zero.' : null;
  }
  int? rowHeightChange(Map<String, String> values) {
    if (!['rowHeightEnabled', 'rowHeight', 'rowHeightRule']
        .any((key) => rowChanged(key, values))) return null;
    return values['rowHeightEnabled'] != 'true' ? 0 :
        (double.parse(values['rowHeight']!.replaceAll(',', '.')) * 567).round();
  }
  String? validateColumns() {
    for (final entry in draftColumnValues.entries) {
      if (automaticColumns.containsKey(entry.key)) continue;
      if (!convertedColumns && entry.value == initialColumnValues[entry.key]) continue;
      final width = double.tryParse(entry.value.replaceAll(',', '.'));
      if (width == null || !width.isFinite || width <= 0) {
        return 'Informe uma largura maior que zero para a coluna ${entry.key + 1}.';
      }
    }
    if (convertedColumns || editedColumns.isNotEmpty) {
      final changes = {for (final entry in draftColumnNumbers.entries)
        if (!automaticColumns.containsKey(entry.key) && draftColumnUnits[entry.key] == 'Percentual' &&
            (convertedColumns || editedColumns.contains(entry.key))) entry.key: entry.value};
      if (ops.tableColumnWidthsWithPercentages(columnWidths, changes) == null) {
        return 'As larguras percentuais não deixam espaço para todas as colunas.';
      }
    }
    if (automaticColumns.isNotEmpty) {
      final preferences = {...initialColumnPreferences};
      for (final entry in draftColumnNumbers.entries) {
        if (convertedColumns || editedColumns.contains(entry.key)) {
          preferences[entry.key] = {'type': draftColumnUnits[entry.key] == 'Percentual' ? 'pct' : 'dxa',
            'value': entry.value};
        }
      }
      if (ops.tableColumnWidthsWithoutPreferences(columnWidths, preferences,
          automaticColumns.keys.toSet()) == null) {
        return 'As larguras preferenciais não deixam espaço para a coluna automática.';
      }
    }
    return null;
  }
  Map<int, int> pendingColumns(String unit) => {
    for (final entry in draftColumnNumbers.entries)
      if (!automaticColumns.containsKey(entry.key) &&
          draftColumnUnits[entry.key] == unit &&
          (convertedColumns || editedColumns.contains(entry.key)))
        entry.key: entry.value,
  };
  late OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: controller,
    title: 'Propriedades da Tabela',
    initialGroup: initialGroup,
    fields: fields,
    onAction: (key) {
      if (key == 'previousRow' || key == 'nextRow') {
        const rowKeys = ['rowHeightEnabled', 'rowHeight', 'rowHeightRule',
          'rowCantSplit', 'repeatHeader'];
        final values = {for (final name in rowKeys) name: dialog.fieldValue(name) ?? ''};
        final error = rowError(values);
        dialog.showValidationError(error);
        if (error != null) { dialog.focusField('rowHeight'); return; }
        // Word applies the current row before navigating. Cancel only discards
        // the current unapplied edits; each visited edit has its own undo step.
        ops.applyTableProperties(controller.activeView.state, controller.dispatch,
            rowHeightTwips: rowHeightChange(values),
            rowHeightRule: values['rowHeightRule'] == 'Exatamente' ? 'exact' : 'atLeast',
            rowCantSplit: rowChanged('rowCantSplit', values) ? values['rowCantSplit'] != 'true' : null,
            repeatHeaderRows: rowChanged('repeatHeader', values) ? values['repeatHeader'] == 'true' : null);
        currentRow = (currentRow + (key == 'nextRow' ? 1 : -1)) % map.rows;
        final currentMap = OfficeTableMap.of(controller.activeView.state.doc, map.tablePos);
        final first = currentMap.cellCovering(currentRow, 0);
        final last = currentMap.cellCovering(currentRow, currentMap.columns - 1);
        if (first != null && last != null) {
          ops.selectCellRange(controller.activeView.state, controller.dispatch,
              first.pos + 1, last.pos + 1);
        }
        final row = controller.activeView.state.doc.nodeAt(ops.tableRowPositions(currentMap)[currentRow]);
        final rawWord = row?.attrs['word'];
        final word = rawWord is Map ? rawWord : const {};
        final height = word['heightTwips'];
        final enabled = height is num && height > 0;
        final next = <String, String>{
          'rowHeightEnabled': '$enabled',
          'rowHeight': height is num ? _cm(height.toInt()) : '0',
          'rowHeightRule': word['heightRule'] == 'exact' ? 'Exatamente' : 'Pelo menos',
          'rowCantSplit': word['cantSplit'] == true ? 'false' : 'true',
          'repeatHeader': word['tblHeader'] == true ? 'true' : 'false',
        };
        for (final entry in next.entries) {
          initial[entry.key] = entry.value;
          dialog.setFieldValue(entry.key, entry.value);
        }
        dialog.setFieldValue('currentRow', '${currentRow + 1} de ${map.rows}');
        dialog.setFieldDisabled('rowHeight', !enabled);
        dialog.setFieldDisabled('rowHeightRule', !enabled);
        dialog.setFieldDisabled('repeatHeader', currentRow != 0);
        dialog.focusField(enabled ? 'rowHeight' : 'rowHeightEnabled');
        return;
      }
      if (key != 'previousColumn' && key != 'nextColumn') return;
      storeColumn(dialog.fieldValue('columnWidth') ?? '');
      final error = validateColumns();
      dialog.showValidationError(error);
      if (error != null) { dialog.focusField('columnWidth'); return; }
      // Previous/Next applies before changing the selection, as in Word.
      // Cancel discards only the pending edit, not previously visited columns.
      for (final entry in automaticColumns.entries) {
        if (entry.value == null) {
          clearedColumnDisplays.putIfAbsent(entry.key, () => columnWidths[entry.key]);
        }
      }
      ops.applyTableProperties(controller.activeView.state, controller.dispatch,
          columnWidthsTwips: pendingColumns('Centímetros'),
          columnWidthPercentages: pendingColumns('Percentual'),
          automaticColumnWidths: automaticColumns,
          projectedColumnWidths: columnWidths,
          availableTwips: availableWidth);
      editedColumns.clear();
      convertedColumns = false;
      automaticColumns.clear();
      initialColumnValues.addAll(draftColumnValues);
      final currentMap = OfficeTableMap.of(controller.activeView.state.doc, map.tablePos);
      for (var column = 0; column < map.columns; column++) {
        final preference = _preferredColumnPreference(currentMap, column);
        if (preference != null) initialColumnPreferences[column] = preference;
      }
      columnWidths = officeTableColumnWidths(controller.activeView.pageGraph,
          map.tablePos, columns: map.columns);
      currentColumn = (currentColumn + (key == 'nextColumn' ? 1 : -1)) % map.columns;
      final clearedWidth = clearedColumnDisplays.remove(currentColumn);
      if (clearedWidth != null) {
        // Word revisits a cleared preference using the original displayed dxa
        // width; confirming it is a separate change from the earlier clear.
        automaticColumns[currentColumn] = clearedWidth;
        draftColumnNumbers[currentColumn] = clearedWidth;
        draftColumnUnits[currentColumn] = 'Centímetros';
        draftColumnValues[currentColumn] = _cm(clearedWidth);
      }
      columnUnit = draftColumnUnits[currentColumn]!;
      columnWidthEnabled = true;
      dialog.setFieldValue('columnWidthEnabled', 'true');
      dialog.setFieldDisabled('columnWidth', false);
      dialog.setFieldDisabled('columnWidthUnit', false);
      dialog.setFieldValue('columnWidthUnit', columnUnit);
      dialog.setFieldValue('currentColumn', '${currentColumn + 1} de ${map.columns}');
      dialog.setFieldValue('columnWidth', draftColumnValues[currentColumn]!);
      // Word navigation changes the actual column selection, even if the
      // properties are later cancelled. Selection-only transactions do not
      // dirty the document or add an undo step.
      final first = map.cellCovering(0, currentColumn);
      final last = map.cellCovering(map.rows - 1, currentColumn);
      if (first != null && last != null) {
        ops.selectCellRange(controller.activeView.state, controller.dispatch,
            first.pos + 1, last.pos + 1);
      }
      dialog.focusField('columnWidth');
    },
    validate: (values) {
      final error = rowError(values);
      if (error != null) return error;
      storeColumn(values['columnWidth'] ?? '');
      final columnError = validateColumns();
      if (columnError != null) return columnError;
      if (values['tablePreferredWidthEnabled'] != 'true') return null;
      final width = double.tryParse(
          (values['tablePreferredWidth'] ?? '').replaceAll(',', '.'));
      if (width == null || !width.isFinite || width <= 0) {
        return 'Informe uma largura preferencial maior que zero.';
      }
      return null;
    },
    onFieldChanged: (key) {
      if (key == 'rowHeightEnabled') {
        final disabled = dialog.fieldValue(key) != 'true';
        dialog.setFieldDisabled('rowHeight', disabled);
        dialog.setFieldDisabled('rowHeightRule', disabled);
      }
      if (key == 'columnWidthEnabled') {
        columnWidthEnabled = dialog.fieldValue(key) == 'true';
        if (columnWidthEnabled) {
          automaticColumns.remove(currentColumn);
        } else {
          automaticColumns[currentColumn] = null;
        }
        dialog.setFieldDisabled('columnWidth', !columnWidthEnabled);
        dialog.setFieldDisabled('columnWidthUnit', !columnWidthEnabled);
      }
      if (key == 'columnWidthUnit') {
        storeColumn(dialog.fieldValue('columnWidth') ?? '');
        final next = dialog.fieldValue(key) ?? columnUnit;
        if (next != columnUnit && tableWidth > 0) {
          final to = next == 'Percentual' ? 'pct' : 'dxa';
          for (var column = 0; column < map.columns; column++) {
            if (automaticColumns.containsKey(column)) continue;
            final from = draftColumnUnits[column] == 'Percentual' ? 'pct' : 'dxa';
            draftColumnUnits[column] = next;
            // Word converts the active preference; untouched other columns
            // use their actual share of the rendered table.
            draftColumnNumbers[column] = column == currentColumn || editedColumns.contains(column)
                ? convertColumn(draftColumnNumbers[column]!, from, to)
                : convertColumn(columnWidths[column], 'dxa', to);
          }
          columnUnit = next;
          convertedColumns = true;
          for (var column = 0; column < map.columns; column++) {
            draftColumnValues[column] = columnText(draftColumnNumbers[column]!, draftColumnUnits[column]!);
          }
          dialog.setFieldValue('columnWidth', draftColumnValues[currentColumn]!);
        }
      }
      if (key == 'tablePreferredWidthEnabled') {
        final disabled = dialog.fieldValue(key) != 'true';
        dialog.setFieldDisabled('tablePreferredWidth', disabled);
        dialog.setFieldDisabled('tableWidthUnit', disabled);
      }
      if (key == 'tableWidthUnit') {
        final next = dialog.fieldValue(key) ?? widthUnit;
        final value = double.tryParse(
            (dialog.fieldValue('tablePreferredWidth') ?? '').replaceAll(',', '.'));
        if (next != widthUnit && value != null && availableWidth != null &&
            availableWidth > 0) {
          dialog.setFieldValue('tablePreferredWidth', _decimal(
              next == 'Percentual' ? value * 567 * 100 / availableWidth
                  : value * availableWidth / 100 / 567));
        }
        widthUnit = next;
      }
      if (key.startsWith('tableAlign')) {
        dialog.setFieldDisabled(
            'tableIndent', dialog.fieldValue('tableAlignLeft') != 'true');
      }
    },
    onApply: (values) {
      bool changed(String key) {
        if (!values.containsKey(key)) return false;
        final before = (initial[key] ?? '').trim().replaceAll(',', '.');
        final after = (values[key] ?? '').trim().replaceAll(',', '.');
        final number = double.tryParse(before);
        return number != null
            ? number != double.tryParse(after)
            : before != after;
      }

      int? twips(String key, {bool allowNegative = false}) {
        final raw = (values[key] ?? '').trim().replaceAll(',', '.');
        if (raw.isEmpty) return null;
        final parsed = double.tryParse(raw);
        if (parsed == null ||
            !parsed.isFinite ||
            (!allowNegative && parsed < 0)) return null;
        return (parsed * 567).round();
      }

      Map<String, int> margins(String prefix) {
        final sides = <String, int>{};
        for (final side in const ['Top', 'Bottom', 'Left', 'Right']) {
          final value = twips('$prefix$side');
          if (changed('$prefix$side') && value != null) {
            sides[side.toLowerCase()] = value;
          }
        }
        return sides;
      }

      ops.applyTableProperties(
        controller.activeView.state,
        controller.dispatch,
        tableCellMargins: margins('tableMargin'),
        tablePreferredWidth: ['tablePreferredWidthEnabled',
                'tablePreferredWidth', 'tableWidthUnit'].any(changed)
            ? values['tablePreferredWidthEnabled'] != 'true'
                ? {'type': 'auto', 'value': 0}
                : {
                    'type': values['tableWidthUnit'] == 'Percentual' ? 'pct' : 'dxa',
                    'value': (double.parse(values['tablePreferredWidth']!
                        .replaceAll(',', '.')) *
                        (values['tableWidthUnit'] == 'Percentual' ? 50 : 567)).round(),
                  }
            : null,
        tableAlignment: ['Left', 'Center', 'Right']
                .any((side) => changed('tableAlign$side'))
            ? (values['tableAlignCenter'] == 'true'
                ? 'center'
                : values['tableAlignRight'] == 'true'
                    ? 'right'
                    : 'left')
            : null,
        tableIndentTwips:
            values['tableAlignLeft'] == 'true' && changed('tableIndent')
                ? twips('tableIndent', allowNegative: true)
                : null,
        rowHeightTwips: rowHeightChange(values),
        rowHeightRule:
            values['rowHeightRule'] == 'Exatamente' ? 'exact' : 'atLeast',
        rowCantSplit:
            changed('rowCantSplit') ? values['rowCantSplit'] != 'true' : null,
        // Disabled away from the initial row; unchanged controls are a no-op.
        repeatHeaderRows:
            changed('repeatHeader') ? values['repeatHeader'] == 'true' : null,
        columnWidthsTwips: pendingColumns('Centímetros'),
        columnWidthPercentages: pendingColumns('Percentual'),
        automaticColumnWidths: automaticColumns,
        cellWidthTwips: changed('cellWidth') ? twips('cellWidth') : null,
        cellVerticalAlign: !changed('cellVerticalAlign')
            ? null
            : switch (values['cellVerticalAlign']) {
                'Centro' => 'center',
                'Inferior' => 'bottom',
                _ => 'top',
              },
        cellMargins: margins('cellMargin'),
        projectedColumnWidths: columnWidths,
        availableTwips: officeTableAvailableWidth(
            controller.activeView.pageGraph, map.tablePos),
      );
    },
  );
  dialog.open();
}

Map? _effectiveTableWord(OfficeTableMap map) {
  final rawWord = map.table.attrs['word'];
  final word = rawWord is Map ? rawWord : null;
  final style = word?['stylePresentation'];
  return style is Map
      ? mergeTableStyleProperties(
          OfficeTableStyle(Map<String, dynamic>.from(style),
                  word?['tableLookXml'] as String?)
              .table,
          word)
      : word;
}

/// Resolve the table default, independently of any selected cell override.
int _tableMargin(OfficeTableMap map, String key) {
  final effective = _effectiveTableWord(map);
  final side = switch (key) {
    'tableMarginTop' => 'top',
    'tableMarginBottom' => 'bottom',
    'tableMarginLeft' => 'left',
    _ => 'right',
  };
  final fallback =
      effective == null ? 60 : (side == 'left' || side == 'right' ? 108 : 0);
  final margins = effective?['cellMargins'];
  final value = margins is Map ? margins[side] : null;
  if (value is! Map || '${value['type'] ?? 'dxa'}'.toLowerCase() != 'dxa')
    return fallback;
  final raw = value['value'];
  final parsed = raw is num ? raw.toInt() : int.tryParse('$raw');
  return parsed != null && parsed >= 0 ? parsed : fallback;
}

/// twips → cm com duas casas, o formato dos campos do Word em pt-BR.
String _cm(int twips) {
  final value = twips / 567.0;
  return value == value.roundToDouble()
      ? '${value.round()}'
      : value.toStringAsFixed(2);
}

String _decimal(double value) => value == value.roundToDouble()
    ? '${value.round()}' : value.toStringAsFixed(2);

/// Word keeps the declared column preference even when the table's total width
/// scales the displayed grid. Use the projection only when no preference exists.
Map<String, dynamic>? _preferredColumnPreference(OfficeTableMap map, int column) {
  for (final cell in map.cells) {
    if (cell.column != column || cell.columnSpan != 1) continue;
    final word = cell.node.attrs['word'];
    final width = word is Map ? word['width'] : null;
    if (width is Map && const ['dxa', 'pct'].contains(width['type'])) {
      final value = width['value'];
      if (value is num && value > 0) return {'type': width['type'], 'value': value.round()};
    }
  }
  return null;
}
