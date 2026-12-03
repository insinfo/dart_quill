/// Counters for editable Quill lists. Each nesting level owns its ordinal;
/// visiting a child does not advance or reset its parent's sequence.
library;

import '../model/index.dart';

class OfficeListCounter {
  final Map<int, int> _values = {};
  final Map<int, String> _kinds = {};

  static int level(PMNode node) {
    final raw = node.attrs['indent'];
    return (raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0).clamp(0, 8);
  }

  int next(PMNode node) {
    if (node.type.name != 'listItem') {
      reset();
      return 0;
    }
    final depth = level(node);
    final kind = '${node.attrs['kind']}';
    _values.removeWhere((key, _) => key > depth);
    _kinds.removeWhere((key, _) => key > depth);
    if (_kinds[depth] != kind) _values.remove(depth);
    _kinds[depth] = kind;
    if (kind != 'ordered') return 0;
    return _values[depth] = (_values[depth] ?? 0) + 1;
  }

  void reset() {
    _values.clear();
    _kinds.clear();
  }

  // Pagination convergence must compare the full stack, not just the last
  // displayed number: a changed parent affects later siblings after a child.
  int get signature {
    if (_kinds.isEmpty) return 0;
    final levels = _kinds.keys.toList()..sort();
    return Object.hashAll([
      for (final depth in levels) ...[depth, _kinds[depth], _values[depth] ?? 0]
    ]);
  }
}
