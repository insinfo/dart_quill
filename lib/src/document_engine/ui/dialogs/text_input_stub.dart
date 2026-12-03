import '../../../platform/dom.dart';

void insertDialogText(
    DomElement input, String text, int caretBack, String prefix) {
  input.value += text;
  if (!input.value.startsWith(prefix)) input.value = '$prefix${input.value}';
}
