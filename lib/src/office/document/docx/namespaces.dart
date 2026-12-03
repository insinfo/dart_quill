import '../../ce_xml.dart';

const wordprocessingNamespace =
    'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _compatibilityNamespace =
    'http://schemas.openxmlformats.org/markup-compatibility/2006';

/// Supplies the canonical names expected by the Word model, without changing
/// the stored OPC bytes. Namespace aliases remain declared for opaque values.
/// Ordinary Word XML takes the fast path and is returned verbatim.
String normalizeWordprocessingNamespaces(String source) {
  final declarations = RegExp(r'''xmlns(?::([^\s=]+))?\s*=\s*(["'])(.*?)\2''');
  final bindings = declarations.allMatches(source).toList();
  if (!bindings.any((m) =>
      (m[3] == wordprocessingNamespace && m[1] != 'w') ||
      (m[1] == 'w' && m[3] != wordprocessingNamespace))) {
    return source;
  }
  final document = XmlDocument.parse(source);
  final reserved = {
    for (final m in bindings)
      if (m[1] != null) m[1]!
  };
  final foreignPrefixes = <String, String>{};
  String foreignPrefix(String uri) => foreignPrefixes.putIfAbsent(uri, () {
        var index = 1;
        while (reserved.contains('wordNs$index')) {
          index++;
        }
        final prefix = 'wordNs$index';
        reserved.add(prefix);
        return prefix;
      });
  var usesWord = false;
  void visit(XmlElement element, Map<String, String> inherited) {
    final scope = Map<String, String>.from(inherited);
    for (final attr in element.attributes) {
      if (attr.qname == 'xmlns') scope[''] = attr.value;
      if (attr.prefix == 'xmlns') scope[attr.localName] = attr.value;
    }
    String name(String qname, {bool attribute = false}) {
      final prefix = XmlNameUtil.prefix(qname) ?? '';
      if (attribute && prefix.isEmpty) return qname;
      final uri = scope[prefix];
      if (uri == wordprocessingNamespace) {
        usesWord = true;
        return 'w:${XmlNameUtil.localName(qname)}';
      }
      if (prefix == 'w' && uri != null) {
        return '${foreignPrefix(uri)}:${XmlNameUtil.localName(qname)}';
      }
      return qname;
    }

    final elementUri = scope[element.prefix ?? ''];
    element.qname = name(element.qname);
    for (final attr in element.attributes) {
      if (attr.qname == 'xmlns:w' && attr.value != wordprocessingNamespace) {
        attr.qname = 'xmlns:${foreignPrefix(attr.value)}';
        continue;
      }
      if (attr.qname == 'xmlns' || attr.prefix == 'xmlns') continue;
      final attrUri = scope[attr.prefix];
      // MCE values are namespace-prefix/QName lists. Retained aliases stay
      // valid; only a conflicting original "w" binding needs relocation.
      final prefixList = (attrUri == _compatibilityNamespace &&
              const {
                'Ignorable',
                'MustUnderstand',
                'ProcessContent',
                'PreserveElements',
                'PreserveAttributes'
              }.contains(attr.localName)) ||
          (elementUri == _compatibilityNamespace && attr.qname == 'Requires');
      if (prefixList &&
          scope['w'] != null &&
          scope['w'] != wordprocessingNamespace) {
        final replacement = foreignPrefix(scope['w']!);
        attr.value = attr.value.replaceAllMapped(
            RegExp(r'(?<!\S)w(?=[:\s]|$)'), (_) => replacement);
      }
      attr.qname = name(attr.qname, attribute: true);
    }
    for (final child in element.childElements) {
      visit(child, scope);
    }
  }

  visit(document.rootElement, const {});
  if (usesWord)
    document.rootElement.setAttribute('xmlns:w', wordprocessingNamespace);
  // Bind relocated foreign prefixes at the root, including scopes that used
  // the same original prefix for different namespace URIs.
  for (final entry in foreignPrefixes.entries) {
    document.rootElement.setAttribute('xmlns:${entry.value}', entry.key);
  }
  return document.toXmlString();
}

/// Finds the body boundary without treating comments/CDATA as markup. Body
/// attributes and an empty self-closing body are legal in Word documents.
(String, String) wordDocumentBodyEnvelope(String source) {
  final tags = RegExp(
      r'''<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<(?:[^"'<>]|"[^"]*"|'[^']*')*>''');
  RegExpMatch? opening;
  for (final match in tags.allMatches(source)) {
    final tag = match[0]!;
    if (opening == null && RegExp(r'^<w:body(?=[\s/>])').hasMatch(tag)) {
      if (tag.endsWith('/>')) {
        return (
          '${source.substring(0, match.end - 2)}>',
          '</w:body>${source.substring(match.end)}'
        );
      }
      opening = match;
    } else if (opening != null && RegExp(r'^</w:body\s*>$').hasMatch(tag)) {
      return (source.substring(0, opening.end), source.substring(match.start));
    }
  }
  throw const FormatException(
      'document.xml sem corpo WordprocessingML válido.');
}
