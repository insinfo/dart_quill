import 'package:dart_quill/src/office/document/docx/reader.dart' show DocxReader;
import 'dart:convert';
import 'dart:typed_data';
import 'package:dart_quill/dart_quill_office.dart' as office;
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/blots/abstract/blot.dart';
import 'package:dart_quill/src/blots/block.dart';
import 'package:dart_quill/src/blots/break.dart';
import 'package:dart_quill/src/blots/cursor.dart';
import 'package:dart_quill/src/blots/inline.dart';
import 'package:dart_quill/src/blots/scroll.dart';
import 'package:dart_quill/src/blots/text.dart';
import 'package:dart_quill/src/core/emitter.dart';
import 'package:dart_quill/src/formats/list.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:dart_quill/src/platform/platform.dart';
import 'package:test/test.dart';
import 'fake_dom.dart';

// Global test adapter - set this once at the start of tests
final testAdapter = FakeDomAdapter();

/// Initialize the fake DOM adapter for testing
/// This swaps out the real HTML DOM with a fake implementation
void initializeFakeDom() {
  domBindings.adapter = testAdapter;
}

/// Normalize HTML by removing newlines and extra spaces
String normalizeHTML(String html) {
  return html.replaceAll(RegExp(r'\r?\n\s*'), '').trim();
}

/// Helper to create RegistryEntry for a blot type
RegistryEntry _createEntry(
    String name, int scope, Blot Function([dynamic]) create,
    {List<String> tagNames = const [], List<String> classNames = const []}) {
  return RegistryEntry(
    blotName: name,
    scope: scope,
    create: create,
    tagNames: tagNames,
    classNames: classNames,
  );
}

/// Create a Registry with default blots and optional custom formats
Registry createRegistry([List<RegistryEntry>? formats]) {
  final registry = Registry();

  // Register custom formats first
  if (formats != null) {
    for (final format in formats) {
      registry.register(format);
    }
  }

  // Register basic blots using testAdapter (FakeDom)
  registry.register(_createEntry(
      'block',
      Scope.BLOCK_BLOT,
      ([value]) => Block(value is DomElement
          ? value
          : testAdapter.document.createElement('p')),
      tagNames: ['P']));

  registry.register(_createEntry(
      'break',
      Scope.INLINE_BLOT,
      ([value]) => Break(value is DomElement
          ? value
          : testAdapter.document.createElement('br')),
      tagNames: ['BR']));

  registry.register(_createEntry(
      'cursor',
      Scope.INLINE_BLOT,
      ([value]) => Cursor(value is DomElement
          ? value
          : testAdapter.document.createElement('span')),
      tagNames: ['SPAN'],
      classNames: ['ql-cursor']));

  // The generic inline wrapper (`<span>`), which upstream's factory registers
  // too: it is what hosts an inline ATTRIBUTOR (color/size/font) when the
  // text has no wrapper yet. Without it `TextBlot.formatAt` throws
  // "Unknown blot inline".
  registry.register(_createEntry(
      'inline',
      Scope.INLINE_BLOT,
      ([value]) => Inline(value is DomElement
          ? value
          : testAdapter.document.createElement('span')),
      tagNames: ['SPAN']));

  registry.register(_createEntry('scroll', Scope.BLOCK_BLOT, ([value]) {
    if (value is! DomElement) throw ArgumentError('Scroll requires DomElement');
    return Scroll(registry, value, emitter: Emitter());
  }, tagNames: ['DIV']));

  registry.register(_createEntry('text', Scope.INLINE_BLOT, ([value]) {
    final text = value is String ? value : '';
    return TextBlot(testAdapter.document.createTextNode(text));
  }));

  registry.register(_createEntry(
      'list-container',
      Scope.BLOCK_BLOT,
      ([value]) => ListContainer(value is DomElement
          ? value
          : testAdapter.document.createElement('ol')),
      tagNames: ['OL', 'UL']));

  registry.register(_createEntry(
      'list',
      Scope.BLOCK_BLOT,
      ([value]) => ListItem(value is DomElement
          ? value
          : testAdapter.document.createElement('li')),
      tagNames: ['LI']));

  return registry;
}

/// Create a Scroll with initial HTML content using FakeDom.
///
/// Port of the upstream factory (`test/unit/__helpers__/factory.ts`): the
/// scroll root is a FRESH `<div>` appended to [container] (the body by
/// default), never the container itself — so two scrolls in one test are
/// independent, exactly as upstream.
Scroll createScroll(String html, {Registry? registry, DomElement? container}) {
  final emitter = Emitter();
  // Always use testAdapter which is FakeDomAdapter
  final doc = testAdapter.document;
  final parent = container ?? doc.body;
  final root = doc.createElement('div');
  parent.append(root);
  root.innerHTML = normalizeHTML(html);
  final resolvedRegistry = registry ?? createRegistry();
  final scroll = Scroll(
    resolvedRegistry,
    root,
    emitter: emitter,
  );
  return scroll;
}

/// Custom matcher for comparing HTML content (innerHTML by default).
///
/// Port of the upstream test helper `toEqualHTML`
/// (`referencias/quilljs/test/unit/__helpers__/expect.ts`): both sides are
/// parsed and re-serialized, `.ql-ui` nodes are dropped and attributes are
/// sorted by name, so only meaningful differences fail.
///
/// The previous version serialized a **whitelist** of attributes, which hid
/// everything else — `data-list`, `rel`, `target`, `style` never showed up,
/// so a wrong element compared equal to a right one.
class EqualHTML extends Matcher {
  EqualHTML(this.expected,
      {this.includeOuterTag = false, this.ignoreAttrs = const []});

  final String expected;
  final bool includeOuterTag;

  /// Attributes dropped from BOTH sides before comparing, like upstream's
  /// `toEqualHTML(html, { ignoreAttrs })` — used for values that are random
  /// by design, such as the table module's `data-row` ids.
  final List<String> ignoreAttrs;

  @override
  bool matches(dynamic item, Map<dynamic, dynamic> matchState) {
    if (item is! DomElement) return false;
    return _getHTML(item, includeOuterTag: includeOuterTag) == _expectedHTML();
  }

  /// Parses the expectation with the same DOM the editor uses, then
  /// serializes it through the same writer — upstream does exactly this by
  /// assigning `innerHTML` on a scratch `<div>`.
  String _expectedHTML() {
    final holder = testAdapter.document.createElement('div');
    if (holder is FakeDomElement) {
      holder.innerHTML = normalizeHTML(expected);
    }
    return _getHTML(holder);
  }

  @override
  Description describe(Description description) {
    return description.add('HTML equals ').addDescriptionOf(_expectedHTML());
  }

  @override
  Description describeMismatch(dynamic item, Description mismatchDescription,
      Map<dynamic, dynamic> matchState, bool verbose) {
    if (item is! DomElement) {
      return mismatchDescription.add('is not a DomElement');
    }

    final actual = _getHTML(item, includeOuterTag: includeOuterTag);
    return mismatchDescription.add('has HTML ').addDescriptionOf(actual);
  }

  String _getHTML(DomElement element, {bool includeOuterTag = false}) {
    final buffer = StringBuffer();
    if (includeOuterTag) {
      _buildHTML(element, buffer);
    } else {
      // innerHTML only - children without the outer tag
      for (final child in element.childNodes) {
        _buildHTML(child, buffer);
      }
    }
    return buffer.toString();
  }

  void _buildHTML(DomNode node, StringBuffer buffer) {
    if (node is DomText) {
      buffer.write(node.data);
      return;
    }
    if (node is! DomElement) return;
    // Upstream's helper deletes every `.ql-ui` node before comparing: they
    // are editor chrome (the checklist/list marker), not document content.
    if (node.classes.contains('ql-ui')) return;

    final tagName = node.tagName.toLowerCase();
    buffer.write('<$tagName');

    // ALL attributes, sorted by name — upstream sorts both sides so the
    // comparison never depends on insertion order.
    final names = node.attributeNames.toList()..sort();
    for (final name in names) {
      if (ignoreAttrs.contains(name)) continue;
      final value = node.getAttribute(name);
      if (value == null) continue;
      buffer.write(' $name="$value"');
    }

    buffer.write('>');

    const voidElements = [
      'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', //
      'link', 'meta', 'source', 'track', 'wbr',
    ];
    if (voidElements.contains(tagName)) return;

    for (final child in node.childNodes) {
      _buildHTML(child, buffer);
    }
    buffer.write('</$tagName>');
  }
}

/// The string form of the upstream `toEqualHTML`: both sides are parsed with
/// the same DOM and re-serialized, so indentation and attribute order in the
/// expectation are irrelevant. Used where the subject is an HTML *string*
/// (e.g. `Editor.getHTML`) rather than a live element.
void expectHtmlStringEquals(String actual, String expected) {
  final holder = testAdapter.document.createElement('div');
  if (holder is FakeDomElement) {
    holder.innerHTML = normalizeHTML(actual);
  }
  expect(holder, EqualHTML(expected));
}

/// Extension to add toEqualHTML matcher to test API
extension HtmlMatchers on DomElement {
  Matcher toEqualHTML(String expected) => EqualHTML(expected);
}

/// Expect that a DomElement's innerHTML equals the expected HTML (default behavior)
void expectHTML(DomElement element, String expected,
    {bool includeOuterTag = false, List<String> ignoreAttrs = const []}) {
  expect(
      element,
      EqualHTML(expected,
          includeOuterTag: includeOuterTag, ignoreAttrs: ignoreAttrs));
}

/// Fixture OOXML sintética com a estrutura de um sumário do Word.
/// Não é uma captura/exportação certificada pelo aplicativo nativo.
Uint8List tocContentControlFixture(
    {String extraProperties = '',
    String titleStyle = 'TOCHeading',
    bool trailingParagraph = false,
    bool customTocStyles = false}) {
  final schema = office.officeQuillSchema();
  final bytes = office.OfficeDocxCodec(schema: schema).exportDocument(schema
      .node('doc', null, office.Fragment.from([schema.node('paragraph')])));
  final archive = ZipArchive.decodeBytes(bytes);
  final original = archive.readString('word/document.xml')!;
  final body = '''<w:sdt><w:sdtPr><w:alias w:val="Sumário do Word"/>
<w:tag w:val="preservar-metadados"/><w:id w:val="4242"/>
<w:docPartObj><w:docPartGallery w:val="Table of Contents"/><w:docPartUnique/></w:docPartObj>$extraProperties</w:sdtPr>
<w:sdtEndPr><w:rPr><w:lang w:val="pt-BR"/></w:rPr></w:sdtEndPr><w:sdtContent>
<w:p><w:pPr><w:pStyle w:val="$titleStyle"/></w:pPr><w:r><w:t>Sumário</w:t></w:r></w:p>
<w:p><w:pPr><w:pStyle w:val="TOC1"/><w:tabs><w:tab w:val="right" w:leader="dot" w:pos="9000"/></w:tabs></w:pPr>
<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> TOC \\o "1-3" \\h \\z \\u </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r>
<w:hyperlink w:anchor="_TocNative42"><w:r><w:t>Título original</w:t><w:tab/></w:r>
<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText> PAGEREF _TocNative42 \\h </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>2</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:hyperlink></w:p>
<w:p><w:pPr><w:pStyle w:val="TOC2"/><w:tabs><w:tab w:val="right" w:leader="dot" w:pos="9000"/></w:tabs></w:pPr>
<w:hyperlink w:anchor="_TocNative43"><w:r><w:t>Detalhes</w:t><w:tab/></w:r>
<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText> PAGEREF _TocNative43 \\h </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>3</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:hyperlink>
<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>${trailingParagraph ? '<w:p/>' : ''}</w:sdtContent></w:sdt>
<w:p><w:pPr><w:pStyle w:val="Heading1"/><w:pageBreakBefore/></w:pPr><w:bookmarkStart w:id="42" w:name="_TocNative42"/><w:r><w:t>Título original</w:t></w:r><w:bookmarkEnd w:id="42"/></w:p>
<w:p><w:pPr><w:pStyle w:val="Heading2"/><w:pageBreakBefore/></w:pPr><w:bookmarkStart w:id="43" w:name="_TocNative43"/><w:r><w:t>Detalhes</w:t></w:r><w:bookmarkEnd w:id="43"/></w:p>
<w:customXml w:element="nao-alterar"><w:p><w:r><w:t>XML opaco preservado</w:t></w:r></w:p></w:customXml>''';
  if (customTocStyles) {
    final styles = archive.readString('word/styles.xml')!;
    const tocStyles =
        '''<w:style w:type="paragraph" w:styleId="Sumrio1"><w:name w:val="toc 1"/><w:basedOn w:val="Normal"/>
<w:pPr><w:spacing w:before="120" w:after="60"/><w:ind w:left="180"/></w:pPr><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="28"/><w:b/><w:color w:val="7030A0"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="IndiceDetalhes"><w:name w:val="Sumário 2"/><w:basedOn w:val="Normal"/>
<w:pPr><w:spacing w:before="0" w:after="90" w:line="360" w:lineRule="auto"/><w:ind w:left="540"/></w:pPr><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="22"/><w:i/><w:color w:val="008040"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="TOC3"><w:name w:val="toc 3"/><w:basedOn w:val="Normal"/>
<w:pPr><w:ind w:left="900"/><w:spacing w:after="30"/></w:pPr><w:rPr><w:sz w:val="20"/><w:u w:val="single"/><w:color w:val="0070C0"/></w:rPr></w:style>''';
    archive.setFile(
        'word/styles.xml',
        utf8.encode(styles.replaceFirst('</w:styles>',
            '${tocStyles.replaceAll(RegExp(r'>\s+<'), '><')}</w:styles>')));
  }
  final content = customTocStyles
      ? body
          .replaceAll('w:val="TOC1"', 'w:val="Sumrio1"')
          .replaceAll('w:val="TOC2"', 'w:val="IndiceDetalhes"')
      : body;
  archive.setFile(
      'word/document.xml',
      utf8.encode(original.replaceFirst(
          '<w:p/>', content.replaceAll(RegExp(r'>\s+<'), '><'))));
  return archive.encode();
}

/// Resets a hanging indent from a base style, including inside a table.
Uint8List paragraphIndentOverrideFixture() {
    final source = DocxReader.createEmpty();
    source.package.setPartString('word/styles.xml', '''<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
      <w:style w:type="paragraph" w:styleId="Pendente"><w:name w:val="Pendente"/><w:basedOn w:val="Normal"/><w:pPr><w:ind w:left="788" w:right="120" w:hanging="431"/></w:pPr></w:style>
      <w:style w:type="paragraph" w:styleId="SemPendente"><w:name w:val="Sem pendente"/><w:basedOn w:val="Pendente"/><w:pPr><w:ind w:firstLine="0"/></w:pPr></w:style>
      <w:style w:type="paragraph" w:styleId="Primeira"><w:name w:val="Primeira"/><w:pPr><w:ind w:firstLine="500"/></w:pPr></w:style>
    </w:styles>''');
    source.package.setPartString('word/document.xml', '''<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
      <w:p><w:pPr><w:pStyle w:val="SemPendente"/></w:pPr><w:r><w:t>Derivado</w:t></w:r></w:p>
      <w:p><w:pPr><w:pStyle w:val="Pendente"/><w:ind w:left="0" w:firstLine="200"/></w:pPr><w:r><w:t>Primeira linha</w:t></w:r></w:p>
      <w:p><w:pPr><w:pStyle w:val="Primeira"/><w:ind w:hanging="0"/></w:pPr><w:r><w:t>Sem primeira linha</w:t></w:r></w:p>
      <w:tbl><w:tblPr><w:tblW w:w="3000" w:type="dxa"/></w:tblPr><w:tblGrid><w:gridCol w:w="3000"/></w:tblGrid><w:tr><w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/></w:tcPr><w:p><w:pPr><w:pStyle w:val="Pendente"/><w:ind w:left="0" w:firstLine="0"/></w:pPr><w:r><w:t>Texto dentro da célula</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
      <w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:bottom="1440" w:left="1440" w:right="1440"/></w:sectPr>
    </w:body></w:document>''');
  return source.package.save();
}
