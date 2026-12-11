import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/product_model.dart';
import '../services/google_sheets_service.dart';
import '../widgets/product_search_dialog.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';
import '../theme/app_theme.dart';

class RecordDeductionScreen extends StatefulWidget {
  final Function(int)? onNavigateToTab;
  final String? initialProduct;

  const RecordDeductionScreen({
    super.key,
    this.onNavigateToTab,
    this.initialProduct,
  });

  @override
  State<RecordDeductionScreen> createState() => _RecordDeductionScreenState();
}

class _RecordDeductionScreenState extends State<RecordDeductionScreen> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _batchIdController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  ProductItem? _selectedProduct;
  bool _isLoading = false;

  final List<String> _quickBatchPrefixes = [
    'AZ-',
    'FM-',
    'LD-',
    'TZ-',
    'VS-',
    'LB-',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialProduct != null) {
      final products = GoogleSheetsService().cachedProducts;
      final match =
          products.where((p) => p.productName == widget.initialProduct);
      if (match.isNotEmpty) {
        _selectedProduct = match.first;
      }
    }
  }

  @override
  void dispose() {
    _batchIdController.dispose();
    _quantityController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _openProductSelector() async {
    HapticFeedback.selectionClick();
    final products = GoogleSheetsService().cachedProducts;
    final selected = await showDialog<ProductItem>(
      context: context,
      builder: (context) => ProductSearchDialog(
        products: products,
        selectedProduct: _selectedProduct?.productName,
      ),
    );

    if (selected != null) {
      setState(() {
        _selectedProduct = selected;
      });
      HapticFeedback.lightImpact();
    }
  }

  void _applyBatchPrefix(String prefix) {
    HapticFeedback.selectionClick();
    final current = _batchIdController.text.trim();
    if (current.isEmpty || !current.startsWith(prefix)) {
      _batchIdController.text = prefix;
      _batchIdController.selection = TextSelection.fromPosition(
        TextPosition(offset: prefix.length),
      );
    }
    setState(() {});
  }

  Future<void> _submitDeduction() async {
    HapticFeedback.mediumImpact();

    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_selectedProduct == null) {
      TelegramToast.show(
        context,
        message: 'Please select a Product SKU first',
        isSuccess: false,
        icon: Icons.inventory_2_outlined,
      );
      return;
    }

    final qty = int.tryParse(_quantityController.text.trim()) ?? 0;
    if (qty <= 0) {
      TelegramToast.show(
        context,
        message: 'Quantity must be greater than 0',
        isSuccess: false,
      );
      return;
    }

    setState(() => _isLoading = true);

    final batchId = _batchIdController.text.trim();
    final productName = _selectedProduct!.productName;
    final notes = _notesController.text.trim();

    final result = await GoogleSheetsService().recordDeduction(
      batchId: batchId,
      productName: productName,
      quantityDeducted: qty,
      operatorNotes: notes,
    );

    setState(() => _isLoading = false);
    if (!mounted) return;

    if (result['success'] == true) {
      HapticFeedback.heavyImpact();
      final isSynced = result['synced'] == true;

      TelegramToast.show(
        context,
        message: isSynced
            ? 'Logged $batchId to Google Sheets!'
            : 'Warning: Sheet not connected — $batchId saved offline only',
        isSuccess: isSynced,
        icon: isSynced ? Icons.cloud_done_rounded : Icons.warning_amber_rounded,
        duration: Duration(seconds: isSynced ? 3 : 4),
      );

      _showSuccessModal(
        batchId: batchId,
        productName: productName,
        qty: qty,
        isSynced: isSynced,
        syncMessage: result['message']?.toString(),
      );

      _batchIdController.clear();
      _quantityController.clear();
      _notesController.clear();
      setState(() {
        _selectedProduct = null;
      });
    } else {
      TelegramToast.show(
        context,
        message: result['message'] ?? 'Failed to log deduction',
        isSuccess: false,
      );
    }
  }

  void _showSuccessModal({
    required String batchId,
    required String productName,
    required int qty,
    required bool isSynced,
    String? syncMessage,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badgeAccent = isSynced
        ? AppColors.successTone(isDark)
        : AppColors.warningTone(isDark);
    final badgeBg = isSynced
        ? AppColors.successSoft(isDark)
        : AppColors.warningSoft(isDark);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
          decoration: BoxDecoration(
            color: AppColors.surface(isDark),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isSynced
                  ? AppColors.borderHighlight(isDark)
                  : badgeAccent.withValues(alpha: 0.45),
            ),
            boxShadow: AppColors.cardShadow(isDark),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border(isDark),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: badgeAccent.withValues(alpha: 0.38),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: badgeAccent.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(
                  isSynced
                      ? Icons.check_rounded
                      : Icons.warning_amber_rounded,
                  color: badgeAccent,
                  size: 30,
                ),
              ),
              const SizedBox(height: 14),
              QuantixGradientText(
                isSynced
                    ? 'Deduction Recorded'
                    : 'Saved Offline (Not Synced)',
                isDark: isDark,
                style: AppTypography.display(isDark, size: 20),
              ),
              const SizedBox(height: 4),
              Text(
                isSynced
                    ? 'Successfully appended to "Batch Deduction Log"'
                    : (syncMessage ??
                        'Warning: App is not connected to Google Sheet. Connect in Settings to sync.'),
                textAlign: TextAlign.center,
                style: AppTypography.body(
                  isDark,
                  size: 12.5,
                  color: isSynced
                      ? AppColors.textSecondary(isDark)
                      : badgeAccent,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceNested(isDark),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border(isDark)),
                ),
                child: Column(
                  children: [
                    _modalInfoRow('Batch ID', batchId,
                        isDark: isDark, isMono: true),
                    Divider(height: 14, color: AppColors.border(isDark)),
                    _modalInfoRow('Product SKU', productName, isDark: isDark),
                    Divider(height: 14, color: AppColors.border(isDark)),
                    _modalInfoRow(
                      'Quantity Drawn',
                      '-$qty units',
                      highlightColor: AppColors.errorTone(isDark),
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textSecondary(isDark),
                        side: BorderSide(color: AppColors.border(isDark)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(
                        'Close',
                        style: AppTypography.body(
                          isDark,
                          size: 13.5,
                          weight: FontWeight.w600,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (widget.onNavigateToTab != null)
                    Expanded(
                      child: TelegramBouncyButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          widget.onNavigateToTab!(isSynced ? 1 : 4);
                        },
                        height: 46,
                        borderRadius: 12,
                        backgroundColor: isSynced
                            ? AppColors.primary(isDark)
                            : badgeAccent,
                        child: Text(
                          isSynced ? 'View Log' : 'Connect Sheet',
                          style: AppTypography.body(
                            isDark,
                            size: 13.5,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modalInfoRow(
    String label,
    String value, {
    Color? highlightColor,
    required bool isDark,
    bool isMono = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label(
            isDark,
            size: 12,
            color: AppColors.textSecondary(isDark),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: (isMono
                    ? AppTypography.mono(isDark, size: 12.5)
                    : AppTypography.body(isDark, size: 13, weight: FontWeight.w700))
                .copyWith(
              color: highlightColor ?? AppColors.textPrimary(isDark),
            ),
          ),
        ),
      ],
    );
  }

  String _formatStock(int val) {
    final s = val.toString();
    return s.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
  }

  List<double> _buildSkuTrajectory(ProductItem p, int typedQty) {
    final start = p.startingStock.toDouble().clamp(1.0, double.infinity);
    final cur = p.currentStock.toDouble().clamp(0.0, start);
    final mid1 = start - (start - cur) * 0.25;
    final mid2 = start - (start - cur) * 0.55;
    final mid3 = start - (start - cur) * 0.80;
    final projected = (cur - typedQty).clamp(0.0, start);
    return [start, mid1, mid2, mid3, cur, projected];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final int qtyTyped = int.tryParse(_quantityController.text.trim()) ?? 0;

    return QuantixAmbientBackground(
      isDark: isDark,
      child: Material(
        color: Colors.transparent,
        child: Center(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            child: QuantixEntrance(
              index: 0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: QuantixSurfaceCard(
                  padding: const EdgeInsets.all(22),
                  borderRadius: 20,
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Live Status & Display Header
                        ValueListenableBuilder<SheetConnectionState>(
                          valueListenable:
                              GoogleSheetsService().connectionNotifier,
                          builder: (context, connState, _) {
                            final isConnected = connState.status ==
                                SheetConnectionStatus.connected;
                            final isChecking = connState.status ==
                                SheetConnectionStatus.checking;
                            final dotColor = isConnected
                                ? AppColors.successTone(isDark)
                                : (isChecking
                                    ? AppColors.infoTone(isDark)
                                    : AppColors.warningTone(isDark));
                            final statusText = isConnected
                                ? 'Sync Ready • Google Sheets'
                                : (isChecking
                                    ? 'Checking Google Sheet...'
                                    : 'Sheet Not Connected • Offline Queue');

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    QuantixLiveDot(
                                      color: dotColor,
                                      size: 6,
                                      pulse: isConnected || isChecking,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        statusText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.label(
                                          isDark,
                                          size: 11.5,
                                          weight: FontWeight.w600,
                                          color: isConnected || isChecking
                                              ? AppColors.textSecondary(isDark)
                                              : dotColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (connState.isWarning) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.warningSoft(isDark),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.warningTone(isDark)
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.warning_amber_rounded,
                                          size: 18,
                                          color: AppColors.warningTone(isDark),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            connState.status ==
                                                    SheetConnectionStatus
                                                        .notConfigured
                                                ? 'Google Sheet is not connected. Deductions will only be saved locally.'
                                                : 'Sheet disconnected: ${connState.message}',
                                            style: AppTypography.label(
                                              isDark,
                                              size: 11.5,
                                              weight: FontWeight.w600,
                                              color:
                                                  AppColors.textPrimary(isDark),
                                            ),
                                          ),
                                        ),
                                        if (widget.onNavigateToTab != null) ...[
                                          const SizedBox(width: 8),
                                          InkWell(
                                            onTap: () =>
                                                widget.onNavigateToTab!(4),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppColors.warningTone(
                                                        isDark)
                                                    .withValues(alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                'Connect',
                                                style: AppTypography.label(
                                                  isDark,
                                                  size: 11,
                                                  weight: FontWeight.w700,
                                                  color: AppColors.warningTone(
                                                      isDark),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        QuantixGradientText(
                          'Record Deduction',
                          isDark: isDark,
                          style: AppTypography.display(isDark, size: 24),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Log batch label consumption to master ledger',
                          style: AppTypography.body(
                            isDark,
                            size: 12.5,
                            weight: FontWeight.w400,
                            color: AppColors.textSecondary(isDark),
                          ),
                        ),
                        const SizedBox(height: 22),

                        // 1. BATCH ID FIELD
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Batch ID',
                                  style: AppTypography.label(
                                    isDark,
                                    size: 13,
                                    weight: FontWeight.w600,
                                    color: AppColors.textPrimary(isDark),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '*',
                                  style: TextStyle(
                                    color: AppColors.errorTone(isDark),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: _quickBatchPrefixes.map((p) {
                                    final isPrefixActive = _batchIdController
                                        .text
                                        .trim()
                                        .toUpperCase()
                                        .startsWith(p);
                                    return Padding(
                                      padding: const EdgeInsets.only(left: 5),
                                      child: InkWell(
                                        onTap: () => _applyBatchPrefix(p),
                                        borderRadius: BorderRadius.circular(7),
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 160),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isPrefixActive
                                                ? AppColors.primarySoft(isDark)
                                                : AppColors.surfaceNested(
                                                    isDark),
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            border: Border.all(
                                              color: isPrefixActive
                                                  ? AppColors.primary(isDark)
                                                      .withValues(alpha: 0.5)
                                                  : AppColors.border(isDark),
                                            ),
                                          ),
                                          child: Text(
                                            p,
                                            style: AppTypography.mono(
                                              isDark,
                                              size: 10.5,
                                              weight: FontWeight.w700,
                                              color: isPrefixActive
                                                  ? AppColors.primary(isDark)
                                                  : AppColors.textSecondary(
                                                      isDark),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _batchIdController,
                          textCapitalization: TextCapitalization.characters,
                          onChanged: (_) => setState(() {}),
                          style: AppTypography.mono(
                            isDark,
                            size: 14,
                            weight: FontWeight.w600,
                          ),
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Batch ID is required';
                            }
                            return null;
                          },
                          decoration: _quantixInputDecoration(
                            isDark,
                            hint: 'e.g. AZ-2505',
                          ),
                        ),
                        const SizedBox(height: 18),

                        // 2. PRODUCT DROPDOWN SELECTOR
                        Row(
                          children: [
                            Text(
                              'Product Name',
                              style: AppTypography.label(
                                isDark,
                                size: 13,
                                weight: FontWeight.w600,
                                color: AppColors.textPrimary(isDark),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '*',
                              style: TextStyle(
                                color: AppColors.errorTone(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: _openProductSelector,
                          borderRadius: BorderRadius.circular(12),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceNested(isDark),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _selectedProduct != null
                                    ? AppColors.primary(isDark)
                                    : AppColors.border(isDark),
                                width: _selectedProduct != null ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                QuantixVectorIcon(
                                  kind: QuantixIconKind.catalog,
                                  size: 17,
                                  color: _selectedProduct != null
                                      ? AppColors.primary(isDark)
                                      : AppColors.textTertiary(isDark),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _selectedProduct?.productName ??
                                        'Select product SKU...',
                                    style: AppTypography.body(
                                      isDark,
                                      size: 14,
                                      weight: _selectedProduct != null
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: _selectedProduct != null
                                          ? AppColors.textPrimary(isDark)
                                          : AppColors.textSecondary(isDark),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Quantix-style Live SKU Balance & Sparkline Card
                        if (_selectedProduct != null) ...[
                          const SizedBox(height: 12),
                          _buildSelectedSkuPreviewCard(
                            _selectedProduct!,
                            qtyTyped,
                            isDark,
                          ),
                        ],
                        const SizedBox(height: 18),

                        // 3. QUANTITY DEDUCTED FIELD
                        Row(
                          children: [
                            Text(
                              'Quantity Deducted',
                              style: AppTypography.label(
                                isDark,
                                size: 13,
                                weight: FontWeight.w600,
                                color: AppColors.textPrimary(isDark),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '*',
                              style: TextStyle(
                                color: AppColors.errorTone(isDark),
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _quantityController,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          style: AppTypography.numeric(
                            isDark,
                            size: 16,
                            weight: FontWeight.w700,
                          ),
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Quantity is required';
                            }
                            final num = int.tryParse(val.trim());
                            if (num == null || num <= 0) {
                              return 'Enter a valid positive number';
                            }
                            return null;
                          },
                          decoration: _quantixInputDecoration(
                            isDark,
                            hint: 'Enter quantity',
                          ),
                        ),

                        if (_selectedProduct != null &&
                            qtyTyped > _selectedProduct!.currentStock) ...[
                          const SizedBox(height: 8),
                          QuantixStatusPill(
                            label:
                                'Exceeds available stock ($qtyTyped > ${_selectedProduct!.currentStock})',
                            tone: QuantixBadgeTone.negative,
                            icon: Icons.warning_amber_rounded,
                          ),
                        ],
                        const SizedBox(height: 18),

                        // 4. OPERATOR / NOTES FIELD
                        Text(
                          'Operator / Notes',
                          style: AppTypography.label(
                            isDark,
                            size: 13,
                            weight: FontWeight.w600,
                            color: AppColors.textPrimary(isDark),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 3,
                          minLines: 2,
                          style: AppTypography.body(isDark, size: 13.5),
                          decoration: _quantixInputDecoration(
                            isDark,
                            hint: 'Operator initials or line remarks',
                          ),
                        ),
                        const SizedBox(height: 22),

                        // 5. PRIMARY SUBMIT BUTTON
                        TelegramBouncyButton(
                          onPressed: _submitDeduction,
                          isLoading: _isLoading,
                          backgroundColor: AppColors.primary(isDark),
                          height: 48,
                          borderRadius: 12,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const QuantixVectorIcon(
                                kind: QuantixIconKind.deduct,
                                color: Colors.white,
                                size: 17,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Record Deduction',
                                style: AppTypography.heading(
                                  isDark,
                                  size: 14.5,
                                  weight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedSkuPreviewCard(
    ProductItem product,
    int qtyTyped,
    bool isDark,
  ) {
    final isLow = product.currentStock <= 500;
    final isMid = product.currentStock <= 2000;
    final tone = isLow
        ? QuantixBadgeTone.negative
        : (isMid ? QuantixBadgeTone.warning : QuantixBadgeTone.positive);
    final chartColor = isLow
        ? AppColors.errorTone(isDark)
        : AppColors.primary(isDark);
    final projected = (product.currentStock - qtyTyped).clamp(0, 9999999);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceNested(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderHighlight(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Available Balance',
                      style: AppTypography.label(
                        isDark,
                        size: 11,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 2),
                    QuantixSplitMetric(
                      primaryText: _formatStock(product.currentStock),
                      secondaryText: qtyTyped > 0
                          ? '  →  ${_formatStock(projected)} units'
                          : ' units',
                      fontSize: 21,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              QuantixStatusPill(
                label: product.stockStatus,
                tone: tone,
                icon: isLow
                    ? Icons.trending_down_rounded
                    : Icons.trending_up_rounded,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          QuantixSparkline(
            points: _buildSkuTrajectory(product, qtyTyped),
            color: chartColor,
            height: 38,
          ),
        ],
      ),
    );
  }

  InputDecoration _quantixInputDecoration(
    bool isDark, {
    required String hint,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.body(
        isDark,
        size: 13.5,
        weight: FontWeight.w400,
        color: AppColors.textTertiary(isDark),
      ),
      filled: true,
      fillColor: AppColors.surfaceNested(isDark),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.border(isDark)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.border(isDark)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.primary(isDark), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.errorTone(isDark)),
      ),
    );
  }
}
