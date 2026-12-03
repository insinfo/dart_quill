// Port of org.apache.poi.hwpf.model.PlexOfCps / GenericPropertyNode
// (Apache POI, Apache-2.0).
//
// Uma PLC é um array de n+1 CPs (int32) seguido de n estruturas de
// [cbStruct] bytes: a entrada i cobre o intervalo [cp[i], cp[i+1]).
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';

/// Entrada de uma PLC: intervalo de CPs + bytes da estrutura.
class PlexNode {
  final int start;
  final int end;
  final Uint8List bytes;

  const PlexNode(this.start, this.end, this.bytes);
}

/// PLC genérica (`PlexOfCps`).
class PlexOfCps {
  /// Mesmo teto defensivo do POI (`MAX_NUMBER_OF_PROPERTIES`).
  static const int maxProperties = 100000;

  final List<PlexNode> nodes;

  PlexOfCps._(this.nodes);

  static final PlexOfCps empty = PlexOfCps._(const []);

  /// Lê a PLC de [cb] bytes a partir de [start] em [buf].
  factory PlexOfCps.read(Uint8List buf, int start, int cb, int cbStruct) {
    if (cb <= 0 || start < 0 || start + cb > buf.length) return empty;
    final iMac = (cb - 4) ~/ (4 + cbStruct);
    if (iMac <= 0) return empty;
    if (iMac > maxProperties) {
      throw FormatException('PLC com $iMac entradas excede o limite.');
    }
    final structBase = start + 4 * (iMac + 1);
    return PlexOfCps._([
      for (var x = 0; x < iMac; x++)
        PlexNode(
          LittleEndian.getInt(buf, start + x * 4),
          LittleEndian.getInt(buf, start + (x + 1) * 4),
          Uint8List.sublistView(
              buf, structBase + cbStruct * x, structBase + cbStruct * (x + 1)),
        ),
    ]);
  }

  /// Lê só o array de CPs de uma PLC sem estruturas (PlcfHdd, PlcffndTxt…):
  /// devolve todos os n+1 CPs.
  static List<int> readCps(Uint8List buf, int start, int cb) {
    if (cb < 4 || start < 0 || start + cb > buf.length) return const [];
    return [
      for (var i = 0; i < cb ~/ 4; i++) LittleEndian.getInt(buf, start + i * 4),
    ];
  }

  int get length => nodes.length;
}
