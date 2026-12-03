/// A base dos diálogos do editor (Fonte…, Parágrafo…, Propriedades…).
///
/// Um diálogo é a saída para o que NÃO cabe na ribbon: as dezenas de
/// propriedades que o usuário ajusta de uma vez, vê juntas e confirma ou
/// descarta em bloco. Duas decisões definem este componente:
///
/// * **Confirmar/Cancelar é atômico.** O diálogo NÃO aplica nada enquanto o
///   usuário mexe nos campos; ele junta tudo e emite UMA transação no OK.
///   Aplicar campo a campo encheria o histórico de undo de passos que o
///   usuário nunca pediu — no Word, desfazer depois de "Parágrafo… → OK"
///   volta o parágrafo inteiro, não a última caixinha tocada.
/// * **Vive no overlay**, como todo popup: mesma camada, mesmo z-index,
///   mesma regra de Esc. A diferença é que o diálogo é MODAL — um véu cobre
///   o editor e o clique fora não fecha, porque fechar sem querer no meio de
///   um formulário perde o que já foi preenchido.
library;

import '../../../platform/dom.dart';
import '../controller.dart';
import '../overlay.dart';
import 'text_input_stub.dart' if (dart.library.js_interop) 'text_input_web.dart';

/// Grupo de popup dos diálogos: abrir um fecha o anterior.
const String officeDialogGroup = 'dialog';

/// Um campo do formulário, para os diálogos declararem em vez de montar DOM.
class OfficeDialogField {
  const OfficeDialogField({
    required this.key,
    required this.label,
    required this.kind,
    this.value = '',
    this.options = const [],
    this.step,
    this.min,
    this.max,
    this.hint,
    this.group,
    this.radioGroup,
    this.disabled = false,
  });

  final String key;
  final String label;

  /// Aba do diálogo a que o campo pertence ("Tabela", "Linha"…).
  ///
  /// Nulo em diálogos de página única (Fonte…, Parágrafo…). Quando pelo
  /// menos um campo declara grupo, o diálogo desenha a régua de abas do
  /// Word: os campos continuam TODOS montados e o OK continua lendo todos
  /// de uma vez — trocar de aba não pode descartar o que já foi preenchido
  /// na anterior.
  final String? group;
  final String? radioGroup;
  final bool disabled;

  /// `text`, `combo` (texto com sugestões), `number`, `select`, `check`, `radio`, `statistic` ou `button`.
  final String kind;

  /// Valor inicial (para `check`, `'true'`/`'false'`).
  final String value;

  /// Opções de um `select`.
  final List<String> options;

  final String? step;
  final String? min;
  final String? max;

  /// Texto pequeno abaixo do campo, para a unidade ou uma ressalva.
  final String? hint;
}

/// Um diálogo modal montado no overlay.
class OfficeDialog {
  static int _comboId = 0;
  OfficeDialog({
    required this.controller,
    required this.title,
    required this.fields,
    required this.onApply,
    this.initialGroup,
    this.initialField,
    this.onFieldChanged,
    this.onAction,
    this.closeOnly = false,
    this.closeLabel = 'Fechar',
    this.onCancel,
    this.validate,
  }) : _kit = OfficeDomKit(controller.adapter);

  final OfficeWordController controller;
  final String title;
  final bool closeOnly;
  final String closeLabel;
  final void Function()? onCancel;
  final String? Function(Map<String, String>)? validate;
  DomElement? _error;
  final List<OfficeDialogField> fields;

  /// A aba que abre selecionada. Serve ao comando que TEM um assunto — o
  /// botão "Margens da Célula…" abre Propriedades da Tabela já na aba
  /// Célula, em vez de largar o usuário na primeira.
  final String? initialGroup;

  /// Campo que recebe o foco quando o diálogo abre.
  final String? initialField;
  final void Function(String key)? onFieldChanged;
  final void Function(String key)? onAction;

  /// Validation feedback for actions that keep the dialog open.
  void showValidationError(String? message) {
    final error = _error;
    if (error != null) _kit.setText(error, message ?? '');
  }

  void focusField(String key) {
    final input = _inputs[key];
    if (input != null) controller.adapter.focus(input);
  }

  void insertFieldText(String key, String text, {int caretBack = 0, String prefix = ''}) {
    final input = _inputs[key];
    if (input == null) return;
    insertDialogText(input, text, caretBack, prefix);
    controller.adapter.focus(input);
    onFieldChanged?.call(key);
  }

  String? fieldValue(String key) {
    final input = _inputs[key];
    if (input == null) return null;
    final field = fields.firstWhere((field) => field.key == key);
    return field.kind == 'check' || field.kind == 'radio'
        ? '${input.checked}' : input.value;
  }

  void setFieldDisabled(String key, bool disabled) {
    final input = _inputs[key];
    if (input == null) return;
    if (disabled) {
      input.setAttribute('disabled', '');
    } else {
      input.removeAttribute('disabled');
    }
  }

  void setFieldValue(String key, String value) {
    final input = _inputs[key];
    if (input == null) return;
    final field = fields.firstWhere((f) => f.key == key);
    if (field.kind == 'statistic') {
      _kit.setText(input, value);
    } else if (field.kind == 'radio' || field.kind == 'check') {
      input.checked = value == 'true';
    } else {
      input.value = value;
    }
  }

  /// Chamado UMA vez, no OK, com todos os valores. Cancelar não chama nada.
  final void Function(Map<String, String> values) onApply;

  final OfficeDomKit _kit;
  final Map<String, DomElement> _inputs = {};
  final Map<String, DomElement> _panels = {};
  final Map<String, DomElement> _tabs = {};
  OfficePopupHandle? _handle;
  String? _activeGroup;
  final List<DomElement> _footerButtons = [];

  bool get isOpen => _handle?.isOpen ?? false;

  void open() {
    controller.syncSelection();
    controller.overlay.closeAll();
    _inputs.clear();
    _panels.clear();
    _tabs.clear();
    _footerButtons.clear();
    _activeGroup = null;
    final veil = _kit.el('div', 'dq-office-dialog-veil');
    final dialog = _kit.el('div', 'dq-office-dialog');
    dialog.setAttribute('role', 'dialog');
    dialog.setAttribute('aria-modal', 'true');
    dialog.setAttribute('aria-label', title);
    dialog.addEventListener('keydown', _handleKeyDown);
    // Os campos do modal precisam receber foco por clique.
    dialog.addEventListener('pointerdown', (event) => event.stopPropagation());
    // Preserve a ativação nativa de checkboxes, rádios e seus rótulos.
    // Só cliques no véu devem cancelar a ação padrão do navegador.
    dialog.addEventListener('click', (event) => event.stopPropagation());

    final header = _kit.el('div', 'dq-office-dialog-title');
    header.appendText(title);
    dialog.append(header);

    final groups = <String>[
      for (final field in fields)
        if (field.group != null) field.group!,
    ].toSet().toList();

    final body = _kit.el('div', 'dq-office-dialog-body');
    if (groups.isEmpty) {
      _appendFields(body, fields);
    } else {
      final active =
          groups.contains(initialGroup) ? initialGroup! : groups.first;
      _activeGroup = active;
      dialog.append(_buildTabs(groups, active));
      for (final group in groups) {
        final panel = _kit.el('div', 'dq-office-dialog-panel');
        panel.setAttribute('data-panel', group);
        if (group != active) {
          panel.setAttribute('style', 'display:none;');
        }
        _appendFields(panel, fields.where((field) => field.group == group));
        _panels[group] = panel;
        body.append(panel);
      }
    }
    dialog.append(body);
    _error = null;
    if (validate != null) {
      _error = _kit.el('div', 'dq-office-dialog-hint');
      _error!.setAttribute('role', 'alert');
      dialog.append(_error!);
    }

    final footer = _kit.el('div', 'dq-office-dialog-footer');
    _footerButtons.addAll(closeOnly
        ? [
            _kit.button(closeLabel, closeLabel, close,
                extraClass: 'dq-office-dialog-button dq-office-dialog-primary'),
          ]
        : [
            _kit.button('Cancelar', 'Cancelar', close,
                extraClass: 'dq-office-dialog-button'),
            _kit.button('OK', 'Aplicar', _apply,
                extraClass: 'dq-office-dialog-button dq-office-dialog-primary'),
          ]);
    for (final button in _footerButtons) {
      footer.append(button);
    }
    dialog.append(footer);

    // O véu ENGOLE o clique: um formulário meio preenchido não pode se
    // perder porque o ponteiro escorregou para fora.
    veil.addEventListener('pointerdown', (event) => event.preventDefault());
    veil.addEventListener('click', (event) => event.preventDefault());
    veil.append(dialog);

    _handle = controller.overlay.open(
      officeDialogGroup,
      veil,
      placement: OfficePopupPlacement.atPoint,
      x: 0,
      y: 0,
      extraClass: 'dq-office-dialog-popup',
      persistent: true,
    );
    final initial = _inputs[initialField] ?? _visibleInputs.firstOrNull;
    controller.adapter.focus(initial ?? _footerButtons.first);
  }

  void close({bool cancelled = true}) {
    final wasOpen = isOpen;
    controller.overlay.closeGroup(officeDialogGroup);
    _handle = null;
    _inputs.clear();
    _panels.clear();
    _tabs.clear();
    _footerButtons.clear();
    _activeGroup = null;
    if (wasOpen) controller.activeView.focus();
    if (wasOpen && cancelled) onCancel?.call();
  }

  /// A régua de abas do diálogo (Tabela / Linha / Coluna / Célula).
  DomElement _buildTabs(List<String> groups, String active) {
    final strip = _kit.el('div', 'dq-office-dialog-tabs');
    strip.setAttribute('role', 'tablist');
    for (final group in groups) {
      final tab = _kit.el('button', 'dq-office-dialog-tab');
      tab.setAttribute('type', 'button');
      tab.setAttribute('role', 'tab');
      tab.setAttribute('data-tab', group);
      tab.setAttribute('aria-selected', '${group == active}');
      if (group == active) tab.classes.add('dq-office-dialog-tab-active');
      tab.appendText(group);
      tab.addEventListener('mousedown', (event) => event.preventDefault());
      tab.addEventListener('click', (event) {
        event.preventDefault();
        _showGroup(group);
      });
      _tabs[group] = tab;
      strip.append(tab);
    }
    return strip;
  }

  void _showGroup(String group) {
    _activeGroup = group;
    _panels.forEach((key, panel) {
      panel.setAttribute('style', key == group ? '' : 'display:none;');
    });
    _tabs.forEach((key, tab) {
      tab.setAttribute('aria-selected', '${key == group}');
      if (key == group) {
        tab.classes.add('dq-office-dialog-tab-active');
      } else {
        tab.classes.remove('dq-office-dialog-tab-active');
      }
    });
  }

  List<DomElement> get _visibleInputs {
    final visible = fields.where((field) =>
        (field.group == null || field.group == _activeGroup) &&
        field.kind != 'statistic' &&
        _inputs[field.key] != null &&
        _inputs[field.key]!.getAttribute('disabled') == null);
    final radioTargets = <String, DomElement>{};
    for (final field in visible.where((field) => field.kind == 'radio')) {
      final group = field.radioGroup ?? field.key;
      final input = _inputs[field.key]!;
      // Um grupo sem seleção ainda precisa ser alcançável por Tab.
      if (!radioTargets.containsKey(group) || input.checked) {
        radioTargets[group] = input;
      }
    }
    return [
      for (final field in visible)
        if (field.kind != 'radio' ||
            identical(radioTargets[field.radioGroup ?? field.key],
                _inputs[field.key]))
          _inputs[field.key]!,
    ];
  }

  void _handleKeyDown(DomEvent event) {
    if (event is! DomKeyboardEvent) return;
    // Nenhum atalho do documento deve atravessar um modal aberto.
    event.stopPropagation();
    if (event.isComposing) return;
    if (event.key == 'Escape') {
      event.preventDefault();
      close();
    } else if (event.key == 'Tab') {
      event.preventDefault();
      if (event.ctrlKey && _tabs.isNotEmpty) {
        final groups = _tabs.keys.toList();
        final index = groups.indexOf(_activeGroup ?? groups.first);
        final next = (index + (event.shiftKey ? -1 : 1)) % groups.length;
        _showGroup(groups[next]);
        controller.adapter.focus(_tabs[groups[next]]!);
        return;
      }
      final controls = [..._tabs.values, ..._visibleInputs, ..._footerButtons];
      final index = controls.indexWhere(controller.adapter.hasFocus);
      final next = index < 0
          ? (event.shiftKey ? controls.length - 1 : 0)
          : (index + (event.shiftKey ? -1 : 1)) % controls.length;
      controller.adapter.focus(controls[next]);
    } else if (event.key == 'Enter' &&
        !event.ctrlKey &&
        !event.metaKey &&
        !event.altKey) {
      event.preventDefault();
      final actions = fields.where((field) => field.kind == 'button' &&
          controller.adapter.hasFocus(_inputs[field.key]!));
      if (actions.isNotEmpty) {
        onAction?.call(actions.first.key);
      } else if (controller.adapter.hasFocus(_footerButtons.first)) {
        close();
      } else {
        _apply();
      }
    }
  }

  void _apply() {
    if (closeOnly) {
      close();
      return;
    }
    final values = <String, String>{};
    for (final field in fields) {
      final element = _inputs[field.key]!;
      values[field.key] = field.kind == 'radio' || field.kind == 'check'
          ? '${element.checked}'
          : element.value;
    }
    final error = validate?.call(values);
    if (error != null) {
      _kit.setText(_error!, error);
      return;
    }
    close(cancelled: false);
    // A seleção é ressincronizada ANTES de aplicar: o usuário passou pelo
    // formulário, e o comando tem de agir em onde ele estava, não onde o
    // modelo parou.
    controller.syncSelection();
    onApply(values);
  }

  void _appendFields(DomElement parent, Iterable<OfficeDialogField> fields) {
    DomElement? actions;
    for (final field in fields) {
      if (field.kind == 'button') {
        if (actions == null) {
          actions = _kit.el('div', 'dq-office-dialog-actions');
          parent.append(actions);
        }
        actions.append(_buildField(field));
      } else {
        actions = null;
        parent.append(_buildField(field));
      }
    }
  }

  DomElement _buildField(OfficeDialogField field) {
    if (field.kind == 'button') {
      final button = _kit.el('button', 'dq-office-dialog-button');
      button.setAttribute('type', 'button');
      button.setAttribute('data-field', field.key);
      button.appendText(field.label);
      if (field.disabled) button.setAttribute('disabled', '');
      button.addEventListener('click', (_) => onAction?.call(field.key));
      _inputs[field.key] = button;
      return button;
    }
    final wrap = _kit.el('label', 'dq-office-dialog-field');
    final caption = _kit.el('span', 'dq-office-dialog-label');
    caption.appendText(field.label);
    wrap.append(caption);

    late final DomElement input;
    switch (field.kind) {
      case 'statistic':
        input = _kit.el('output', 'dq-office-dialog-statistic');
        input.appendText(field.value);
      case 'select':
        input = _kit.el('select', 'dq-office-dialog-input');
        for (final option in field.options) {
          final item = _kit.el('option', '');
          item.setAttribute('value', option);
          if (option == field.value) {
            item.setAttribute('selected', 'selected');
          }
          item.appendText(option);
          input.append(item);
        }
        input.value = field.value;
      case 'check':
      case 'radio':
        input = _kit.el('input', 'dq-office-dialog-check');
        input.setAttribute(
            'type', field.kind == 'radio' ? 'radio' : 'checkbox');
        if (field.radioGroup != null)
          input.setAttribute('name', field.radioGroup!);
        input.checked = field.value == 'true';
        if (field.kind == 'radio') wrap.classes.add('dq-office-dialog-radio');
      case 'number':
        input = _kit.el('input', 'dq-office-dialog-input');
        input.setAttribute('type', 'number');
        if (field.step != null) {
          input.setAttribute('step', field.step!.replaceAll(',', '.'));
        }
        if (field.min != null) {
          input.setAttribute('min', field.min!.replaceAll(',', '.'));
        }
        if (field.max != null) {
          input.setAttribute('max', field.max!.replaceAll(',', '.'));
        }
        // A apresentação pode ser localizada, mas value/step HTML exigem ponto.
        input.value = field.value.replaceAll(',', '.');
      default:
        input = _kit.el('input', 'dq-office-dialog-input');
        input.setAttribute('type', 'text');
        input.value = field.value;
    }
    if (field.kind == 'combo') {
      final id = 'dq-office-dialog-options-${_comboId++}';
      input.setAttribute('list', id);
      final list = _kit.el('datalist', '')..setAttribute('id', id);
      for (final value in field.options) {
        list.append(_kit.el('option', '')..setAttribute('value', value));
      }
      wrap.append(list);
    }
    if (field.disabled) input.setAttribute('disabled', '');
    input.setAttribute('data-field', field.key);
    input.addEventListener(['number', 'text', 'combo'].contains(field.kind) ? 'input' : 'change',
        (_) => onFieldChanged?.call(field.key));
    _inputs[field.key] = input;
    wrap.append(input);

    if (field.hint != null) {
      final hint = _kit.el('span', 'dq-office-dialog-hint');
      hint.appendText(field.hint!);
      wrap.append(hint);
    }
    return wrap;
  }
}
