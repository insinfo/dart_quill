/// Inserir → Texto → "Campo" — o diálogo Campo do Word, simplificado.
///
/// À esquerda, as categorias e os nomes de campo; ao lado, a descrição e as
/// propriedades do campo escolhido (formato de data para os de data; caixa
/// ou numeração `\*` para os demais) e "Preservar formatação durante
/// atualizações" (`\* MERGEFORMAT`). A caixa "Códigos de campo" mostra a
/// instrução montada e é EDITÁVEL: quem souber a sintaxe digita direto, e o
/// que estiver nela é o que o OK insere ([officeInsertField]).
library;

import '../../../platform/dom.dart';
import '../controller.dart';
import '../insert_fields.dart';
import 'date_time_dialog.dart'
    show officeDialogMakeListBox, officeDialogSetOptions;
import 'dialog.dart';

const officeFieldAllCategories = '(Todas)';

/// Formatos `\*` de caixa: (código, rótulo do Word pt-BR).
const officeFieldTextFormats = [
  (value: '', label: '(nenhum)'),
  (value: 'Upper', label: 'Maiúsculas'),
  (value: 'Lower', label: 'Minúsculas'),
  (value: 'FirstCap', label: 'Primeira letra maiúscula'),
  (value: 'Caps', label: 'Iniciais Maiúsculas'),
];

/// Formatos `\*` de numeração: (código, rótulo do Word pt-BR).
const officeFieldNumberFormats = [
  (value: '', label: '(nenhum)'),
  (value: 'ARABIC', label: '1, 2, 3, ...'),
  (value: 'alphabetic', label: 'a, b, c, ...'),
  (value: 'ALPHABETIC', label: 'A, B, C, ...'),
  (value: 'roman', label: 'i, ii, iii, ...'),
  (value: 'ROMAN', label: 'I, II, III, ...'),
];

List<OfficeFieldDefinition> _fieldsOf(String category) => [
      for (final field in officeFieldCatalog)
        if (category == officeFieldAllCategories || field.category == category)
          field,
    ]..sort((a, b) => a.name.compareTo(b.name));

List<({String value, String label})> _formatsOf(OfficeFieldKind kind) =>
    switch (kind) {
      OfficeFieldKind.number => officeFieldNumberFormats,
      _ => officeFieldTextFormats,
    };

/// Monta a instrução como o diálogo do Word: `NOME [\@ "imagem" | \* fmt]
/// [\* MERGEFORMAT]`.
String officeComposeFieldCode(String name,
    {String datePicture = '', String format = '', bool preserve = true}) {
  final definition = officeFieldDefinition(name);
  final parts = [name.toUpperCase()];
  if (definition?.kind == OfficeFieldKind.date) {
    if (datePicture.trim().isNotEmpty) parts.add('\\@ "${datePicture.trim()}"');
  } else if (format.isNotEmpty) {
    parts.add('\\* $format');
  }
  if (preserve) parts.add('\\* MERGEFORMAT');
  return parts.join(' ');
}

/// Abre o diálogo "Campo". [clock] existe para os testes.
void openFieldDialog(OfficeWordController c,
    {String initialField = 'DATE', DateTime Function()? clock}) {
  final now = clock ?? DateTime.now;
  c.syncSelection();
  var category = officeFieldAllCategories;
  var definition =
      officeFieldDefinition(initialField) ?? officeFieldCatalog.first;
  final initialPicture = officeDateTimeFormats.first;

  String preview(String code) {
    final result = officeFieldResult(c, code, now: now());
    if (result == null) return '(calculado ao atualizar o campo no Word)';
    return result.isEmpty ? '(vazio)' : result;
  }

  final initialCode = officeComposeFieldCode(definition.name,
      datePicture:
          definition.kind == OfficeFieldKind.date ? initialPicture : '');

  late final OfficeDialog dialog;
  DomElement? root;

  DomElement? input(String key) => root?.querySelector('[data-field="$key"]');

  void showField(String key, bool visible) {
    final wrap = input(key)?.parentNode;
    if (wrap is DomElement) {
      wrap.setAttribute('style', visible ? '' : 'display:none;');
    }
    dialog.setFieldDisabled(key, !visible);
  }

  /// Código do formato selecionado — o `<select>` refeito guarda o código;
  /// sem ele, guarda o rótulo.
  String formatCode() {
    final value = dialog.fieldValue('format') ?? '';
    for (final format in _formatsOf(definition.kind)) {
      if (format.value == value || format.label == value) return format.value;
    }
    return '';
  }

  void recompose() {
    final code = officeComposeFieldCode(
      definition.name,
      datePicture: dialog.fieldValue('datePicture') ?? '',
      format: formatCode(),
      preserve: dialog.fieldValue('preserve') == 'true',
    );
    dialog.setFieldValue('code', code);
    dialog.setFieldValue('preview', preview(code));
  }

  void selectField(OfficeFieldDefinition next) {
    definition = next;
    dialog.setFieldValue('description', next.description);
    final isDate = next.kind == OfficeFieldKind.date;
    showField('datePicture', isDate);
    showField('format', !isDate);
    final select = input('format');
    if (select != null) {
      officeDialogSetOptions(c, select, _formatsOf(next.kind), '');
    }
    if (isDate) {
      final current = dialog.fieldValue('datePicture') ?? '';
      if (current.trim().isEmpty) {
        dialog.setFieldValue('datePicture', initialPicture);
      }
    }
    recompose();
  }

  void refillNames() {
    final fields = _fieldsOf(category);
    if (fields.isEmpty) return;
    final keep = fields.any((field) => field.name == definition.name);
    final selected = keep ? definition : fields.first;
    final select = input('name');
    if (select != null) {
      officeDialogSetOptions(
          c,
          select,
          [for (final field in fields) (value: field.name, label: field.name)],
          selected.name);
    }
    if (!keep) selectField(selected);
  }

  dialog = OfficeDialog(
    controller: c,
    title: 'Campo',
    initialField: 'name',
    fields: [
      OfficeDialogField(
        key: 'category',
        label: 'Categorias:',
        kind: 'select',
        options: [officeFieldAllCategories, ...officeFieldCategories],
        value: category,
      ),
      OfficeDialogField(
        key: 'name',
        label: 'Nomes de campo:',
        kind: 'select',
        options: [for (final field in _fieldsOf(category)) field.name],
        value: definition.name,
      ),
      OfficeDialogField(
        key: 'description',
        label: 'Descrição:',
        kind: 'statistic',
        value: definition.description,
      ),
      OfficeDialogField(
        key: 'datePicture',
        label: 'Formatos de data:',
        kind: 'combo',
        options: officeDateTimeFormats,
        value: definition.kind == OfficeFieldKind.date ? initialPicture : '',
        hint: 'd dia, M mês, yyyy ano, HH:mm:ss hora; texto entre aspas '
            'simples',
      ),
      OfficeDialogField(
        key: 'format',
        label: 'Formato:',
        kind: 'select',
        options: [
          for (final format in _formatsOf(definition.kind)) format.label
        ],
        value: '(nenhum)',
      ),
      const OfficeDialogField(
        key: 'preserve',
        label: 'Preservar formatação durante atualizações',
        kind: 'check',
        value: 'true',
      ),
      OfficeDialogField(
        key: 'code',
        label: 'Códigos de campo:',
        kind: 'text',
        value: initialCode,
        hint: r'Ex.: DATE \@ "dd/MM/yyyy"  ·  PAGE \* ROMAN  ·  '
            r'AUTHOR \* Upper',
      ),
      OfficeDialogField(
        key: 'preview',
        label: 'Visualização:',
        kind: 'statistic',
        value: preview(initialCode),
      ),
    ],
    onFieldChanged: (key) {
      switch (key) {
        case 'category':
          category = dialog.fieldValue('category') ?? officeFieldAllCategories;
          refillNames();
        case 'name':
          final next = officeFieldDefinition(dialog.fieldValue('name') ?? '');
          if (next != null) selectField(next);
        case 'datePicture' || 'format' || 'preserve':
          recompose();
        case 'code':
          // O usuário digitou a instrução: ela manda; só a prévia acompanha.
          dialog.setFieldValue(
              'preview', preview(dialog.fieldValue('code') ?? ''));
      }
    },
    validate: (values) => (values['code'] ?? '').trim().isEmpty
        ? 'Digite os códigos de campo ou escolha um campo na lista.'
        : null,
    onApply: (values) => officeInsertField(c, values['code']!, now: now()),
  );
  dialog.open();

  root = c.hostElement.querySelector('[role="dialog"]');
  if (root == null) return;
  root.classes.add('dq-office-field-dialog');
  final names = input('name');
  if (names != null) {
    officeDialogMakeListBox(
        c,
        names,
        [
          for (final field in _fieldsOf(category))
            (value: field.name, label: field.name)
        ],
        definition.name,
        size: 10);
    names.addEventListener('dblclick',
        (_) => root?.querySelector('.dq-office-dialog-primary')?.click());
  }
  final code = input('code');
  final codeWrap = code?.parentNode;
  if (codeWrap is DomElement)
    codeWrap.classes.add('dq-office-dialog-codefield');
  selectField(definition);
}
