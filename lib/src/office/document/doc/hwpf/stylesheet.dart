// Port of org.apache.poi.hwpf.model.StyleSheet, StyleDescription, StdfBase,
// Stshif e UPX (Apache POI, Apache-2.0).
//
// STSH = cbStshi (2) | STSHI (cbStshi) | (cbStd (2) | STD)*cstd.
// STD  = StdfBase (10) [StdfPost2000 (8), quando cbSTDBaseInFile = 0x12]
//        | xstzName (cch + UTF-16 + nulo) | UPX* (cbUpx (2) + bytes, com
//        preenchimento até par).
//
// A herança (istdBase) é resolvida como `createPap`/`createChp` do Java,
// com uma diferença documentada: o CHP-raiz parte das fontes padrão de
// `Stshif.rgftcStandardChpStsh` (ftcAsci/ftcFE/ftcOther), que é o que o
// [MS-DOC] 2.9.271 define como padrão de estilo — o Java parte de ftc = 0.
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';
import 'properties.dart';
import 'sprm_uncompressors.dart';

/// Uma definição de estilo (STD).
class StyleDescription {
  /// stk: 1 parágrafo, 2 caractere, 3 tabela, 4 numeração.
  final int stk;
  final int sti;
  final int istdBase;
  final int istdNext;
  final String name;
  final bool hidden;
  final bool semiHidden;
  final bool qFormat;
  final List<Uint8List> upxs;

  StyleDescription._(this.stk, this.sti, this.istdBase, this.istdNext,
      this.name, this.hidden, this.semiHidden, this.qFormat, this.upxs);

  static const int paragraphStyle = 1;
  static const int characterStyle = 2;
  static const int tableStyle = 3;
  static const int numberingStyle = 4;

  /// PAPX do estilo (istd + grpprl), só para estilos de parágrafo.
  Uint8List? get papx => stk == paragraphStyle && upxs.isNotEmpty ? upxs[0] : null;

  /// CHPX do estilo (`getCHPX`).
  Uint8List? get chpx => switch (stk) {
        paragraphStyle => upxs.length > 1 ? upxs[1] : null,
        characterStyle => upxs.isNotEmpty ? upxs[0] : null,
        _ => null,
      };
}

/// Folha de estilos com PAP/CHP resolvidos por herança.
class StyleSheet {
  static const int nilStyle = 4095;

  final List<StyleDescription?> styles;
  final int ftcAscii;
  final int ftcFE;
  final int ftcOther;

  final Map<int, ParagraphProperties> _paps = {};
  final Map<int, CharacterProperties> _chps = {};

  StyleSheet._(this.styles, this.ftcAscii, this.ftcFE, this.ftcOther);

  static final StyleSheet empty = StyleSheet._(const [], 0, 0, 0);

  factory StyleSheet.read(Uint8List table, int offset, int lcb) {
    if (lcb <= 0 || offset + 2 > table.length) return empty;
    final start = offset;
    final cbStshi = LittleEndian.getUShort(table, offset);
    offset += 2;
    final cstd = LittleEndian.getUShort(table, offset);
    final cbStdBase = LittleEndian.getUShort(table, offset + 2);
    final ftcAscii =
        cbStshi >= 14 ? LittleEndian.getUShort(table, offset + 0xc) : 0;
    final ftcFE = cbStshi >= 16 ? LittleEndian.getUShort(table, offset + 0xe) : 0;
    final ftcOther =
        cbStshi >= 18 ? LittleEndian.getUShort(table, offset + 0x10) : 0;
    offset = start + 2 + cbStshi;
    final styles = <StyleDescription?>[];
    for (var x = 0; x < cstd; x++) {
      if (offset + 2 > table.length) break;
      final stdSize = LittleEndian.getUShort(table, offset);
      offset += 2;
      if (stdSize > 0 && offset + stdSize <= table.length) {
        styles.add(_readStd(table, offset, cbStdBase));
      } else {
        styles.add(null);
      }
      offset += stdSize;
    }
    return StyleSheet._(styles, ftcAscii, ftcFE, ftcOther);
  }

  static StyleDescription? _readStd(Uint8List std, int offset, int baseLength) {
    try {
      final info1 = LittleEndian.getUShort(std, offset);
      final info2 = LittleEndian.getUShort(std, offset + 2);
      final info3 = LittleEndian.getUShort(std, offset + 4);
      final grfstd = LittleEndian.getUShort(std, offset + 8);
      var nameStart = offset + baseLength;
      final nameLength = LittleEndian.getUShort(std, nameStart);
      nameStart += 2;
      final name = String.fromCharCodes([
        for (var i = 0; i < nameLength; i++)
          LittleEndian.getUShort(std, nameStart + i * 2),
      ]);
      var varOffset = nameStart + (nameLength + 1) * 2;
      final cupx = info3 & 0x000F;
      final upxs = <Uint8List>[];
      for (var x = 0; x < cupx; x++) {
        final upxSize = LittleEndian.getUShort(std, varOffset);
        varOffset += 2;
        upxs.add(Uint8List.fromList(
            Uint8List.sublistView(std, varOffset, varOffset + upxSize)));
        varOffset += upxSize;
        if (upxSize & 1 == 1) varOffset++;
      }
      return StyleDescription._(
        info2 & 0x000F,
        info1 & 0x0FFF,
        (info2 & 0xFFF0) >> 4,
        (info3 & 0xFFF0) >> 4,
        name,
        grfstd & 0x0002 != 0,
        grfstd & 0x0100 != 0,
        grfstd & 0x1000 != 0,
        upxs,
      );
    } on FormatException {
      return null;
    } on RangeError {
      return null;
    }
  }

  StyleDescription? style(int istd) =>
      istd >= 0 && istd < styles.length ? styles[istd] : null;

  /// CHP-raiz: padrão do CHP com as fontes padrão do STSHI.
  CharacterProperties get defaultChp => CharacterProperties()
    ..ftcAscii = ftcAscii
    ..ftcFE = ftcFE
    ..ftcOther = ftcOther
    ..ftcBi = ftcOther;

  /// PAP resolvido de um estilo de parágrafo (`getParagraphStyle`).
  ParagraphProperties paragraphStyle(int istd) =>
      _resolvePap(istd, 0)?.copy() ?? ParagraphProperties();

  /// CHP resolvido de um estilo (`getCharacterStyle`).
  CharacterProperties characterStyle(int istd) =>
      _resolveChp(istd, 0)?.copy() ?? defaultChp;

  /// Aplica um estilo de CARACTERE (sprmCIstd de um run) sobre o CHP do
  /// estilo de parágrafo: a cadeia istdBase do estilo de caractere, da raiz
  /// para o próprio estilo. O Java aplica só o CHPX do próprio estilo;
  /// percorrer a cadeia é o que o [MS-DOC] 2.4.6.4 descreve e só difere
  /// quando há estilos de caractere derivados.
  CharacterProperties applyCharacterStyle(
      CharacterProperties paragraphChp, int istd) {
    final chain = <StyleDescription>[];
    var current = istd;
    final seen = <int>{};
    while (current != nilStyle && seen.add(current)) {
      final sd = style(current);
      if (sd == null || sd.stk != StyleDescription.characterStyle) break;
      chain.add(sd);
      current = sd.istdBase;
    }
    var chp = paragraphChp;
    for (final sd in chain.reversed) {
      final chpx = sd.chpx;
      if (chpx != null) chp = applyChpSprms(chp, chpx, 0);
    }
    return chp.copy()..istd = istd;
  }

  ParagraphProperties? _resolvePap(int istd, int nesting) {
    final cached = _paps[istd];
    if (cached != null) return cached;
    final sd = style(istd);
    if (sd == null || nesting > 100) return null;
    final papx = sd.papx;
    var parent = ParagraphProperties();
    final base = sd.istdBase;
    if (base != nilStyle && base != istd) {
      parent = _resolvePap(base, nesting + 1) ?? ParagraphProperties();
    }
    final pap = papx == null || papx.length < 2
        ? parent.copy()
        : applyPapSprms(parent, papx, 2);
    pap.istd = istd;
    return _paps[istd] = pap;
  }

  CharacterProperties? _resolveChp(int istd, int nesting) {
    final cached = _chps[istd];
    if (cached != null) return cached;
    final sd = style(istd);
    if (sd == null || nesting > 100) return null;
    var parent = defaultChp;
    final base = sd.istdBase;
    if (base != nilStyle && base != istd) {
      parent = _resolveChp(base, nesting + 1) ?? defaultChp;
    }
    final chpx = sd.chpx;
    final chp = chpx == null ? parent.copy() : applyChpSprms(parent, chpx, 0);
    if (sd.stk == StyleDescription.characterStyle) chp.istd = istd;
    return _chps[istd] = chp;
  }
}
