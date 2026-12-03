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

  final columnWidths =
      officeTableColumnWidths(graph, map.tablePos, columns: map.columns);
  final projectedColumnWidth = cell.column < columnWidths.length
      ? columnWidths[cell.column] : (box?.widthTwips ?? 0);
  final columnWidth = _preferredColumnWidth(map, cell.column) ?? projectedColumnWidth;
  var currentColumn = cell.column;
  final initialColumnValues = <int, String>{
    for (var column = 0; column < map.columns; column++)
      column: _cm(_preferredColumnWidth(map, column) ??
          (column < columnWidths.length ? columnWidths[column] : 0)),
  };
  final draftColumnValues = Map<int, String>.from(initialColumnValues);

  // A aba Linha mostra a PRIMEIRA linha da seleção; o OK aplica a todas
  // elas, como o Word faz com várias linhas selecionadas.
  final rowPositions = ops.selectedRowPositions(state);
  final row =
      rowPositions.isEmpty ? null : state.doc.nodeAt(rowPositions.first);
  final rowWord = row?.attrs['word'];
  final rowMap = rowWord is Map ? rowWord : const {};
  final heightTwips = rowMap['heightTwips'];

  // A margem interna EFETIVA da célula é a que o compositor resolveu (tcMar
  // → tblCellMar → padrão), e é ela que o usuário vê. Sem projeção (documento
  // ainda não composto) o campo fica vazio em vez de inventar um número.
  String margin(int? twips) => twips == null ? '' : _cm(twips);

  // A aba Linha só oferece "repetir como cabeçalho" quando a seleção alcança
  // a primeira linha — fora daí a caixinha não teria efeito nenhum, porque o
  // compositor só honra a corrida INICIAL de `w:tblHeader`.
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
      key: 'rowHeight',
      label: 'Altura da linha',
      kind: 'number',
      step: '0.1',
      min: '0',
      group: officeRowTab,
      value: heightTwips is num ? _cm(heightTwips.toInt()) : '0',
      hint: 'cm — 0 deixa a altura automática',
    ),
    OfficeDialogField(
      key: 'rowHeightRule',
      label: 'Regra da altura',
      kind: 'select',
      options: const ['Pelo menos', 'Exatamente'],
      group: officeRowTab,
      value: rowMap['heightRule'] == 'exact' ? 'Exatamente' : 'Pelo menos',
      hint: '"Exatamente" corta o conteúdo que não couber, como no Word',
    ),
    OfficeDialogField(
      key: 'rowCantSplit',
      label: 'Permitir quebra da linha entre páginas',
      kind: 'check',
      group: officeRowTab,
      value: rowMap['cantSplit'] == true ? 'false' : 'true',
    ),
    if (headerAvailable)
      OfficeDialogField(
        key: 'repeatHeader',
        label: 'Repetir como linha de cabeçalho em cada página',
        kind: 'check',
        group: officeRowTab,
        value: ops.tableHeaderRowCount(map) > 0 ? 'true' : 'false',
      ),
    OfficeDialogField(
      key: 'currentColumn',
      label: 'Coluna',
      kind: 'statistic',
      group: officeColumnTab,
      value: '${currentColumn + 1} de ${map.columns}',
    ),
    OfficeDialogField(
      key: 'columnWidth',
      label: 'Largura da coluna',
      kind: 'number',
      step: '0.1',
      min: '0',
      group: officeColumnTab,
      value: columnWidth > 0 ? _cm(columnWidth) : '',
      hint: 'cm — largura preferencial',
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
  late OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: controller,
    title: 'Propriedades da Tabela',
    initialGroup: initialGroup,
    fields: fields,
    onAction: (key) {
      if (key != 'previousColumn' && key != 'nextColumn') return;
      draftColumnValues[currentColumn] = dialog.fieldValue('columnWidth') ?? '';
      currentColumn = (currentColumn + (key == 'nextColumn' ? 1 : -1)) % map.columns;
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
      draftColumnValues[currentColumn] = values['columnWidth'] ?? '';
      for (final entry in draftColumnValues.entries) {
        if (entry.value == initialColumnValues[entry.key]) continue;
        final width = double.tryParse(entry.value.replaceAll(',', '.'));
        if (width == null || !width.isFinite || width <= 0) {
          return 'Informe uma largura maior que zero para a coluna ${entry.key + 1}.';
        }
      }
      if (values['tablePreferredWidthEnabled'] != 'true') return null;
      final width = double.tryParse(
          (values['tablePreferredWidth'] ?? '').replaceAll(',', '.'));
      if (width == null || !width.isFinite || width <= 0) {
        return 'Informe uma largura preferencial maior que zero.';
      }
      return null;
    },
    onFieldChanged: (key) {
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
        rowHeightTwips: changed('rowHeight') || changed('rowHeightRule')
            ? twips('rowHeight')
            : null,
        rowHeightRule:
            values['rowHeightRule'] == 'Exatamente' ? 'exact' : 'atLeast',
        rowCantSplit:
            changed('rowCantSplit') ? values['rowCantSplit'] != 'true' : null,
        // Ausente quando a aba Linha não ofereceu a caixinha: aí a seleção
        // não alcança a primeira linha e não há cabeçalho a decidir.
        repeatHeaderRows:
            changed('repeatHeader') ? values['repeatHeader'] == 'true' : null,
        columnWidthsTwips: {
          for (final entry in draftColumnValues.entries)
            if (double.tryParse(entry.value.replaceAll(',', '.')) !=
                double.tryParse(initialColumnValues[entry.key]!.replaceAll(',', '.')))
              entry.key: (double.parse(entry.value.replaceAll(',', '.')) * 567).round(),
        },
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
int? _preferredColumnWidth(OfficeTableMap map, int column) {
  for (final cell in map.cells) {
    if (cell.column != column || cell.columnSpan != 1) continue;
    final word = cell.node.attrs['word'];
    final width = word is Map ? word['width'] : null;
    if (width is Map && width['type'] == 'dxa') {
      final value = width['value'];
      if (value is num && value > 0) return value.round();
    }
  }
  return null;
}
