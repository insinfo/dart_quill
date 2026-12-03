// Port of org.apache.poi.hwpf.model.ListTables, ListData, LSTF, ListLevel,
// LVLF, Xst, PlfLfo, LFO, LFOData e ListFormatOverrideLevel
// (Apache POI, Apache-2.0).
//
// PlfLst (em fcPlfLst) = cLst (2) | LSTF (28) * cLst; os LVLs vêm logo em
// seguida no stream de tabela, 1 (lista simples) ou 9 por LSTF.
// LVL = LVLF (28) | grpprlPapx | grpprlChpx | xst (cch + UTF-16).
// PlfLfo (em fcPlfLfo) = lfoMac (4) | LFO (16) * lfoMac | LFOData * lfoMac,
// e cada LFOData = cp (4) | LFOLVL * clfolvl (LFOLVLBase de 8 bytes, mais
// um LVL completo quando fFormatting).
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';

/// Um nível de lista (LVL).
class ListLevel {
  final int startAt;

  /// nfc ([MS-DOC] MSONFC): 0 decimal, 1/2 romanos, 3/4 letras, 0x17
  /// marcador, 0xFF nenhum…
  final int nfc;
  final int jc;
  final bool legal;
  final bool noRestart;
  final int ilvlRestartLim;

  /// rgbxchNums: posições (1-based) dos marcadores de nível em [text].
  final List<int> levelNumberPositions;

  /// ixchFollow: 0 tabulação, 1 espaço, 2 nada.
  final int follow;
  final Uint8List grpprlPapx;
  final Uint8List grpprlChpx;
  final String text;
  final int sizeInBytes;

  const ListLevel._(
      this.startAt,
      this.nfc,
      this.jc,
      this.legal,
      this.noRestart,
      this.ilvlRestartLim,
      this.levelNumberPositions,
      this.follow,
      this.grpprlPapx,
      this.grpprlChpx,
      this.text,
      this.sizeInBytes);

  /// `ListLevel.read`.
  static ListLevel read(Uint8List data, int start) {
    var offset = start;
    final startAt = LittleEndian.getInt(data, offset);
    final nfc = LittleEndian.getUByte(data, offset + 4);
    final info = LittleEndian.getUByte(data, offset + 5);
    final rgbxchNums = <int>[
      for (var i = 0; i < 9; i++) LittleEndian.getUByte(data, offset + 6 + i),
    ];
    final follow = LittleEndian.getUByte(data, offset + 0xf);
    final cbChpx = LittleEndian.getUByte(data, offset + 0x18);
    final cbPapx = LittleEndian.getUByte(data, offset + 0x19);
    final restartLim = LittleEndian.getUByte(data, offset + 0x1a);
    offset += 28;
    final papx = Uint8List.fromList(Uint8List.sublistView(data, offset, offset + cbPapx));
    offset += cbPapx;
    final chpx = Uint8List.fromList(Uint8List.sublistView(data, offset, offset + cbChpx));
    offset += cbChpx;
    final cch = LittleEndian.getUShort(data, offset);
    offset += 2;
    final text = String.fromCharCodes([
      for (var i = 0; i < cch; i++) LittleEndian.getUShort(data, offset + i * 2),
    ]);
    offset += cch * 2;
    return ListLevel._(
      startAt,
      nfc,
      info & 0x03,
      info & 0x04 != 0,
      info & 0x08 != 0,
      restartLim,
      rgbxchNums,
      follow,
      papx,
      chpx,
      text,
      offset - start,
    );
  }
}

/// Definição de lista (LSTF + níveis).
class ListData {
  final int lsid;
  final bool simple;
  final List<int> paragraphStyles;
  final List<ListLevel> levels;

  const ListData(this.lsid, this.simple, this.paragraphStyles, this.levels);
}

/// Sobrescrita de nível (LFOLVL).
class ListFormatOverrideLevel {
  final int ilvl;
  final int startAt;
  final bool overrideStart;
  final ListLevel? level;

  const ListFormatOverrideLevel(
      this.ilvl, this.startAt, this.overrideStart, this.level);
}

/// Instância de lista (LFO + LFOData), referida pelo ilfo (1-based).
class ListFormatOverride {
  final int lsid;
  final List<ListFormatOverrideLevel> levels;

  const ListFormatOverride(this.lsid, this.levels);
}

/// Tabelas de listas do documento.
class ListTables {
  final List<ListData> lists;
  final List<ListFormatOverride> overrides;

  const ListTables(this.lists, this.overrides);

  static const ListTables empty = ListTables([], []);

  factory ListTables.read(Uint8List table, int fcPlfLst, int lcbPlfLst,
      int fcPlfLfo, int lcbPlfLfo) {
    final lists = <ListData>[];
    if (fcPlfLst > 0 && lcbPlfLst > 0 && fcPlfLst + 2 <= table.length) {
      var offset = fcPlfLst;
      final cLst = LittleEndian.getUShort(table, offset);
      offset += 2;
      var levelOffset = offset + cLst * 28;
      for (var x = 0; x < cLst; x++) {
        final lsid = LittleEndian.getInt(table, offset);
        final styles = <int>[
          for (var i = 0; i < 9; i++) LittleEndian.getUShort(table, offset + 8 + i * 2),
        ];
        final flags = LittleEndian.getUByte(table, offset + 0x1a);
        final simple = flags & 0x01 != 0;
        offset += 28;
        final levels = <ListLevel>[];
        for (var y = 0; y < (simple ? 1 : 9); y++) {
          final lvl = ListLevel.read(table, levelOffset);
          levels.add(lvl);
          levelOffset += lvl.sizeInBytes;
        }
        lists.add(ListData(lsid, simple, styles, levels));
      }
    }
    final overrides = <ListFormatOverride>[];
    if (fcPlfLfo > 0 && lcbPlfLfo > 0 && fcPlfLfo + 4 <= table.length) {
      var offset = fcPlfLfo;
      final lfoMac = LittleEndian.getUInt(table, offset);
      offset += 4;
      if (lfoMac > 100000) {
        throw const FormatException('PlfLfo com contagem inválida.');
      }
      final lsids = <int>[];
      final counts = <int>[];
      for (var x = 0; x < lfoMac; x++) {
        lsids.add(LittleEndian.getInt(table, offset));
        counts.add(LittleEndian.getUByte(table, offset + 0xc));
        offset += 16;
      }
      for (var x = 0; x < lfoMac; x++) {
        offset += 4; // cp
        final levels = <ListFormatOverrideLevel>[];
        for (var y = 0; y < counts[x]; y++) {
          final startAt = LittleEndian.getInt(table, offset);
          final flags = LittleEndian.getInt(table, offset + 4);
          offset += 8;
          ListLevel? lvl;
          if (flags & 0x20 != 0) {
            lvl = ListLevel.read(table, offset);
            offset += lvl.sizeInBytes;
          }
          levels.add(ListFormatOverrideLevel(
              flags & 0x0F, startAt, flags & 0x10 != 0, lvl));
        }
        overrides.add(ListFormatOverride(lsids[x], levels));
      }
    }
    return ListTables(lists, overrides);
  }

  /// LFO de um ilfo (1-based), ou `null`.
  ListFormatOverride? lfo(int ilfo) =>
      ilfo >= 1 && ilfo <= overrides.length ? overrides[ilfo - 1] : null;

  /// Lista com [lsid], ou `null`.
  ListData? listById(int lsid) {
    for (final l in lists) {
      if (l.lsid == lsid) return l;
    }
    return null;
  }

  /// Nível efetivo (com sobrescrita de formatação do LFO, se houver).
  ListLevel? level(int ilfo, int ilvl) {
    final o = lfo(ilfo);
    if (o == null) return null;
    for (final lvl in o.levels) {
      if (lvl.ilvl == ilvl && lvl.level != null) return lvl.level;
    }
    final data = listById(o.lsid);
    if (data == null || data.levels.isEmpty) return null;
    return ilvl < data.levels.length ? data.levels[ilvl] : data.levels.first;
  }
}
