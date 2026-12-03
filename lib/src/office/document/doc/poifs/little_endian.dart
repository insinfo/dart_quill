// Port of org.apache.poi.util.LittleEndian (Apache POI, Apache-2.0).
//
// Copiado do port `poe` (lib/src/common/io/little_endian.dart, mesmo autor)
// e reduzido ao que o leitor de `.doc` usa: só leitura, com limites
// verificados — um `.doc` corrompido não pode derrubar o conversor com
// RangeError opaco, então os acessos fora do buffer viram FormatException.
library;

import 'dart:typed_data';

/// Leitura little-endian sobre [Uint8List] + offset, como o POI faz sobre
/// `byte[]`.
class LittleEndian {
  LittleEndian._();

  static void _check(Uint8List data, int offset, int size) {
    if (offset < 0 || offset + size > data.length) {
      throw FormatException(
          'Leitura fora do buffer (offset $offset, tamanho $size, '
          'buffer ${data.length}).');
    }
  }

  static int getUByte(Uint8List data, int offset) {
    _check(data, offset, 1);
    return data[offset];
  }

  /// Byte com sinal (equivale ao `byte` do Java).
  static int getByte(Uint8List data, int offset) {
    final v = getUByte(data, offset);
    return v < 0x80 ? v : v - 0x100;
  }

  static int getUShort(Uint8List data, int offset) {
    _check(data, offset, 2);
    return data[offset] | (data[offset + 1] << 8);
  }

  static int getShort(Uint8List data, int offset) {
    final v = getUShort(data, offset);
    return v < 0x8000 ? v : v - 0x10000;
  }

  /// Inteiro sem sinal de 32 bits.
  ///
  /// Montado com aritmética, não com `<< 24`: no dart2js os operadores de
  /// bit são de 32 bits COM sinal, e o byte alto viraria número negativo.
  static int getUInt(Uint8List data, int offset) {
    _check(data, offset, 4);
    return data[offset] +
        data[offset + 1] * 0x100 +
        data[offset + 2] * 0x10000 +
        data[offset + 3] * 0x1000000;
  }

  /// Inteiro com sinal de 32 bits.
  static int getInt(Uint8List data, int offset) {
    final v = getUInt(data, offset);
    return v < 0x80000000 ? v : v - 0x100000000;
  }

  /// Converte um valor sem sinal de 8 bits em `byte` Java com sinal.
  static int toSignedByte(int value) {
    final v = value & 0xff;
    return v < 0x80 ? v : v - 0x100;
  }

  /// Converte um valor sem sinal de 16 bits em `short` Java com sinal.
  static int toSignedShort(int value) {
    final v = value & 0xffff;
    return v < 0x8000 ? v : v - 0x10000;
  }
}
