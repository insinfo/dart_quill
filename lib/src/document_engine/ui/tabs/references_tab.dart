library;

import '../../../platform/dom.dart';
import '../menu.dart';
import '../ribbon.dart';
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
  final insertButton = insert.querySelector('button')!;
  final update = kit.button(
      'Atualizar Tabela', 'Atualizar Sumário', () => openUpdateTocDialog(c),
      icon: 'contents-update',
      extraClass: 'dq-office-btn-labeled dq-office-btn-big dq-office-btn-wide');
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
        update,
      ])
    ])
  ];
}
