import 'dart:convert';
import 'dart:typed_data';

import '../../ce_opc.dart';
import '../../ce_xml.dart';
import '../../ce_zip.dart';

import 'drawing_ml.dart';
import 'model.dart';
import 'namespaces.dart';
import 'numbering.dart';
import 'styles.dart';

/// Resultado da leitura de um .docx (roteiro_editor_profissional, F2.1).
class DocxFile {
  final OpcPackage package;
  final WpDocumentModel document;
  final WpStyleSheet styles;
  final WpNumbering numbering;
  final WpSettings settings;

  /// Nome da parte principal (normalmente `word/document.xml`).
  final String mainPartName;

  /// Envelope até (e incluindo) a abertura de `w:body`. Prefixos alternativos
  /// são normalizados apenas na visão de leitura; o pacote original é retido.
  final String documentBodyPrefix;

  /// Envelope a partir de `</w:body>`, na mesma visão de leitura.
  final String documentBodySuffix;

  /// Headers/footers da seção única do corpus, por tipo (default/first/even).
  final Map<String, WpHeaderFooter> headersByType;
  final Map<String, WpHeaderFooter> footersByType;

  /// Notas de fidelidade: qnames preservados-sem-mapeamento e avisos.
  final List<String> fidelityNotes;

  /// Tema de cores do pacote (`word/theme/theme1.xml`).
  final DrawingTheme theme;

  DocxFile({
    this.theme = DrawingTheme.office,
    required this.package,
    required this.document,
    required this.styles,
    required this.numbering,
    required this.settings,
    required this.mainPartName,
    required this.documentBodyPrefix,
    required this.documentBodySuffix,
    required this.headersByType,
    required this.footersByType,
    required this.fidelityNotes,
  });

  /// Bytes de uma imagem referenciada por `r:embed` a partir de uma parte.
  Uint8List? imageBytes(String relId, {String fromPart = 'word/document.xml'}) {
    final rel = package.relationshipsFor(fromPart).byId(relId);
    if (rel == null || rel.isExternal) return null;
    return package.partBytes(package.resolveTarget(fromPart, rel.target));
  }

  /// Content type de uma imagem referenciada por `r:embed`.
  String? imageContentType(String relId,
      {String fromPart = 'word/document.xml'}) {
    final rel = package.relationshipsFor(fromPart).byId(relId);
    if (rel == null || rel.isExternal) return null;
    return package.contentTypeOf(package.resolveTarget(fromPart, rel.target));
  }

  /// URL de um hyperlink externo (`r:id`) de uma parte.
  String? hyperlinkUrl(String relId, {String fromPart = 'word/document.xml'}) {
    final rel = package.relationshipsFor(fromPart).byId(relId);
    return rel != null && rel.isExternal ? rel.target : null;
  }
}

String _buildWordDefaultStyles() {
  const List<int> sizes = <int>[32, 26, 24, 22, 22, 22];
  const List<String> colors = <String>[
    '2F5496',
    '2F5496',
    '1F4E79',
    '2F5496',
    '2F5496',
    '1F4E79'
  ];
  final StringBuffer styles =
      StringBuffer('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr/></w:pPrDefault></w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>''');
  for (int index = 0; index < 6; index++) {
    final int number = index + 1;
    styles.write('''
  <w:style w:type="paragraph" w:styleId="Heading$number">
    <w:name w:val="heading $number"/><w:aliases w:val="Título $number"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:uiPriority w:val="${9 + index}"/><w:qFormat/>
    <w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before="${number <= 2 ? 240 : 120}" w:after="0"/><w:outlineLvl w:val="$index"/></w:pPr>
    <w:rPr><w:rFonts w:ascii="Calibri Light" w:hAnsi="Calibri Light"/><w:color w:val="${colors[index]}"/><w:sz w:val="${sizes[index]}"/><w:szCs w:val="${sizes[index]}"/></w:rPr>
  </w:style>''');
  }
  styles.write('\n</w:styles>');
  return styles.toString();
}

/// Reader DOCX → modelo tipado.
class DocxReader {
  final List<String> _notes = [];
  final bool _captureSourceXml;
  final bool _expandTocControls;
  var _tocControlOrdinal = 0;

  /// Tema do pacote: resolve os `schemeClr` das autoformas e do WordArt.
  DrawingTheme _theme = DrawingTheme.office;

  void _loadTheme(OpcPackage package, String mainPart) {
    final rel = package.relationshipsFor(mainPart).firstOfType(RelType.theme);
    final name = rel == null
        ? 'word/theme/theme1.xml'
        : package.resolveTarget(mainPart, rel.target);
    _theme = DrawingTheme.parse(package.partString(name));
  }
  final Map<String, int>? _timings;

  DocxReader._({
    required bool captureSourceXml,
    required bool expandTocControls,
    Map<String, int>? timings,
  })  : _captureSourceXml = captureSourceXml,
        _expandTocControls = expandTocControls,
        _timings = timings;

  /// [timings] is an opt-in diagnostic sink, in microseconds. Production
  /// callers pay no stopwatch/logging cost when it is omitted.
  static DocxFile read(
    Uint8List bytes, {
    bool captureSourceXml = true,
    bool expandTocControls = false,
    Map<String, int>? timings,
  }) {
    final watch = timings == null ? null : (Stopwatch()..start());
    final file = DocxReader._(
      captureSourceXml: captureSourceXml,
      expandTocControls: expandTocControls,
      timings: timings,
    )._read(bytes);
    if (watch != null) {
      watch.stop();
      timings!['totalUs'] = watch.elapsedMicroseconds;
    }
    return file;
  }

  /// Os blocos de uma "história" avulsa do pacote — o cabeçalho de uma seção
  /// intermediária, uma nota de rodapé — com o MESMO parser do corpo.
  ///
  /// [parent] é o elemento que contém os blocos (`w:hdr`, `w:ftr`,
  /// `w:footnote`). Avisos de fidelidade vão para [notes].
  static List<WpBlock> parseStoryBlocks(
    XmlElement parent, {
    bool captureSourceXml = true,
    List<String>? notes,
  }) {
    final reader = DocxReader._(
      captureSourceXml: captureSourceXml,
      expandTocControls: false,
    );
    final blocks = reader._parseBlocks(parent);
    notes?.addAll(reader._notes);
    return blocks;
  }

  /// Variante cooperativa para a thread principal do browser.
  ///
  /// Cada parser continua sendo exatamente o mesmo do caminho síncrono, mas
  /// ZIP, XML principal, body, estilos, numeração, settings e regiões ficam em
  /// tarefas separadas. Isso evita somar todos os custos num único long task;
  /// [read] permanece a API de baixa latência para VM e persistência.
  static Future<DocxFile> readAsync(
    Uint8List bytes, {
    bool captureSourceXml = true,
    bool expandTocControls = false,
    Map<String, int>? timings,
  }) async {
    final watch = timings == null ? null : (Stopwatch()..start());
    final file = await DocxReader._(
      captureSourceXml: captureSourceXml,
      expandTocControls: expandTocControls,
      timings: timings,
    )._readAsync(bytes);
    if (watch != null) {
      watch.stop();
      timings!['totalUs'] = watch.elapsedMicroseconds;
    }
    return file;
  }

  T _measure<T>(String name, T Function() operation) {
    final timings = _timings;
    if (timings == null) return operation();
    final watch = Stopwatch()..start();
    final result = operation();
    watch.stop();
    timings[name] = watch.elapsedMicroseconds;
    return result;
  }

  Future<T> _measureAsync<T>(
      String name, Future<T> Function() operation) async {
    final timings = _timings;
    if (timings == null) return operation();
    final watch = Stopwatch()..start();
    final result = await operation();
    watch.stop();
    timings[name] = watch.elapsedMicroseconds;
    return result;
  }

  /// Cria um DOCX mínimo e válido para exportar documentos iniciados no
  /// editor, sem exigir que o usuário tenha aberto previamente um template.
  static DocxFile createEmpty({String? stylesXml}) {
    final ZipArchive archive = ZipArchive()
      ..setFile('[Content_Types].xml',
          utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>'''))
      ..setFile('_rels/.rels',
          utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>'''))
      ..setFile('word/document.xml',
          utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body><w:p/><w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body>
</w:document>'''));
    archive
      ..setFile('word/_rels/document.xml.rels',
          utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>'''))
      ..setFile('word/styles.xml',
          utf8.encode(stylesXml ?? _buildWordDefaultStyles()));
    return read(archive.encode());
  }

  DocxFile _read(Uint8List bytes) {
    final package = _measure('opcDecodeUs', () => OpcPackage.decode(bytes,
        xmlReadTransform: normalizeWordprocessingNamespaces));
    final mainPart = package.mainDocumentPartName;
    _loadTheme(package, mainPart);

    final documentXml = package.partString(mainPart);
    if (documentXml == null) {
      throw FormatException('Parte principal ausente: $mainPart');
    }
    final documentRoot = _measure(
      'documentXmlParseUs',
      () => XmlDocument.parse(documentXml).rootElement,
    );
    final bodyEl = documentRoot.firstChild('w:body');
    if (bodyEl == null) {
      throw const FormatException('document.xml sem <w:body>.');
    }

    final (bodyPrefix, bodySuffix) = wordDocumentBodyEnvelope(documentXml);

    final section = _measure(
      'sectionParseUs',
      () => WpSectionProperties.fromXml(bodyEl.firstChild('w:sectPr')),
    );
    final body = _measure(
      'bodyParseUs',
      () => _parseBlocks(bodyEl, skip: const {'w:sectPr'}),
    );

    final styles = _measure(
      'stylesParseUs',
      () => _parsePart(
        package,
        'word/styles.xml',
        WpStyleSheet.parse,
        orElse: WpStyleSheet.new,
      ),
    );
    final numbering = _measure(
      'numberingParseUs',
      () => _parsePart(
        package,
        'word/numbering.xml',
        WpNumbering.parse,
        orElse: WpNumbering.new,
      ),
    );
    final settings = _measure('settingsParseUs', () {
      final settingsRel =
          package.relationshipsFor(mainPart).firstOfType(RelType.settings);
      final settingsXml = package.partString(settingsRel == null
          ? 'word/settings.xml'
          : package.resolveTarget(mainPart, settingsRel.target));
      return WpSettings.fromXml(settingsXml == null
          ? null
          : XmlDocument.parse(settingsXml).rootElement);
    });

    final headers = <String, WpHeaderFooter>{};
    final footers = <String, WpHeaderFooter>{};
    _measure('regionsParseUs', () {
      if (section != null) {
        final rels = package.relationshipsFor(mainPart);
        for (final (refs, into, rootName) in [
          (section.headerReferences, headers, 'w:hdr'),
          (section.footerReferences, footers, 'w:ftr'),
        ]) {
          for (final ref in refs) {
            final rel = rels.byId(ref.relId);
            if (rel == null) {
              _notes.add('referência de header/footer sem rel: ${ref.relId}');
              continue;
            }
            final partName = package.resolveTarget(mainPart, rel.target);
            final xml = package.partString(partName);
            if (xml == null) {
              _notes.add('parte de header/footer ausente: $partName');
              continue;
            }
            final root = XmlDocument.parse(xml).rootElement;
            if (root.qname != rootName) {
              _notes.add('raiz inesperada em $partName: ${root.qname}');
            }
            into[ref.type] =
                WpHeaderFooter(partName: partName, blocks: _parseBlocks(root));
          }
        }
      }
    });

    return DocxFile(
      package: package,
      document: WpDocumentModel(body: body, section: section),
      styles: styles,
      numbering: numbering,
      settings: settings,
      mainPartName: mainPart,
      documentBodyPrefix: bodyPrefix,
      documentBodySuffix: bodySuffix,
      headersByType: headers,
      footersByType: footers,
      fidelityNotes: _notes,
      theme: _theme,
    );
  }

  Future<DocxFile> _readAsync(Uint8List bytes) async {
    final package = _measure('opcDecodeUs', () => OpcPackage.decode(bytes,
        xmlReadTransform: normalizeWordprocessingNamespaces));
    await Future<void>.delayed(Duration.zero);
    final mainPart = package.mainDocumentPartName;
    _loadTheme(package, mainPart);

    final documentXml = package.partString(mainPart);
    if (documentXml == null) {
      throw FormatException('Parte principal ausente: $mainPart');
    }
    final documentRoot = await _measureAsync(
      'documentXmlParseUs',
      () async => (await XmlDocument.parseAsync(documentXml)).rootElement,
    );
    await Future<void>.delayed(Duration.zero);
    final bodyEl = documentRoot.firstChild('w:body');
    if (bodyEl == null) {
      throw const FormatException('document.xml sem <w:body>.');
    }

    final (bodyPrefix, bodySuffix) = wordDocumentBodyEnvelope(documentXml);

    final section = _measure(
      'sectionParseUs',
      () => WpSectionProperties.fromXml(bodyEl.firstChild('w:sectPr')),
    );
    await Future<void>.delayed(Duration.zero);
    final body = _measure(
      'bodyParseUs',
      () => _parseBlocks(bodyEl, skip: const {'w:sectPr'}),
    );
    await Future<void>.delayed(Duration.zero);

    final styles = _measure(
      'stylesParseUs',
      () => _parsePart(
        package,
        'word/styles.xml',
        WpStyleSheet.parse,
        orElse: WpStyleSheet.new,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final numbering = _measure(
      'numberingParseUs',
      () => _parsePart(
        package,
        'word/numbering.xml',
        WpNumbering.parse,
        orElse: WpNumbering.new,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final settings = _measure('settingsParseUs', () {
      final settingsRel =
          package.relationshipsFor(mainPart).firstOfType(RelType.settings);
      final settingsXml = package.partString(settingsRel == null
          ? 'word/settings.xml'
          : package.resolveTarget(mainPart, settingsRel.target));
      return WpSettings.fromXml(settingsXml == null
          ? null
          : XmlDocument.parse(settingsXml).rootElement);
    });
    await Future<void>.delayed(Duration.zero);

    final headers = <String, WpHeaderFooter>{};
    final footers = <String, WpHeaderFooter>{};
    _measure('regionsParseUs', () {
      if (section != null) {
        final rels = package.relationshipsFor(mainPart);
        for (final (refs, into, rootName) in [
          (section.headerReferences, headers, 'w:hdr'),
          (section.footerReferences, footers, 'w:ftr'),
        ]) {
          for (final ref in refs) {
            final rel = rels.byId(ref.relId);
            if (rel == null) {
              _notes.add('referência de header/footer sem rel: ${ref.relId}');
              continue;
            }
            final partName = package.resolveTarget(mainPart, rel.target);
            final xml = package.partString(partName);
            if (xml == null) {
              _notes.add('parte de header/footer ausente: $partName');
              continue;
            }
            final root = XmlDocument.parse(xml).rootElement;
            if (root.qname != rootName) {
              _notes.add('raiz inesperada em $partName: ${root.qname}');
            }
            into[ref.type] =
                WpHeaderFooter(partName: partName, blocks: _parseBlocks(root));
          }
        }
      }
    });
    await Future<void>.delayed(Duration.zero);

    return DocxFile(
      package: package,
      document: WpDocumentModel(body: body, section: section),
      styles: styles,
      numbering: numbering,
      settings: settings,
      mainPartName: mainPart,
      documentBodyPrefix: bodyPrefix,
      documentBodySuffix: bodySuffix,
      headersByType: headers,
      footersByType: footers,
      fidelityNotes: _notes,
      theme: _theme,
    );
  }

  static T _parsePart<T>(
      OpcPackage package, String partName, T Function(String) parse,
      {required T Function() orElse}) {
    final xml = package.partString(partName);
    return xml == null ? orElse() : parse(xml);
  }

  // ---- Blocos ----

  List<WpBlock> _parseBlocks(XmlElement parent, {Set<String> skip = const {}}) {
    final blocks = <WpBlock>[];
    for (final child in parent.childElements) {
      if (skip.contains(child.qname)) continue;
      if (_expandTocControls && child.qname == 'w:sdt') {
        final expanded = _parseTocControl(child);
        if (expanded != null) {
          blocks.addAll(expanded);
          continue;
        }
      }
      switch (child.qname) {
        case 'w:p':
          blocks.add(_parseParagraph(child));
        case 'w:tbl':
          blocks.add(_parseTable(child));
        case _:
          _notes.add('bloco preservado: ${child.qname}');
          blocks.add(WpPreservedBlock(child.qname, child.toXmlString()));
      }
    }
    return blocks;
  }

  List<WpParagraph>? _parseTocControl(XmlElement element) {
    final content = element.firstChild('w:sdtContent');
    final properties = element.firstChild('w:sdtPr');
    // Controle de conteúdo de bloco (sumário, página de rosto, número de
    // página do rodapé, campos de formulário dos modelos): os parágrafos
    // viram blocos editáveis e o invólucro `w:sdt` é reconstituído na
    // gravação (`DocxWriter.serializeBlockGroups`). Deixá-lo opaco tornava
    // o texto INVISÍVEL na tela e no PDF. Só conteúdo exclusivamente de
    // parágrafos tem esse caminho — uma tabela não carrega a chave do
    // controle e perderia o invólucro.
    //
    // Controles protegidos (`w:lock`), vinculados a XML (`w:dataBinding`) ou
    // temporários continuam opacos: o editor não sabe respeitar essa
    // semântica, e editar ali corromperia o vínculo.
    if (content == null ||
        properties?.firstChild('w:dataBinding') != null ||
        properties?.firstChild('w:lock') != null ||
        properties?.firstChild('w:temporary') != null ||
        content.childElements.any((e) => e.qname != 'w:p')) return null;
    final instructions =
        content.descendantsNamed('w:instrText').map((e) => e.text).join();
    final isToc =
        RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(instructions);
    if (!isToc && !content.childElements.any((e) => e.qname == 'w:p')) {
      return null;
    }
    final shell = element.copy();
    shell.firstChild('w:sdtContent')!.children.clear();
    final control = WpTocControl(
      key: '${isToc ? 'toc' : 'sdt'}-${_tocControlOrdinal++}',
      shellXml: shell.toXmlString(),
      sourceXml: _captureSourceXml ? element.toXmlString() : null,
      sourceContent: _captureSourceXml
          ? content.childElements.map((e) => e.toXmlString()).join()
          : null,
    );
    return [
      for (final paragraph in content.childElements)
        _parseParagraph(paragraph, tocControl: control)
    ];
  }

  WpParagraph _parseParagraph(XmlElement el, {WpTocControl? tocControl}) {
    WpParagraphProperties? properties;
    final inlines = <WpInline>[];
    for (final child in el.childElements) {
      if (child.qname == 'w:pPr') {
        properties = WpParagraphProperties.fromXml(child);
      } else {
        _parseInline(child, inlines);
      }
    }
    return WpParagraph(
      properties: properties,
      attributes: WpParagraphAttributes.fromXml(el),
      inlines: inlines,
      sourceXml: _captureSourceXml ? el.toXmlString() : null,
      tocControl: tocControl,
    );
  }

  /// Invólucros inline cujo conteúdo é TEXTO VISÍVEL do parágrafo.
  ///
  /// O Word mostra o que está dentro de uma inserção controlada
  /// (`w:ins`/`w:moveTo`), de um controle de conteúdo inline (`w:sdt` — os
  /// campos "[descrição do objeto]" dos modelos da AGU), de marcas
  /// inteligentes e XML personalizado e dos invólucros de direção. Tratados
  /// como opacos, esses trechos ficavam invisíveis no editor e no PDF.
  /// O conteúdo entra como runs normais; um parágrafo intocado volta byte a
  /// byte pelo `sourceXml`, e um parágrafo EDITADO grava o texto sem o
  /// invólucro (revisão aceita, controle convertido em texto).
  ///
  /// `w:del`/`w:moveFrom` (texto excluído) continuam opacos: invisíveis,
  /// como na visão "Final" do Word, e preservados no arquivo.
  static const _transparentInlineWrappers = {
    'w:ins',
    'w:moveTo',
    'w:smartTag',
    'w:customXml',
    'w:dir',
    'w:bdo',
  };

  void _parseInline(XmlElement child, List<WpInline> inlines) {
    switch (child.qname) {
      case 'w:r':
        inlines.add(_parseRun(child));
      case 'w:hyperlink':
        inlines.add(WpHyperlink(
          relId: child.getAttribute('r:id'),
          anchor: child.getAttribute('w:anchor'),
          runs: _runsOf(child),
        ));
      case 'w:fldSimple':
        inlines.add(WpSimpleField(
          instruction: child.getAttribute('w:instr') ?? '',
          fieldLockValue: child.getAttribute('w:fldLock'),
          dirtyValue: child.getAttribute('w:dirty'),
          runs: _runsOf(child),
        ));
      case 'w:sdt':
        final content = child.firstChild('w:sdtContent');
        if (content == null) {
          inlines.add(WpPreservedInline(child.qname, child.toXmlString()));
          return;
        }
        _notes.add('controle de conteúdo inline exposto como texto');
        for (final nested in content.childElements) {
          _parseInline(nested, inlines);
        }
      case final qname when _transparentInlineWrappers.contains(qname):
        if (qname == 'w:ins' || qname == 'w:moveTo') {
          _notes.add('revisão controlada ($qname) exibida como texto');
        }
        for (final nested in child.childElements) {
          // `w:rPr` de `w:customXml`/`w:smartTag` é metadado do invólucro.
          if (nested.qname == 'w:customXmlPr' ||
              nested.qname == 'w:smartTagPr') continue;
          _parseInline(nested, inlines);
        }
      case _:
        inlines.add(WpPreservedInline(child.qname, child.toXmlString()));
    }
  }

  /// Os runs de um hyperlink/campo simples, atravessando os mesmos
  /// invólucros transparentes do parágrafo. Antes, um run dentro de
  /// `w:hyperlink > w:ins` era descartado — na tela e no arquivo salvo.
  List<WpRun> _runsOf(XmlElement parent) {
    final runs = <WpRun>[];
    void visit(XmlElement element) {
      for (final child in element.childElements) {
        switch (child.qname) {
          case 'w:r':
            runs.add(_parseRun(child));
          case 'w:sdt':
            final content = child.firstChild('w:sdtContent');
            if (content != null) visit(content);
          case final qname when _transparentInlineWrappers.contains(qname):
            visit(child);
          case _:
            break;
        }
      }
    }

    visit(parent);
    return runs;
  }

  WpRun _parseRun(XmlElement el) {
    WpRunProperties? properties;
    final content = <WpRunContent>[];
    for (final child in el.childElements) {
      switch (child.qname) {
        case 'w:rPr':
          properties = WpRunProperties.fromXml(child);
        case 'w:t':
          content.add(WpText(child.text));
        case 'w:tab':
          content.add(WpTabChar());
        case 'w:br':
          content.add(WpBreak(child.getAttribute('w:type')));
        case 'w:cr':
          content.add(WpBreak());
        case 'w:noBreakHyphen':
          content.add(WpNoBreakHyphen());
        case 'w:softHyphen':
          break; // hífen opcional: invisível fora da quebra
        case 'w:sym':
          content.add(WpSymbol(
            font: child.getAttribute('w:font'),
            charHex: child.getAttribute('w:char'),
          ));
        case 'w:drawing':
          // Autoforma sem `mc:AlternateContent` (geradores que só escrevem
          // DrawingML): o mesmo caminho da caixa de texto.
          final shape = child.descendantsNamed('wps:wsp').isEmpty
              ? null
              : _parseTextBox(child);
          content.add(shape ?? _parseDrawing(child));
        case 'w:fldChar':
          content.add(WpFieldChar(
            child.getAttribute('w:fldCharType') ?? 'begin',
            rawXml: child.toXmlString(),
          ));
        case 'w:instrText':
          content.add(WpInstrText(child.text, rawXml: child.toXmlString()));
        case 'w:lastRenderedPageBreak':
          // Cache de paginação do último layout do Word. Ele não é conteúdo
          // nem uma quebra manual, mas sua posição inline é a única pista
          // exata para reconstruir a fronteira original no primeiro render.
          // Preserve-o como run content opaco; o codec decide se o conjunto
          // é confiável e o writer o remove assim que o documento é editado.
          content.add(WpPreservedRunContent(child.qname, child.toXmlString()));
        case 'mc:AlternateContent':
          // Shape com caixa de texto (carimbo). Se não for, cai no preserved.
          final tb = _parseTextBox(child);
          content.add(
              tb ?? WpPreservedRunContent(child.qname, child.toXmlString()));
        case _:
          content.add(WpPreservedRunContent(child.qname, child.toXmlString()));
      }
    }
    return WpRun(properties: properties, content: content);
  }

  /// Parseia um `mc:AlternateContent` (ou `w:drawing`) que seja uma
  /// autoforma DrawingML (`wps:wsp`): caixa de texto, forma com ou sem
  /// texto, linha/seta ou WordArt. Retorna null (→ preserved) quando não é
  /// uma forma única — grupos (`wpg:wgp`), telas e gráficos continuam
  /// preservados intactos.
  WpTextBox? _parseTextBox(XmlElement el) {
    XmlElement? wsp;
    for (final w in el.descendantsNamed('wps:wsp')) {
      wsp = w;
      break;
    }
    if (wsp == null) return null;
    for (final _ in el.descendantsNamed('wpg:wgp')) {
      return null;
    }
    for (final _ in el.descendantsNamed('wpc:wpc')) {
      return null;
    }
    XmlElement? txbx;
    for (final t in wsp.descendantsNamed('w:txbxContent')) {
      txbx = t;
      break;
    }

    String? hAlign, hRelativeFrom, vRelativeFrom, vAlign;
    int? offX, offY, cx, cy;
    String? wrapMode, wrapSide;
    int? distL, distT, distR, distB;
    XmlElement? anchor;
    for (final a in el.descendantsNamed('wp:anchor')) {
      anchor = a;
      break;
    }
    if (anchor != null) {
      final wrap = _wrapElementOf(anchor);
      // `wp:wrapNone` (ou a ausência de qualquer wrap) só diz que o texto não
      // desvia; quem separa "atrás" de "na frente" é `behindDoc` na âncora.
      final behind = anchor.getAttribute('behindDoc');
      wrapMode = switch (wrap?.qname) {
        'wp:wrapSquare' => 'square',
        'wp:wrapTight' => 'tight',
        'wp:wrapThrough' => 'through',
        'wp:wrapTopAndBottom' => 'topAndBottom',
        _ => behind == '1' || behind == 'true' ? 'behindText' : 'inFrontOfText',
      };
      wrapSide = wrap?.getAttribute('wrapText');
      distL = int.tryParse(
          wrap?.getAttribute('distL') ?? anchor.getAttribute('distL') ?? '');
      distT = int.tryParse(
          wrap?.getAttribute('distT') ?? anchor.getAttribute('distT') ?? '');
      distR = int.tryParse(
          wrap?.getAttribute('distR') ?? anchor.getAttribute('distR') ?? '');
      distB = int.tryParse(
          wrap?.getAttribute('distB') ?? anchor.getAttribute('distB') ?? '');
      final posH = anchor.firstChild('wp:positionH');
      hAlign = posH?.firstChild('wp:align')?.text.trim();
      hRelativeFrom = posH?.getAttribute('relativeFrom');
      offX = int.tryParse(posH?.firstChild('wp:posOffset')?.text.trim() ?? '');
      final posV = anchor.firstChild('wp:positionV');
      vRelativeFrom = posV?.getAttribute('relativeFrom');
      vAlign = posV?.firstChild('wp:align')?.text.trim();
      offY = int.tryParse(posV?.firstChild('wp:posOffset')?.text.trim() ?? '');
    }
    XmlElement? extent;
    for (final e in el.descendantsNamed('wp:extent')) {
      extent = e;
      break;
    }
    cx = int.tryParse(extent?.getAttribute('cx') ?? '');
    cy = int.tryParse(extent?.getAttribute('cy') ?? '');

    int? insetLeft, insetTop, insetRight, insetBottom;
    String? verticalAnchor, textWarp;
    var autoFit = false;
    final bodyPr = wsp.firstChild('wps:bodyPr');
    if (bodyPr != null) {
      insetLeft = int.tryParse(bodyPr.getAttribute('lIns') ?? '');
      insetTop = int.tryParse(bodyPr.getAttribute('tIns') ?? '');
      insetRight = int.tryParse(bodyPr.getAttribute('rIns') ?? '');
      insetBottom = int.tryParse(bodyPr.getAttribute('bIns') ?? '');
      verticalAnchor = bodyPr.getAttribute('anchor');
      textWarp = bodyPr.firstChild('a:prstTxWarp')?.getAttribute('prst');
      autoFit = bodyPr.firstChild('a:spAutoFit') != null;
    }

    final spPr = wsp.firstChild('wps:spPr');
    final xfrm = spPr?.firstChild('a:xfrm');
    final geometry = spPr?.firstChild('a:prstGeom')?.getAttribute('prst');
    final custom = customGeometryJson(spPr?.firstChild('a:custGeom'));
    final style = drawingShapeStyleOf(wsp, _theme);
    bool flag(String? raw) => raw == '1' || raw == 'true';

    return WpTextBox(
      positionHAlign: hAlign,
      positionHRelativeFrom: hRelativeFrom,
      positionVRelativeFrom: vRelativeFrom,
      positionVAlign: vAlign,
      offsetXEmu: offX,
      offsetYEmu: offY,
      extentCxEmu: cx,
      extentCyEmu: cy,
      insetLeftEmu: insetLeft,
      insetTopEmu: insetTop,
      insetRightEmu: insetRight,
      insetBottomEmu: insetBottom,
      borderWidthEmu: style.line == null ? 0 : style.lineWidthEmu,
      borderColorHex: style.line?.hex,
      fillColorHex: style.fill?.hex,
      fillAlpha: (style.fill?.alpha ?? 1) < 1 ? style.fill!.alpha : null,
      fontColorHex: style.fontColor?.hex,
      wrapMode: wrapMode,
      wrapSide: wrapSide,
      wrapDistLeftEmu: distL,
      wrapDistTopEmu: distT,
      wrapDistRightEmu: distR,
      wrapDistBottomEmu: distB,
      shapePreset: geometry ?? (custom == null ? 'rect' : null),
      customGeometry: custom,
      hasText: txbx != null,
      rotationDeg: (int.tryParse(xfrm?.getAttribute('rot') ?? '') ?? 0) / 60000,
      flipH: flag(xfrm?.getAttribute('flipH')),
      flipV: flag(xfrm?.getAttribute('flipV')),
      lineDash: style.lineDash,
      headEnd: style.headEnd,
      tailEnd: style.tailEnd,
      verticalAnchor: verticalAnchor,
      textWarp: textWarp == 'textNoShape' ? null : textWarp,
      autoFit: autoFit,
      blocks: txbx == null ? const [] : _parseBlocks(txbx),
      rawXml: el.toXmlString(),
    );
  }

  /// O elemento de disposição do texto de uma âncora DrawingML.
  ///
  /// A busca é entre os filhos DIRETOS: `wp:wrapPolygon` também tem `distL`,
  /// e uma varredura por descendentes acharia o polígono antes do wrap.
  static XmlElement? _wrapElementOf(XmlElement anchor) {
    const wrapNames = {
      'wp:wrapSquare',
      'wp:wrapTight',
      'wp:wrapThrough',
      'wp:wrapTopAndBottom',
      'wp:wrapNone',
    };
    for (final child in anchor.childElements) {
      if (wrapNames.contains(child.qname)) return child;
    }
    return null;
  }

  WpDrawing _parseDrawing(XmlElement el) {
    final inline = el.firstChild('wp:inline');
    final anchor = el.firstChild('wp:anchor');
    final container = inline ?? anchor;
    final extent = container?.firstChild('wp:extent');
    String? embed;
    for (final blip in el.descendantsNamed('a:blip')) {
      embed = blip.getAttribute('r:embed') ?? blip.getAttribute('r:link');
      if (embed != null) break;
    }
    if (anchor != null) {
      _notes.add('drawing flutuante (anchor) tratado como inline');
    }
    return WpDrawing(
      embedRelId: embed,
      widthEmu: double.tryParse(extent?.getAttribute('cx') ?? ''),
      heightEmu: double.tryParse(extent?.getAttribute('cy') ?? ''),
      isInline: inline != null,
      rawXml: el.toXmlString(),
    );
  }

  // ---- Tabela ----

  WpTable _parseTable(XmlElement el) {
    WpTableProperties? properties;
    final grid = <int>[];
    final rows = <WpTableRow>[];
    final childOrder = <WpTableChildToken>[];
    for (final child in el.childElements) {
      switch (child.qname) {
        case 'w:tblPr':
          properties = WpTableProperties.fromXml(child);
          childOrder.add(const WpTableChildToken.properties());
        case 'w:tblGrid':
          for (final col in child.childrenNamed('w:gridCol')) {
            grid.add(int.tryParse(col.getAttribute('w:w') ?? '') ?? 0);
          }
          childOrder.add(const WpTableChildToken.grid());
        case 'w:tr':
          rows.add(_parseRow(child));
          childOrder.add(const WpTableChildToken.row());
        // Seção repetitiva / XML personalizado em volta de LINHAS: as linhas
        // são da tabela (sem elas a grade e o texto somem); o invólucro só
        // volta ao arquivo enquanto a tabela não é editada.
        case 'w:sdt' || 'w:customXml'
            when _wrappedChildren(child, 'w:tr').isNotEmpty:
          _notes.add('linhas dentro de ${child.qname} expostas na tabela');
          for (final row in _wrappedChildren(child, 'w:tr')) {
            rows.add(_parseRow(row));
            childOrder.add(const WpTableChildToken.row());
          }
        case _:
          _notes.add('filho de tabela preservado: ${child.qname}');
          childOrder.add(WpTableChildToken.preserved(
            child.qname,
            child.toXmlString(),
          ));
      }
    }
    return WpTable(
        properties: properties,
        gridColumnsTwips: grid,
        rows: rows,
        childOrder: childOrder,
        sourceXml: _captureSourceXml ? el.toXmlString() : null);
  }

  WpTableCell _parseCell(XmlElement child) {
    WpTableCellProperties? tcPr;
    final tcPrEl = child.firstChild('w:tcPr');
    if (tcPrEl != null) {
      tcPr = WpTableCellProperties.fromXml(tcPrEl);
    }
    return WpTableCell(
      properties: tcPr,
      blocks: _parseBlocks(child, skip: const {'w:tcPr'}),
      sourceXml: _captureSourceXml ? child.toXmlString() : null,
    );
  }

  /// Os elementos [qname] dentro de um `w:sdt`/`w:customXml` (inclusive
  /// aninhados), na ordem do documento.
  List<XmlElement> _wrappedChildren(XmlElement wrapper, String qname) {
    final result = <XmlElement>[];
    void visit(XmlElement element) {
      for (final child in element.childElements) {
        if (child.qname == qname) {
          result.add(child);
        } else if (child.qname == 'w:sdtContent' ||
            child.qname == 'w:sdt' ||
            child.qname == 'w:customXml') {
          visit(child);
        }
      }
    }

    visit(wrapper);
    return result;
  }

  WpTableRow _parseRow(XmlElement el) {
    WpTableRowProperties? properties;
    final cells = <WpTableCell>[];
    for (final child in el.childElements) {
      switch (child.qname) {
        case 'w:trPr':
          properties = WpTableRowProperties.fromXml(child);
        case 'w:tc':
          cells.add(_parseCell(child));
        // Controle de conteúdo em volta de uma CÉLULA (a caixa "Sim/Não/Não
        // se aplica" das listas de verificação): ignorá-lo apagava a célula
        // — a linha ficava com uma coluna a menos e, salva, sem o texto.
        case 'w:sdt' || 'w:customXml'
            when _wrappedChildren(child, 'w:tc').isNotEmpty:
          _notes.add('célula dentro de ${child.qname} exposta na linha');
          for (final cell in _wrappedChildren(child, 'w:tc')) {
            cells.add(_parseCell(cell));
          }
        case 'w:tblPrEx':
          _notes.add('tblPrEx ignorado em linha de tabela');
        case _:
          _notes.add('filho de linha ignorado: ${child.qname}');
      }
    }
    return WpTableRow(
      properties: properties,
      cells: cells,
      sourceXml: _captureSourceXml ? el.toXmlString() : null,
    );
  }
}
