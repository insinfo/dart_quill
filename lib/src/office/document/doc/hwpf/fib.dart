// Port of org.apache.poi.hwpf.model.FileInformationBlock, FibBase,
// FibRgW97, FibRgLw97, FIBFieldHandler (Apache POI, Apache-2.0).
//
// O FIB abre o stream `WordDocument`. A ordem e os tamanhos seguem o Java e
// o [MS-DOC] 2.5.1:
//
//   FibBase (32) | csw (2) | FibRgW97 (28) | cslw (2) | FibRgLw97 (88)
//   | cbRgFcLcb (2) | FibRgFcLcb (cbRgFcLcb * 8) | cswNew (2) | FibRgCswNew
//
// Os offsets das estruturas variáveis (FibRgFcLcb) são lidos como pares
// (fc, lcb) indexados pelas constantes de [FibField], iguais às do
// `FIBFieldHandler` do POI.
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';

/// Índices dos pares fc/lcb de FibRgFcLcb97 (ver `FIBFieldHandler`).
abstract final class FibField {
  static const int stshfOrig = 0;
  static const int stshf = 1;
  static const int plcffndRef = 2;
  static const int plcffndTxt = 3;
  static const int plcfandRef = 4;
  static const int plcfandTxt = 5;
  static const int plcfSed = 6;
  static const int plcfHdd = 11;
  static const int plcfBteChpx = 12;
  static const int plcfBtePapx = 13;
  static const int sttbfFfn = 15;
  static const int plcfFldMom = 16;
  static const int plcfFldHdr = 17;
  static const int plcfFldFtn = 18;
  static const int sttbfBkmk = 21;
  static const int plcfBkf = 22;
  static const int plcfBkl = 23;
  static const int dop = 31;
  static const int clx = 33;
  static const int grpXstAtnOwners = 36;
  static const int sttbfAtnBkmk = 37;
  static const int plcSpaMom = 40;
  static const int plcSpaHdr = 41;
  static const int plcfAtnBkf = 42;
  static const int plcfAtnBkl = 43;
  static const int plcfendRef = 46;
  static const int plcfendTxt = 47;
  static const int plcfFldEdn = 48;
  static const int dggInfo = 50;
  static const int plcfTxbxTxt = 56;
  static const int plcfHdrTxbxTxt = 58;
  static const int plfLst = 73;
  static const int plfLfo = 74;

  /// FibRgFcLcb2002.fcAtrdExtra (Word 2002+): ATRDPost10 com a data de cada
  /// comentário, paralelo ao PlcfandRef. Fora do `FIBFieldHandler` do POI
  /// (que para em 92); índice de [MS-DOC] 2.5.9.
  static const int atrdExtra = 112;
}

/// File Information Block de um documento Word 97–2003.
class FileInformationBlock {
  /// Identificador mágico de um documento Word (FibBase.wIdent).
  static const int wordIdent = 0xA5EC;

  final int wIdent;

  /// nFib da FibBase (é este que o POI usa para recusar Word 6/95).
  final int baseNFib;
  final int lid;
  final int flags1;
  final int lKey;
  final int flags2;

  final int cbRgFcLcb;
  final int cswNew;
  final int nFibNew;

  // FibRgLw97 — contagens de caracteres de cada subdocumento.
  final int ccpText;
  final int ccpFtn;
  final int ccpHdd;
  final int ccpMcr;
  final int ccpAtn;
  final int ccpEdn;
  final int ccpTxbx;
  final int ccpHdrTxbx;

  final List<int> _fcLcb;

  FileInformationBlock._({
    required this.wIdent,
    required this.baseNFib,
    required this.lid,
    required this.flags1,
    required this.lKey,
    required this.flags2,
    required this.cbRgFcLcb,
    required this.cswNew,
    required this.nFibNew,
    required this.ccpText,
    required this.ccpFtn,
    required this.ccpHdd,
    required this.ccpMcr,
    required this.ccpAtn,
    required this.ccpEdn,
    required this.ccpTxbx,
    required this.ccpHdrTxbx,
    required List<int> fcLcb,
  }) : _fcLcb = fcLcb;

  /// Lê só a FibBase (32 bytes) — suficiente para decidir se o arquivo é
  /// Word 97+, Word 6/95 ou criptografado antes de interpretar o resto.
  static FileInformationBlock parse(Uint8List main) {
    if (main.length < 32) {
      throw const FormatException('Stream WordDocument truncado (sem FIB).');
    }
    final wIdent = LittleEndian.getUShort(main, 0x0);
    final baseNFib = LittleEndian.getUShort(main, 0x2);
    final lid = LittleEndian.getUShort(main, 0x6);
    final flags1 = LittleEndian.getUShort(main, 0xa);
    final lKey = LittleEndian.getInt(main, 0xe);
    final flags2 = LittleEndian.getUByte(main, 0x13);

    var offset = 32;
    // csw + FibRgW97 (14 shorts) + cslw.
    offset += 2 + 28 + 2;
    final lw = offset; // FibRgLw97 (22 ints) em 64.
    int lwInt(int index) =>
        main.length >= lw + index * 4 + 4 ? LittleEndian.getInt(main, lw + index * 4) : 0;

    var cbRgFcLcb = 0;
    var cswNew = 0;
    var nFibNew = -1;
    final fcLcb = <int>[];
    if (baseNFib >= 105 && main.length >= 154) {
      // `FileInformationBlock(byte[])`: após FibRgLw97 (88 bytes) vem
      // cbRgFcLcb, e o blob começa em 154 (`fillVariableFields(..., 154,
      // ...)`).
      offset = lw + 88;
      cbRgFcLcb = LittleEndian.getUShort(main, offset);
      offset += 2;
      for (var i = 0; i < cbRgFcLcb * 2; i++) {
        final at = offset + i * 4;
        fcLcb.add(at + 4 <= main.length ? LittleEndian.getInt(main, at) : 0);
      }
      offset += cbRgFcLcb * 8;
      if (offset + 2 <= main.length) {
        cswNew = LittleEndian.getUShort(main, offset);
        offset += 2;
        if (cswNew != 0 && offset + 2 <= main.length) {
          nFibNew = LittleEndian.getUShort(main, offset);
        }
      }
    }

    return FileInformationBlock._(
      wIdent: wIdent,
      baseNFib: baseNFib,
      lid: lid,
      flags1: flags1,
      lKey: lKey,
      flags2: flags2,
      cbRgFcLcb: cbRgFcLcb,
      cswNew: cswNew,
      nFibNew: nFibNew,
      ccpText: lwInt(3),
      ccpFtn: lwInt(4),
      ccpHdd: lwInt(5),
      ccpMcr: lwInt(6),
      ccpAtn: lwInt(7),
      ccpEdn: lwInt(8),
      ccpTxbx: lwInt(9),
      ccpHdrTxbx: lwInt(10),
      fcLcb: fcLcb,
    );
  }

  /// nFib efetivo (`getNFib()`): o de FibRgCswNew quando presente.
  int get nFib => cswNew == 0 ? baseNFib : nFibNew;

  bool get fDot => flags1 & 0x0001 != 0;
  bool get fComplex => flags1 & 0x0004 != 0;
  bool get fHasPic => flags1 & 0x0008 != 0;
  bool get fEncrypted => flags1 & 0x0100 != 0;
  bool get fWhichTblStm => flags1 & 0x0200 != 0;
  bool get fObfuscated => flags1 & 0x8000 != 0;

  /// Nome do stream de tabela (`0Table` ou `1Table`).
  String get tableStreamName => fWhichTblStm ? '1Table' : '0Table';

  /// Offset (no stream de tabela) do par [field] de FibRgFcLcb.
  int fc(int field) => field * 2 < _fcLcb.length ? _fcLcb[field * 2] : 0;

  /// Tamanho do par [field] de FibRgFcLcb.
  int lcb(int field) =>
      field * 2 + 1 < _fcLcb.length ? _fcLcb[field * 2 + 1] : 0;

  /// CP inicial de cada subdocumento, na ordem de `SubdocumentType`.
  int get cpFootnotes => ccpText;
  int get cpHeaders => cpFootnotes + ccpFtn;
  int get cpMacros => cpHeaders + ccpHdd;
  int get cpAnnotations => cpMacros + ccpMcr;
  int get cpEndnotes => cpAnnotations + ccpAtn;
  int get cpTextboxes => cpEndnotes + ccpEdn;
  int get cpHeaderTextboxes => cpTextboxes + ccpTxbx;
  int get cpEnd => cpHeaderTextboxes + ccpHdrTxbx;
}
