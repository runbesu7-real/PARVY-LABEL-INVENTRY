/// Shared formatting helpers for tabular inventory quantities.
class AppFormatters {
  static final RegExp _thousandsRegex = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');

  static String formatNumber(num value, {int decimals = 0, String separator = ','}) {
    final fixed = value.toStringAsFixed(decimals);
    if (separator.isEmpty) return fixed;
    final parts = fixed.split('.');
    final integerPart = parts[0].replaceAllMapped(
      _thousandsRegex,
      (Match m) => '${m[1]}$separator',
    );
    return parts.length > 1 ? '$integerPart.${parts[1]}' : integerPart;
  }

  static String formatInt(int value) => formatNumber(value);
}
