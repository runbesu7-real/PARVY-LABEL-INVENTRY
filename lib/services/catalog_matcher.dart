import '../models/product_model.dart';

/// Single source of truth for SKU normalization, fuzzy matching, and catalog search.
class CatalogMatcher {
  static String normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[\s\-_/]'), '');

  static String familyPrefix(String productName) {
    final idx = productName.indexOf('-');
    return (idx == -1 ? productName : productName.substring(0, idx)).trim();
  }

  /// Extracts unique category prefixes from [products], starting with `'All'`.
  static List<String> categories(List<ProductItem> products) {
    final prefixes = <String>{'All'};
    for (final p in products) {
      final prefix = familyPrefix(p.productName);
      if (prefix.isNotEmpty) prefixes.add(prefix);
    }
    return prefixes.toList();
  }

  /// Filters [products] by text query, optional status label, and optional family prefix.
  static List<ProductItem> filter(
    List<ProductItem> products, {
    String query = '',
    String statusFilter = 'All',
    String category = 'All',
  }) {
    final q = query.trim().toLowerCase();
    final tokens = q.isEmpty
        ? const <String>[]
        : q.split(RegExp(r'[\s\-_/]+')).where((t) => t.isNotEmpty).toList();
    final sf = statusFilter.trim().toLowerCase();
    final cat = category.trim().toLowerCase();

    return products.where((p) {
      final name = p.productName.toLowerCase();
      if (tokens.isNotEmpty && !tokens.every((t) => name.contains(t))) {
        return false;
      }
      if (sf.isNotEmpty && sf != 'all' && !p.stockStatus.toLowerCase().contains(sf)) {
        return false;
      }
      if (cat.isNotEmpty && cat != 'all' && !name.startsWith(cat)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Finds the best matching SKU in [products] for free-form text or shorthand
  /// (e.g. "FM 250", "Rx500", "LL-2601 1000ml"), or returns null if ambiguous/missing.
  static ProductItem? findBestMatch(List<ProductItem> products, String rawQuery) {
    final clean = rawQuery.trim().toLowerCase();
    if (clean.isEmpty) return null;

    // 1. Exact match (case-insensitive)
    for (final p in products) {
      if (p.productName.toLowerCase() == clean) return p;
    }

    // 2. Normalized match (ignoring spaces, hyphens, slashes) and shorthand units
    final normQ = normalize(clean);
    for (final p in products) {
      final pNorm = normalize(p.productName);
      if (pNorm == normQ ||
          '${normQ}ml' == pNorm ||
          '${normQ}l' == pNorm ||
          '${normQ}mg' == pNorm) {
        return p;
      }
    }

    // 3. Family + volume match (e.g. "FM 250" -> family "fm", vol "250")
    final volMatch = RegExp(r'\b(\d{2,5})\b').firstMatch(clean);
    final famMatch = RegExp(r'\b([a-zA-Z]{2,6})\b').firstMatch(clean);
    if (volMatch != null && famMatch != null) {
      final vol = volMatch.group(1)!;
      final fam = famMatch.group(1)!.toLowerCase();
      for (final p in products) {
        final pLow = p.productName.toLowerCase();
        final pFam = RegExp(r'\b([a-zA-Z]{2,6})\b').firstMatch(pLow);
        final pVol = RegExp(r'\b(\d{2,5})\b').firstMatch(pLow);
        if (pFam != null &&
            pFam.group(1)!.toLowerCase() == fam &&
            pVol != null &&
            pVol.group(1) == vol) {
          return p;
        }
      }
    }

    // 4. "picture" / "pic" descriptor match
    if (clean.contains('picture') || clean.contains('pic')) {
      for (final p in products) {
        final pLow = p.productName.toLowerCase();
        if (famMatch != null &&
            pLow.startsWith(famMatch.group(1)!.toLowerCase()) &&
            pLow.contains('picture')) {
          return p;
        }
      }
    }

    // 5. Substring containment (longer SKU names checked first, volume-guarded)
    final sorted = List<ProductItem>.from(products)
      ..sort((a, b) => b.productName.length.compareTo(a.productName.length));
    for (final p in sorted) {
      final pLow = p.productName.toLowerCase();
      final pNorm = normalize(pLow);
      if (pNorm.contains(normQ) || (normQ.length >= 4 && normQ.contains(pNorm))) {
        if (volMatch != null) {
          final pVol = RegExp(r'\b(\d{2,5})\b').firstMatch(pLow);
          if (pVol != null && pVol.group(1) != volMatch.group(1)) continue;
        }
        return p;
      }
    }

    return null;
  }
}
