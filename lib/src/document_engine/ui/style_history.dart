import '../model/index.dart';
import '../office/style_catalog.dart';
import '../state/index.dart';
import '../transform/index.dart';

final officeStyleHistoryKey = PluginKey<OfficeStyleCatalog>('officeStyles');

/// A definição de estilo acompanha os mesmos eventos de undo dos parágrafos.
/// O step não muda posições nem introduz metadados de sessão no documento.
class OfficeStyleCatalogStep extends Step {
  OfficeStyleCatalogStep(OfficeStyleCatalog before, OfficeStyleCatalog after)
      : before = before.copy(),
        after = after.copy();

  final OfficeStyleCatalog before;
  final OfficeStyleCatalog after;

  @override
  StepResult apply(PMNode doc) => StepResult.ok(doc);

  @override
  Step invert(PMNode doc) => OfficeStyleCatalogStep(after, before);

  @override
  Step map(Mappable mapping) => this;

  @override
  dynamic toJSON() => {
        'stepType': 'officeStyleCatalog',
        'before': before.toHistoryJson(),
        'after': after.toHistoryJson(),
      };

  static Step fromJSON(Schema schema, dynamic json) => OfficeStyleCatalogStep(
        OfficeStyleCatalog.fromHistoryJson(json['before']),
        OfficeStyleCatalog.fromHistoryJson(json['after']),
      );
}

Plugin<OfficeStyleCatalog> officeStyleHistoryPlugin(
    OfficeStyleCatalog initial) {
  if (!stepsByID.containsKey('officeStyleCatalog')) {
    Step.jsonID('officeStyleCatalog', OfficeStyleCatalogStep.fromJSON);
  }
  return Plugin(PluginSpec(
    key: officeStyleHistoryKey,
    state: StateField<OfficeStyleCatalog>(
      init: (EditorStateConfig config, EditorState state) => initial.copy(),
      apply: (Transaction tr, OfficeStyleCatalog value, EditorState oldState,
          EditorState newState) {
        for (final step in tr.steps) {
          if (step is OfficeStyleCatalogStep) value = step.after;
        }
        return value;
      },
      toJSON: (value) => (value as OfficeStyleCatalog).toHistoryJson(),
      fromJSON: (config, value, state) =>
          OfficeStyleCatalog.fromHistoryJson(value),
    ),
  ));
}
