// Port of org.apache.poi.hwpf.sprm.SprmOperation / SprmIterator
// (Apache POI, Apache-2.0).
//
// Um SPRM é um opcode de 16 bits — ispmd (bits 0–8), fSpec (9), sgc (10–12,
// o tipo: 1 PAP, 2 CHP, 3 PIC, 4 SEP, 5 TAP) e spra (13–15, o tamanho do
// operando) — seguido do operando.
//
// Divergência deliberada do Java: o POI lê o operando de `sprmPChgTabs`
// (0xC615) com contagem de 2 bytes. O [MS-DOC] 2.6.2 define
// `PChgTabsOperand.cb` com 1 byte e um cálculo especial quando cb == 255;
// seguimos a especificação, porque a leitura de 2 bytes desalinha o resto
// do grpprl quando há tabulações removidas.
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';

/// Uma operação SPRM dentro de um grpprl.
class SprmOperation {
  static const int typePap = 1;
  static const int typeChp = 2;
  static const int typePic = 3;
  static const int typeSep = 4;
  static const int typeTap = 5;

  static const int _sprmPChgTabs = 0xC615;
  static const int _sprmTDefTable = 0xD608;

  final Uint8List grpprl;

  /// Offset do opcode.
  final int offset;

  /// Opcode sem sinal de 16 bits.
  final int value;

  /// Offset do operando (após opcode e, para tamanho variável, o cb).
  int operandOffset;

  /// Tamanho total da operação (opcode + operando), em bytes.
  late final int size;

  SprmOperation(this.grpprl, this.offset)
      : value = LittleEndian.getUShort(grpprl, offset),
        operandOffset = offset + 2 {
    size = _initSize();
  }

  int get operation => value & 0x1ff;
  int get type => (value & 0x1c00) >> 10;
  int get sizeCode => (value & 0xe000) >> 13;

  int _initSize() {
    switch (sizeCode) {
      case 0:
      case 1:
        return 3;
      case 2:
      case 4:
      case 5:
        return 4;
      case 3:
        return 6;
      case 7:
        return 5;
      case 6:
        if (value == _sprmTDefTable) {
          // cb de 2 bytes, "incrementado de 1" ([MS-DOC] TDefTableOperand).
          final cb = LittleEndian.getUShort(grpprl, operandOffset);
          operandOffset += 2;
          return cb + 3;
        }
        if (value == _sprmPChgTabs) {
          final cb = LittleEndian.getUByte(grpprl, operandOffset);
          operandOffset += 1;
          if (cb != 255) return cb + 3;
          // cb == 255: PChgTabsDelClose (1 + 4n) + PChgTabsAdd (1 + 3n).
          final del = LittleEndian.getUByte(grpprl, operandOffset);
          final addAt = operandOffset + 1 + del * 4;
          final add = LittleEndian.getUByte(grpprl, addAt);
          return 3 + 1 + del * 4 + 1 + add * 3;
        }
        final cb = LittleEndian.getUByte(grpprl, operandOffset);
        operandOffset += 1;
        return cb + 3;
      default:
        throw const FormatException('SPRM com código de tamanho inválido.');
    }
  }

  /// Operando numérico com a mesma semântica de `getOperand()` do Java:
  /// byte e short COM sinal, int com sinal, 3 bytes sem sinal.
  int get operand {
    switch (sizeCode) {
      case 0:
      case 1:
        return LittleEndian.getByte(grpprl, operandOffset);
      case 2:
      case 4:
      case 5:
        return LittleEndian.getShort(grpprl, operandOffset);
      case 3:
        return LittleEndian.getInt(grpprl, operandOffset);
      case 6:
        // Java: primeiros (até 4) bytes do operando variável.
        var result = 0;
        final len = LittleEndian.getUByte(grpprl, operandOffset - 1);
        for (var i = 0; i < len && i < 4; i++) {
          if (operandOffset + i >= grpprl.length) break;
          result += grpprl[operandOffset + i] * (1 << (8 * i));
        }
        return result;
      case 7:
        return grpprl[operandOffset] +
            grpprl[operandOffset + 1] * 0x100 +
            grpprl[operandOffset + 2] * 0x10000;
      default:
        throw const FormatException('SPRM com código de tamanho inválido.');
    }
  }

  /// Operando como byte sem sinal.
  int get operandUByte => LittleEndian.getUByte(grpprl, operandOffset);

  /// Bytes do operando variável (sem o cb).
  Uint8List get variableOperand {
    final end = (offset + size).clamp(operandOffset, grpprl.length);
    return Uint8List.sublistView(grpprl, operandOffset, end);
  }

  @override
  String toString() =>
      '[SPRM] (0x${value.toRadixString(16)}) @$offset size=$size';
}

/// Itera as operações de um grpprl a partir de [offset].
///
/// `hasNext` segue o Java (`_offset < length - 1`). Uma operação truncada
/// (o tamanho declarado ultrapassa o buffer) encerra a iteração em vez de
/// lançar, como o `try/catch` em volta dos uncompressors do POI.
Iterable<SprmOperation> iterateSprms(Uint8List grpprl, [int offset = 0]) sync* {
  var at = offset;
  while (at < grpprl.length - 1) {
    final SprmOperation op;
    try {
      op = SprmOperation(grpprl, at);
    } on FormatException {
      return;
    }
    if (op.size <= 0 || at + op.size > grpprl.length) return;
    yield op;
    at += op.size;
  }
}
