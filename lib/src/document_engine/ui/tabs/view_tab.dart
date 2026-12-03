library;

import '../../../platform/dom.dart';
import '../ribbon.dart';
import '../find_replace.dart';
import '../view_preferences.dart';

List<DomElement> buildViewTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final settings = officeViewPreferences(c);
  DomElement check(
      String label, bool Function() value, void Function(bool) apply) {
    final wrap = kit.el('label', 'dq-office-view-check');
    final input = kit.el('input', '');
    input.setAttribute('type', 'checkbox');
    if (label == 'Painel de Navegação')
      input.setAttribute('data-view-navigation', 'true');
    input.checked = value();
    input.addEventListener('change', (_) => apply(input.checked));
    wrap.append(input);
    wrap.appendText(label);
    ctx.registerRefresh(() {
      input.checked = value();
    });
    return wrap;
  }

  DomElement large(String label, String icon, void Function() action) =>
      kit.button(label, label, action,
          icon: icon, extraClass: 'dq-office-btn-labeled dq-office-view-large');
  return [
    kit.group('Imersão', [
      kit.row([
        large('Foco', 'focus-mode', () => settings.setFocus(true)),
      ])
    ]),
    kit.group('Mostrar', [
      kit.row([check('Régua', () => settings.rulerVisible, settings.setRuler)]),
      kit.row([
        check('Linhas de Grade', () => settings.gridVisible, settings.setGrid)
      ]),
      kit.row([
        check('Painel de Navegação', () => officeFindPanel(c).isOpen,
            (visible) {
          if (visible) {
            officeFindPanel(c).openNavigation();
          } else {
            officeFindPanel(c).close();
          }
        })
      ]),
    ]),
    kit.group('Zoom', [
      kit.row([
        large('Zoom', 'zoom-in', () => openZoomDialog(c)),
        large('100%', 'zoom-100', () => c.setZoom(1)),
        large('Uma Página', 'zoom-fit', () => settings.fitPage()),
        large('Várias Páginas', 'multiple-pages', settings.fitMultiplePages),
        large('Largura da Página', 'zoom-width',
            () => settings.fitPage(wholePage: false)),
      ])
    ]),
  ];
}
