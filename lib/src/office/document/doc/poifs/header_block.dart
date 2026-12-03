// Port of org.apache.poi.poifs.storage.HeaderBlock (Apache POI, Apache-2.0).
//
// Copiado do port `poe` (lib/src/poifs/storage/header_block.dart) e reduzido
// à leitura. Acrescenta o `miniStreamCutoff` do cabeçalho (offset 56), que o
// POI também lê, em vez de supor 4096.
library;

import 'dart:typed_data';

import 'little_endian.dart';

/// Assinatura de um arquivo OLE2/CFB (`D0 CF 11 E0 A1 B1 1A E1`).
const List<int> ole2Magic = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];

/// `true` quando [bytes] começa com a assinatura OLE2.
bool hasOle2Magic(Uint8List bytes) {
  if (bytes.length < ole2Magic.length) return false;
  for (var i = 0; i < ole2Magic.length; i++) {
    if (bytes[i] != ole2Magic[i]) return false;
  }
  return true;
}

/// Cabeçalho de 512 bytes de um arquivo OLE2.
class HeaderBlock {
  static const int headerSize = 512;

  final int bigBlockSize; // 512 ou 4096
  final int bATCount;
  final int propertyStart;
  final int miniStreamCutoff;
  final int sbatStart;
  final int sbatCount;
  final int xbatStart;
  final int xbatCount;
  final List<int> bATArray;

  HeaderBlock._({
    required this.bigBlockSize,
    required this.bATCount,
    required this.propertyStart,
    required this.miniStreamCutoff,
    required this.sbatStart,
    required this.sbatCount,
    required this.xbatStart,
    required this.xbatCount,
    required this.bATArray,
  });

  factory HeaderBlock.parse(Uint8List data) {
    if (data.length < headerSize) {
      throw const FormatException(
          'Cabeçalho OLE2 truncado (esperado 512 bytes).');
    }
    if (!hasOle2Magic(data)) {
      throw const FormatException(
          'Assinatura OLE2/CFB inválida (não é D0 CF 11 E0 A1 B1 1A E1).');
    }
    final sectorShift = LittleEndian.getUShort(data, 30);
    if (sectorShift != 9 && sectorShift != 12) {
      throw FormatException('Tamanho de setor OLE2 inválido (2^$sectorShift).');
    }
    final cutoff = LittleEndian.getInt(data, 56);
    final bATArray = <int>[
      for (var i = 0; i < 109; i++) LittleEndian.getInt(data, 76 + i * 4),
    ];
    return HeaderBlock._(
      bigBlockSize: 1 << sectorShift,
      bATCount: LittleEndian.getInt(data, 44),
      propertyStart: LittleEndian.getInt(data, 48),
      miniStreamCutoff: cutoff > 0 ? cutoff : 4096,
      sbatStart: LittleEndian.getInt(data, 60),
      sbatCount: LittleEndian.getInt(data, 64),
      xbatStart: LittleEndian.getInt(data, 68),
      xbatCount: LittleEndian.getInt(data, 72),
      bATArray: bATArray,
    );
  }
}
