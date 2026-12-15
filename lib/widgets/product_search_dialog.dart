import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/product_model.dart';
import '../theme/app_theme.dart';
import 'quantix_ui.dart';

class ProductSearchDialog extends StatefulWidget {
  final List<ProductItem> products;
  final String? selectedProduct;

  const ProductSearchDialog({
    super.key,
    required this.products,
    this.selectedProduct,
  });

  @override
  State<ProductSearchDialog> createState() => _ProductSearchDialogState();
}

class _ProductSearchDialogState extends State<ProductSearchDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<ProductItem> _filteredProducts = [];
  String _selectedCategory = 'All';

  @override
  void initState() {
    super.initState();
    _filteredProducts = widget.products;
    _searchController.addListener(_filter);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filter() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      _filteredProducts = widget.products.where((p) {
        final matchesQuery =
            query.isEmpty || p.productName.toLowerCase().contains(query);
        final matchesCategory = _selectedCategory == 'All' ||
            p.productName
                .toLowerCase()
                .startsWith(_selectedCategory.toLowerCase());
        return matchesQuery && matchesCategory;
      }).toList();
    });
  }

  List<String> get _categories {
    final Set<String> prefixes = {'All'};
    for (final p in widget.products) {
      final parts = p.productName.split('-');
      if (parts.isNotEmpty) {
        prefixes.add(parts[0].trim());
      }
    }
    return prefixes.toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: AppColors.borderHighlight(isDark)),
      ),
      backgroundColor: AppColors.surface(isDark),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      elevation: isDark ? 24 : 12,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft(isDark),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: QuantixVectorIcon(
                      kind: QuantixIconKind.catalog,
                      color: AppColors.primary(isDark),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Select Product SKU',
                          style: AppTypography.heading(isDark, size: 17),
                        ),
                        Text(
                          'Choose from ${widget.products.length} registered label products',
                          style: AppTypography.label(
                            isDark,
                            size: 11.5,
                            weight: FontWeight.w500,
                            color: AppColors.textSecondary(isDark),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Close',
                    icon: Icon(
                      Icons.close_rounded,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.border(isDark)),

            // Search Bar
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                style: AppTypography.body(isDark, size: 14),
                decoration: InputDecoration(
                  hintText: 'Search product name (e.g. AZ, FM, 100 mL)...',
                  hintStyle: AppTypography.body(
                    isDark,
                    size: 13.5,
                    weight: FontWeight.w400,
                    color: AppColors.textTertiary(isDark),
                  ),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.all(12),
                    child: QuantixVectorIcon(
                      kind: QuantixIconKind.search,
                      size: 18,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: AppColors.textSecondary(isDark),
                          ),
                          onPressed: () => _searchController.clear(),
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.surfaceNested(isDark),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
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
                    borderSide: BorderSide(
                      color: AppColors.primary(isDark),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),

            // Category Chips
            SizedBox(
              height: 36,
              child: QuantixScrollEdgeFade(
                axis: Axis.horizontal,
                fadeExtent: 14.0,
                child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _categories.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final cat = _categories[index];
                  final isSelected = _selectedCategory == cat;
                  return InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _selectedCategory = cat;
                        _filter();
                      });
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primarySoft(isDark)
                            : AppColors.surfaceNested(isDark),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primary(isDark)
                              : AppColors.border(isDark),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          cat,
                          style: AppTypography.label(
                            isDark,
                            size: 12,
                            weight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected
                                ? AppColors.primary(isDark)
                                : AppColors.textSecondary(isDark),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              ),
            ),
            const SizedBox(height: 12),

            // Products List
            Expanded(
              child: _filteredProducts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          QuantixVectorIcon(
                            kind: QuantixIconKind.search,
                            size: 40,
                            color: AppColors.textTertiary(isDark),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No matching products found',
                            style: AppTypography.body(
                              isDark,
                              size: 14,
                              color: AppColors.textSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                    )
                  : QuantixScrollEdgeFade(
                      axis: Axis.vertical,
                      fadeExtent: 14.0,
                      child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      physics: const BouncingScrollPhysics(),
                      itemCount: _filteredProducts.length,
                      separatorBuilder: (context, index) => Divider(
                        height: 1,
                        color: AppColors.border(isDark),
                      ),
                      itemBuilder: (context, index) {
                        final product = _filteredProducts[index];
                        final isCurrentSelected =
                            widget.selectedProduct == product.productName;

                        QuantixBadgeTone tone = QuantixBadgeTone.positive;
                        if (product.currentStock <= 500) {
                          tone = QuantixBadgeTone.negative;
                        } else if (product.currentStock <= 2000) {
                          tone = QuantixBadgeTone.warning;
                        }

                        return InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.pop(context, product);
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isCurrentSelected
                                  ? AppColors.primarySoft(isDark)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        product.productName,
                                        style: AppTypography.heading(
                                          isDark,
                                          size: 14.5,
                                          weight: isCurrentSelected
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: isCurrentSelected
                                              ? AppColors.primary(isDark)
                                              : AppColors.textPrimary(isDark),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Starting: ${product.startingStock}  •  Deducted: ${product.totalDeducted}',
                                        style: AppTypography.label(
                                          isDark,
                                          size: 11.5,
                                          weight: FontWeight.w500,
                                          color:
                                              AppColors.textSecondary(isDark),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                QuantixStatusPill(
                                  label: '${product.currentStock} left',
                                  tone: tone,
                                  compact: true,
                                ),
                                if (isCurrentSelected) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: AppColors.primary(isDark),
                                    size: 19,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
