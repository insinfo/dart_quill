/// Column widths use twips for numeric Word grids and CSS pixels for
/// table-better/Quill maps. Layout and DOCX must resolve the same units.
int? officeColumnWidthTwips(dynamic value) {
  if (value is num) return value.round();
  if (value is! Map) return null;
  final explicitTwips =
      value['widthTwips'] ?? (value['unit'] == 'twips' ? value['width'] : null);
  if (explicitTwips != null) {
    return explicitTwips is num
        ? explicitTwips.round()
        : int.tryParse('$explicitTwips');
  }
  final rawPx = value['width'];
  final px = rawPx is num ? rawPx.toDouble() : double.tryParse('$rawPx');
  return px == null ? null : (px * 15).round();
}
