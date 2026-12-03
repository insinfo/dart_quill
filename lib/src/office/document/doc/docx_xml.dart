// Serialização das propriedades HWPF (CHP/PAP/SEP/TAP) em WordprocessingML.
//
// Cada função recebe o valor RESOLVIDO e a sua base (o estilo, ou o padrão
// do documento) e escreve só o que difere — o mesmo modelo de herança do
// OOXML (docDefaults → estilo → numeração → direto). A ordem dos filhos
// segue os schemas CT_RPr / CT_PPr / CT_SectPr / CT_TblPr / CT_TcPr do
// ECMA-376, que o Word exige.
library;

import '../xml/serializer.dart';
import 'hwpf/font_table.dart';
import 'hwpf/properties.dart';

String attr(String value) => XmlEscape.attribute(value);

String hex6(int rgb) => rgb.toRadixString(16).padLeft(6, '0').toUpperCase();

String colorValue(DocColor color) => color == null ? 'auto' : hex6(color);

/// brcType ([MS-DOC] 2.9.21) → ST_Border.
String borderStyle(int type) => switch (type) {
      0 || 0xFF => 'nil',
      1 => 'single',
      2 => 'thick',
      3 => 'double',
      5 => 'single',
      6 => 'dotted',
      7 => 'dashed',
      8 => 'dotDash',
      9 => 'dotDotDash',
      10 => 'triple',
      11 => 'thinThickSmallGap',
      12 => 'thickThinSmallGap',
      13 => 'thinThickThinSmallGap',
      14 => 'thinThickMediumGap',
      15 => 'thickThinMediumGap',
      16 => 'thinThickThinMediumGap',
      17 => 'thinThickLargeGap',
      18 => 'thickThinLargeGap',
      19 => 'thinThickThinLargeGap',
      20 => 'wave',
      21 => 'doubleWave',
      22 => 'dashSmallGap',
      23 => 'dashDotStroked',
      24 => 'threeDEmboss',
      25 => 'threeDEngrave',
      26 => 'outset',
      27 => 'inset',
      _ => 'single',
    };

/// Uma borda como elemento `<w:{name} .../>`.
String borderXml(String name, Brc brc) {
  if (brc.isNone) return '<w:$name w:val="nil"/>';
  // dptLineWidth em oitavos de ponto; hairline (5) vira a linha mínima.
  final size = brc.type == 5 ? 2 : (brc.width <= 0 ? 4 : brc.width);
  final buffer = StringBuffer('<w:$name w:val="${borderStyle(brc.type)}" '
      'w:sz="$size" w:space="${brc.space}" w:color="${colorValue(brc.color)}"');
  if (brc.shadow) buffer.write(' w:shadow="1"');
  if (brc.frame) buffer.write(' w:frame="1"');
  buffer.write('/>');
  return buffer.toString();
}

/// Ipat → ST_Shd.
String shadingPattern(int ipat) {
  const named = {
    0: 'clear', 1: 'solid', 2: 'pct5', 3: 'pct10', 4: 'pct20', 5: 'pct25',
    6: 'pct30', 7: 'pct40', 8: 'pct50', 9: 'pct60', 10: 'pct70', 11: 'pct75',
    12: 'pct80', 13: 'pct90', 14: 'horzStripe', 15: 'vertStripe',
    16: 'reverseDiagStripe', 17: 'diagStripe', 18: 'horzCross',
    19: 'diagCross', 20: 'thinHorzStripe', 21: 'thinVertStripe',
    22: 'thinReverseDiagStripe', 23: 'thinDiagStripe', 24: 'thinHorzCross',
    25: 'thinDiagCross', 0x25: 'pct12', 0x26: 'pct15', 0x2B: 'pct35',
    0x2C: 'pct37', 0x2E: 'pct45', 0x31: 'pct55', 0x33: 'pct62',
    0x34: 'pct65', 0x39: 'pct85', 0x3A: 'pct87', 0x3C: 'pct95',
  };
  final name = named[ipat];
  if (name != null) return name;
  // Percentuais finos sem equivalente exato (2,5%, 7,5%…): o mais próximo.
  const fine = {
    0x23: 'pct5', 0x24: 'pct10', 0x27: 'pct20', 0x28: 'pct20', 0x29: 'pct25',
    0x2A: 'pct30', 0x2D: 'pct40', 0x2F: 'pct50', 0x30: 'pct50', 0x32: 'pct60',
    0x35: 'pct70', 0x36: 'pct70', 0x37: 'pct75', 0x38: 'pct80', 0x3B: 'pct90',
    0x3D: 'pct95', 0x3E: 'pct95',
  };
  return fine[ipat] ?? 'clear';
}

String shadingXml(Shd shd) {
  if (shd.ipat == 0xFFFF) return '<w:shd w:val="nil"/>';
  // Sólido = 100% da cor de frente: vira preenchimento simples, que é como
  // o Word mostra e como editores sem padrões desenham.
  if (shd.ipat == 1) {
    return '<w:shd w:val="clear" w:color="auto" '
        'w:fill="${shd.fore == null ? '000000' : hex6(shd.fore!)}"/>';
  }
  return '<w:shd w:val="${shadingPattern(shd.ipat)}" '
      'w:color="${colorValue(shd.fore)}" w:fill="${colorValue(shd.back)}"/>';
}

/// kul → ST_Underline.
String underlineStyle(int kul) => switch (kul) {
      0 => 'none',
      1 => 'single',
      2 => 'words',
      3 => 'double',
      4 => 'dotted',
      6 => 'thick',
      7 => 'dash',
      9 => 'dotDash',
      10 => 'dotDotDash',
      11 => 'wave',
      20 => 'dottedHeavy',
      23 => 'dashedHeavy',
      25 => 'dashDotHeavy',
      26 => 'dashDotDotHeavy',
      27 => 'wavyHeavy',
      39 => 'dashLong',
      43 => 'wavyDouble',
      55 => 'dashLongHeavy',
      _ => 'single',
    };

/// icoHighlight → ST_HighlightColor.
String? highlightName(int ico) => switch (ico) {
      1 => 'black',
      2 => 'blue',
      3 => 'cyan',
      4 => 'green',
      5 => 'magenta',
      6 => 'red',
      7 => 'yellow',
      8 => 'white',
      9 => 'darkBlue',
      10 => 'darkCyan',
      11 => 'darkGreen',
      12 => 'darkMagenta',
      13 => 'darkRed',
      14 => 'darkYellow',
      15 => 'darkGray',
      16 => 'lightGray',
      _ => null,
    };

String _toggle(String name, bool value) =>
    value ? '<w:$name/>' : '<w:$name w:val="0"/>';

/// `w:rPr` com o que [chp] difere de [base]. [styleId] vira `w:rStyle`.
String runPropertiesXml(CharacterProperties chp, CharacterProperties base,
    FontTable fonts,
    {String? styleId, bool wrap = true}) {
  final b = StringBuffer();
  if (styleId != null) b.write('<w:rStyle w:val="${attr(styleId)}"/>');
  final fontAttrs = StringBuffer();
  void font(String name, int ftc, int baseFtc) {
    if (ftc == baseFtc) return;
    final family = fonts.nameOf(ftc);
    if (family != null) fontAttrs.write(' w:$name="${attr(family)}"');
  }

  font('ascii', chp.ftcAscii, base.ftcAscii);
  font('hAnsi', chp.ftcOther, base.ftcOther);
  font('eastAsia', chp.ftcFE, base.ftcFE);
  font('cs', chp.ftcBi, base.ftcBi);
  if (fontAttrs.isNotEmpty) b.write('<w:rFonts$fontAttrs/>');
  if (chp.bold != base.bold) b.write(_toggle('b', chp.bold));
  if (chp.boldBi != base.boldBi) b.write(_toggle('bCs', chp.boldBi));
  if (chp.italic != base.italic) b.write(_toggle('i', chp.italic));
  if (chp.italicBi != base.italicBi) b.write(_toggle('iCs', chp.italicBi));
  if (chp.caps != base.caps) b.write(_toggle('caps', chp.caps));
  if (chp.smallCaps != base.smallCaps) b.write(_toggle('smallCaps', chp.smallCaps));
  if (chp.strike != base.strike) b.write(_toggle('strike', chp.strike));
  if (chp.dstrike != base.dstrike) b.write(_toggle('dstrike', chp.dstrike));
  if (chp.outline != base.outline) b.write(_toggle('outline', chp.outline));
  if (chp.shadow != base.shadow) b.write(_toggle('shadow', chp.shadow));
  if (chp.emboss != base.emboss) b.write(_toggle('emboss', chp.emboss));
  if (chp.imprint != base.imprint) b.write(_toggle('imprint', chp.imprint));
  if (chp.noProof != base.noProof) b.write(_toggle('noProof', chp.noProof));
  if (chp.vanish != base.vanish) b.write(_toggle('vanish', chp.vanish));
  if (chp.color != base.color) b.write('<w:color w:val="${colorValue(chp.color)}"/>');
  if (chp.dxaSpace != base.dxaSpace) b.write('<w:spacing w:val="${chp.dxaSpace}"/>');
  if (chp.charScale != base.charScale && chp.charScale > 0) {
    b.write('<w:w w:val="${chp.charScale}"/>');
  }
  if (chp.hpsKern != base.hpsKern) b.write('<w:kern w:val="${chp.hpsKern}"/>');
  if (chp.hpsPos != base.hpsPos) b.write('<w:position w:val="${chp.hpsPos}"/>');
  if (chp.hps != base.hps) b.write('<w:sz w:val="${chp.hps}"/>');
  if (chp.hpsBi != base.hpsBi) b.write('<w:szCs w:val="${chp.hpsBi}"/>');
  final hl = chp.highlight ? highlightName(chp.icoHighlight) : null;
  final baseHl = base.highlight ? highlightName(base.icoHighlight) : null;
  if (hl != baseHl) b.write('<w:highlight w:val="${hl ?? 'none'}"/>');
  if (chp.kul != base.kul) b.write('<w:u w:val="${underlineStyle(chp.kul)}"/>');
  if (chp.brc != base.brc && chp.brc != null) b.write(borderXml('bdr', chp.brc!));
  if (chp.shd != base.shd && chp.shd != null) b.write(shadingXml(chp.shd!));
  if (chp.iss != base.iss) {
    b.write('<w:vertAlign w:val="${switch (chp.iss) {
      1 => 'superscript',
      2 => 'subscript',
      _ => 'baseline',
    }}"/>');
  }
  if (b.isEmpty) return '';
  return wrap ? '<w:rPr>$b</w:rPr>' : b.toString();
}

/// jc → ST_Jc.
String justification(int jc) => switch (jc) {
      1 => 'center',
      2 => 'right',
      3 => 'both',
      4 => 'distribute',
      5 => 'mediumKashida',
      7 => 'highKashida',
      8 => 'lowKashida',
      9 => 'thaiDistribute',
      _ => 'left',
    };

const _tabAlign = ['left', 'center', 'right', 'decimal', 'bar', 'left', 'left', 'left'];
const _tabLeader = ['none', 'dot', 'hyphen', 'underscore', 'heavy', 'middleDot', 'none', 'none'];

/// Filhos de `w:pPr` (sem pStyle/rPr/sectPr) com o que [pap] difere de
/// [base]. [numPr] é o XML de numeração já resolvido (ou vazio).
///
/// [forceIndent] grava `w:ind` completo mesmo sem diferença: num parágrafo
/// numerado o OOXML põe o recuo do nível de lista ACIMA do estilo, enquanto
/// no `.doc` o PAP final já traz o recuo efetivo; gravá-lo direto elimina a
/// ambiguidade de precedência.
String paragraphPropertiesBody(ParagraphProperties pap, ParagraphProperties base,
    {String numPr = '', bool forceIndent = false}) {
  final b = StringBuffer();
  if (pap.keepFollow != base.keepFollow) b.write(_toggle('keepNext', pap.keepFollow));
  if (pap.keep != base.keep) b.write(_toggle('keepLines', pap.keep));
  if (pap.pageBreakBefore != base.pageBreakBefore) {
    b.write(_toggle('pageBreakBefore', pap.pageBreakBefore));
  }
  if (pap.widowControl != base.widowControl) {
    b.write(_toggle('widowControl', pap.widowControl));
  }
  b.write(numPr);
  if (pap.noLineNumbers != base.noLineNumbers) {
    b.write(_toggle('suppressLineNumbers', pap.noLineNumbers));
  }
  final borders = StringBuffer();
  void border(String name, Brc? value, Brc? baseValue) {
    if (value == baseValue || value == null) return;
    borders.write(borderXml(name, value));
  }

  border('top', pap.brcTop, base.brcTop);
  border('left', pap.brcLeft, base.brcLeft);
  border('bottom', pap.brcBottom, base.brcBottom);
  border('right', pap.brcRight, base.brcRight);
  border('between', pap.brcBetween, base.brcBetween);
  border('bar', pap.brcBar, base.brcBar);
  if (borders.isNotEmpty) b.write('<w:pBdr>$borders</w:pBdr>');
  if (pap.shd != base.shd && pap.shd != null) b.write(shadingXml(pap.shd!));
  if (!_sameTabs(pap.tabs, base.tabs)) {
    final tabs = StringBuffer();
    final positions = {...pap.tabs.keys, ...base.tabs.keys}.toList()..sort();
    for (final pos in positions) {
      final tab = pap.tabs[pos];
      final inherited = base.tabs[pos];
      if (tab == null) {
        tabs.write('<w:tab w:val="clear" w:pos="$pos"/>');
      } else if (tab != inherited) {
        tabs.write('<w:tab w:val="${_tabAlign[tab.jc & 7]}" '
            '${tab.leader != 0 ? 'w:leader="${_tabLeader[tab.leader & 7]}" ' : ''}'
            'w:pos="$pos"/>');
      }
    }
    if (tabs.isNotEmpty) b.write('<w:tabs>$tabs</w:tabs>');
  }
  if (pap.noAutoHyph != base.noAutoHyph) {
    b.write(_toggle('suppressAutoHyphens', pap.noAutoHyph));
  }
  if (pap.bidi != base.bidi) b.write(_toggle('bidi', pap.bidi));
  if (pap.dyaBefore != base.dyaBefore ||
      pap.dyaAfter != base.dyaAfter ||
      pap.beforeAuto != base.beforeAuto ||
      pap.afterAuto != base.afterAuto ||
      pap.lspd != base.lspd) {
    final line = pap.lspd;
    final rule = line.multiple ? 'auto' : (line.dyaLine < 0 ? 'exact' : 'atLeast');
    b.write('<w:spacing w:before="${pap.dyaBefore}"'
        '${pap.beforeAuto ? ' w:beforeAutospacing="1"' : (base.beforeAuto ? ' w:beforeAutospacing="0"' : '')}'
        ' w:after="${pap.dyaAfter}"'
        '${pap.afterAuto ? ' w:afterAutospacing="1"' : (base.afterAuto ? ' w:afterAutospacing="0"' : '')}'
        ' w:line="${line.dyaLine.abs()}" w:lineRule="$rule"/>');
  }
  if (forceIndent ||
      pap.dxaLeft != base.dxaLeft ||
      pap.dxaRight != base.dxaRight ||
      pap.dxaLeft1 != base.dxaLeft1) {
    // Os atributos de w:ind herdam um a um: só o que difere é gravado.
    b.write('<w:ind');
    if (forceIndent || pap.dxaLeft != base.dxaLeft) b.write(' w:left="${pap.dxaLeft}"');
    if (forceIndent || pap.dxaRight != base.dxaRight) b.write(' w:right="${pap.dxaRight}"');
    if (forceIndent || pap.dxaLeft1 != base.dxaLeft1) {
      b.write(pap.dxaLeft1 < 0
          ? ' w:hanging="${-pap.dxaLeft1}"'
          : ' w:firstLine="${pap.dxaLeft1}"');
    }
    b.write('/>');
  }
  if (pap.contextualSpacing != base.contextualSpacing) {
    b.write(_toggle('contextualSpacing', pap.contextualSpacing));
  }
  if (pap.effectiveJc != base.effectiveJc) {
    b.write('<w:jc w:val="${justification(pap.effectiveJc)}"/>');
  }
  if (pap.lvl != base.lvl && pap.lvl >= 0 && pap.lvl <= 9) {
    b.write('<w:outlineLvl w:val="${pap.lvl}"/>');
  }
  return b.toString();
}

bool _sameTabs(Map<int, TabStop> a, Map<int, TabStop> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}
