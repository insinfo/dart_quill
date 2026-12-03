/// Peças internas do port POIFS/HWPF que valem um teste isolado: as que
/// divergem do Java de propósito ou que quebram em silêncio no dart2js.
library;

import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:dart_quill/src/office/document/doc/hwpf/sprm.dart';
import 'package:dart_quill/src/office/document/doc/hwpf/sprm_uncompressors.dart';
import 'package:dart_quill/src/office/document/doc/hwpf/properties.dart';
import 'package:dart_quill/src/office/document/doc/poifs/little_endian.dart';

void main() {
  group('LittleEndian', () {
    test('getUInt devolve sem sinal sem depender de << 24', () {
      final bytes = Uint8List.fromList([0xFF, 0xFF, 0xFF, 0xFF]);
      expect(LittleEndian.getUInt(bytes, 0), 0xFFFFFFFF);
      expect(LittleEndian.getInt(bytes, 0), -1);
    });

    test('leitura fora dos limites é FormatException, não RangeError cru', () {
      expect(() => LittleEndian.getUShort(Uint8List(1), 0), throwsFormatException);
    });
  });

  group('SPRM', () {
    test('operandos com o sinal do Java', () {
      // sprmPDxaLeft (0x845E) = -283.
      final grpprl = Uint8List.fromList([0x5E, 0x84, 0xE5, 0xFE]);
      final op = iterateSprms(grpprl).single;
      expect(op.value, 0x845E);
      expect(op.type, SprmOperation.typePap);
      expect(op.operand, -283);
    });

    test('sprmPChgTabs com cb = 255 segue o MS-DOC (não o POI)', () {
      // cb=255, 1 tabulação removida (pos 720, close 30), 1 adicionada
      // (pos 1440, TBD 0x01 = centralizada), seguida de sprmPJc80 = 2.
      final grpprl = Uint8List.fromList([
        0x15, 0xC6, 0xFF, // opcode + cb especial
        0x01, 0xD0, 0x02, 0x1E, 0x00, // del: n=1, pos, close
        0x01, 0xA0, 0x05, 0x01, // add: n=1, pos, tbd
        0x03, 0x24, 0x02, // sprmPJc80
      ]);
      final ops = iterateSprms(grpprl).toList();
      expect(ops.map((o) => o.value), [0xC615, 0x2403]);
      expect(ops.first.size, 12);
      final pap = applyPapSprms(ParagraphProperties(), grpprl, 0);
      expect(pap.jc, 2);
    });

    test('operação truncada encerra a iteração sem lançar', () {
      // sprmTDefTable com cb maior que o buffer.
      final grpprl = Uint8List.fromList([0x08, 0xD6, 0xFF, 0x00, 0x01]);
      expect(iterateSprms(grpprl), isEmpty);
    });
  });
}
