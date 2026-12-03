import 'package:web/web.dart' as web;
import '../../../platform/dom.dart';

void insertDialogText(
    DomElement input, String text, int caretBack, String prefix) {
  final native = input.identityKey as web.HTMLInputElement;
  final start = native.selectionStart ?? native.value.length;
  final end = native.selectionEnd ?? start;
  final replacement = native.value.replaceRange(start, end, text);
  final extra = replacement.startsWith(prefix) ? '' : prefix;
  native.value = '$extra$replacement';
  final caret = extra.length + start + text.length - caretBack;
  native.setSelectionRange(caret, caret);
}
