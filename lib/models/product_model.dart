enum StockTier {
  critical,
  low,
  monitor,
  adequate,
}

class ProductItem {
  static const int criticalThreshold = 500;
  static const int lowThreshold = 1000;
  static const int monitorThreshold = 2000;

  final String productName;
  final int startingStock;
  final int totalDeducted;
  final int currentStock;
  final String stockStatus;
  final String shortageAlert;

  ProductItem({
    required this.productName,
    required this.startingStock,
    this.totalDeducted = 0,
    required this.currentStock,
    this.stockStatus = 'Adequate Stock',
    this.shortageAlert = 'In Stock',
  });

  static StockTier classifyTier(int currentStock) {
    if (currentStock <= criticalThreshold) return StockTier.critical;
    if (currentStock <= lowThreshold) return StockTier.low;
    if (currentStock <= monitorThreshold) return StockTier.monitor;
    return StockTier.adequate;
  }

  static String statusLabelForTier(StockTier tier) => switch (tier) {
        StockTier.critical => 'Critical Shortage',
        StockTier.low => 'Low Stock',
        StockTier.monitor => 'Monitor Stock',
        StockTier.adequate => 'Adequate Stock',
      };

  static String alertLabelForTier(StockTier tier) => switch (tier) {
        StockTier.critical => 'Action: Urgent Reorder',
        StockTier.low => 'Action: Reorder Soon',
        StockTier.monitor => 'Prepare Order',
        StockTier.adequate => 'In Stock',
      };

  StockTier get tier {
    final s = stockStatus.toLowerCase();
    if (s.contains('critical')) return StockTier.critical;
    if (s.contains('low')) return StockTier.low;
    if (s.contains('monitor')) return StockTier.monitor;
    if (s.contains('adequate')) return StockTier.adequate;
    return classifyTier(currentStock);
  }

  factory ProductItem.fromStock({
    required String productName,
    required int startingStock,
    required int totalDeducted,
    required int currentStock,
  }) {
    final tier = classifyTier(currentStock);
    return ProductItem(
      productName: productName,
      startingStock: startingStock,
      totalDeducted: totalDeducted,
      currentStock: currentStock,
      stockStatus: statusLabelForTier(tier),
      shortageAlert: alertLabelForTier(tier),
    );
  }

  /// Generates a 6-point illustrative trajectory from starting to current stock.
  List<double> buildTrajectoryPoints() {
    final s = startingStock.toDouble().clamp(1.0, double.infinity);
    final c = currentStock.toDouble().clamp(0.0, s);
    final delta = s - c;
    return [
      s,
      s - delta * 0.18,
      s - delta * 0.42,
      s - delta * 0.36,
      s - delta * 0.78,
      c,
    ];
  }

  factory ProductItem.fromJson(Map<String, dynamic> json) {
    return ProductItem(
      productName: json['productName']?.toString() ?? '',
      startingStock: int.tryParse(json['startingStock']?.toString().replaceAll(',', '') ?? '0') ?? 0,
      totalDeducted: int.tryParse(json['totalDeducted']?.toString().replaceAll(',', '') ?? '0') ?? 0,
      currentStock: int.tryParse(json['currentStock']?.toString().replaceAll(',', '') ?? '0') ?? 0,
      stockStatus: json['stockStatus']?.toString() ?? 'Adequate Stock',
      shortageAlert: json['shortageAlert']?.toString() ?? 'In Stock',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'productName': productName,
      'startingStock': startingStock,
      'totalDeducted': totalDeducted,
      'currentStock': currentStock,
      'stockStatus': stockStatus,
      'shortageAlert': shortageAlert,
    };
  }

  // Pre-loaded catalog of all 101 products from Google Sheet "Label Inventory Tracker"
  static List<ProductItem> get defaultProducts => [
    ProductItem(productName: 'FM - 1000 mL', startingStock: 6400, totalDeducted: 590, currentStock: 5810, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'FM - 500 mL', startingStock: 6500, totalDeducted: 225, currentStock: 6275, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'FM - 250 mL', startingStock: 8700, totalDeducted: 500, currentStock: 8200, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'FM - 100 mL', startingStock: 5000, totalDeducted: 350, currentStock: 4650, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'FM - pictures', startingStock: 7400, totalDeducted: 470, currentStock: 6930, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'Rx - 1000mL', startingStock: 2000, totalDeducted: 0, currentStock: 2000, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'Rx - 500mL', startingStock: 450, totalDeducted: 0, currentStock: 450, stockStatus: 'Critical Shortage', shortageAlert: 'Action: Urgent Reorder'),
    ProductItem(productName: 'Rx - pictures', startingStock: 2300, totalDeducted: 0, currentStock: 2300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BS - 1000 mL', startingStock: 2000, totalDeducted: 0, currentStock: 2000, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'BS - 500 mL', startingStock: 3700, totalDeducted: 0, currentStock: 3700, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BS - 250 mL', startingStock: 2400, totalDeducted: 0, currentStock: 2400, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BS - 90 mL', startingStock: 5000, totalDeducted: 0, currentStock: 5000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BS - pictures', startingStock: 6000, totalDeducted: 0, currentStock: 6000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LD - 1000 mL', startingStock: 3900, totalDeducted: 175, currentStock: 3725, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LD - 500 mL', startingStock: 3300, totalDeducted: 190, currentStock: 3110, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LD - 250 mL', startingStock: 3300, totalDeducted: 0, currentStock: 3300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LD - 100 mL', startingStock: 5800, totalDeducted: 170, currentStock: 5630, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'NB - 1000 mL', startingStock: 3900, totalDeducted: 0, currentStock: 3900, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'NB - 500 mL', startingStock: 7600, totalDeducted: 0, currentStock: 7600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'NB - 250 mL', startingStock: 4100, totalDeducted: 0, currentStock: 4100, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'NB - 100 mL', startingStock: 6000, totalDeducted: 0, currentStock: 6000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LV - 1000 mL', startingStock: 6000, totalDeducted: 0, currentStock: 6000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LV - 500 mL', startingStock: 4300, totalDeducted: 0, currentStock: 4300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LV - 250 mL', startingStock: 3600, totalDeducted: 0, currentStock: 3600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LV - 100 mL', startingStock: 6600, totalDeducted: 0, currentStock: 6600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'TM - 1000 mL', startingStock: 2900, totalDeducted: 0, currentStock: 2900, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'TM - 500 mL', startingStock: 6000, totalDeducted: 0, currentStock: 6000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'TM - 250 mL', startingStock: 8300, totalDeducted: 0, currentStock: 8300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'TM - 100 mL', startingStock: 6300, totalDeducted: 0, currentStock: 6300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'VS - 1000 mL', startingStock: 5500, totalDeducted: 0, currentStock: 5500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'VS - 500 mL', startingStock: 4000, totalDeducted: 20, currentStock: 3980, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'VS - 250 mL', startingStock: 1600, totalDeducted: 0, currentStock: 1600, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'VS - 100 mL', startingStock: 4500, totalDeducted: 0, currentStock: 4500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'VS - pictures', startingStock: 5400, totalDeducted: 0, currentStock: 5400, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ZD - 1000 mL', startingStock: 4800, totalDeducted: 0, currentStock: 4800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ZD - 500 mL', startingStock: 5100, totalDeducted: 0, currentStock: 5100, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ZD - 250 mL', startingStock: 5300, totalDeducted: 0, currentStock: 5300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ZD - 100 mL', startingStock: 4500, totalDeducted: 0, currentStock: 4500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ZD - pictures', startingStock: 5500, totalDeducted: 0, currentStock: 5500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ND - 1000mL', startingStock: 5500, totalDeducted: 0, currentStock: 5500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ND - 500mL', startingStock: 5800, totalDeducted: 0, currentStock: 5800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ND - 250mL', startingStock: 6000, totalDeducted: 0, currentStock: 6000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ND - pictures', startingStock: 5500, totalDeducted: 0, currentStock: 5500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'AZ - 500 mL', startingStock: 10600, totalDeducted: 0, currentStock: 10600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'AZ - 250 mL', startingStock: 4400, totalDeducted: 0, currentStock: 4400, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'AZ - 100 mL', startingStock: 6300, totalDeducted: 130, currentStock: 6170, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'AZ - Boxes', startingStock: 4500, totalDeducted: 0, currentStock: 4500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BH - 1000 mL', startingStock: 5600, totalDeducted: 0, currentStock: 5600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BH - 500 mL', startingStock: 2700, totalDeducted: 0, currentStock: 2700, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BH - 250 mL', startingStock: 6600, totalDeducted: 0, currentStock: 6600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BH - 100 mL', startingStock: 7500, totalDeducted: 0, currentStock: 7500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'EQ - 500 mL', startingStock: 7200, totalDeducted: 0, currentStock: 7200, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'EQ - 250 mL', startingStock: 7000, totalDeducted: 0, currentStock: 7000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'EQ - 100 mL', startingStock: 4500, totalDeducted: 0, currentStock: 4500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'IM - 1000 mL', startingStock: 5800, totalDeducted: 0, currentStock: 5800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'IM - 500 mL', startingStock: 1250, totalDeducted: 0, currentStock: 1250, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'IM - 250 mL', startingStock: 5700, totalDeducted: 0, currentStock: 5700, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'IM - 100 mL', startingStock: 3600, totalDeducted: 0, currentStock: 3600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LQ - 1000 mL', startingStock: 3800, totalDeducted: 0, currentStock: 3800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LQ - 500 mL', startingStock: 4900, totalDeducted: 0, currentStock: 4900, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LQ - 250 mL', startingStock: 5700, totalDeducted: 0, currentStock: 5700, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LQ - 100 mL', startingStock: 2000, totalDeducted: 0, currentStock: 2000, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'LL - 1000mL', startingStock: 8500, totalDeducted: 0, currentStock: 8500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LL - 500mL', startingStock: 3300, totalDeducted: 0, currentStock: 3300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LL - 250mL', startingStock: 4000, totalDeducted: 0, currentStock: 4000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BHT - 1000 mL', startingStock: 2800, totalDeducted: 0, currentStock: 2800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BHT - 500 mL', startingStock: 9000, totalDeducted: 0, currentStock: 9000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BHT - 250 mL', startingStock: 4000, totalDeducted: 95, currentStock: 3905, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'BHT - 100 mL', startingStock: 1800, totalDeducted: 220, currentStock: 1580, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'LK (Old) - 1000 mL', startingStock: 7400, totalDeducted: 0, currentStock: 7400, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LK (Old) - 500 mL', startingStock: 6500, totalDeducted: 0, currentStock: 6500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LK (Old) - 250 mL', startingStock: 5200, totalDeducted: 0, currentStock: 5200, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LK (Old) - 100 mL', startingStock: 3500, totalDeducted: 0, currentStock: 3500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LK (New) - 1000 mL', startingStock: 7200, totalDeducted: 0, currentStock: 7200, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LK (New) - 500 mL', startingStock: 8600, totalDeducted: 0, currentStock: 8600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LK (New) - 250 mL', startingStock: 9500, totalDeducted: 0, currentStock: 9500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LT - 1000 mL', startingStock: 8800, totalDeducted: 0, currentStock: 8800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LT - 500 mL', startingStock: 5000, totalDeducted: 0, currentStock: 5000, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LT - 250 mL', startingStock: 5500, totalDeducted: 0, currentStock: 5500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LT - 100 mL', startingStock: 3800, totalDeducted: 0, currentStock: 3800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'LT - pictures', startingStock: 10500, totalDeducted: 0, currentStock: 10500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'L 15 - 500 mL', startingStock: 3200, totalDeducted: 0, currentStock: 3200, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'L 15 - 250 mL', startingStock: 4800, totalDeducted: 0, currentStock: 4800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'L 15 - 90 mL', startingStock: 7500, totalDeducted: 0, currentStock: 7500, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'L 15 - 30 mL', startingStock: 3600, totalDeducted: 0, currentStock: 3600, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'L 15 - 90 mL Boxes', startingStock: 7400, totalDeducted: 0, currentStock: 7400, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'L 15 - 30 mL Boxes', startingStock: 6700, totalDeducted: 0, currentStock: 6700, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ONL - 500 mL', startingStock: 7200, totalDeducted: 0, currentStock: 7200, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ONL - 250 mL', startingStock: 6900, totalDeducted: 0, currentStock: 6900, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'ONL - 100 mL', startingStock: 4100, totalDeducted: 0, currentStock: 4100, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'CG - 5000 mL', startingStock: 1500, totalDeducted: 0, currentStock: 1500, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'CG - 2000 mL', startingStock: 4300, totalDeducted: 0, currentStock: 4300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'CG - 1000 mL', startingStock: 5300, totalDeducted: 0, currentStock: 5300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'HZ - 5000 mL', startingStock: 1000, totalDeducted: 0, currentStock: 1000, stockStatus: 'Low Stock', shortageAlert: 'Action: Reorder Soon'),
    ProductItem(productName: 'HZ - 2000 mL', startingStock: 3800, totalDeducted: 0, currentStock: 3800, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'HZ - 1000 mL', startingStock: 8700, totalDeducted: 0, currentStock: 8700, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'PP - 5000 mL', startingStock: 1500, totalDeducted: 0, currentStock: 1500, stockStatus: 'Monitor Stock', shortageAlert: 'Prepare Order'),
    ProductItem(productName: 'PP - 2000 mL', startingStock: 4300, totalDeducted: 0, currentStock: 4300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'PP - 1000 mL', startingStock: 5300, totalDeducted: 0, currentStock: 5300, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'TZ - 250 mL', startingStock: 3600, totalDeducted: 320, currentStock: 3280, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
    ProductItem(productName: 'TZ - 100 mL', startingStock: 5600, totalDeducted: 780, currentStock: 4820, stockStatus: 'Adequate Stock', shortageAlert: 'In Stock'),
  ];
}
