/// Materialize the presentation used for tables without Word metadata.
/// Existing Word maps (including intentionally borderless tables) stay intact.
Map<String, dynamic> officeTableWordProperties(dynamic value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return {
    'layout': 'fixed',
    'borders': {
      for (final side in ['top', 'right', 'bottom', 'left', 'insideH', 'insideV'])
        side: {'val': 'single', 'sizeEighths': 6, 'color': '000000'},
    },
    'cellMargins': {
      for (final side in ['top', 'right', 'bottom', 'left'])
        side: {'type': 'dxa', 'value': 60},
    },
  };
}
