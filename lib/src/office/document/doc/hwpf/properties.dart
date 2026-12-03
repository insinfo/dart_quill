// Port of org.apache.poi.hwpf.usermodel.CharacterProperties,
// ParagraphProperties, SectionProperties, TableProperties,
// TableCellDescriptor, BorderCode, ShadingDescriptor(80), LineSpacingDescriptor,
// TabDescriptor e org.apache.poi.hwpf.model.Colorref (Apache POI, Apache-2.0).
//
// Só os campos que o conversor para WordprocessingML usa. Os valores
// padrão são os dos construtores `*AbstractType()` do POI (ex.: hps = 20,
// istd do CHP = 10, fWidowControl = true, lvl = 9, página Carta 12240×15840
// com margens 1800/1440 e bkc = 2).
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';

/// Cor RGB `0xRRGGBB`, ou `null` para "automático".
typedef DocColor = int?;

/// Paleta `Ico` do [MS-DOC] 2.9.119 (índices 1–16; 0 = automático).
///
/// O POI (`Colorref.valueOfIco`) usa tons X11 para 9–16 (ex.: 0x8B0000);
/// aqui ficam os valores RGB da especificação, que são os que o Word
/// desenha.
const List<int> icoPalette = [
  0x000000, // 0 auto (tratado à parte)
  0x000000, 0x0000FF, 0x00FFFF, 0x00FF00, 0xFF00FF, 0xFF0000, 0xFFFF00,
  0xFFFFFF, 0x000080, 0x008080, 0x008000, 0x800080, 0x800000, 0x808000,
  0x808080, 0xC0C0C0,
];

/// Converte um índice Ico em cor (`null` = automático).
DocColor colorFromIco(int ico) =>
    ico <= 0 || ico >= icoPalette.length ? null : icoPalette[ico];

/// Lê um COLORREF (R, G, B, fAuto). fAuto = 0xFF significa automático.
DocColor readColorref(Uint8List data, int offset) {
  final r = LittleEndian.getUByte(data, offset);
  final g = LittleEndian.getUByte(data, offset + 1);
  final b = LittleEndian.getUByte(data, offset + 2);
  final auto = LittleEndian.getUByte(data, offset + 3);
  if (auto == 0xFF) return null;
  return (r << 16) | (g << 8) | b;
}

/// Borda (`BorderCode` / BRC80 / BRC).
class Brc {
  /// brcType ([MS-DOC] 2.9.21); 0 = sem borda, 0xFF = nil.
  final int type;

  /// Largura em oitavos de ponto (dptLineWidth).
  final int width;
  final DocColor color;

  /// Espaço até o texto, em pontos.
  final int space;
  final bool shadow;
  final bool frame;

  const Brc(this.type, this.width, this.color, this.space,
      {this.shadow = false, this.frame = false});

  static const Brc none = Brc(0, 0, null, 0);
  static const Brc nil = Brc(0xFF, 0, null, 0);

  bool get isNil => type == 0xFF;
  bool get isNone => type == 0 || type == 0xFF;

  /// BRC80 (4 bytes): dptLineWidth, brcType, ico, dptSpace|fShadow|fFrame.
  /// 0xFFFFFFFF é "nil" (Brc80MayBeNil).
  static Brc fromBrc80(Uint8List data, int offset) {
    if (LittleEndian.getUInt(data, offset) == 0xFFFFFFFF) return nil;
    final info2 = LittleEndian.getUShort(data, offset + 2);
    return Brc(
      LittleEndian.getUByte(data, offset + 1),
      LittleEndian.getUByte(data, offset),
      colorFromIco(info2 & 0xff),
      (info2 & 0x1f00) >> 8,
      shadow: info2 & 0x2000 != 0,
      frame: info2 & 0x4000 != 0,
    );
  }

  /// BRC (8 bytes): cv, dptLineWidth, brcType, dptSpace|fShadow|fFrame.
  static Brc fromBrc(Uint8List data, int offset) {
    if (LittleEndian.getUInt(data, offset) == 0xFFFFFFFF &&
        LittleEndian.getUInt(data, offset + 4) == 0xFFFFFFFF) {
      return nil;
    }
    final flags = LittleEndian.getUShort(data, offset + 6);
    return Brc(
      LittleEndian.getUByte(data, offset + 5),
      LittleEndian.getUByte(data, offset + 4),
      readColorref(data, offset),
      flags & 0x1f,
      shadow: flags & 0x20 != 0,
      frame: flags & 0x40 != 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Brc &&
      other.type == type &&
      other.width == width &&
      other.color == color &&
      other.space == space &&
      other.shadow == shadow &&
      other.frame == frame;

  @override
  int get hashCode => Object.hash(type, width, color, space, shadow, frame);
}

/// Sombreamento (`ShadingDescriptor`): cores de frente/fundo e padrão.
class Shd {
  final DocColor fore;
  final DocColor back;

  /// Ipat ([MS-DOC] 2.9.130); 0 = limpo, 1 = sólido, 0xFFFF = nil.
  final int ipat;

  const Shd(this.fore, this.back, this.ipat);

  bool get isEmpty => ipat == 0xFFFF || (ipat == 0 && back == null);

  /// SHD80 (2 bytes): icoFore (5 bits), icoBack (5 bits), ipat (6 bits) —
  /// `ShadingDescriptor80.toShadingDescriptor()`.
  static Shd fromShd80(int value) => Shd(colorFromIco(value & 0x1f),
      colorFromIco((value & 0x3e0) >> 5), (value & 0xfc00) >> 10);

  /// SHD (10 bytes): cvFore, cvBack, ipat.
  static Shd fromShd(Uint8List data, int offset) => Shd(
      readColorref(data, offset),
      readColorref(data, offset + 4),
      LittleEndian.getUShort(data, offset + 8));

  @override
  bool operator ==(Object other) =>
      other is Shd && other.fore == fore && other.back == back && other.ipat == ipat;

  @override
  int get hashCode => Object.hash(fore, back, ipat);
}

/// Entrelinha (`LineSpacingDescriptor`): dyaLine + fMultLinespace.
class Lspd {
  final int dyaLine;
  final bool multiple;

  const Lspd(this.dyaLine, this.multiple);

  static const Lspd single = Lspd(240, true);

  @override
  bool operator ==(Object other) =>
      other is Lspd && other.dyaLine == dyaLine && other.multiple == multiple;

  @override
  int get hashCode => Object.hash(dyaLine, multiple);
}

/// Parada de tabulação (`TabDescriptor`): jc (3 bits) e tlc (3 bits).
class TabStop {
  final int position;
  final int jc;
  final int leader;

  const TabStop(this.position, this.jc, this.leader);

  @override
  bool operator ==(Object other) =>
      other is TabStop &&
      other.position == position &&
      other.jc == jc &&
      other.leader == leader;

  @override
  int get hashCode => Object.hash(position, jc, leader);
}

/// Propriedades de caractere resolvidas (CHP).
class CharacterProperties {
  int istd = 10;
  bool bold = false;
  bool italic = false;
  bool strike = false;
  bool dstrike = false;
  bool outline = false;
  bool shadow = false;
  bool emboss = false;
  bool imprint = false;
  bool smallCaps = false;
  bool caps = false;
  bool vanish = false;
  bool boldBi = false;
  bool italicBi = false;
  bool rMark = false;
  bool rMarkDel = false;
  bool fldVanish = false;
  bool spec = false;
  bool obj = false;
  bool ole2 = false;
  bool data = false;
  bool noProof = false;
  int fcPic = -1;
  int fcObj = 0;
  int kul = 0;
  DocColor color;
  int hps = 20;
  int hpsBi = 20;
  int hpsPos = 0;
  int iss = 0;
  int ftcAscii = 0;
  int ftcFE = 0;
  int ftcOther = 0;
  int ftcBi = 0;
  int icoHighlight = 0;
  bool highlight = false;
  Shd? shd;
  int dxaSpace = 0;
  int hpsKern = 0;
  int charScale = 100;
  int lidDefault = 0x0400;
  int lidFE = 0x0400;
  int ftcSym = 0;
  int xchSym = 0;
  Brc? brc;

  CharacterProperties();

  CharacterProperties copy() => CharacterProperties()
    ..istd = istd
    ..bold = bold
    ..italic = italic
    ..strike = strike
    ..dstrike = dstrike
    ..outline = outline
    ..shadow = shadow
    ..emboss = emboss
    ..imprint = imprint
    ..smallCaps = smallCaps
    ..caps = caps
    ..vanish = vanish
    ..boldBi = boldBi
    ..italicBi = italicBi
    ..rMark = rMark
    ..rMarkDel = rMarkDel
    ..fldVanish = fldVanish
    ..spec = spec
    ..obj = obj
    ..ole2 = ole2
    ..data = data
    ..noProof = noProof
    ..fcPic = fcPic
    ..fcObj = fcObj
    ..kul = kul
    ..color = color
    ..hps = hps
    ..hpsBi = hpsBi
    ..hpsPos = hpsPos
    ..iss = iss
    ..ftcAscii = ftcAscii
    ..ftcFE = ftcFE
    ..ftcOther = ftcOther
    ..ftcBi = ftcBi
    ..icoHighlight = icoHighlight
    ..highlight = highlight
    ..shd = shd
    ..dxaSpace = dxaSpace
    ..hpsKern = hpsKern
    ..charScale = charScale
    ..lidDefault = lidDefault
    ..lidFE = lidFE
    ..ftcSym = ftcSym
    ..xchSym = xchSym
    ..brc = brc;
}

/// Propriedades de parágrafo resolvidas (PAP).
class ParagraphProperties {
  int istd = 0;
  int jc = 0;
  int? jcLogical;
  bool keep = false;
  bool keepFollow = false;
  bool pageBreakBefore = false;
  int ilvl = 0;
  int ilfo = 0;
  bool noLineNumbers = false;
  int dxaLeft = 0;
  int dxaRight = 0;
  int dxaLeft1 = 0;
  Lspd lspd = Lspd.single;
  int dyaBefore = 0;
  int dyaAfter = 0;
  bool beforeAuto = false;
  bool afterAuto = false;
  bool contextualSpacing = false;
  bool inTable = false;
  bool ttp = false;
  int itap = 0;
  bool innerTableCell = false;
  bool innerTtp = false;
  int dxaAbs = 0;
  int dyaAbs = 0;
  int dxaWidth = 0;
  int pcHorz = 0;
  int pcVert = 0;
  int wr = 0;
  Brc? brcTop;
  Brc? brcLeft;
  Brc? brcBottom;
  Brc? brcRight;
  Brc? brcBetween;
  Brc? brcBar;
  Shd? shd;
  bool widowControl = false;
  int lvl = 9;
  bool bidi = false;
  bool noAutoHyph = false;
  Map<int, TabStop> tabs = const {};

  ParagraphProperties();

  /// Profundidade de tabela efetiva: sprmPItap, ou 1 para fInTable sem itap
  /// (Word 97).
  int get tableDepth => itap > 0 ? itap : (inTable ? 1 : 0);

  /// Alinhamento efetivo: o lógico (sprmPJc) prevalece sobre o físico
  /// (sprmPJc80) quando presente.
  int get effectiveJc => jcLogical ?? jc;

  /// Parágrafo em quadro posicionado (frame).
  bool get isFramed => dxaAbs != 0 || dyaAbs != 0 || dxaWidth != 0;

  ParagraphProperties copy() => ParagraphProperties()
    ..istd = istd
    ..jc = jc
    ..jcLogical = jcLogical
    ..keep = keep
    ..keepFollow = keepFollow
    ..pageBreakBefore = pageBreakBefore
    ..ilvl = ilvl
    ..ilfo = ilfo
    ..noLineNumbers = noLineNumbers
    ..dxaLeft = dxaLeft
    ..dxaRight = dxaRight
    ..dxaLeft1 = dxaLeft1
    ..lspd = lspd
    ..dyaBefore = dyaBefore
    ..dyaAfter = dyaAfter
    ..beforeAuto = beforeAuto
    ..afterAuto = afterAuto
    ..contextualSpacing = contextualSpacing
    ..inTable = inTable
    ..ttp = ttp
    ..itap = itap
    ..innerTableCell = innerTableCell
    ..innerTtp = innerTtp
    ..dxaAbs = dxaAbs
    ..dyaAbs = dyaAbs
    ..dxaWidth = dxaWidth
    ..pcHorz = pcHorz
    ..pcVert = pcVert
    ..wr = wr
    ..brcTop = brcTop
    ..brcLeft = brcLeft
    ..brcBottom = brcBottom
    ..brcRight = brcRight
    ..brcBetween = brcBetween
    ..brcBar = brcBar
    ..shd = shd
    ..widowControl = widowControl
    ..lvl = lvl
    ..bidi = bidi
    ..noAutoHyph = noAutoHyph
    ..tabs = tabs;
}

/// Propriedades de seção (SEP).
class SectionProperties {
  int bkc = 2;
  bool titlePage = false;
  int ccolM1 = 0;
  int dxaColumns = 720;
  bool lineBetween = false;
  bool evenlySpaced = true;
  int xaPage = 12240;
  int yaPage = 15840;

  /// sprmSBOrientation: 1 = retrato, 2 = paisagem.
  int orientation = 1;
  int dxaLeft = 1800;
  int dxaRight = 1800;
  int dyaTop = 1440;
  int dyaBottom = 1440;
  int dzaGutter = 0;
  int dyaHdrTop = 720;
  int dyaHdrBottom = 720;
  int pgnStart = 1;
  bool pgnRestart = false;
  int nfcPgn = 0;
  int vjc = 0;
  int lnc = 0;
  int nLnnMod = 0;
  int dxaLnn = 0;
  int lnnMin = 0;
  int pgbProp = 0;
  int dyaLinePitch = 0;
  int clm = 0;
  int textFlow = 0;
  Brc? brcTop;
  Brc? brcLeft;
  Brc? brcBottom;
  Brc? brcRight;
  List<int> colWidths = [];
  List<int> colSpacings = [];
}

/// Descritor de célula (TC80 + ajustes por sprm).
class TableCell {
  bool firstMerged = false;
  bool merged = false;
  bool vertical = false;
  bool vertMerge = false;
  bool vertRestart = false;
  int vertAlign = 0;
  int ftsWidth = 0;
  int wWidth = 0;
  Brc? brcTop;
  Brc? brcLeft;
  Brc? brcBottom;
  Brc? brcRight;
  Shd? shd;

  /// Margens internas por lado (twips), `null` = padrão da tabela.
  int? padTop;
  int? padLeft;
  int? padBottom;
  int? padRight;

  TableCell();

  /// TC80 (20 bytes) — `TableCellDescriptor.convertBytesToTC`.
  static TableCell fromTc80(Uint8List data, int offset) {
    final rgf = LittleEndian.getUShort(data, offset);
    return TableCell()
      ..firstMerged = rgf & 0x0001 != 0
      ..merged = rgf & 0x0002 != 0
      ..vertical = rgf & 0x0004 != 0
      ..vertMerge = rgf & 0x0020 != 0
      ..vertRestart = rgf & 0x0040 != 0
      ..vertAlign = (rgf & 0x0180) >> 7
      ..ftsWidth = (rgf & 0x0E00) >> 9
      ..wWidth = LittleEndian.getShort(data, offset + 2)
      ..brcTop = Brc.fromBrc80(data, offset + 4)
      ..brcLeft = Brc.fromBrc80(data, offset + 8)
      ..brcBottom = Brc.fromBrc80(data, offset + 12)
      ..brcRight = Brc.fromBrc80(data, offset + 16);
  }
}

/// Propriedades de linha de tabela (TAP).
class TableProperties {
  int itcMac = 0;
  List<int> rgdxaCenter = [];
  List<TableCell> cells = [];
  int dxaGapHalf = 0;
  int jc = 0;
  int dyaRowHeight = 0;
  bool cantSplit = false;
  bool tableHeader = false;
  bool bidi = false;
  Brc? brcTop;
  Brc? brcLeft;
  Brc? brcBottom;
  Brc? brcRight;
  Brc? brcHorizontal;
  Brc? brcVertical;
  int ftsWidth = 0;
  int wWidth = 0;
  int? padTop;
  int? padLeft;
  int? padBottom;
  int? padRight;
  int istd = -1;
  Shd? shdTable;
}
