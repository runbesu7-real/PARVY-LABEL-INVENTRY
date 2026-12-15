import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/product_model.dart';
import '../../services/ai_agent_service.dart';
import '../../services/google_sheets_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/product_search_dialog.dart';

/// Bottom sheet modal for editing and re-validating a prepared deduction card.
class EditDeductionSheet extends StatefulWidget {
  final Map<String, dynamic> card;
  final List<Map<String, dynamic>>? batchCards;
  final AiAgentService aiService;

  const EditDeductionSheet({
    super.key,
    required this.card,
    this.batchCards,
    required this.aiService,
  });

  @override
  State<EditDeductionSheet> createState() => _EditDeductionSheetState();
}

class _EditDeductionSheetState extends State<EditDeductionSheet> {
  late final TextEditingController _productCtrl;
  late final TextEditingController _batchCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _notesCtrl;
  String? _inlineError;
  bool _isRefreshingCatalog = false;

  @override
  void initState() {
    super.initState();
    _productCtrl = TextEditingController(
      text: widget.card['productName']?.toString() ?? '',
    );
    _batchCtrl = TextEditingController(
      text: widget.card['batchId']?.toString() ?? '',
    );
    _qtyCtrl = TextEditingController(
      text: widget.card['quantityDeducted']?.toString() ?? '',
    );
    _notesCtrl = TextEditingController(
      text: widget.card['notes']?.toString() ?? '',
    );
    if (widget.card['readyToLog'] == false) {
      _inlineError = widget.card['error']?.toString();
    }
  }

  @override
  void dispose() {
    _productCtrl.dispose();
    _batchCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _submit({required bool logNow}) {
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final prep = widget.aiService.validateEditedCard(
      productName: _productCtrl.text.trim(),
      batchId: _batchCtrl.text.trim(),
      quantity: qty,
      notes: _notesCtrl.text.trim(),
      editingCard: widget.card,
      batchCards: widget.batchCards,
    );
    if (prep['readyToLog'] != true) {
      setState(() {
        _inlineError =
            prep['error']?.toString() ??
            'Please check product, batch, and quantity.';
      });
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop({'prep': prep, 'logNow': logNow});
  }

  InputDecoration _fieldDecoration(bool isDark, String hint) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: AppColors.surfaceNested(isDark),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: AppColors.border(isDark)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(left: 12, right: 12, bottom: bottomInset + 12),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              decoration: BoxDecoration(
                color: AppColors.surface(isDark),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border(isDark)),
                boxShadow: AppColors.cardShadow(isDark),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.edit_note_rounded,
                          color: AppColors.primary(isDark),
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Edit Deduction Item',
                            style: AppTypography.heading(isDark, size: 16),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            Navigator.of(context).pop();
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            color: AppColors.textSecondary(isDark),
                          ),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                    if (_inlineError != null && _inlineError!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.errorTone(isDark)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.errorTone(isDark)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          _inlineError!,
                          style: AppTypography.label(
                            isDark,
                            size: 12,
                            weight: FontWeight.w600,
                            color: AppColors.errorTone(isDark),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Product SKU',
                      style: AppTypography.label(
                        isDark,
                        size: 12,
                        weight: FontWeight.w600,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _productCtrl,
                            style: AppTypography.body(isDark, size: 13.5),
                            decoration: _fieldDecoration(isDark, 'e.g. TZ - 250 mL'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            FocusManager.instance.primaryFocus?.unfocus();
                            final selected = await showDialog<ProductItem>(
                              context: context,
                              builder: (_) => ProductSearchDialog(
                                products: GoogleSheetsService().cachedProducts,
                                selectedProduct: _productCtrl.text.trim(),
                              ),
                            );
                            if (selected != null && mounted) {
                              setState(() {
                                _productCtrl.text = selected.productName;
                                _inlineError = null;
                              });
                            }
                          },
                          icon: const Icon(Icons.search_rounded, size: 16),
                          label: const Text('Pick'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Sync latest SKUs from Google Sheet',
                          onPressed: _isRefreshingCatalog
                              ? null
                              : () async {
                                  setState(() => _isRefreshingCatalog = true);
                                  await GoogleSheetsService().fetchProducts(
                                    forceRefresh: true,
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _isRefreshingCatalog = false;
                                      _inlineError = null;
                                    });
                                  }
                                },
                          icon: _isRefreshingCatalog
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.sync_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Batch ID',
                                style: AppTypography.label(
                                  isDark,
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _batchCtrl,
                                textCapitalization:
                                    TextCapitalization.characters,
                                style: AppTypography.body(isDark, size: 13.5),
                                decoration: _fieldDecoration(isDark, 'TZ-2603'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Quantity',
                                style: AppTypography.label(
                                  isDark,
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _qtyCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: AppTypography.body(isDark, size: 13.5),
                                decoration: _fieldDecoration(isDark, '25'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Notes (Optional)',
                      style: AppTypography.label(
                        isDark,
                        size: 12,
                        weight: FontWeight.w600,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _notesCtrl,
                      style: AppTypography.body(isDark, size: 13),
                      decoration: _fieldDecoration(isDark, 'Operator notes'),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _submit(logNow: false),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Save'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => _submit(logNow: true),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              backgroundColor: AppColors.primary(isDark),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Save & Log'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
