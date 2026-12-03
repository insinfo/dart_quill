/// Inserir → Texto → "Data e Hora", como no Word em Português (Brasil).
///
/// A lista mostra a data/hora ATUAL em cada formato disponível. Sem
/// "Atualizar automaticamente" o OK insere texto puro com as marcas do
/// cursor; com a caixa, insere o campo `DATE \@ "<formato>"` (ou `TIME`)
/// com o texto como resultado em cache — ver [officeInsertDateTime].
library;

import '../../../platform/dom.dart';
import '../controller.dart';
import '../insert_fields.dart';
import 'dialog.dart';

/// Idiomas oferecidos pelo diálogo (o formatador é pt-BR).
const officeDateTimeLanguages = ['Português (Brasil)'];

// A escolha da última inserção vale para a próxima, como no Word.
String _lastPicture = officeDateTimeFormats.first;
bool _lastUpdate = false;

/// Abre o diálogo "Data e Hora". [clock] existe para os testes.
void openDateTimeDialog(OfficeWordController c, {DateTime Function()? clock}) {
  final now = clock ?? DateTime.now;
  c.syncSelection();
  final opened = now();
  final samples = [
    for (final picture in officeDateTimeFormats)
      officeFormatWordDate(opened, picture),
  ];
  final initial = officeDateTimeFormats.contains(_lastPicture)
      ? _lastPicture
      : officeDateTimeFormats.first;

  /// O valor do `<select>` é a imagem; sem a lista refeita (DOM sem
  /// `querySelector`), é o texto de exemplo — os dois voltam à imagem.
  String pictureOf(String value) {
    if (officeDateTimeFormats.contains(value)) return value;
    final index = samples.indexOf(value);
    return index < 0 ? initial : officeDateTimeFormats[index];
  }

  late final OfficeDialog dialog;
  dialog = OfficeDialog(
    controller: c,
    title: 'Data e Hora',
    initialField: 'format',
    fields: [
      OfficeDialogField(
        key: 'format',
        label: 'Formatos disponíveis:',
        kind: 'select',
        options: samples,
        value: samples[officeDateTimeFormats.indexOf(initial)],
      ),
      OfficeDialogField(
        key: 'language',
        label: 'Idioma:',
        kind: 'select',
        options: officeDateTimeLanguages,
        value: officeDateTimeLanguages.first,
      ),
      OfficeDialogField(
        key: 'update',
        label: 'Atualizar automaticamente',
        kind: 'check',
        value: '$_lastUpdate',
      ),
    ],
    onApply: (values) {
      final picture = pictureOf(values['format'] ?? '');
      final update = values['update'] == 'true';
      _lastPicture = picture;
      _lastUpdate = update;
      officeInsertDateTime(c, picture, update: update, now: now());
    },
  );
  dialog.open();

  // Enfeite do Word: a lista é uma caixa de listagem (não um combo), cada
  // item tem a IMAGEM como valor e o duplo clique confirma.
  final root = c.hostElement.querySelector('[role="dialog"]');
  if (root == null) return;
  root.classes.add('dq-office-datetime-dialog');
  final select = root.querySelector('[data-field="format"]');
  if (select == null) return;
  officeDialogMakeListBox(
      c,
      select,
      [
        for (var i = 0; i < samples.length; i++)
          (value: officeDateTimeFormats[i], label: samples[i]),
      ],
      initial,
      size: 12);
  select.addEventListener('dblclick',
      (_) => root.querySelector('.dq-office-dialog-primary')?.click());
}

/// Transforma o `<select>` de um [OfficeDialog] numa caixa de listagem do
/// Word: [size] linhas visíveis, ocupando a largura do diálogo, com
/// [options] (valor, rótulo) e [selected] escolhido.
void officeDialogMakeListBox(
  OfficeWordController c,
  DomElement select,
  List<({String value, String label})> options,
  String selected, {
  int size = 8,
}) {
  officeDialogSetOptions(c, select, options, selected);
  select.setAttribute('size', '$size');
  final wrap = select.parentNode;
  if (wrap is DomElement) wrap.classes.add('dq-office-dialog-listfield');
}

/// Refaz as opções de um `<select>` do diálogo.
void officeDialogSetOptions(
  OfficeWordController c,
  DomElement select,
  List<({String value, String label})> options,
  String selected,
) {
  while (select.firstChild != null) {
    select.firstChild!.remove();
  }
  final kit = OfficeDomKit(c.adapter);
  for (final option in options) {
    final item = kit.el('option', '');
    item.setAttribute('value', option.value);
    if (option.value == selected) item.setAttribute('selected', 'selected');
    item.appendText(option.label);
    select.append(item);
  }
  select.value = selected;
}
