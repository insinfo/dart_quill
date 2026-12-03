// Port of org.apache.poi.hwpf.HWPFDocument / HWPFDocumentCore, SectionTable,
// SEPX, SectionDescriptor, NotesTables, HeaderStories (PlcfHdd),
// BookmarksTables, FSPATable e DocumentProperties (Apache POI, Apache-2.0).
// Os comentários (anotações) vêm de `annotations.dart`, lido do [MS-DOC].
//
// Abre o contêiner OLE2, valida o FIB (Word 97+, sem criptografia) e expõe
// o texto por CP, os parágrafos (com PAPX), os runs (com CHPX), as seções,
// as histórias de cabeçalho/rodapé, as notas, os marcadores, as âncoras de
// formas e o conteúdo OfficeArt. A interpretação para WordprocessingML fica
// no conversor (`doc_to_docx.dart`).
library;

import 'dart:typed_data';

import '../doc_exception.dart';
import '../poifs/header_block.dart';
import '../poifs/little_endian.dart';
import '../poifs/poifs_file_system.dart';
import 'annotations.dart';
import 'bin_tables.dart';
import 'fib.dart';
import 'font_table.dart';
import 'list_tables.dart';
import 'office_art.dart';
import 'piece_table.dart';
import 'plex.dart';
import 'properties.dart';
import 'sprm.dart';
import 'sprm_uncompressors.dart';
import 'stylesheet.dart';

/// Parágrafo bruto: [start, end) em CP, com o PAPX (istd + grpprl).
class DocParagraph {
  final int start;
  final int end;
  final Uint8List papx;

  /// `true` quando a fronteira veio do FKP; `false` no recurso de varrer o
  /// texto (FC fora das bin tables).
  final bool fromFkp;

  DocParagraph(this.start, this.end, this.papx, this.fromFkp);

  int get istd => papx.length >= 2 ? LittleEndian.getUShort(papx, 0) : 0;
}

/// Run bruto: [start, end) em CP com o CHPX (grpprl).
class DocRun {
  final int start;
  final int end;
  final Uint8List chpx;

  const DocRun(this.start, this.end, this.chpx);
}

/// Seção: [start, end) em CP do documento principal + SEP.
class DocSection {
  final int start;
  final int end;
  final SectionProperties sep;

  const DocSection(this.start, this.end, this.sep);
}

/// Referência de nota (FRD): CP da marca e se é numerada automaticamente.
class NoteReference {
  final int cp;
  final bool auto;

  const NoteReference(this.cp, this.auto);
}

/// Notas de rodapé ou de fim: referências no texto principal e o intervalo
/// de cada história no subdocumento.
class NotesTable {
  final List<NoteReference> references;

  /// CPs (relativos ao subdocumento) das histórias; n+1 entradas.
  final List<int> textCps;

  const NotesTable(this.references, this.textCps);

  static const NotesTable empty = NotesTable([], []);
}

/// Marcador (bookmark): nome e intervalo em CP.
class Bookmark {
  final String name;
  final int start;
  final int end;

  const Bookmark(this.name, this.start, this.end);
}

/// Documento Word 97–2003 aberto.
class HwpfDocument {
  final FileInformationBlock fib;
  final Uint8List main;
  final Uint8List table;
  final Uint8List data;
  final PieceTable pieces;
  final BinTable chpBin;
  final BinTable papBin;
  final StyleSheet styles;
  final FontTable fonts;
  final ListTables lists;
  final List<DocSection> sections;
  final List<int> headerStoryCps;
  final NotesTable footnotes;
  final NotesTable endnotes;
  final List<Bookmark> bookmarks;

  /// Comentários (anotações) do texto principal.
  final AnnotationTable annotations;
  final List<Fspa> mainShapes;
  final List<Fspa> headerShapes;
  final OfficeArtContent officeArt;

  /// PlcftxbxTxt: CPs (relativos ao subdocumento de caixas de texto) do
  /// início de cada história de caixa de texto, com a guarda no fim.
  final List<int> textboxStoryCps;

  /// PlcfHdrtxbxTxt: o mesmo para as caixas de texto dos cabeçalhos.
  final List<int> headerTextboxStoryCps;

  /// Índices das histórias de caixa de texto em uso (FTXBXS.fReusable == 0),
  /// sem a história-guarda final.
  final List<int> liveTextboxStories;
  final List<int> liveHeaderTextboxStories;

  /// DOP.fFacingPages: cabeçalhos/rodapés diferentes em páginas pares.
  final bool facingPages;

  /// DOP.dxaTab: tabulação padrão (twips).
  final int defaultTabStop;

  /// DOP.fAutoHyphen: hifenização automática do documento.
  final bool autoHyphenation;

  /// DOP.fHyphCapitals: hifeniza palavras em maiúsculas.
  final bool hyphenateCapitals;

  /// DOP.dxaHotZ: zona de hifenização (twips).
  final int hyphenationZone;

  /// DOP.cConsecHypLim: máximo de linhas hifenizadas seguidas (0 = livre).
  final int consecutiveHyphenLimit;

  /// DOP.fMirrorMargins: margens espelhadas.
  final bool mirrorMargins;

  /// Número de entradas no stream ObjectPool (objetos OLE incorporados).
  final bool hasObjectPool;

  HwpfDocument._({
    required this.fib,
    required this.main,
    required this.table,
    required this.data,
    required this.pieces,
    required this.chpBin,
    required this.papBin,
    required this.styles,
    required this.fonts,
    required this.lists,
    required this.sections,
    required this.headerStoryCps,
    required this.footnotes,
    required this.endnotes,
    required this.bookmarks,
    required this.annotations,
    required this.mainShapes,
    required this.headerShapes,
    required this.officeArt,
    required this.textboxStoryCps,
    required this.headerTextboxStoryCps,
    required this.liveTextboxStories,
    required this.liveHeaderTextboxStories,
    required this.facingPages,
    required this.defaultTabStop,
    required this.autoHyphenation,
    required this.hyphenateCapitals,
    required this.hyphenationZone,
    required this.consecutiveHyphenLimit,
    required this.mirrorMargins,
    required this.hasObjectPool,
  });

  /// Texto completo (todos os subdocumentos) indexado por CP.
  String get text => pieces.text;

  /// Abre e valida um `.doc`. Lança [DocConversionException] com o motivo
  /// (não-OLE, não-Word, Word 6/95, criptografado ou corrompido).
  static HwpfDocument open(Uint8List bytes) {
    if (!hasOle2Magic(bytes)) {
      throw DocConversionException(DocErrorKind.notWordDocument, _sniff(bytes));
    }
    final POIFSFileSystem fs;
    try {
      fs = POIFSFileSystem.open(bytes);
    } on FormatException catch (e) {
      throw DocConversionException(
          DocErrorKind.corrupt, 'Contêiner OLE2 corrompido: ${e.message}');
    }
    final main = fs.readStream('WordDocument');
    if (main == null) {
      final hint = fs.hasEntry('Workbook') || fs.hasEntry('Book')
          ? ' (parece uma planilha do Excel)'
          : fs.hasEntry('PowerPoint Document')
              ? ' (parece uma apresentação do PowerPoint)'
              : '';
      throw DocConversionException(DocErrorKind.notWordDocument,
          'O arquivo OLE2 não tem o stream WordDocument$hint.');
    }
    final FileInformationBlock fib;
    try {
      fib = FileInformationBlock.parse(main);
    } on FormatException catch (e) {
      throw DocConversionException(DocErrorKind.corrupt, e.message);
    }
    // HWPFDocument: "nFib < 106 → OldWordFileFormatException".
    if (fib.baseNFib < 106) {
      throw DocConversionException(
          DocErrorKind.legacyWordVersion,
          'Documento do Word 6.0/95 ou anterior (nFib ${fib.baseNFib}); '
          'só o formato Word 97–2003 é suportado. Abra e salve-o de novo '
          'em um Word recente.');
    }
    if (fib.wIdent != FileInformationBlock.wordIdent) {
      throw DocConversionException(DocErrorKind.notWordDocument,
          'Assinatura do FIB inválida (0x${fib.wIdent.toRadixString(16)}).');
    }
    if (fib.fEncrypted) {
      throw DocConversionException(
          DocErrorKind.encrypted,
          fib.fObfuscated
              ? 'Documento protegido por senha (ofuscação XOR); remova a '
                  'senha no Word antes de importar.'
              : 'Documento criptografado (protegido por senha para abrir); '
                  'remova a senha no Word antes de importar.');
    }
    final table = fs.readStream(fib.tableStreamName);
    if (table == null) {
      throw DocConversionException(DocErrorKind.corrupt,
          'Stream de tabela "${fib.tableStreamName}" ausente.');
    }
    final data = fs.readStream('Data') ?? Uint8List(0);
    try {
      return _read(fib, main, table, data, fs.hasEntry('ObjectPool'));
    } on DocConversionException {
      rethrow;
    } on FormatException catch (e) {
      throw DocConversionException(DocErrorKind.corrupt, e.message);
    } on RangeError catch (e) {
      throw DocConversionException(
          DocErrorKind.corrupt, 'Estrutura fora dos limites: ${e.message}');
    }
  }

  static String _sniff(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04) {
      return 'O arquivo é um pacote ZIP/OOXML (provavelmente .docx), não um '
          '.doc binário.';
    }
    if (bytes.length >= 5 && String.fromCharCodes(bytes.sublist(0, 5)) == '{\\rtf') {
      return 'O arquivo é RTF, não um .doc binário do Word.';
    }
    return 'O arquivo não é um documento OLE2 do Word 97–2003.';
  }

  static HwpfDocument _read(FileInformationBlock fib, Uint8List main,
      Uint8List table, Uint8List data, bool hasObjectPool) {
    final pieces =
        PieceTable.read(main, table, fib.fc(FibField.clx), fib.lcb(FibField.clx));
    final chpBin = BinTable.read(main, table, fib.fc(FibField.plcfBteChpx),
        fib.lcb(FibField.plcfBteChpx), false);
    final papBin = BinTable.read(main, table, fib.fc(FibField.plcfBtePapx),
        fib.lcb(FibField.plcfBtePapx), true);
    final styles =
        StyleSheet.read(table, fib.fc(FibField.stshf), fib.lcb(FibField.stshf));
    final fonts =
        FontTable.read(table, fib.fc(FibField.sttbfFfn), fib.lcb(FibField.sttbfFfn));
    final lists = ListTables.read(table, fib.fc(FibField.plfLst),
        fib.lcb(FibField.plfLst), fib.fc(FibField.plfLfo), fib.lcb(FibField.plfLfo));

    // SectionTable: PlcfSed com SED de 12 bytes (fcSepx no offset 2).
    final sedPlex =
        PlexOfCps.read(table, fib.fc(FibField.plcfSed), fib.lcb(FibField.plcfSed), 12);
    final sections = <DocSection>[];
    for (final node in sedPlex.nodes) {
      final fcSepx = LittleEndian.getInt(node.bytes, 2);
      var sep = SectionProperties();
      if (fcSepx != -1 && fcSepx >= 0 && fcSepx + 2 <= main.length) {
        final size = LittleEndian.getUShort(main, fcSepx);
        if (fcSepx + 2 + size <= main.length) {
          sep = applySepSprms(
              Uint8List.sublistView(main, fcSepx + 2, fcSepx + 2 + size), 0);
        }
      }
      sections.add(DocSection(node.start, node.end, sep));
    }
    sections.sort((a, b) => a.start.compareTo(b.start));
    if (sections.isEmpty) {
      sections.add(DocSection(0, fib.ccpText, SectionProperties()));
    }

    final hdd = fib.ccpHdd > 0
        ? PlexOfCps.readCps(table, fib.fc(FibField.plcfHdd), fib.lcb(FibField.plcfHdd))
        : const <int>[];

    NotesTable notes(int refField, int txtField) {
      final refs = PlexOfCps.read(table, fib.fc(refField), fib.lcb(refField), 2);
      return NotesTable([
        for (final n in refs.nodes)
          NoteReference(n.start, LittleEndian.getShort(n.bytes, 0) != 0),
      ], PlexOfCps.readCps(table, fib.fc(txtField), fib.lcb(txtField)));
    }

    final dopAt = fib.fc(FibField.dop);
    final dopOk = fib.lcb(FibField.dop) >= 18 && dopAt + 18 <= table.length;

    List<Fspa> shapes(int field) => [
          for (final n in PlexOfCps.read(table, fib.fc(field), fib.lcb(field), 26).nodes)
            Fspa(
              n.start,
              LittleEndian.getInt(n.bytes, 0),
              LittleEndian.getInt(n.bytes, 4),
              LittleEndian.getInt(n.bytes, 8),
              LittleEndian.getInt(n.bytes, 12),
              LittleEndian.getInt(n.bytes, 16),
              LittleEndian.getUShort(n.bytes, 20),
            ),
        ];

    // PlcftxbxTxt/PlcfHdrtxbxTxt: PLC com FTXBXS de 22 bytes por história.
    List<int> textboxCps(int field) {
      final plex = PlexOfCps.read(table, fib.fc(field), fib.lcb(field), 22);
      if (plex.length == 0) return const <int>[];
      return [for (final n in plex.nodes) n.start, plex.nodes.last.end];
    }

    // FTXBXS.fReusable (offset 8): entrada liberada, sem caixa associada.
    List<int> liveStories(int field, int ccp) {
      if (ccp <= 0) return const <int>[];
      final plex = PlexOfCps.read(table, fib.fc(field), fib.lcb(field), 22);
      return [
        for (var i = 0; i + 1 < plex.length; i++)
          if (LittleEndian.getShort(plex.nodes[i].bytes, 8) == 0) i,
      ];
    }

    return HwpfDocument._(
      fib: fib,
      main: main,
      table: table,
      data: data,
      pieces: pieces,
      chpBin: chpBin,
      papBin: papBin,
      styles: styles,
      fonts: fonts,
      lists: lists,
      sections: sections,
      headerStoryCps: hdd,
      footnotes: notes(FibField.plcffndRef, FibField.plcffndTxt),
      endnotes: notes(FibField.plcfendRef, FibField.plcfendTxt),
      bookmarks: _readBookmarks(table, fib),
      annotations: AnnotationTable.read(table, fib),
      mainShapes: shapes(FibField.plcSpaMom),
      headerShapes: shapes(FibField.plcSpaHdr),
      officeArt: OfficeArtContent.read(
          table, fib.fc(FibField.dggInfo), fib.lcb(FibField.dggInfo)),
      textboxStoryCps:
          fib.ccpTxbx > 0 ? textboxCps(FibField.plcfTxbxTxt) : const <int>[],
      headerTextboxStoryCps: fib.ccpHdrTxbx > 0
          ? textboxCps(FibField.plcfHdrTxbxTxt)
          : const <int>[],
      liveTextboxStories: liveStories(FibField.plcfTxbxTxt, fib.ccpTxbx),
      liveHeaderTextboxStories:
          liveStories(FibField.plcfHdrTxbxTxt, fib.ccpHdrTxbx),
      facingPages: dopOk && table[dopAt] & 0x01 != 0,
      defaultTabStop: dopOk ? LittleEndian.getUShort(table, dopAt + 0xa) : 720,
      // DOPAbstractType: byte 5 = docinfo (0x08 fHyphCapitals, 0x10
      // fAutoHyphen), byte 6 = docinfo1 (0x20 fMirrorMargins), 0xE dxaHotZ,
      // 0x10 cConsecHypLim.
      autoHyphenation: dopOk && table[dopAt + 5] & 0x10 != 0,
      hyphenateCapitals: !dopOk || table[dopAt + 5] & 0x08 != 0,
      hyphenationZone: dopOk ? LittleEndian.getShort(table, dopAt + 0xe) : 0,
      consecutiveHyphenLimit:
          dopOk ? LittleEndian.getShort(table, dopAt + 0x10) : 0,
      mirrorMargins: dopOk && table[dopAt + 6] & 0x20 != 0,
      hasObjectPool: hasObjectPool,
    );
  }

  /// BookmarksTables: SttbfBkmk (STTB estendida) + PlcfBkf (FBKF: ibkl) +
  /// PlcfBkl.
  static List<Bookmark> _readBookmarks(Uint8List table, FileInformationBlock fib) {
    final names = readSttb(table, fib.fc(FibField.sttbfBkmk), fib.lcb(FibField.sttbfBkmk));
    final starts = PlexOfCps.read(table, fib.fc(FibField.plcfBkf), fib.lcb(FibField.plcfBkf), 4);
    final ends = PlexOfCps.readCps(table, fib.fc(FibField.plcfBkl), fib.lcb(FibField.plcfBkl));
    final result = <Bookmark>[];
    for (var i = 0; i < starts.length && i < names.length; i++) {
      final node = starts.nodes[i];
      final ibkl = LittleEndian.getUShort(node.bytes, 0);
      final end = ibkl < ends.length ? ends[ibkl] : node.start;
      result.add(Bookmark(names[i], node.start, end < node.start ? node.start : end));
    }
    return result;
  }

  /// STTB ([MS-DOC] 2.2.4): fExtend 0xFFFF (UTF-16) ou cadeias de 8 bits.
  static List<String> readSttb(Uint8List table, int offset, int lcb) {
    if (lcb <= 0 || offset + 6 > table.length) return const [];
    var at = offset;
    final extended = LittleEndian.getUShort(table, at) == 0xFFFF;
    if (extended) at += 2;
    final count = LittleEndian.getUShort(table, at);
    final cbExtra = LittleEndian.getUShort(table, at + 2);
    at += 4;
    final result = <String>[];
    for (var i = 0; i < count; i++) {
      if (extended) {
        final cch = LittleEndian.getUShort(table, at);
        at += 2;
        result.add(String.fromCharCodes([
          for (var k = 0; k < cch; k++) LittleEndian.getUShort(table, at + k * 2),
        ]));
        at += cch * 2;
      } else {
        final cch = LittleEndian.getUByte(table, at);
        at += 1;
        result.add(String.fromCharCodes(Uint8List.sublistView(table, at, at + cch)));
        at += cch;
      }
      at += cbExtra;
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // Parágrafos e runs
  // -------------------------------------------------------------------------

  /// Parágrafos que cobrem [cpStart, cpEnd).
  List<DocParagraph> paragraphs(int cpStart, int cpEnd) {
    final result = <DocParagraph>[];
    var cp = cpStart;
    final text = pieces.text;
    final end = cpEnd < text.length ? cpEnd : text.length;
    while (cp < end) {
      final found = _paragraphEnd(cp);
      int lim;
      Uint8List papx;
      var fromFkp = true;
      if (found == null || found.$1 <= cp) {
        lim = _scanParagraphEnd(cp, end);
        papx = Uint8List(2);
        fromFkp = false;
      } else {
        lim = found.$1;
        papx = found.$2;
      }
      if (lim > end) lim = end;
      // Um PAPX do FKP pode cobrir vários parágrafos com as mesmas
      // propriedades (o gravador do Cocoa/textutil faz isso). Como no
      // PAPBinTable.rebuild do POI, cada 0x0D/0x07 fecha um parágrafo.
      var from = cp;
      for (var i = cp; i < lim - 1; i++) {
        final c = text.codeUnitAt(i);
        if (c == 0x0D || c == 0x07) {
          result.add(DocParagraph(from, i + 1, papx, fromFkp));
          from = i + 1;
        }
      }
      result.add(DocParagraph(from, lim, papx, fromFkp));
      cp = lim;
    }
    return result;
  }

  int _scanParagraphEnd(int cp, int end) {
    final text = pieces.text;
    for (var i = cp; i < end; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x0D || c == 0x07) return i + 1;
    }
    return end;
  }

  /// [MS-DOC] 2.4.2 "Determining Paragraph Boundaries".
  (int, Uint8List)? _paragraphEnd(int cpStart) {
    var cp = cpStart;
    for (var guard = 0; guard < 100000; guard++) {
      final pi = pieces.pieceIndexAt(cp);
      if (pi < 0) return null;
      final piece = pieces.pieces[pi];
      final fc = piece.fc + (cp - piece.cpStart) * piece.bytesPerChar;
      final hit = papBin.lookup(fc);
      if (hit == null) return null;
      final (fkp, index) = hit;
      final fcLim = fkp.rgfc[index + 1];
      if (fcLim <= piece.fcEnd) {
        final cpLim = piece.cpStart + (fcLim - piece.fc + piece.bytesPerChar - 1) ~/ piece.bytesPerChar;
        if (cpLim <= cpStart) return null;
        var papx = resolveHugePapx(fkp.papx(index), data);
        final prm = pieces.prmGrpprl(pieces.pieces[pieces.pieceIndexAt(cpLim - 1).clamp(0, pieces.pieces.length - 1)]);
        if (prm != null) papx = _appendTyped(papx, prm, SprmOperation.typePap, 2);
        return (cpLim, papx);
      }
      // O parágrafo continua no próximo pedaço.
      cp = piece.cpEnd;
      if (pi + 1 >= pieces.pieces.length) {
        return (cp, resolveHugePapx(fkp.papx(index), data));
      }
    }
    return null;
  }

  /// Runs de caractere em [start, end) (CHPX do FKP + prm do pedaço).
  List<DocRun> runs(int start, int end) {
    final result = <DocRun>[];
    var cp = start;
    while (cp < end) {
      final pi = pieces.pieceIndexAt(cp);
      if (pi < 0) {
        result.add(DocRun(cp, end, Uint8List(0)));
        break;
      }
      final piece = pieces.pieces[pi];
      final fc = piece.fc + (cp - piece.cpStart) * piece.bytesPerChar;
      var limit = piece.cpEnd;
      var chpx = Uint8List(0);
      final hit = chpBin.lookup(fc);
      if (hit != null) {
        final (fkp, index) = hit;
        final fcLim = fkp.rgfc[index + 1];
        final cpLim = piece.cpStart +
            (fcLim - piece.fc + piece.bytesPerChar - 1) ~/ piece.bytesPerChar;
        if (cpLim < limit) limit = cpLim;
        chpx = fkp.chpx(index);
      }
      if (limit > end) limit = end;
      if (limit <= cp) limit = cp + 1;
      final prm = pieces.prmGrpprl(piece);
      if (prm != null) chpx = _appendTyped(chpx, prm, SprmOperation.typeChp, 0);
      result.add(DocRun(cp, limit, chpx));
      cp = limit;
    }
    return result;
  }

  /// Acrescenta a [base] os SPRMs de [extra] do tipo [type] (o prm complexo
  /// do pedaço é aplicado depois do FKP, como no `rebuild` do POI).
  static Uint8List _appendTyped(Uint8List base, Uint8List extra, int type, int keep) {
    final builder = BytesBuilder(copy: true)..add(base);
    var appended = false;
    for (final sprm in iterateSprms(extra)) {
      if (sprm.type != type) continue;
      builder.add(Uint8List.sublistView(extra, sprm.offset, sprm.offset + sprm.size));
      appended = true;
    }
    return appended ? builder.toBytes() : base;
  }

  // -------------------------------------------------------------------------
  // Propriedades resolvidas
  // -------------------------------------------------------------------------

  /// PAP resolvido de um parágrafo: estilo → (nível de lista) → PAPX.
  ParagraphProperties paragraphProperties(DocParagraph p) {
    final styleId = p.istd;
    final base = styles.paragraphStyle(styleId);
    var pap = applyPapSprms(base, p.papx, 2);
    if (pap.ilfo > 0) {
      final lvl = lists.level(pap.ilfo, pap.ilvl);
      if (lvl != null && lvl.grpprlPapx.isNotEmpty) {
        // Paragraph.newParagraph do POI: PAP com o PAPX → LVL → de novo o
        // estilo e o PAPX. O grpprl PRÓPRIO do estilo vence o nível de lista
        // (um estilo numerado com recuo zero fica com recuo zero).
        // Divergência deliberada: a base é o estilo com a cadeia istdBase
        // resolvida; o POI parte só do grpprl próprio do estilo e perde o
        // que vem dos estilos-pai.
        var withLevel = applyPapSprms(pap, lvl.grpprlPapx, 0);
        final own = styles.style(styleId)?.papx;
        if (own != null && own.length >= 2) {
          withLevel = applyPapSprms(withLevel, own, 2);
        }
        pap = applyPapSprms(withLevel, p.papx, 2);
      }
    }
    pap.istd = styleId;
    return pap;
  }

  /// Base de comparação do PAP direto: estilo + nível de lista.
  ParagraphProperties paragraphBaseline(ParagraphProperties pap) {
    final base = styles.paragraphStyle(pap.istd);
    if (pap.ilfo > 0) {
      final lvl = lists.level(pap.ilfo, pap.ilvl);
      if (lvl != null && lvl.grpprlPapx.isNotEmpty) {
        var withLevel = applyPapSprms(base, lvl.grpprlPapx, 0);
        final own = styles.style(pap.istd)?.papx;
        if (own != null && own.length >= 2) {
          withLevel = applyPapSprms(withLevel, own, 2);
        }
        return withLevel..istd = pap.istd;
      }
    }
    return base;
  }

  /// CHP de estilo de um run: estilo de parágrafo + estilo de caractere.
  CharacterProperties runStyleProperties(int paragraphIstd, Uint8List chpx) {
    final paraChp = styles.characterStyle(paragraphIstd);
    final charIstd = findChpIstd(chpx, 0);
    if (charIstd == null || charIstd == 10 || styles.style(charIstd) == null) {
      return paraChp;
    }
    return styles.applyCharacterStyle(paraChp, charIstd);
  }

  /// CHP resolvido de um run (`uncompressCHP`).
  CharacterProperties runProperties(CharacterProperties styleChp, Uint8List chpx) =>
      applyChpSprms(styleChp, chpx, 0, toggleBase: styleChp);

  /// TAP da linha cuja marca de fim é [rowEnd].
  TableProperties tableProperties(DocParagraph rowEnd) =>
      uncompressTap(rowEnd.papx, 2);
}
