/// Preferências de visualização: alteram a superfície, nunca o documento.
library;

import '../../platform/dom.dart';
import 'controller.dart';
import 'dialogs/dialog.dart';

final Expando<OfficeViewPreferences> _preferences = Expando();
OfficeViewPreferences officeViewPreferences(OfficeWordController controller) =>
    _preferences[controller] ??= OfficeViewPreferences(controller);

class OfficeViewPreferences {
  OfficeViewPreferences(this.controller) {
    controller.hostElement.addEventListener('keydown', (event) {
      if (event is DomKeyboardEvent && event.key == 'Escape' && focusMode) {
        event.preventDefault();
        setFocus(false);
      }
    });
  }
  final OfficeWordController controller;
  DomElement? _exitFocus;
  bool multiplePages = false;

  double get _widestPage {
    var width = controller.pageSetup.widthTwips.toDouble();
    for (final page in controller.view.pageGraph.pages) {
      if (page.setup.widthTwips > width) width = page.setup.widthTwips.toDouble();
    }
    return width / 15;
  }

  /// A grade usa apenas a projeção: exportação, seleção e histórico usam
  /// exatamente o mesmo documento e o mesmo grafo de páginas.
  void refreshLayout() {
    if (!controller.viewReady) return;
    final pages = controller.view.host;
    var columns = 1;
    if (multiplePages) {
      final canvas = controller.hostElement.querySelector('.dq-office-canvas');
      final width = _widestPage * controller.zoom;
      columns = (((canvas?.clientWidth ?? 800) - 52 + 26) / (width + 26))
          .floor().clamp(1, controller.view.pageGraph.pages.length.clamp(1, 100));
      pages.setAttribute('style',
          'display:grid;grid-template-columns:repeat($columns,${width.toStringAsFixed(2)}px);'
          'justify-content:center;justify-items:center;align-items:start;');
    } else {
      pages.removeAttribute('style');
    }
    controller.view.setPageColumns(columns);
  }

  double multiplePagesZoom() {
    final canvas = controller.hostElement.querySelector('.dq-office-canvas');
    var height = controller.pageSetup.heightTwips.toDouble() / 15;
    for (final page in controller.view.pageGraph.pages) {
      final value = page.setup.heightTwips / 15;
      if (value > height) height = value;
    }
    final byWidth = ((canvas?.clientWidth ?? 800) - 52 - 26) / (_widestPage * 2);
    final byHeight = ((canvas?.clientHeight ?? 600) - 52) / height;
    final value = byWidth < byHeight ? byWidth : byHeight;
    return (value * 100).floor().clamp(10, 500) / 100;
  }

  void fitMultiplePages() {
    multiplePages = true;
    controller.setZoom(multiplePagesZoom());
    controller.revealSelection();
  }
  bool get rulerVisible =>
      !controller.hostElement.classes.contains('dq-office-hide-rulers');
  bool get gridVisible =>
      controller.hostElement.classes.contains('dq-office-show-grid');
  bool get focusMode =>
      controller.hostElement.classes.contains('dq-office-focus');

  void _toggle(String name, bool enabled) {
    if (enabled) {
      controller.hostElement.classes.add(name);
    } else {
      controller.hostElement.classes.remove(name);
    }
  }

  void setRuler(bool visible) => _toggle('dq-office-hide-rulers', !visible);
  void setGrid(bool visible) => _toggle('dq-office-show-grid', visible);
  void setFocus(bool enabled) {
    _toggle('dq-office-focus', enabled);
    if (enabled) {
      final kit = OfficeDomKit(controller.adapter);
      _exitFocus ??= kit.button(
          'Sair do Foco', 'Sair do Foco (Esc)', () => setFocus(false),
          extraClass: 'dq-office-exit-focus dq-office-btn-labeled',
          icon: 'close');
      controller.hostElement.append(_exitFocus!);
      controller.activeView.focus();
    } else {
      _exitFocus?.remove();
      controller.activeView.focus();
    }
  }

  double fittedZoom({required bool wholePage}) {
    final canvas = controller.hostElement.querySelector('.dq-office-canvas');
    final pages = controller.view.pageGraph.pages;
    final page = pages.isEmpty
        ? controller.pageSetup
        : pages[controller.view.visiblePageIndex.clamp(0, pages.length - 1)]
            .setup;
    final width = (canvas?.clientWidth ?? 800) - 64;
    final height = (canvas?.clientHeight ?? 600) - 52;
    final byWidth = width / (page.widthTwips / 15);
    final byHeight = height / (page.heightTwips / 15);
    final fitted = wholePage && byHeight < byWidth ? byHeight : byWidth;
    return (fitted * 100).floor().clamp(10, 500) / 100;
  }

  void fitPage({bool wholePage = true}) {
    multiplePages = false;
    controller.setZoom(fittedZoom(wholePage: wholePage));
    controller.revealSelection();
  }
}

void openZoomDialog(OfficeWordController controller) {
  final preferences = officeViewPreferences(controller);
  final percent = (controller.zoom * 100).round();
  const presets = [200, 150, 125, 100, 75];
  final keys = [...presets.map((p) => 'zoom$p'), 'width', 'page', 'multiple'];
  String? selected = preferences.multiplePages
      ? 'multiple' : presets.contains(percent) ? 'zoom$percent' : null;
  late OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: controller,
    title: 'Zoom',
    initialField: 'percentage',
    fields: [
      for (final preset in presets)
        OfficeDialogField(
            key: 'zoom$preset',
            label: '$preset%',
            kind: 'radio',
            radioGroup: 'office-zoom',
            value: '${selected == 'zoom$preset'}'),
      const OfficeDialogField(
          key: 'width',
          label: 'Largura da página',
          kind: 'radio',
          radioGroup: 'office-zoom'),
      const OfficeDialogField(
          key: 'page',
          label: 'Página inteira',
          kind: 'radio',
          radioGroup: 'office-zoom'),
      OfficeDialogField(
          key: 'multiple', label: 'Várias páginas', kind: 'radio',
          radioGroup: 'office-zoom', value: '${selected == 'multiple'}'),
      OfficeDialogField(
          key: 'percentage',
          label: 'Porcentagem:',
          kind: 'number',
          value: '$percent',
          min: '10',
          max: '500',
          step: '1'),
    ],
    onFieldChanged: (key) {
      if (key == 'percentage') {
        selected = null;
        for (final option in keys) {
          dialog.setFieldValue(option, 'false');
        }
      } else {
        selected = key;
        final value = key == 'multiple'
            ? (preferences.multiplePagesZoom() * 100).round()
            : key == 'width' || key == 'page'
            ? (preferences.fittedZoom(wholePage: key == 'page') * 100).round()
            : int.parse(key.substring(4));
        dialog.setFieldValue('percentage', '$value');
      }
    },
    onApply: (values) {
      if (selected == 'multiple') {
        preferences.fitMultiplePages();
      } else if (selected == 'width' || selected == 'page') {
        preferences.fitPage(wholePage: selected == 'page');
      } else {
        final value = double.tryParse(values['percentage'] ?? '');
        if (value != null && value.isFinite)
          controller.setZoom(value.clamp(10, 500) / 100);
      }
    },
  );
  dialog.open();
}
