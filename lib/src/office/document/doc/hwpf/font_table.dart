// Port of org.apache.poi.hwpf.model.FontTable e Ffn (Apache POI, Apache-2.0).
//
// SttbfFfn = cData (2) | cbExtra (2) | FFN*. Cada FFN: cbFfnM1 (1), info
// (prq 0x03, fTrueType 0x04, ff 0x70), wWeight (2), chs (1), ixchSzAlt (1),
// panose (10), fs (24) e o nome UTF-16 terminado em nulo (+ nome
// alternativo a partir de ixchSzAlt).
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';

/// Uma fonte (FFN).
class Ffn {
  final String name;
  final String? altName;
  final int charset;

  /// Família (ff): 0 desconhecida, 1 roman, 2 swiss, 3 modern, 4 script,
  /// 5 decorative.
  final int family;

  /// Pitch (prq): 0 padrão, 1 fixo, 2 variável.
  final int pitch;
  final bool trueType;

  const Ffn(this.name, this.altName, this.charset, this.family, this.pitch,
      this.trueType);
}

/// Tabela de fontes do documento.
class FontTable {
  final List<Ffn> fonts;

  const FontTable(this.fonts);

  static const FontTable empty = FontTable([]);

  factory FontTable.read(Uint8List table, int offset, int lcb) {
    if (lcb <= 0 || offset + 4 > table.length) return empty;
    final end = offset + lcb;
    final count = LittleEndian.getUShort(table, offset);
    offset += 4;
    final fonts = <Ffn>[];
    for (var i = 0; i < count && offset < end; i++) {
      final size = LittleEndian.getUByte(table, offset) + 1;
      if (size < 40 || offset + size > table.length) break;
      final info = LittleEndian.getUByte(table, offset + 1);
      final chs = LittleEndian.getUByte(table, offset + 4);
      final ixchSzAlt = LittleEndian.getUByte(table, offset + 5);
      final chars = <int>[
        for (var p = offset + 40; p + 1 < offset + size; p += 2)
          LittleEndian.getUShort(table, p),
      ];
      String readZ(int from) {
        final buffer = StringBuffer();
        for (var k = from; k < chars.length && chars[k] != 0; k++) {
          buffer.writeCharCode(chars[k]);
        }
        return buffer.toString();
      }

      final alt = ixchSzAlt > 0 && ixchSzAlt < chars.length ? readZ(ixchSzAlt) : '';
      fonts.add(Ffn(readZ(0), alt.isEmpty ? null : alt, chs,
          (info & 0x70) >> 4, info & 0x03, info & 0x04 != 0));
      offset += size;
    }
    return FontTable(fonts);
  }

  /// Nome da fonte [ftc], ou `null` se o índice não existir.
  String? nameOf(int ftc) =>
      ftc >= 0 && ftc < fonts.length && fonts[ftc].name.isNotEmpty
          ? fonts[ftc].name
          : null;
}
