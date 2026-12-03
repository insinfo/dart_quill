// Deterministic fallback for VM model tests. The browser uses Intl.Collator.
int Function(String, String) officeTextComparator(
    String locale, bool caseSensitive) {
  String base(String value) {
    const accented = 'áàâãäåéèêëíìîïóòôõöúùûüçñ';
    const plain = 'aaaaaaeeeeiiiiooooouuuucn';
    return value.toLowerCase().split('').map((c) {
      final index = accented.indexOf(c);
      return index < 0 ? c : plain[index];
    }).join();
  }

  return (a, b) {
    final primary = base(a).compareTo(base(b));
    if (primary != 0) return primary;
    return (caseSensitive ? a : a.toLowerCase())
        .compareTo(caseSensitive ? b : b.toLowerCase());
  };
}
