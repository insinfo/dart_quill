import 'dart:convert';

import '../layout/page_graph.dart';
import '../model/index.dart';
import '../state/index.dart';
import '../transform/index.dart';

/// Configuração documental; texto das regiões tem seu próprio histórico.
class OfficePageSettings {
  OfficePageSettings(
      {required this.setup,
      required List<PageSetupTwips> sections,
      required this.titlePage,
      required this.evenAndOddHeaders,
      required this.pageSetupDirty,
      required this.headerFooterFlagsDirty})
      : sections = List.unmodifiable(sections);
  final PageSetupTwips setup;
  final List<PageSetupTwips> sections;
  final bool titlePage,
      evenAndOddHeaders,
      pageSetupDirty,
      headerFooterFlagsDirty;

  OfficePageSettings copyWith(
          {PageSetupTwips? setup,
          List<PageSetupTwips>? sections,
          bool? titlePage,
          bool? evenAndOddHeaders,
          bool? pageSetupDirty,
          bool? headerFooterFlagsDirty}) =>
      OfficePageSettings(
          setup: setup ?? this.setup,
          sections: sections ?? this.sections,
          titlePage: titlePage ?? this.titlePage,
          evenAndOddHeaders: evenAndOddHeaders ?? this.evenAndOddHeaders,
          pageSetupDirty: pageSetupDirty ?? this.pageSetupDirty,
          headerFooterFlagsDirty:
              headerFooterFlagsDirty ?? this.headerFooterFlagsDirty);

  bool sameAs(OfficePageSettings other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());
  Map<String, dynamic> toJson() => {
        'setup': _setupJson(setup),
        'sections': sections.map(_setupJson).toList(),
        'titlePage': titlePage,
        'evenAndOddHeaders': evenAndOddHeaders,
        'pageSetupDirty': pageSetupDirty,
        'headerFooterFlagsDirty': headerFooterFlagsDirty,
      };
  static OfficePageSettings fromJson(dynamic value) => OfficePageSettings(
      setup: _setupFromJson(value['setup']),
      sections: [for (final item in value['sections']) _setupFromJson(item)],
      titlePage: value['titlePage'],
      evenAndOddHeaders: value['evenAndOddHeaders'],
      pageSetupDirty: value['pageSetupDirty'],
      headerFooterFlagsDirty: value['headerFooterFlagsDirty']);
}

Map<String, dynamic>? _borderJson(TableBorder? side) => side == null
    ? null
    : {'style': side.style, 'width': side.widthTwips, 'color': side.color};
TableBorder? _borderFromJson(dynamic value) => value == null
    ? null
    : TableBorder(
        style: value['style'],
        widthTwips: value['width'],
        color: value['color']);
Map<String, dynamic> _setupJson(PageSetupTwips value) => {
      'width': value.widthTwips,
      'height': value.heightTwips,
      'top': value.marginTopTwips,
      'right': value.marginRightTwips,
      'bottom': value.marginBottomTwips,
      'left': value.marginLeftTwips,
      'header': value.headerDistanceTwips,
      'footer': value.footerDistanceTwips,
      'gridPitch': value.documentGridLinePitchTwips,
      'gridType': value.documentGridType,
      'columns': value.columnCount,
      'columnSpacing': value.columnSpacingTwips,
      'color': value.pageColor,
      'borderSpace': value.pageBorderSpacePt,
      'borders': value.pageBorders == null
          ? null
          : {
              'top': _borderJson(value.pageBorders!.top),
              'right': _borderJson(value.pageBorders!.right),
              'bottom': _borderJson(value.pageBorders!.bottom),
              'left': _borderJson(value.pageBorders!.left)
            },
      'watermark': value.watermark?.toJson(),
    };
PageSetupTwips _setupFromJson(dynamic value) {
  final borders = value['borders'];
  return PageSetupTwips(
      widthTwips: value['width'],
      heightTwips: value['height'],
      marginTopTwips: value['top'],
      marginRightTwips: value['right'],
      marginBottomTwips: value['bottom'],
      marginLeftTwips: value['left'],
      headerDistanceTwips: value['header'],
      footerDistanceTwips: value['footer'],
      documentGridLinePitchTwips: value['gridPitch'],
      documentGridType: value['gridType'],
      columnCount: value['columns'],
      columnSpacingTwips: value['columnSpacing'],
      pageColor: value['color'],
      pageBorderSpacePt: value['borderSpace'],
      pageBorders: borders == null
          ? null
          : BlockBorders(
              top: _borderFromJson(borders['top']),
              right: _borderFromJson(borders['right']),
              bottom: _borderFromJson(borders['bottom']),
              left: _borderFromJson(borders['left'])),
      watermark: OfficePageWatermark.fromJson(value['watermark']));
}

final officePageSettingsKey =
    PluginKey<OfficePageSettings>('officePageSettings');

class OfficePageSettingsStep extends Step {
  OfficePageSettingsStep(this.before, this.after);
  final OfficePageSettings before, after;
  @override
  StepResult apply(PMNode doc) => StepResult.ok(doc);
  @override
  Step invert(PMNode doc) => OfficePageSettingsStep(after, before);
  @override
  Step map(Mappable mapping) => this;
  @override
  dynamic toJSON() => {
        'stepType': 'officePageSettings',
        'before': before.toJson(),
        'after': after.toJson()
      };
  static Step fromJSON(Schema schema, dynamic json) => OfficePageSettingsStep(
      OfficePageSettings.fromJson(json['before']),
      OfficePageSettings.fromJson(json['after']));
}

const _copiedSectionSetup = 'officeCopiedSectionSetup';

bool _endsSection(PMNode node) {
  final style = node.attrs['style'];
  return style is Map && style['sectionBreak'] == true;
}

typedef _SectionBlock = ({int pos, int end, PMNode node, PageSetupTwips setup});

List<_SectionBlock> _sectionBlocks(PMNode doc, OfficePageSettings settings) {
  var pos = 0;
  var section = 0;
  return [
    for (var i = 0; i < doc.childCount; i++)
      (() {
        final node = doc.child(i);
        final setup = settings.sections.isEmpty
            ? settings.setup
            : settings.sections[section.clamp(0, settings.sections.length - 1)];
        final block =
            (pos: pos, end: pos + node.nodeSize - 1, node: node, setup: setup);
        pos += node.nodeSize;
        if (_endsSection(node)) section++;
        return block;
      })(),
  ];
}

/// Só a cópia que inclui o token final do parágrafo leva a quebra e sua
/// geometria. Selecionar algumas palavras não pode criar uma seção ao colar.
Slice officeCopySectionGeometry(EditorState state, Slice slice) {
  final settings = officePageSettingsKey.getState(state);
  if (settings == null) return slice;
  final boundaries = {
    for (final block in _sectionBlocks(state.doc, settings))
      if (_endsSection(block.node)) block.end: block.setup
  };
  var offset = state.selection.from - slice.openStart;
  final nodes = <PMNode>[];
  for (var i = 0; i < slice.content.childCount; i++) {
    final node = slice.content.child(i);
    final end = offset + node.nodeSize - 1;
    offset += node.nodeSize;
    if (!_endsSection(node)) {
      nodes.add(node);
      continue;
    }
    final style = Map<String, dynamic>.from(node.attrs['style'] as Map);
    final setup = end < state.selection.to ? boundaries[end] : null;
    if (setup == null) {
      style.remove('sectionBreak');
      style.remove(_copiedSectionSetup);
    } else {
      style[_copiedSectionSetup] = _setupJson(setup);
    }
    nodes.add(node.type
        .create({...node.attrs, 'style': style}, node.content, node.marks));
  }
  return Slice(Fragment.from(nodes), slice.openStart, slice.openEnd);
}

Transaction? _reconcileSectionBoundaries(List<Transaction> transactions,
    EditorState oldState, EditorState newState) {
  if (!transactions.any((tr) => tr.docChanged) ||
      transactions
          .any((tr) => tr.steps.any((s) => s is OfficePageSettingsStep))) {
    return null;
  }
  final previous = officePageSettingsKey.getState(oldState)!;
  final current = officePageSettingsKey.getState(newState)!;
  final before = _sectionBlocks(oldState.doc, previous);
  final after = _sectionBlocks(newState.doc, current);
  if (!before.any((b) => _endsSection(b.node)) &&
      !after.any((b) => _endsSection(b.node)) &&
      !transactions.any((tr) => tr.getMeta('officePasteSlice') is Slice))
    return null;
  final mapping = Mapping();
  final splitEnds = <(int, int)>[];
  final pastedEnds = <(int, int, dynamic)>[];
  for (final transaction in transactions) {
    for (final step in transaction.steps) {
      // Enter divide o parágrafo, mas não insere outra quebra de seção.
      // O marcador acompanha o fechamento original, no segundo fragmento.
      if (step is ReplaceStep &&
          step.from == step.to &&
          step.slice.openStart == 1 &&
          step.slice.openEnd == 1 &&
          step.slice.content.childCount == 2 &&
          step.slice.content.child(0).content.size == 0 &&
          step.slice.content.child(1).content.size == 0) {
        splitEnds.add((step.from, mapping.maps.length + 1));
      }
      mapping.appendMap(step.getMap());
    }
    final pasted = transaction.getMeta('officePasteSlice');
    final from = transaction.getMeta('officePasteFrom');
    if (pasted is Slice && from is int) {
      var offset = transaction.mapping.map(from, -1) - pasted.openStart;
      for (var i = 0; i < pasted.content.childCount; i++) {
        final node = pasted.content.child(i);
        final style = node.attrs['style'];
        if (_endsSection(node) &&
            style is Map &&
            style[_copiedSectionSetup] is Map) {
          pastedEnds.add((
            offset + node.nodeSize - 1,
            mapping.maps.length,
            style[_copiedSectionSetup]
          ));
        }
        offset += node.nodeSize;
      }
    }
  }
  final copiedBoundaries = {
    for (final entry in pastedEnds)
      mapping.slice(entry.$2).map(entry.$1): entry.$3
  };
  final splitClosings = {
    for (final item in splitEnds) mapping.slice(item.$2).map(item.$1, -1)
  };
  final surviving = <int, _SectionBlock>{};
  for (final block in before) {
    if (!block.node.isTextblock) continue;
    final mapped = mapping.mapResult(block.end);
    if (!mapped.deleted) surviving[mapped.pos] = block;
  }
  final inverse = mapping.invert();
  final tr = newState.tr;
  final sections = <PageSetupTwips>[];
  for (final block in after) {
    if (!block.node.isTextblock) continue;
    final original = surviving[block.end];
    final style = block.node.attrs['style'];
    final copied = copiedBoundaries[block.end] ??
        (style is Map ? style[_copiedSectionSetup] : null);
    final ends = copiedBoundaries.containsKey(block.end)
        ? true
        : splitClosings.contains(block.end)
            ? false
            : original != null
                ? _endsSection(original.node)
                : _endsSection(block.node);
    if (ends) {
      PageSetupTwips? setup;
      if (copied is Map) {
        try {
          setup = _setupFromJson(copied);
        } catch (_) {/* use destination */}
      }
      setup ??= original?.setup;
      if (setup == null) {
        final oldPos = inverse.map(block.pos);
        setup = before
            .firstWhere((b) => oldPos <= b.end, orElse: () => before.last)
            .setup;
      }
      sections.add(setup);
    }
    if (ends != _endsSection(block.node) || copied != null) {
      final normalized = <String, dynamic>{
        if (style is Map) ...style.cast<String, dynamic>()
      };
      normalized.remove(_copiedSectionSetup);
      if (ends) {
        normalized['sectionBreak'] = true;
      } else {
        normalized.remove('sectionBreak');
      }
      tr.setNodeAttribute(
          block.pos, 'style', normalized.isEmpty ? null : normalized);
    }
  }
  // Excluir a fronteira elimina a configuração anterior. A seção unida
  // herda a seguinte, inclusive quando a última fronteira desaparece.
  final finalSetup =
      previous.sections.isEmpty ? previous.setup : previous.sections.last;
  sections.add(finalSetup);
  final next = current.copyWith(
      setup: sections.length == 1 ? finalSetup : current.setup,
      sections: sections.length == 1 ? const [] : sections,
      pageSetupDirty: current.pageSetupDirty ||
          sections.length !=
              before.where((b) => _endsSection(b.node)).length + 1);
  if (!current.sameAs(next)) tr.step(OfficePageSettingsStep(current, next));
  return tr.docChanged ? tr : null;
}

Plugin<OfficePageSettings> officePageSettingsPlugin(
    OfficePageSettings initial) {
  if (!stepsByID.containsKey('officePageSettings')) {
    Step.jsonID('officePageSettings', OfficePageSettingsStep.fromJSON);
  }
  return Plugin(PluginSpec(
    key: officePageSettingsKey,
    appendTransaction: _reconcileSectionBoundaries,
    state: StateField<OfficePageSettings>(
      init: (EditorStateConfig config, EditorState state) => initial,
      apply: (Transaction tr, OfficePageSettings value, EditorState oldState,
          EditorState newState) {
        for (final step in tr.steps) {
          if (step is OfficePageSettingsStep) value = step.after;
        }
        return value;
      },
      toJSON: (value) => (value as OfficePageSettings).toJson(),
      fromJSON: (config, value, state) => OfficePageSettings.fromJson(value),
    ),
  ));
}
