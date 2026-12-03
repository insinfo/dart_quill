// Port of org.apache.poi.hwpf.model.ComplexFileTable, TextPieceTable,
// TextPiece, PieceDescriptor e PropertyModifier (Apache POI, Apache-2.0).
//
// CLX = Prc* (0x01 | cbGrpprl (2) | grpprl) | Pcdt (0x02 | lcb (4) |
// PlcPcd). Cada PCD (8 bytes) = descriptor (2) | fc (4) | prm (2). Bit 30 de
// fc marca texto "comprimido" (8 bits, CP1252, fc real = (fc & ~0x40000000)
// / 2); sem ele o texto é UTF-16LE em fc.
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';
import 'plex.dart';

/// Um pedaço de texto contíguo no stream WordDocument.
class TextPiece {
  final int cpStart;
  final int cpEnd;

  /// Offset em bytes no stream WordDocument.
  final int fc;
  final bool unicode;

  /// PropertyModifier (prm) do PCD.
  final int prm;

  const TextPiece(this.cpStart, this.cpEnd, this.fc, this.unicode, this.prm);

  int get bytesPerChar => unicode ? 2 : 1;
  int get fcEnd => fc + (cpEnd - cpStart) * bytesPerChar;

  /// prm complexo (fComplex): índice em `ComplexFileTable.grpprls`.
  bool get prmComplex => prm & 0x0001 != 0;
  int get igrpprl => (prm & 0xfffe) >> 1;
}

/// CP1252 → Unicode para os bytes 0x80–0x9F (o resto é ISO-8859-1), como
/// os "compressed characters" do [MS-DOC] 2.4.1.
const List<int> _cp1252High = [
  0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
  0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
];

/// Tabela de pedaços + texto completo do documento.
class PieceTable {
  final List<TextPiece> pieces;

  /// grpprls dos Prc (referidos por prm complexos).
  final List<Uint8List> grpprls;

  /// Texto de todos os subdocumentos, indexado por CP.
  final String text;

  /// Quantidade de caracteres cujos bytes estavam fora do stream.
  final int missingChars;

  PieceTable._(this.pieces, this.grpprls, this.text, this.missingChars);

  factory PieceTable.read(Uint8List main, Uint8List table, int fcClx, int lcbClx) {
    if (lcbClx <= 0 || fcClx < 0 || fcClx >= table.length) {
      throw const FormatException('Documento sem tabela de pedaços (CLX).');
    }
    var offset = fcClx;
    final grpprls = <Uint8List>[];
    while (offset < table.length && table[offset] == 0x01) {
      offset++;
      final size = LittleEndian.getShort(table, offset);
      offset += 2;
      if (size < 0 || offset + size > table.length) {
        throw const FormatException('CLX corrompido (Prc fora do stream).');
      }
      grpprls.add(Uint8List.fromList(Uint8List.sublistView(table, offset, offset + size)));
      offset += size;
    }
    if (offset >= table.length || table[offset] != 0x02) {
      throw const FormatException(
          'Tabela de pedaços corrompida (byte 0x02 esperado no CLX).');
    }
    final pieceTableSize = LittleEndian.getInt(table, offset + 1);
    offset += 5;
    final plex = PlexOfCps.read(table, offset, pieceTableSize, 8);
    final pieces = <TextPiece>[];
    for (final node in plex.nodes) {
      var fc = LittleEndian.getInt(node.bytes, 2);
      final prm = LittleEndian.getUShort(node.bytes, 6);
      final unicode = fc & 0x40000000 == 0;
      if (!unicode) fc = (fc & 0x3FFFFFFF) ~/ 2;
      if (node.end < node.start) continue;
      pieces.add(TextPiece(node.start, node.end, fc, unicode, prm));
    }
    pieces.sort((a, b) => a.cpStart.compareTo(b.cpStart));
    var missing = 0;
    final buffer = StringBuffer();
    var cp = 0;
    for (final piece in pieces) {
      // Buracos entre pedaços (não deveriam existir) viram espaços para
      // manter o alinhamento de CP.
      while (cp < piece.cpStart) {
        buffer.writeCharCode(0x20);
        cp++;
        missing++;
      }
      for (var i = 0; i < piece.cpEnd - piece.cpStart; i++) {
        final at = piece.fc + i * piece.bytesPerChar;
        if (piece.unicode) {
          if (at + 1 < main.length) {
            buffer.writeCharCode(main[at] | (main[at + 1] << 8));
          } else {
            buffer.writeCharCode(0xFFFD);
            missing++;
          }
        } else {
          if (at < main.length) {
            final b = main[at];
            buffer.writeCharCode(b >= 0x80 && b <= 0x9F ? _cp1252High[b - 0x80] : b);
          } else {
            buffer.writeCharCode(0xFFFD);
            missing++;
          }
        }
      }
      cp = piece.cpEnd;
    }
    return PieceTable._(pieces, grpprls, buffer.toString(), missing);
  }

  /// Índice do pedaço que contém [cp], ou -1.
  int pieceIndexAt(int cp) {
    var lo = 0;
    var hi = pieces.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final p = pieces[mid];
      if (cp < p.cpStart) {
        hi = mid - 1;
      } else if (cp >= p.cpEnd) {
        lo = mid + 1;
      } else {
        return mid;
      }
    }
    return -1;
  }

  /// grpprl do prm complexo do pedaço, ou `null`.
  Uint8List? prmGrpprl(TextPiece piece) {
    if (!piece.prmComplex) return null;
    final i = piece.igrpprl;
    return i >= 0 && i < grpprls.length ? grpprls[i] : null;
  }
}
