// Port of org.apache.poi.hwpf.sprm.CharacterSprmUncompressor,
// ParagraphSprmUncompressor, SectionSprmUncompressor e
// TableSprmUncompressor (Apache POI, Apache-2.0).
//
// A tabela de casos segue o Java operação a operação. Onde o POI ignora um
// SPRM que o Word 2000+ grava e que muda a aparência do documento, o caso
// foi acrescentado segundo o [MS-DOC] 2.6 e está marcado com "(MS-DOC)":
// bordas/sombreamento no formato novo (BRC/SHD de 8/10 bytes), espaçamento
// automático e contextual, fontes de script complexo, escala de caractere,
// bordas e sombreamento de células (sprmTSetBrc*, sprmTDefTableShd*),
// mesclagem vertical (sprmTVertMerge) e alinhamento vertical
// (sprmTVertAlign).
//
// Correções em relação ao Java, também marcadas: `sprmPShd` lia o SHD no
// offset absoluto 3 do grpprl (`new ShadingDescriptor(sprm.getGrpprl(), 3)`)
// em vez do offset do operando; `sprmSBOrientation` era lido como booleano
// (`operand != 0`), mas o valor 1 é retrato e 2 é paisagem.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../poifs/little_endian.dart';
import 'properties.dart';
import 'sprm.dart';

// ---------------------------------------------------------------------------
// CHP
// ---------------------------------------------------------------------------

/// Aplica os SPRMs de caractere de [grpprl] sobre uma cópia de [base].
///
/// [toggleBase] é o CHP de referência para os operandos 0x80/0x81 (o
/// `oldCHP` do Java): o estilo sob a formatação direta.
CharacterProperties applyChpSprms(
    CharacterProperties base, Uint8List grpprl, int offset,
    {CharacterProperties? toggleBase}) {
  var target = base.copy();
  final old = toggleBase ?? base;
  for (final sprm in iterateSprms(grpprl, offset)) {
    if (sprm.type != SprmOperation.typeChp) continue;
    try {
      target = _uncompressChpOperation(old, target, sprm);
    } on FormatException {
      // Operando truncado: o Java engole a exceção e segue.
    } on RangeError {
      // idem
    }
  }
  return target;
}

/// `getCHPFlag`: 0 falso, 1 verdadeiro, 0x80 herda, 0x81 inverte.
bool _chpFlag(int operand, bool oldValue) {
  final x = operand & 0xff;
  if (x == 0) return false;
  if (x == 1) return true;
  if (x & 0x81 == 0x80) return oldValue;
  if (x & 0x81 == 0x81) return !oldValue;
  return false;
}

CharacterProperties _uncompressChpOperation(CharacterProperties oldChp,
    CharacterProperties newChp, SprmOperation sprm) {
  final grpprl = sprm.grpprl;
  final at = sprm.operandOffset;
  switch (sprm.operation) {
    case 0x00:
      newChp.rMarkDel = sprm.operand != 0;
    case 0x01:
      newChp.rMark = sprm.operand != 0;
    case 0x02:
      newChp.fldVanish = sprm.operand != 0;
    case 0x03:
      // sprmCPicLocation: posição do PICF no stream Data.
      newChp.fcPic = sprm.operand;
      newChp.spec = true;
    case 0x06:
      newChp.data = sprm.operand != 0;
    case 0x09:
      newChp.spec = true;
      newChp.ftcSym = LittleEndian.getShort(grpprl, at);
      newChp.xchSym = LittleEndian.getUShort(grpprl, at + 2);
    case 0x0a:
      newChp.ole2 = sprm.operand != 0;
    case 0x0c:
      newChp.icoHighlight = sprm.operand & 0xff;
      newChp.highlight = sprm.operand != 0;
    case 0x0e:
      newChp.fcObj = sprm.operand;
    case 0x30:
      newChp.istd = sprm.operand & 0xffff;
    case 0x32:
      newChp
        ..bold = false
        ..italic = false
        ..outline = false
        ..strike = false
        ..shadow = false
        ..smallCaps = false
        ..caps = false
        ..vanish = false
        ..kul = 0
        ..color = null;
    case 0x33:
      // sprmCPlain: volta ao CHP do estilo, preservando fSpec.
      final spec = newChp.spec;
      return oldChp.copy()..spec = spec;
    case 0x35:
      newChp.bold = _chpFlag(sprm.operand, oldChp.bold);
    case 0x36:
      newChp.italic = _chpFlag(sprm.operand, oldChp.italic);
    case 0x37:
      newChp.strike = _chpFlag(sprm.operand, oldChp.strike);
    case 0x38:
      newChp.outline = _chpFlag(sprm.operand, oldChp.outline);
    case 0x39:
      newChp.shadow = _chpFlag(sprm.operand, oldChp.shadow);
    case 0x3a:
      newChp.smallCaps = _chpFlag(sprm.operand, oldChp.smallCaps);
    case 0x3b:
      newChp.caps = _chpFlag(sprm.operand, oldChp.caps);
    case 0x3c:
      newChp.vanish = _chpFlag(sprm.operand, oldChp.vanish);
    case 0x3d:
      newChp.ftcAscii = sprm.operand & 0xffff;
    case 0x3e:
      newChp.kul = sprm.operand & 0xff;
    case 0x3f:
      final operand = sprm.operand;
      final hps = operand & 0xff;
      if (hps != 0) newChp.hps = hps;
      var cInc = LittleEndian.toSignedByte((operand & 0xff00) >> 8);
      cInc = LittleEndian.toSignedByte((cInc & 0xff) >> 1);
      if (cInc != 0) newChp.hps = math.max(newChp.hps + cInc * 2, 2);
      final hpsPos = LittleEndian.toSignedByte((operand & 0xff0000) >> 16);
      if (hpsPos != -128) newChp.hpsPos = hpsPos;
      final fAdjust = (operand & 0x0100) > 0;
      if (fAdjust && hpsPos != -128 && hpsPos != 0 && oldChp.hpsPos == 0) {
        newChp.hps = math.max(newChp.hps - 2, 2);
      }
      if (fAdjust && hpsPos == 0 && oldChp.hpsPos != 0) {
        newChp.hps = math.max(newChp.hps + 2, 2);
      }
    case 0x40:
      newChp.dxaSpace = sprm.operand;
    case 0x41:
      newChp.lidDefault = sprm.operand & 0xffff;
    case 0x42:
      newChp.color = colorFromIco(sprm.operand & 0xff);
    case 0x43:
      newChp.hps = sprm.operand & 0xffff;
    case 0x44:
      final hpsLvl = LittleEndian.toSignedByte(sprm.operand);
      newChp.hps = math.max(newChp.hps + hpsLvl * 2, 2);
    case 0x45:
      newChp.hpsPos = sprm.operand;
    case 0x46:
      if (sprm.operand != 0) {
        if (oldChp.hpsPos == 0) newChp.hps = math.max(newChp.hps - 2, 2);
      } else {
        if (oldChp.hpsPos != 0) newChp.hps = math.max(newChp.hps + 2, 2);
      }
    case 0x48:
      newChp.iss = sprm.operand & 0xff;
    case 0x49:
      newChp.hps = LittleEndian.getShort(grpprl, at);
    case 0x4a:
      final increment = LittleEndian.getShort(grpprl, at);
      newChp.hps = math.max(newChp.hps + increment, 8);
    case 0x4b:
      newChp.hpsKern = sprm.operand;
    case 0x4d:
      final percentage = sprm.operand / 100.0;
      newChp.hps = newChp.hps + (percentage * newChp.hps).toInt();
    case 0x4f:
      newChp.ftcAscii = sprm.operand & 0xffff;
    case 0x50:
      newChp.ftcFE = sprm.operand & 0xffff;
    case 0x51:
      newChp.ftcOther = sprm.operand & 0xffff;
    case 0x52:
      // sprmCCharScale (MS-DOC)
      newChp.charScale = sprm.operand & 0xffff;
    case 0x53:
      newChp.dstrike = sprm.operand != 0;
    case 0x54:
      newChp.imprint = sprm.operand != 0;
    case 0x55:
      newChp.spec = sprm.operand != 0;
    case 0x56:
      newChp.obj = sprm.operand != 0;
    case 0x58:
      newChp.emboss = sprm.operand != 0;
    case 0x5c:
      // sprmCFBoldBi (MS-DOC)
      newChp.boldBi = _chpFlag(sprm.operand, oldChp.boldBi);
    case 0x5d:
      // sprmCFItalicBi (MS-DOC)
      newChp.italicBi = _chpFlag(sprm.operand, oldChp.italicBi);
    case 0x5e:
      // sprmCFtcBi (MS-DOC)
      newChp.ftcBi = sprm.operand & 0xffff;
    case 0x61:
      // sprmCHpsBi (MS-DOC)
      newChp.hpsBi = sprm.operand & 0xffff;
    case 0x65:
      newChp.brc = Brc.fromBrc80(grpprl, at);
    case 0x66:
      newChp.shd = Shd.fromShd80(LittleEndian.getUShort(grpprl, at));
    case 0x6d:
      newChp.lidDefault = sprm.operand & 0xffff;
    case 0x6e:
      newChp.lidFE = sprm.operand & 0xffff;
    case 0x70:
      newChp.color = readColorref(grpprl, at);
    case 0x71:
      // sprmCShd (MS-DOC): SHDOperand = cb + SHD de 10 bytes.
      newChp.shd = Shd.fromShd(grpprl, at);
    case 0x72:
      // sprmCBrc (MS-DOC): cb + BRC de 8 bytes.
      newChp.brc = Brc.fromBrc(grpprl, at);
    case 0x75:
      newChp.noProof = _chpFlag(sprm.operand, oldChp.noProof);
    default:
      break;
  }
  return newChp;
}

/// istd do sprmCIstd presente em [grpprl], se houver (`getIstd`).
int? findChpIstd(Uint8List grpprl, int offset) {
  int? istd;
  for (final sprm in iterateSprms(grpprl, offset)) {
    if (sprm.type == SprmOperation.typeChp && sprm.operation == 0x30) {
      istd = sprm.operand & 0xffff;
    }
  }
  return istd;
}

// ---------------------------------------------------------------------------
// PAP
// ---------------------------------------------------------------------------

/// Aplica os SPRMs de parágrafo de [grpprl] (a partir de [offset]) sobre uma
/// cópia de [parent] (`uncompressPAP`).
ParagraphProperties applyPapSprms(
    ParagraphProperties parent, Uint8List grpprl, int offset) {
  final pap = parent.copy();
  for (final sprm in iterateSprms(grpprl, offset)) {
    if (sprm.type != SprmOperation.typePap) continue;
    try {
      _uncompressPapOperation(pap, sprm);
    } on FormatException {
      // segue, como o try/catch do Java
    } on RangeError {
      // idem
    }
  }
  return pap;
}

void _uncompressPapOperation(ParagraphProperties pap, SprmOperation sprm) {
  final grpprl = sprm.grpprl;
  final at = sprm.operandOffset;
  switch (sprm.operation) {
    case 0x00:
      pap.istd = sprm.operand & 0xffff;
    case 0x02:
      final param = LittleEndian.toSignedByte(sprm.operand);
      pap.istd = pap.istd + param;
      pap.lvl = LittleEndian.toSignedByte(pap.lvl + param);
      if ((param >> 7) & 0x01 == 1) {
        pap.istd = math.max(pap.istd, 1);
      } else {
        pap.istd = math.min(pap.istd, 9);
      }
    case 0x03:
      pap.jc = sprm.operand & 0xff;
    case 0x05:
      pap.keep = sprm.operand != 0;
    case 0x06:
      pap.keepFollow = sprm.operand != 0;
    case 0x07:
      pap.pageBreakBefore = sprm.operand != 0;
    case 0x0a:
      pap.ilvl = sprm.operand & 0xff;
    case 0x0b:
      pap.ilfo = LittleEndian.getShort(grpprl, at);
    case 0x0c:
      pap.noLineNumbers = sprm.operand != 0;
    case 0x0d:
      _changeTabsPapx(pap, grpprl, at);
    case 0x0e:
      pap.dxaRight = sprm.operand;
    case 0x0f:
      pap.dxaLeft = sprm.operand;
    case 0x10:
      pap.dxaLeft = math.max(0, pap.dxaLeft + sprm.operand);
    case 0x11:
      pap.dxaLeft1 = sprm.operand;
    case 0x12:
      pap.lspd = Lspd(LittleEndian.getShort(grpprl, at),
          LittleEndian.getShort(grpprl, at + 2) != 0);
    case 0x13:
      pap.dyaBefore = sprm.operand & 0xffff;
    case 0x14:
      pap.dyaAfter = sprm.operand & 0xffff;
    case 0x15:
      // sprmPChgTabs (MS-DOC): o POI ignora.
      _changeTabs(pap, grpprl, at);
    case 0x16:
      pap.inTable = sprm.operand != 0;
    case 0x17:
      pap.ttp = sprm.operand != 0;
    case 0x18:
      pap.dxaAbs = sprm.operand;
    case 0x19:
      pap.dyaAbs = sprm.operand;
    case 0x1a:
      pap.dxaWidth = sprm.operand;
    case 0x1b:
      final param = sprm.operand & 0xff;
      final pcVert = (param & 0x0c) >> 2;
      final pcHorz = param & 0x03;
      if (pcVert != 3) pap.pcVert = pcVert;
      if (pcHorz != 3) pap.pcHorz = pcHorz;
    case 0x23:
      pap.wr = sprm.operand & 0xff;
    case 0x24:
      pap.brcTop = Brc.fromBrc80(grpprl, at);
    case 0x25:
      pap.brcLeft = Brc.fromBrc80(grpprl, at);
    case 0x26:
      pap.brcBottom = Brc.fromBrc80(grpprl, at);
    case 0x27:
      pap.brcRight = Brc.fromBrc80(grpprl, at);
    case 0x28:
      pap.brcBetween = Brc.fromBrc80(grpprl, at);
    case 0x29:
      pap.brcBar = Brc.fromBrc80(grpprl, at);
    case 0x2a:
      pap.noAutoHyph = sprm.operand != 0;
    case 0x2d:
      pap.shd = Shd.fromShd80(LittleEndian.getUShort(grpprl, at));
    case 0x31:
      pap.widowControl = sprm.operand != 0;
    case 0x40:
      pap.lvl = sprm.operand & 0xff;
    case 0x41:
      pap.bidi = sprm.operand != 0;
    case 0x49:
      pap.itap = sprm.operand;
    case 0x4a:
      pap.itap = LittleEndian.toSignedByte(pap.itap + sprm.operand);
    case 0x4b:
      pap.innerTableCell = sprm.operand != 0;
    case 0x4c:
      pap.innerTtp = sprm.operand != 0;
    case 0x4d:
      // sprmPShd: SHD no OPERANDO (o Java usa o offset absoluto 3).
      pap.shd = Shd.fromShd(grpprl, at);
    case 0x4e:
      // sprmPBrcTop..Bar no formato BRC de 8 bytes (MS-DOC).
      pap.brcTop = Brc.fromBrc(grpprl, at);
    case 0x4f:
      pap.brcLeft = Brc.fromBrc(grpprl, at);
    case 0x50:
      pap.brcBottom = Brc.fromBrc(grpprl, at);
    case 0x51:
      pap.brcRight = Brc.fromBrc(grpprl, at);
    case 0x52:
      pap.brcBetween = Brc.fromBrc(grpprl, at);
    case 0x53:
      pap.brcBar = Brc.fromBrc(grpprl, at);
    case 0x5b:
      // sprmPFDyaBeforeAuto (MS-DOC)
      pap.beforeAuto = sprm.operand != 0;
    case 0x5c:
      // sprmPFDyaAfterAuto (MS-DOC)
      pap.afterAuto = sprm.operand != 0;
    case 0x5d:
      pap.dxaRight = sprm.operand;
    case 0x5e:
      pap.dxaLeft = sprm.operand;
    case 0x5f:
      // sprmPNest (MS-DOC): como sprmPNest80.
      pap.dxaLeft = math.max(0, pap.dxaLeft + sprm.operand);
    case 0x60:
      pap.dxaLeft1 = sprm.operand;
    case 0x61:
      pap.jcLogical = sprm.operand & 0xff;
    case 0x6d:
      // sprmPFContextualSpacing (MS-DOC)
      pap.contextualSpacing = sprm.operand != 0;
    default:
      break;
  }
}

/// sprmPChgTabsPapx — `handleTabs` do Java.
void _changeTabsPapx(ParagraphProperties pap, Uint8List grpprl, int at) {
  var offset = at;
  final tabs = Map<int, TabStop>.of(pap.tabs);
  final delSize = LittleEndian.getUByte(grpprl, offset++);
  for (var x = 0; x < delSize; x++) {
    tabs.remove(LittleEndian.getShort(grpprl, offset));
    offset += 2;
  }
  final addSize = LittleEndian.getUByte(grpprl, offset++);
  final start = offset;
  for (var x = 0; x < addSize; x++) {
    final position = LittleEndian.getShort(grpprl, offset);
    final tbd = LittleEndian.getUByte(grpprl, start + 2 * addSize + x);
    tabs[position] = TabStop(position, tbd & 0x07, (tbd >> 3) & 0x07);
    offset += 2;
  }
  pap.tabs = tabs;
}

/// sprmPChgTabs ([MS-DOC] PChgTabsOperand): remoções com tolerância
/// (rgdxaClose) e acréscimos.
void _changeTabs(ParagraphProperties pap, Uint8List grpprl, int at) {
  var offset = at;
  final tabs = Map<int, TabStop>.of(pap.tabs);
  final delSize = LittleEndian.getUByte(grpprl, offset++);
  final closeBase = offset + delSize * 2;
  for (var x = 0; x < delSize; x++) {
    final position = LittleEndian.getShort(grpprl, offset + x * 2);
    final close = LittleEndian.getShort(grpprl, closeBase + x * 2).abs();
    tabs.removeWhere((key, _) => (key - position).abs() <= close);
  }
  offset += delSize * 4;
  final addSize = LittleEndian.getUByte(grpprl, offset++);
  for (var x = 0; x < addSize; x++) {
    final position = LittleEndian.getShort(grpprl, offset + x * 2);
    final tbd = LittleEndian.getUByte(grpprl, offset + addSize * 2 + x);
    tabs[position] = TabStop(position, tbd & 0x07, (tbd >> 3) & 0x07);
  }
  pap.tabs = tabs;
}

// ---------------------------------------------------------------------------
// SEP
// ---------------------------------------------------------------------------

/// `uncompressSEP`: SEP padrão + SPRMs de [grpprl].
SectionProperties applySepSprms(Uint8List grpprl, int offset) {
  final sep = SectionProperties();
  for (final sprm in iterateSprms(grpprl, offset)) {
    try {
      _uncompressSepOperation(sep, sprm);
    } on FormatException {
      // segue
    } on RangeError {
      // segue
    }
  }
  return sep;
}

void _uncompressSepOperation(SectionProperties sep, SprmOperation sprm) {
  final grpprl = sprm.grpprl;
  final at = sprm.operandOffset;
  switch (sprm.operation) {
    case 0x03:
      // sprmSDxaColWidth (MS-DOC): índice + largura.
      _setAt(sep.colWidths, LittleEndian.getUByte(grpprl, at),
          LittleEndian.getShort(grpprl, at + 1));
    case 0x04:
      // sprmSDxaColSpacing (MS-DOC)
      _setAt(sep.colSpacings, LittleEndian.getUByte(grpprl, at),
          LittleEndian.getShort(grpprl, at + 1));
    case 0x05:
      sep.evenlySpaced = sprm.operand != 0;
    case 0x09:
      sep.bkc = sprm.operand & 0xff;
    case 0x0a:
      sep.titlePage = sprm.operand != 0;
    case 0x0b:
      sep.ccolM1 = sprm.operand;
    case 0x0c:
      sep.dxaColumns = sprm.operand;
    case 0x0e:
      sep.nfcPgn = sprm.operand & 0xff;
    case 0x11:
      sep.pgnRestart = sprm.operand != 0;
    case 0x13:
      sep.lnc = sprm.operand & 0xff;
    case 0x15:
      sep.nLnnMod = sprm.operand;
    case 0x16:
      sep.dxaLnn = sprm.operand;
    case 0x17:
      sep.dyaHdrTop = sprm.operand;
    case 0x18:
      sep.dyaHdrBottom = sprm.operand;
    case 0x19:
      sep.lineBetween = sprm.operand != 0;
    case 0x1a:
      sep.vjc = sprm.operand & 0xff;
    case 0x1b:
      sep.lnnMin = sprm.operand;
    case 0x1c:
      sep.pgnStart = sprm.operand & 0xffff;
    case 0x1d:
      // 1 = retrato, 2 = paisagem (o Java usa `!= 0`).
      sep.orientation = sprm.operand & 0xff;
    case 0x1f:
      sep.xaPage = sprm.operand & 0xffff;
    case 0x20:
      sep.yaPage = sprm.operand & 0xffff;
    case 0x21:
      sep.dxaLeft = sprm.operand & 0xffff;
    case 0x22:
      sep.dxaRight = sprm.operand & 0xffff;
    case 0x23:
      sep.dyaTop = sprm.operand;
    case 0x24:
      sep.dyaBottom = sprm.operand;
    case 0x25:
      sep.dzaGutter = sprm.operand & 0xffff;
    case 0x2b:
      sep.brcTop = Brc.fromBrc80(grpprl, at);
    case 0x2c:
      sep.brcLeft = Brc.fromBrc80(grpprl, at);
    case 0x2d:
      sep.brcBottom = Brc.fromBrc80(grpprl, at);
    case 0x2e:
      sep.brcRight = Brc.fromBrc80(grpprl, at);
    case 0x2f:
      sep.pgbProp = sprm.operand & 0xffff;
    case 0x31:
      sep.dyaLinePitch = sprm.operand;
    case 0x32:
      // sprmSClm (MS-DOC)
      sep.clm = sprm.operand & 0xffff;
    case 0x33:
      sep.textFlow = sprm.operand & 0xffff;
    case 0x34:
      // sprmSBrcTop..Right no formato BRC de 8 bytes (MS-DOC).
      sep.brcTop = Brc.fromBrc(grpprl, at);
    case 0x35:
      sep.brcLeft = Brc.fromBrc(grpprl, at);
    case 0x36:
      sep.brcBottom = Brc.fromBrc(grpprl, at);
    case 0x37:
      sep.brcRight = Brc.fromBrc(grpprl, at);
    case 0x44:
      // sprmSPgnStart (MS-DOC, 4 bytes)
      sep.pgnStart = sprm.operand;
    default:
      break;
  }
}

void _setAt(List<int> list, int index, int value) {
  if (index < 0 || index > 64) return;
  while (list.length <= index) {
    list.add(0);
  }
  list[index] = value;
}

// ---------------------------------------------------------------------------
// TAP
// ---------------------------------------------------------------------------

/// `uncompressTAP`: TAP a partir dos SPRMs de tabela do PAPX da marca de fim
/// de linha. [offset] pula o istd do PAPX.
TableProperties uncompressTap(Uint8List grpprl, int offset) {
  final tap = TableProperties();
  for (final sprm in iterateSprms(grpprl, offset)) {
    if (sprm.type != SprmOperation.typeTap) continue;
    try {
      _uncompressTapOperation(tap, sprm);
    } on FormatException {
      // ArrayIndexOutOfBounds no Java: segue.
    } on RangeError {
      // idem
    }
  }
  if (tap.itcMac == 0) {
    tap
      ..itcMac = 1
      ..rgdxaCenter = [0, 0]
      ..cells = [TableCell()];
  }
  return tap;
}

void _forCells(TableProperties tap, int first, int lim, void Function(TableCell) f) {
  for (var c = first; c < lim && c < tap.cells.length; c++) {
    if (c >= 0) f(tap.cells[c]);
  }
}

void _uncompressTapOperation(TableProperties tap, SprmOperation sprm) {
  final grpprl = sprm.grpprl;
  final at = sprm.operandOffset;
  switch (sprm.value) {
    case 0xD608:
      // sprmTDefTable: itcMac, rgdxaCenter[itcMac+1], rgTc80[itcMac].
      final itcMac = LittleEndian.getUByte(grpprl, at);
      final centers = <int>[
        for (var x = 0; x <= itcMac; x++)
          LittleEndian.getShort(grpprl, at + 1 + x * 2),
      ];
      final end = sprm.offset + sprm.size;
      final tcStart = at + 1 + (itcMac + 1) * 2;
      final cells = <TableCell>[];
      for (var x = 0; x < itcMac; x++) {
        final tcAt = tcStart + x * 20;
        cells.add(tcAt + 20 <= end ? TableCell.fromTc80(grpprl, tcAt) : TableCell());
      }
      tap
        ..itcMac = itcMac
        ..rgdxaCenter = centers
        ..cells = cells;
      return;
    case 0x5400:
    case 0x548A:
      // sprmTJc90 / sprmTJc (MS-DOC)
      tap.jc = sprm.operand & 0xff;
      return;
    case 0x9601:
      // sprmTDxaLeft
      if (tap.rgdxaCenter.isEmpty) return;
      final adjust = sprm.operand - (tap.rgdxaCenter[0] + tap.dxaGapHalf);
      for (var x = 0; x < tap.rgdxaCenter.length; x++) {
        tap.rgdxaCenter[x] += adjust;
      }
      return;
    case 0x9602:
      // sprmTDxaGapHalf
      if (tap.rgdxaCenter.isNotEmpty) {
        tap.rgdxaCenter[0] += tap.dxaGapHalf - sprm.operand;
      }
      tap.dxaGapHalf = sprm.operand;
      return;
    case 0x3403:
    case 0x3466:
      tap.cantSplit = sprm.operand != 0;
      return;
    case 0x3404:
      tap.tableHeader = sprm.operand != 0;
      return;
    case 0xD605:
      // sprmTTableBorders80: 6 × BRC80.
      tap
        ..brcTop = Brc.fromBrc80(grpprl, at)
        ..brcLeft = Brc.fromBrc80(grpprl, at + 4)
        ..brcBottom = Brc.fromBrc80(grpprl, at + 8)
        ..brcRight = Brc.fromBrc80(grpprl, at + 12)
        ..brcHorizontal = Brc.fromBrc80(grpprl, at + 16)
        ..brcVertical = Brc.fromBrc80(grpprl, at + 20);
      return;
    case 0xD613:
      // sprmTTableBorders (MS-DOC): 6 × BRC.
      tap
        ..brcTop = Brc.fromBrc(grpprl, at)
        ..brcLeft = Brc.fromBrc(grpprl, at + 8)
        ..brcBottom = Brc.fromBrc(grpprl, at + 16)
        ..brcRight = Brc.fromBrc(grpprl, at + 24)
        ..brcHorizontal = Brc.fromBrc(grpprl, at + 32)
        ..brcVertical = Brc.fromBrc(grpprl, at + 40);
      return;
    case 0x9407:
      tap.dyaRowHeight = sprm.operand;
      return;
    case 0x560B:
    case 0x5664:
      tap.bidi = sprm.operand != 0;
      return;
    case 0xD609:
      // sprmTDefTableShd80 (MS-DOC): SHD80 por célula.
      final count = sprm.variableOperand.length ~/ 2;
      for (var i = 0; i < count && i < tap.cells.length; i++) {
        tap.cells[i].shd = Shd.fromShd80(LittleEndian.getUShort(grpprl, at + i * 2));
      }
      return;
    case 0xD612:
    case 0xD616:
    case 0xD60C:
    case 0xD670:
    case 0xD671:
    case 0xD672:
      // sprmTDefTableShd / 2nd / 3rd (e as versões Raw) (MS-DOC): SHD de
      // 10 bytes para as células 0–21, 22–43 e 44–62.
      final first = switch (sprm.value) {
        0xD616 || 0xD671 => 22,
        0xD60C || 0xD672 => 44,
        _ => 0,
      };
      final count = sprm.variableOperand.length ~/ 10;
      for (var i = 0; i < count; i++) {
        final c = first + i;
        if (c >= tap.cells.length) break;
        tap.cells[c].shd = Shd.fromShd(grpprl, at + i * 10);
      }
      return;
    case 0xD660:
      // sprmTSetShdTable (MS-DOC)
      tap.shdTable = Shd.fromShd(grpprl, at);
      return;
    case 0xF614:
      // sprmTTableWidth (MS-DOC): ftsWidth + wWidth.
      tap
        ..ftsWidth = LittleEndian.getUByte(grpprl, at)
        ..wWidth = LittleEndian.getShort(grpprl, at + 1);
      return;
    case 0x7621:
      _insertCells(tap, sprm.operand);
      return;
    case 0x5624:
      // sprmTMerge (MS-DOC): itcFirst, itcLim.
      final first = LittleEndian.getUByte(grpprl, at);
      final lim = LittleEndian.getUByte(grpprl, at + 1);
      _forCells(tap, first, lim, (c) {
        c.firstMerged = false;
        c.merged = true;
      });
      if (first < tap.cells.length) {
        tap.cells[first]
          ..firstMerged = true
          ..merged = false;
      }
      return;
    case 0x5625:
      // sprmTSplit (MS-DOC)
      _forCells(tap, LittleEndian.getUByte(grpprl, at),
          LittleEndian.getUByte(grpprl, at + 1), (c) {
        c.firstMerged = false;
        c.merged = false;
      });
      return;
    case 0xD620:
    case 0xD62F:
      // sprmTSetBrc80 / sprmTSetBrc (MS-DOC): itcFirst, itcLim,
      // bordersToApply, BRC80/BRC.
      final first = LittleEndian.getUByte(grpprl, at);
      final lim = LittleEndian.getUByte(grpprl, at + 1);
      final which = LittleEndian.getUByte(grpprl, at + 2);
      final brc = sprm.value == 0xD620
          ? Brc.fromBrc80(grpprl, at + 3)
          : Brc.fromBrc(grpprl, at + 3);
      _forCells(tap, first, lim, (c) {
        if (which & 0x01 != 0) c.brcTop = brc;
        if (which & 0x02 != 0) c.brcLeft = brc;
        if (which & 0x04 != 0) c.brcBottom = brc;
        if (which & 0x08 != 0) c.brcRight = brc;
      });
      return;
    case 0xD62B:
      // sprmTVertMerge (MS-DOC): itc + VerticalMergeFlag.
      final itc = LittleEndian.getUByte(grpprl, at);
      final flags = LittleEndian.getUByte(grpprl, at + 1);
      if (itc < tap.cells.length) {
        tap.cells[itc]
          ..vertMerge = flags & 0x01 != 0
          ..vertRestart = flags & 0x02 != 0;
      }
      return;
    case 0xD62C:
      // sprmTVertAlign (MS-DOC): itcFirst, itcLim, vertAlign.
      final align = LittleEndian.getUByte(grpprl, at + 2);
      _forCells(tap, LittleEndian.getUByte(grpprl, at),
          LittleEndian.getUByte(grpprl, at + 1), (c) => c.vertAlign = align);
      return;
    case 0xD635:
      // sprmTCellWidth (MS-DOC): itcFirst, itcLim, ftsWidth, wWidth.
      final fts = LittleEndian.getUByte(grpprl, at + 2);
      final w = LittleEndian.getShort(grpprl, at + 3);
      _forCells(tap, LittleEndian.getUByte(grpprl, at),
          LittleEndian.getUByte(grpprl, at + 1), (c) {
        c
          ..ftsWidth = fts
          ..wWidth = w;
      });
      return;
    case 0xD632:
    case 0xD634:
      // sprmTCellPadding / sprmTCellPaddingDefault: itcFirst, itcLim,
      // grfbrc, ftsWidth, wWidth. O Java aplica 0xD634 às células do
      // intervalo; pela especificação ele é o padrão da TABELA (itcFirst=0,
      // itcLim=1 são nominais), então vai para o TAP.
      final first = LittleEndian.getUByte(grpprl, at);
      final lim = LittleEndian.getUByte(grpprl, at + 1);
      final grfbrc = LittleEndian.getUByte(grpprl, at + 2);
      final fts = LittleEndian.getUByte(grpprl, at + 3);
      final w = LittleEndian.getShort(grpprl, at + 4);
      // ftsWidth 3 = twips; 0/1 = nulo/automático (sem efeito).
      final value = fts == 3 ? w : (fts == 0 || fts == 1 ? 0 : w);
      if (sprm.value == 0xD634) {
        if (grfbrc & 0x01 != 0) tap.padTop = value;
        if (grfbrc & 0x02 != 0) tap.padLeft = value;
        if (grfbrc & 0x04 != 0) tap.padBottom = value;
        if (grfbrc & 0x08 != 0) tap.padRight = value;
      } else {
        _forCells(tap, first, lim, (c) {
          if (grfbrc & 0x01 != 0) c.padTop = value;
          if (grfbrc & 0x02 != 0) c.padLeft = value;
          if (grfbrc & 0x04 != 0) c.padBottom = value;
          if (grfbrc & 0x08 != 0) c.padRight = value;
        });
      }
      return;
    case 0x563A:
      tap.istd = sprm.operand & 0xffff;
      return;
    default:
      return;
  }
}

/// sprmTInsert (`case 0x21` do Java).
void _insertCells(TableProperties tap, int param) {
  var index = (param >> 24) & 0xff;
  final count = (param >> 16) & 0xff;
  final width = param & 0xffff;
  final itcMac = tap.itcMac;
  if (tap.rgdxaCenter.length < itcMac + 1) return;
  final centers = List<int>.filled(itcMac + count + 1, 0);
  final cells = List<TableCell>.generate(itcMac + count, (_) => TableCell());
  if (index >= itcMac) {
    index = itcMac;
    centers.setRange(0, itcMac + 1, tap.rgdxaCenter);
    cells.setRange(0, itcMac, tap.cells);
  } else {
    centers.setRange(0, index + 1, tap.rgdxaCenter);
    centers.setRange(index + count, itcMac + count + 1, tap.rgdxaCenter, index);
    cells.setRange(0, index, tap.cells);
    cells.setRange(index + count, itcMac + count, tap.cells, index);
  }
  for (var x = index; x < index + count; x++) {
    cells[x] = TableCell();
    centers[x] = (x > 0 ? centers[x - 1] : 0) + width;
  }
  centers[index + count] =
      (index + count > 0 ? centers[index + count - 1] : 0) + width;
  tap
    ..itcMac = itcMac + count
    ..rgdxaCenter = centers
    ..cells = cells;
}
