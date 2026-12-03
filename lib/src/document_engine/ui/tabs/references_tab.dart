library;

import '../../../platform/dom.dart';
import '../menu.dart';
import '../ribbon.dart';
import '../ribbon_actions.dart' as actions;
import '../table_of_contents.dart';

List<DomElement> buildReferencesTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final insert = menuButton(
      c,
      'Sumário',
      'Sumário',
      'references:toc',
      () => [
            OfficeMenuEntry(
                label: 'Sumário Automático',
                description: 'Títulos de níveis 1 a 3 e números de página',
                icon: 'contents',
                onSelect: () => insertOfficeToc(c)),
            OfficeMenuEntry(
                label: 'Sumário Personalizado…',
                onSelect: () => openCustomTocDialog(c)),
            const OfficeMenuEntry.separator(),
            OfficeMenuEntry(
                label: 'Remover Sumário',
                enabled: officeCurrentToc(c) != null,
                onSelect: () => removeOfficeToc(c)),
          ],
      icon: 'contents',
      showLabel: true,
      extraClass: 'dq-office-menuwrap-big');
  final addText = menuButton(c, 'Adicionar Texto', 'Adicionar Texto',
      'references:addText', () {
    final levels = <int>{};
    final state = c.activeView.state;
    state.doc.nodesBetween(state.selection.from, state.selection.to,
        (node, pos, parent, index) {
      if (!node.isTextblock) return true;
      levels.add(node.type.name == 'heading'
          ? (node.attrs['level'] as num? ?? 1).toInt() : 0);
      return false;
    });
    return [
      for (var level = 0; level <= 3; level++)
        OfficeMenuEntry(
            label: level == 0 ? 'Não Mostrar no Sumário' : 'Nível $level',
            checked: levels.length == 1 && levels.contains(level),
            onSelect: () => actions.applyTocHeadingLevel(c, level)),
    ];
  }, icon: 'contents-add', showLabel: true,
      extraClass: 'dq-office-menuwrap-labeled');
  final insertButton = insert.querySelector('button')!;
  final update = kit.button(
      'Atualizar Tabela', 'Atualizar Sumário', () => openUpdateTocDialog(c),
      icon: 'contents-update',
      extraClass: 'dq-office-btn-labeled dq-office-btn-small');
  ctx.registerRefresh(() {
    if (c.headerFooter.isActive || c.textBoxSession.isActive) {
      insertButton.setAttribute('disabled', 'disabled');
    } else {
      insertButton.removeAttribute('disabled');
    }
    if (!c.viewReady ||
        officeCurrentToc(c) == null ||
        c.headerFooter.isActive ||
        c.textBoxSession.isActive) {
      update.setAttribute('disabled', 'disabled');
    } else {
      update.removeAttribute('disabled');
    }
  });
  return [
    kit.group('Sumário', [
      kit.row([
        insert,
        kit.el('div', 'dq-office-btn-col')..append(addText)..append(update),
      ])
    ])
  ];
}
