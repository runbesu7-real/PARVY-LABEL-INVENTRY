class DeductionEntry {
  final String id;
  final String date;
  final String batchId;
  final String productName;
  final int quantityDeducted;
  final String remainingBalance;
  final String operatorNotes;
  final DateTime createdAt;
  bool isSynced;

  DeductionEntry({
    required this.id,
    required this.date,
    required this.batchId,
    required this.productName,
    required this.quantityDeducted,
    required this.remainingBalance,
    this.operatorNotes = '',
    DateTime? createdAt,
    this.isSynced = false,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date,
      'batchId': batchId,
      'productName': productName,
      'quantityDeducted': quantityDeducted,
      'remainingBalance': remainingBalance,
      'operatorNotes': operatorNotes,
      'createdAt': createdAt.toIso8601String(),
      'isSynced': isSynced,
    };
  }

  factory DeductionEntry.fromJson(Map<String, dynamic> json) {
    return DeductionEntry(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      date: json['date']?.toString() ?? '',
      batchId: json['batchId']?.toString() ?? '',
      productName: json['productName']?.toString() ?? '',
      quantityDeducted: int.tryParse(json['quantityDeducted']?.toString().replaceAll(',', '') ?? '0') ?? 0,
      remainingBalance: json['remainingBalance']?.toString() ?? '',
      operatorNotes: json['operatorNotes']?.toString() ?? '',
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt']) : null,
      isSynced: json['isSynced'] == true,
    );
  }
}
