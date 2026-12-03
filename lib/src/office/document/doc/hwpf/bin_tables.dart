// Port of org.apache.poi.hwpf.model.CHPBinTable, PAPBinTable,
// FormattedDiskPage, CHPFormattedDiskPage, PAPFormattedDiskPage e PAPX
// (Apache POI, Apache-2.0).
//
// PlcBteChpx/PlcBtePapx mapam faixas de FC (bytes no WordDocument) para
// páginas FKP de 512 bytes (pn * 512). Cada FKP = rgfc[crun + 1] | rgb/rgbx
// | grpprls, com crun no byte 511.
//
// Em vez do `rebuild()` do POI (que converte tudo para CP e reagrupa), as
// fronteiras de parágrafo e de run são achadas como o [MS-DOC] 2.4.2/2.4.3
// descreve: CP → pedaço → FC → FKP; a entrada do FKP dá o FC limite, que
// volta a CP dentro do mesmo pedaço. O resultado é o mesmo do Java para
// documentos bem formados, sem a etapa quadrática de reagrupamento.
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';
import 'plex.dart';
import 'sprm.dart';

/// Uma página FKP já localizada no stream.
class Fkp {
  final Uint8List page;
  final int offset;
  final bool isPap;
  final int crun;
  final List<int> rgfc;

  Fkp._(this.page, this.offset, this.isPap, this.crun, this.rgfc);

  static Fkp? read(Uint8List main, int offset, bool isPap) {
    if (offset < 0 || offset + 512 > main.length) return null;
    final crun = main[offset + 511];
    if (crun == 0) return null;
    final rgfc = <int>[
      for (var i = 0; i <= crun; i++) LittleEndian.getInt(main, offset + i * 4),
    ];
    return Fkp._(main, offset, isPap, crun, rgfc);
  }

  int get fcFirst => rgfc.first;
  int get fcLim => rgfc.last;

  /// Índice da entrada com rgfc[i] <= fc < rgfc[i+1], ou -1.
  int indexOf(int fc) {
    var lo = 0;
    var hi = crun - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (fc < rgfc[mid]) {
        hi = mid - 1;
      } else if (fc >= rgfc[mid + 1]) {
        lo = mid + 1;
      } else {
        return mid;
      }
    }
    return -1;
  }

  /// CHPX da entrada [index] (`CHPFormattedDiskPage.getGrpprl`).
  Uint8List chpx(int index) {
    final b = page[offset + (crun + 1) * 4 + index];
    if (b == 0) return Uint8List(0);
    final at = offset + 2 * b;
    final size = page[at];
    if (at + 1 + size > offset + 512) return Uint8List(0);
    return Uint8List.sublistView(page, at + 1, at + 1 + size);
  }

  /// PAPX da entrada [index] (istd + grpprl) — `PAPFormattedDiskPage
  /// .getGrpprl`. bOffset 0 = parágrafo sem propriedades (istd 0).
  Uint8List papx(int index) {
    final bx = offset + (crun + 1) * 4 + index * 13;
    final b = page[bx];
    if (b == 0) return Uint8List(2);
    var papxOffset = 2 * b;
    var size = 2 * page[offset + papxOffset];
    if (size == 0) {
      size = 2 * page[offset + ++papxOffset];
    } else {
      size--;
    }
    final start = offset + papxOffset + 1;
    if (start + size > offset + 512 || size < 2) return Uint8List(2);
    return Uint8List.sublistView(page, start, start + size);
  }
}

/// Bin table (PlcBteChpx ou PlcBtePapx) com as FKPs carregadas.
class BinTable {
  final List<Fkp> fkps;

  BinTable._(this.fkps);

  factory BinTable.read(Uint8List main, Uint8List table, int fc, int lcb, bool isPap) {
    final plex = PlexOfCps.read(table, fc, lcb, 4);
    final fkps = <Fkp>[];
    for (final node in plex.nodes) {
      // PnFkp: 22 bits de número de página.
      final pn = LittleEndian.getInt(node.bytes, 0) & 0x3FFFFF;
      final fkp = Fkp.read(main, pn * 512, isPap);
      if (fkp != null) fkps.add(fkp);
    }
    fkps.sort((a, b) => a.fcFirst.compareTo(b.fcFirst));
    return BinTable._(fkps);
  }

  /// FKP e índice da entrada que cobre [fc].
  (Fkp, int)? lookup(int fc) {
    var lo = 0;
    var hi = fkps.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final fkp = fkps[mid];
      if (fc < fkp.fcFirst) {
        hi = mid - 1;
      } else if (fc >= fkp.fcLim) {
        lo = mid + 1;
      } else {
        final index = fkp.indexOf(fc);
        return index < 0 ? null : (fkp, index);
      }
    }
    return null;
  }
}

/// sprmPHugePapx: o grpprl real fica no stream Data (`PAPX.findHuge`).
Uint8List resolveHugePapx(Uint8List papx, Uint8List dataStream) {
  if (papx.length < 8 || dataStream.isEmpty) return papx;
  final sprm = SprmOperation(papx, 2);
  if ((sprm.operation == 0x45 || sprm.operation == 0x46) && sprm.sizeCode == 3) {
    final hugeOffset = sprm.operand;
    if (hugeOffset >= 0 && hugeOffset + 1 < dataStream.length) {
      final size = LittleEndian.getUShort(dataStream, hugeOffset);
      if (hugeOffset + 2 + size <= dataStream.length) {
        final out = Uint8List(size + 2)
          ..[0] = papx[0]
          ..[1] = papx[1];
        out.setRange(2, size + 2, dataStream, hugeOffset + 2);
        return out;
      }
    }
  }
  return papx;
}
