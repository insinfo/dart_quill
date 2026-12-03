import '../../platform/dom.dart';
import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../view/editor_view.dart';
import 'controller.dart';
import 'table_border_edges.dart';
import 'table_map.dart';

class _Edge {
  _Edge(this.cell, this.table, this.side, this.vertical, this.axis, this.start,
      this.end);
  final int cell, table;
  final String side;
  final bool vertical;
  final double axis, start, end;
}

/// Transparent table surfaces intercept the painting gesture before it reaches
/// the editor's selection or column-resize handlers. Geometry is read from the
/// active projection, including nested tables and header/footer editors.
class OfficeTableBorderPainter {
  OfficeTableBorderPainter(this.controller, this.border, this.changed) {
    _key = (event) {
      if (event is DomKeyboardEvent && event.key == 'Escape' && active) {
        event.preventDefault();
        event.stopPropagation();
        setActive(false);
      }
    };
    controller.hostElement.addEventListener('keydown', _key);
    controller.adapter.document.addEventListener('pointerup', _up);
    controller.adapter.document.addEventListener('pointermove', _move);
    controller.adapter.document.addEventListener('pointercancel', _cancel);
  }
  final OfficeWordController controller;
  final Map<String, dynamic> Function() border;
  final void Function() changed;
  late final DomEventListener _key;
  final List<DomElement> _surfaces = [], _previews = [];
  final List<_Edge> _edges = [];
  final Map<int, Set<String>> _selected = {};
  _Edge? _drag;
  double _start = 0;
  PMNode? _source;
  bool active = false;
  OfficeEditorView? _keyView;
  bool Function(DomKeyboardEvent)? _previousKeyHandler;

  bool _toolKey(DomKeyboardEvent event) {
    if (active && event.key == 'Escape') {
      setActive(false);
      return true;
    }
    return _previousKeyHandler?.call(event) ?? false;
  }

  void _updateKeyHandler() {
    final view = active && controller.viewReady ? controller.activeView : null;
    if (identical(view, _keyView)) return;
    if (_keyView?.onToolKeyDown == _toolKey) {
      _keyView!.onToolKeyDown = _previousKeyHandler;
    }
    _keyView = view;
    _previousKeyHandler = view?.onToolKeyDown;
    if (view != null) view.onToolKeyDown = _toolKey;
  }

  void setActive(bool value) {
    active = value;
    if (value) controller.activeView.focus();
    _cancel(null);
    refresh();
    changed();
  }

  void refresh() {
    _updateKeyHandler();
    if (_drag != null) {
      if (!identical(_source, controller.activeView.state.doc))
        _cancel(null);
      else
        return;
    }
    for (final element in _surfaces) element.remove();
    _surfaces.clear();
    _edges.clear();
    if (!active || !controller.viewReady) return;
    final kit = OfficeDomKit(controller.adapter);
    for (final cell in controller.activeView.host
        .querySelectorAll('.dq-office-table-cell')) {
      if (cell.getAttribute('data-vmerge') == 'continue') continue;
      final pos = int.tryParse(cell.getAttribute('data-doc-from') ?? '');
      final rect = controller.adapter.getElementBounds(cell);
      if (pos == null || rect == null) continue;
      final table =
          OfficeTableMap.at(controller.activeView.state.doc, pos + 1)?.tablePos;
      if (table == null) continue;
      final x = _n(rect['left']), y = _n(rect['top']);
      final right = x + _n(rect['width']), bottom = y + _n(rect['height']);
      if (right <= x || bottom <= y) continue;
      _edges.addAll([
        _Edge(pos, table, 'top', false, y, x, right),
        _Edge(pos, table, 'bottom', false, bottom, x, right),
        _Edge(pos, table, 'left', true, x, y, bottom),
        _Edge(pos, table, 'right', true, right, y, bottom),
      ]);
    }
    for (final table
        in controller.activeView.host.querySelectorAll('.dq-office-table')) {
      final rect = controller.adapter
          .getElementBounds(table, relativeTo: controller.overlay.layer);
      if (rect == null) continue;
      final layer = kit.el('div', 'dq-office-border-painter');
      layer.setAttribute('aria-hidden', 'true');
      layer.setAttribute(
          'title', 'Pincel de Borda — arraste sobre uma divisa; Esc para sair');
      layer.setAttribute(
          'style',
          'position:absolute;pointer-events:auto;cursor:crosshair;'
              'left:${_n(rect['left']) - 5}px;top:${_n(rect['top']) - 5}px;'
              'width:${_n(rect['width']) + 10}px;height:${_n(rect['height']) + 10}px;');
      layer.addEventListener('pointerdown', _down);
      layer.addEventListener('pointermove', _move);
      layer.addEventListener('pointerup', _up);
      layer.addEventListener('mousedown', (event) => event.preventDefault());
      controller.overlay.layer.append(layer);
      _surfaces.add(layer);
    }
  }

  void _down(DomEvent event) {
    if (!active || event is! DomMouseEvent || event.button != 0) return;
    event.preventDefault();
    event.stopPropagation();
    _Edge? hit;
    var distance = 6.0;
    for (final edge in _edges) {
      final along = edge.vertical ? event.clientY : event.clientX;
      final across = edge.vertical ? event.clientX : event.clientY;
      final delta = (across - edge.axis).abs();
      if (along >= edge.start - 4 &&
          along <= edge.end + 4 &&
          delta < distance) {
        distance = delta.toDouble();
        hit = edge;
      }
    }
    if (hit == null) return;
    _drag = hit;
    _start = (hit.vertical ? event.clientY : event.clientX).toDouble();
    _source = controller.activeView.state.doc;
    _selectTo(_start);
  }

  void _move(DomEvent event) {
    if (_drag == null || event is! DomMouseEvent) return;
    event.preventDefault();
    event.stopPropagation();
    _selectTo((_drag!.vertical ? event.clientY : event.clientX).toDouble());
  }

  void _selectTo(double end) {
    final drag = _drag!;
    final low = _start < end ? _start : end;
    final high = _start > end ? _start : end;
    _selected.clear();
    for (final item in _previews) item.remove();
    _previews.clear();
    final origin =
        controller.adapter.getElementBounds(controller.overlay.layer);
    for (final edge in _edges) {
      if (edge.table != drag.table ||
          edge.vertical != drag.vertical ||
          (edge.axis - drag.axis).abs() > 1 ||
          edge.end < low ||
          edge.start > high) continue;
      (_selected[edge.cell] ??= {}).add(edge.side);
      final mark = OfficeDomKit(controller.adapter)
          .el('div', 'dq-office-border-preview');
      mark.setAttribute(
          'style',
          'position:absolute;pointer-events:none;background:#0078d4;'
              'left:${(edge.vertical ? edge.axis - 1 : edge.start) - _n(origin?['left'])}px;'
              'top:${(edge.vertical ? edge.start : edge.axis - 1) - _n(origin?['top'])}px;'
              'width:${edge.vertical ? 2 : edge.end - edge.start}px;'
              'height:${edge.vertical ? edge.end - edge.start : 2}px;');
      controller.overlay.layer.append(mark);
      _previews.add(mark);
    }
  }

  void _up(DomEvent event) {
    if (_drag == null) return;
    event.preventDefault();
    if (event is DomMouseEvent) {
      _selectTo((_drag!.vertical ? event.clientY : event.clientX).toDouble());
    }
    final valid = identical(_source, controller.activeView.state.doc);
    final edges = <int, Set<String>>{
      for (final e in _selected.entries) e.key: Set.of(e.value)
    };
    _cancel(null);
    if (valid &&
        paintTableBorderEdges(controller.activeView.state, controller.dispatch,
            edges, border())) {
      controller.dispatch(closeHistory(controller.activeView.state.tr));
    }
    refresh();
  }

  void _cancel(DomEvent? event) {
    _drag = null;
    _source = null;
    _selected.clear();
    for (final item in _previews) item.remove();
    _previews.clear();
  }

  void dispose() {
    active = false;
    _updateKeyHandler();
    _cancel(null);
    for (final item in _surfaces) item.remove();
    _surfaces.clear();
    controller.hostElement.removeEventListener('keydown', _key);
    controller.adapter.document.removeEventListener('pointerup', _up);
    controller.adapter.document.removeEventListener('pointermove', _move);
    controller.adapter.document.removeEventListener('pointercancel', _cancel);
  }

  static double _n(dynamic value) => value is num ? value.toDouble() : 0;
}
