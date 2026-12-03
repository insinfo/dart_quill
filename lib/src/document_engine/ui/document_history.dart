import '../history/history.dart' as history;
import '../state/index.dart';
import '../view/editor_view.dart';

/// Ordena os eventos dos históricos regionais sem duplicar seus documentos
/// ou substituir o algoritmo de agrupamento/mapeamento de steps existente.
class OfficeDocumentHistory {
  final Map<String, OfficeEditorView? Function()> _targets = {};
  final Expando<String> _roots = Expando<String>();
  String? rootOf(OfficeEditorView view) => _roots[view];
  OfficeEditorView? activate(String root) => _targets[root]?.call();
  final List<String> _done = [];
  final List<String> _undone = [];
  bool _applying = false;

  /// Eventos documentais podem usar o histórico de uma raiz sem tirar o
  /// usuário do editor ativo. O dono decide isso inspecionando o evento.
  OfficeEditorView? Function(String root, bool redo)? resolveWithoutActivation;
  void Function()? beforeRun;
  void Function()? afterRun;

  void clear() {
    _targets.clear();
    _done.clear();
    _undone.clear();
  }

  void forget(String root) {
    _targets.remove(root);
    _done.removeWhere((value) => value == root);
    _undone.removeWhere((value) => value == root);
  }

  void attach(OfficeEditorView view, String root,
      {required OfficeEditorView? Function() activate}) {
    _targets[root] = activate;
    _roots[view] = root;
    view.prepareTransaction = (tr) {
      if (_applying || !_records(tr)) return;
      // Digitação em A, depois B, depois A são três eventos, mesmo que
      // ocorram dentro do intervalo de agrupamento do histórico de A.
      if (_done.isEmpty || _done.last != root || _undone.isNotEmpty) {
        history.closeHistory(tr);
      }
    };
    view.onTransaction = (tr, before, after) {
      if (_applying) return;
      final historyMeta = tr.getMeta(history.historyKey);
      if (historyMeta is history.HistoryMeta) {
        // Chamadas diretas ao comando de baixo nível também mantêm a fila
        // coerente, embora a UI sempre passe por run().
        _move(root, historyMeta.redo);
        return;
      }
      if (!_records(tr)) return;
      final depth = history.undoDepth(after);
      if (depth == 0) return;
      if (_done.isEmpty ||
          _done.last != root ||
          depth != history.undoDepth(before)) {
        _done.add(root);
      }
      _undone.clear();
      // O plugin regional limita a profundidade. Não mantenha referências
      // a eventos que ele já descartou ao comprimir o histórico.
      var excess = _done.where((value) => value == root).length - depth;
      while (excess > 0) {
        _done.removeAt(_done.indexOf(root));
        excess--;
      }
    };
    view.onHistoryCommand = run;
  }

  bool _records(Transaction tr) =>
      tr.docChanged &&
      tr.getMeta('addToHistory') != false &&
      !history.isHistoryTransaction(tr);

  void _move(String root, bool redo) {
    final source = redo ? _undone : _done;
    final target = redo ? _done : _undone;
    final index = source.lastIndexOf(root);
    if (index < 0) return;
    source.removeAt(index);
    target.add(root);
  }

  bool run(bool redo) {
    if (_applying) return false;
    beforeRun?.call();
    final source = redo ? _undone : _done;
    if (source.isEmpty) return false;
    final root = source.last;
    final activate = _targets[root];
    if (activate == null) return false;
    _applying = true;
    try {
      final retained = resolveWithoutActivation?.call(root, redo);
      final view = retained ?? activate();
      if (view == null) return false;
      final command = redo ? history.redo : history.undo;
      final applied = command(view.state, view.dispatch);
      if (applied) {
        _move(root, redo);
        // Undo de estilo pode remontar o corpo. Foque a view atual,
        // não a instância que acabou de executar a transação.
        if (retained == null) activate()?.focus();
        afterRun?.call();
      }
      return applied;
    } finally {
      _applying = false;
    }
  }
}
