/// Menus do editor: os dropdowns da ribbon (Margens, Orientação, Tamanho,
/// Quebras…), o menu de botão direito e as galerias que abrem sobre o
/// documento.
///
/// Um único construtor para todos porque no Word eles SÃO o mesmo controle:
/// mesma tipografia, mesmo realce, mesmo comportamento de fechamento. Cada
/// aba descreve o menu como dados ([OfficeMenuEntry]) e a montagem, o
/// posicionamento e o fechamento ficam aqui e no [OfficeOverlay].
library;

import '../../platform/dom.dart';
import 'controller.dart';
import 'overlay.dart';

/// Um item de menu. `separator` desenha a linha divisória do Word.
class OfficeMenuEntry {
  const OfficeMenuEntry({
    required this.label,
    this.description,
    this.detail,
    this.icon,
    this.preview,
    this.onSelect,
    this.checked = false,
    this.enabled = true,
  }) : isSeparator = false;

  const OfficeMenuEntry.separator()
      : label = '',
        description = null,
        detail = null,
        icon = null,
        preview = null,
        onSelect = null,
        checked = false,
        enabled = false,
        isSeparator = true;

  final String label;

  /// Linha secundária (o "Sup.: 2,5 cm  Inf.: 2,5 cm" do menu Margens).
  final String? description;

  /// Texto à direita: atalho no menu de contexto, medida na galeria.
  final String? detail;

  final String? icon;

  /// Miniatura visual para galerias de página (margens, orientação, papel).
  final DomElement Function(OfficeDomKit kit)? preview;
  final void Function()? onSelect;

  /// Marca de seleção à esquerda (o ✓ de Hifenização/Números de Linha).
  final bool checked;

  final bool enabled;
  final bool isSeparator;
}

/// Monta o corpo do menu. Não abre nada — quem abre é [openMenu] ou o
/// chamador, via `controller.overlay.open`.
DomElement buildMenu(
  OfficeWordController controller,
  List<OfficeMenuEntry> entries, {
  String? extraClass,
}) {
  final kit = OfficeDomKit(controller.adapter);
  final menu = kit.el(
      'div', 'dq-office-menu${extraClass == null ? '' : ' $extraClass'}');
  menu.setAttribute('role', 'menu');
  final controls = <DomElement>[];
  final actions = <void Function()>[];
  for (final entry in entries) {
    if (entry.isSeparator) {
      menu.append(kit.el('div', 'dq-office-menu-sep'));
      continue;
    }
    final item = kit.el(
        'button',
        'dq-office-menu-item'
            '${entry.checked ? ' dq-office-menu-item-checked' : ''}'
            '${entry.enabled ? '' : ' dq-office-menu-item-disabled'}');
    item.setAttribute('type', 'button');
    item.setAttribute('role', 'menuitem');
    item.setAttribute('tabindex', '-1');
    item.setAttribute('aria-label', entry.label);
    if (!entry.enabled) item.setAttribute('disabled', 'disabled');

    final mark = kit.el('span', 'dq-office-menu-mark');
    if (entry.checked) mark.appendText('✓');
    if (entry.preview != null) {
      item.classes.add('dq-office-menu-item-preview');
      final preview = entry.preview!(kit);
      preview.setAttribute('aria-hidden', 'true');
      item.append(preview);
    } else {
      item.append(mark);
    }

    if (entry.icon != null) {
      item.append(kit.el('span', 'dq-icon dq-icon-${entry.icon}')
        ..setAttribute('aria-hidden', 'true'));
    }

    final texts = kit.el('span', 'dq-office-menu-texts');
    final label = kit.el('span', 'dq-office-menu-label');
    label.appendText(entry.label);
    texts.append(label);
    if (entry.description != null) {
      final description = kit.el('span', 'dq-office-menu-description');
      description.appendText(entry.description!);
      texts.append(description);
      // Num item DESABILITADO a descrição é o MOTIVO: além da linha
      // secundária (que quebra em vez de alargar o menu), ele vira tooltip.
      if (!entry.enabled) item.setAttribute('title', entry.description!);
    }
    item.append(texts);

    if (entry.detail != null) {
      final detail = kit.el('span', 'dq-office-menu-detail');
      detail.appendText(entry.detail!);
      item.append(detail);
    }

    if (entry.enabled) {
      // Escolher um item fecha o menu ANTES de agir: a ação pode repaginar o
      // documento e mover o âncora debaixo do menu.
      void activate() {
        controller.overlay.closeAll();
        controller.syncSelection();
        entry.onSelect?.call();
      }

      controls.add(item);
      actions.add(activate);
      item.addEventListener('click', (event) {
        event.preventDefault();
        activate();
      });
    }
    menu.append(item);
  }
  menu.addEventListener('keydown', (event) {
    if (event is! DomKeyboardEvent || event.isComposing)
      return;
    if (event.key == 'Escape') {
      event.preventDefault();
      event.stopPropagation();
      controller.overlay.dismissContaining(menu);
      return;
    }
    if (controls.isEmpty) return;
    final index = controls.indexWhere(controller.adapter.hasFocus);
    int? next;
    switch (event.key) {
      case 'ArrowDown':
        next = (index + 1) % controls.length;
      case 'ArrowUp':
        next = (index < 0 ? controls.length - 1 : index - 1) % controls.length;
      case 'Home':
        next = 0;
      case 'End':
        next = controls.length - 1;
      case 'Enter':
      case ' ':
        if (index >= 0) {
          event.preventDefault();
          event.stopPropagation();
          actions[index]();
        }
    }
    if (next != null) {
      event.preventDefault();
      event.stopPropagation();
      controller.adapter.focus(controls[next]);
    }
  });
  return menu;
}

/// Abre um menu ancorado num controle da ribbon. Clicar no mesmo controle
/// de novo fecha, como no Word.
OfficePopupHandle? openMenu(
  OfficeWordController controller,
  String group,
  DomElement anchor,
  List<OfficeMenuEntry> entries, {
  String? extraClass,
}) {
  if (controller.overlay.closeGroup(group)) return null;
  final menu = buildMenu(controller, entries, extraClass: extraClass);
  final handle = controller.overlay.open(group, menu, anchor: anchor);
  final first = menu.querySelector('button:not([disabled])');
  if (first != null) controller.adapter.focus(first);
  return handle;
}

/// Abre um menu em coordenadas de tela (menu de contexto).
OfficePopupHandle openMenuAt(
  OfficeWordController controller,
  String group,
  num x,
  num y,
  List<OfficeMenuEntry> entries, {
  String? extraClass,
}) {
  controller.overlay.closeAll();
  final menu = buildMenu(controller, entries, extraClass: extraClass);
  final handle = controller.overlay.open(
    group,
    menu,
    placement: OfficePopupPlacement.atPoint,
    x: x,
    y: y,
  );
  final first = menu.querySelector('button:not([disabled])');
  if (first != null) controller.adapter.focus(first);
  return handle;
}

/// Botão da ribbon que ABRE um menu (com a setinha do Word).
DomElement menuButton(
  OfficeWordController controller,
  String text,
  String title,
  String group,
  List<OfficeMenuEntry> Function() entries, {
  String? icon,
  String? extraClass,
  bool showLabel = false,
}) {
  final kit = OfficeDomKit(controller.adapter);
  final wrap = kit.el(
      'span', 'dq-office-menuwrap${extraClass == null ? '' : ' $extraClass'}');
  final button = kit.button(
    text,
    title,
    // As entradas são construídas na ABERTURA, não no build da aba: itens
    // marcados (papel atual, orientação atual) precisam refletir o estado
    // de agora, não o de quando a ribbon foi montada.
    () => openMenu(controller, group, wrap, entries(), extraClass: null),
    icon: icon,
    extraClass: 'dq-office-btn-menu'
        '${showLabel || (extraClass?.contains('dq-office-menuwrap-big') ?? false) ? ' dq-office-btn-labeled' : ''}',
  );
  wrap.append(button);
  return wrap;
}
