import '../model/index.dart';

/// Word distinguishes an absent flag (inherit) from an explicit false flag.
/// Keep the latter with the other preserved run properties, without changing
/// the JSON shape of existing Quill marks.
const officeBooleanRunProperties = <String, String>{
  'bold': 'wordBold',
  'italic': 'wordItalic',
  'underline': 'wordUnderline',
  'strike': 'wordStrike',
};

bool officeInheritedBold(PMNode? block) {
  final style = block?.attrs['style'];
  if (style is Map && style['bold'] is bool) return style['bold'] as bool;
  return block?.type.name == 'heading';
}

bool officeRunFlag(String name, List<Mark> marks, {bool inherited = false}) {
  if (marks.any((mark) => mark.type.name == name)) return true;
  final key = officeBooleanRunProperties[name];
  for (final mark in marks) {
    final attrs = mark.attrs['attrs'];
    if (mark.type.name == 'opaqueAttrs' && attrs is Map && attrs[key] is bool) {
      return attrs[key] as bool;
    }
  }
  return inherited;
}

List<Mark> officeSetRunFlag(
    Schema schema, List<Mark> marks, String name, bool value) {
  final type = schema.marks[name]!;
  final opaqueType = schema.marks['opaqueAttrs'];
  var result = type.removeFromSet(marks);
  if (opaqueType != null) {
    final old = opaqueType.isInSet(result)?.attrs['attrs'];
    final attrs = old is Map
        ? Map<String, dynamic>.from(old)
        : <String, dynamic>{};
    final key = officeBooleanRunProperties[name]!;
    if (value) {
      attrs.remove(key);
    } else {
      attrs[key] = false;
    }
    result = opaqueType.removeFromSet(result);
    if (attrs.isNotEmpty) {
      result = opaqueType.create({'attrs': attrs}).addToSet(result);
    }
  }
  return value ? type.create().addToSet(result) : result;
}
