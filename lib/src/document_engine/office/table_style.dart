import '../../office/ce_xml.dart';

/// Appearance flags in tblLook; these do not repeat a row on later pages.
enum OfficeTableStyleOption {
  headerRow('firstRow'),
  totalRow('lastRow'),
  firstColumn('firstColumn'),
  lastColumn('lastColumn'),
  bandedRows('noHBand', inverted: true),
  bandedColumns('noVBand', inverted: true);

  const OfficeTableStyleOption(this.flag, {this.inverted = false});
  final String flag;
  final bool inverted;
}

const _lookBits = {
  'firstRow': 0x20,
  'lastRow': 0x40,
  'firstColumn': 0x80,
  'lastColumn': 0x100,
  'noHBand': 0x200,
  'noVBand': 0x400,
};

/// Merge property sets without promoting inherited values to direct formatting.
/// Borders/margins cascade per side; paragraph/run properties per field.
/// Shading remains one complete property.
Map<String, dynamic> mergeTableStyleProperties(Map? base, Map? overlay) {
  final result = <String, dynamic>{...?base?.cast<String, dynamic>()};
  if (overlay == null) return result;
  for (final entry in overlay.entries) {
    if (entry.value == null) continue;
    final key = entry.key as String;
    if (const {
          'borders',
          'margins',
          'cellMargins',
          'paragraph',
          'run',
          'spacing',
          'indent'
        }.contains(key) &&
        entry.value is Map) {
      final merged = mergeTableStyleProperties(
          result[key] is Map ? result[key] as Map : null, entry.value as Map);
      // First-line and hanging indentation are alternative encodings.
      if (key == 'indent') {
        final value = entry.value as Map;
        if (value['hangingTwips'] != null) {
          merged.remove('firstLineTwips');
        } else if (value['firstLineTwips'] != null) {
          merged.remove('hangingTwips');
        }
      }
      result[key] = merged;
    } else {
      result[key] = entry.value;
    }
  }
  return result;
}

/// Table style presentation data. The DOCX package retains the actual styles.
/// Regions are resolved against the current grid, not the imported row numbers,
/// so inserting a row or changing tblLook does not freeze its old appearance.
class OfficeTableStyle {
  final Map data;
  final Map<String, bool> look;

  OfficeTableStyle(this.data, String? lookXml) : look = _readLook(lookXml);

  bool optionEnabled(OfficeTableStyleOption option) =>
      look[option.flag]! != option.inverted;

  /// Keep unknown attributes/bits, and synchronize the bit mask with explicit
  /// booleans (which override the mask in imported documents).
  static String withOption(
      String? xml, OfficeTableStyleOption option, bool enabled) {
    var element = XmlElement('w:tblLook');
    if (xml != null && xml.trim().isNotEmpty) {
      try {
        final parsed = XmlDocument.parse(xml).rootElement;
        if (parsed.localName == 'tblLook') element = parsed;
      } on FormatException {
        // Replace invalid optional metadata with a valid look element.
      } on StateError {
        // A fragment containing only a comment has no root element.
      }
    }
    final flags = _readLook(xml);
    flags[option.flag] = enabled != option.inverted;
    var bits =
        int.tryParse(element.getAttribute('w:val') ?? '', radix: 16) ?? 0;
    for (final entry in _lookBits.entries) {
      final active = flags[entry.key]!;
      bits = active ? bits | entry.value : bits & ~entry.value;
      element.setAttribute('w:${entry.key}', active ? '1' : '0');
    }
    element.setAttribute(
        'w:val', bits.toRadixString(16).padLeft(4, '0').toUpperCase());
    return element.toXmlString();
  }

  Map? get table => data['table'] is Map ? data['table'] as Map : null;

  bool get hasTextFormatting {
    bool hasText(Object? value) =>
        value is Map && (value['paragraph'] is Map || value['run'] is Map);
    return hasText(data['cell']) ||
        (data['regions'] is Map &&
            (data['regions'] as Map).values.any(hasText));
  }

  static Map<String, bool> _readLook(String? xml) {
    final flags = <String, bool>{};
    XmlElement? el;
    if (xml != null && xml.trim().isNotEmpty) {
      try {
        el = XmlDocument.parse(xml).rootElement;
      } on FormatException {
        // Invalid optional metadata must not prevent rendering the document.
      } on StateError {
        // An empty XML fragment has no root element.
      }
    }
    final bits = int.tryParse(el?.getAttribute('w:val') ?? '', radix: 16) ?? 0;
    for (final entry in _lookBits.entries) {
      final value = el?.getAttribute('w:${entry.key}');
      flags[entry.key] = value == null
          ? bits & entry.value != 0
          : value == '1' || value == 'true' || value == 'on';
    }
    return flags;
  }

  Map<String, dynamic> cell({
    required int row,
    required int rowEnd,
    required int rows,
    required int column,
    required int columnEnd,
    required int columns,
  }) {
    var result = mergeTableStyleProperties(null, data['cell'] as Map?);
    final regions = data['regions'] as Map?;
    void apply(String key) {
      result = mergeTableStyleProperties(result, regions?[key] as Map?);
    }

    final firstRow = look['firstRow']! && row == 0;
    final lastRow = look['lastRow']! && rowEnd >= rows;
    final firstColumn = look['firstColumn']! && column == 0;
    final lastColumn = look['lastColumn']! && columnEnd >= columns;
    apply('wholeTable');
    // MS-OI29500: rows, columns, first/last columns, first/last rows, corners.
    // Header/footer rows and first/last columns are excluded from band counts.
    void band(String axis, int index, bool excluded, Object? rawSize) {
      final size = rawSize is num ? rawSize.toInt() : 1;
      if (!excluded && index >= 0 && size > 0) {
        apply('band${(index ~/ size) % 2 + 1}$axis');
      }
    }

    final styledFirstRow = look['firstRow']! && regions?['firstRow'] is Map;
    final styledLastRow = look['lastRow']! && regions?['lastRow'] is Map;
    if (!look['noHBand']!) {
      band('Horz', row - (styledFirstRow ? 1 : 0),
          (styledFirstRow && firstRow) || (styledLastRow && lastRow),
          data['rowBandSize']);
    }
    if (!look['noVBand']!) {
      band('Vert', column - (look['firstColumn']! ? 1 : 0),
          firstColumn || lastColumn, data['columnBandSize']);
    }
    if (firstColumn) apply('firstCol');
    if (lastColumn) apply('lastCol');
    if (firstRow) apply('firstRow');
    if (lastRow) apply('lastRow');
    if (firstRow && firstColumn) apply('nwCell');
    if (firstRow && lastColumn) apply('neCell');
    if (lastRow && firstColumn) apply('swCell');
    if (lastRow && lastColumn) apply('seCell');
    return result;
  }
}
