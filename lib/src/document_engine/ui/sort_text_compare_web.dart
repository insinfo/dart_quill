import 'dart:js_interop';

@JS('Intl.Collator')
extension type _Collator._(JSObject _) implements JSObject {
  external factory _Collator(JSString locale, JSObject options);
  external JSFunction get compare;
}

int Function(String, String) officeTextComparator(
    String locale, bool caseSensitive) {
  final collator = _Collator(
      locale.toJS,
      {
        'sensitivity': caseSensitive ? 'variant' : 'accent',
        'numeric': false,
      }.jsify() as JSObject);
  return (a, b) =>
      (collator.compare.callAsFunction(null, a.toJS, b.toJS) as JSNumber)
          .toDartDouble
          .sign
          .toInt();
}
