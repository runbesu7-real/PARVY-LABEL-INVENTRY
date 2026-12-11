import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/product_model.dart';
import '../services/google_sheets_service.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';
import '../theme/app_theme.dart';
import '../widgets/count_up.dart';

class StockCatalogScreen extends StatefulWidget {
  final Function(String productName)? onSelectProductForDeduction;

  const StockCatalogScreen({super.key, this.onSelectProductForDeduction});

  @override
  State<StockCatalogScreen> createState() => _StockCatalogScreenState();
}

class _StockCatalogScreenState extends State<StockCatalogScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<ProductItem> _products = [];
  bool _isLoading = true;
  String _selectedStatus = 'All';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _products = GoogleSheetsService().cachedProducts;
    _isLoading = _products.isEmpty;
    _loadProducts();
    _searchController.addListener(() {
      final q = _searchController.text.trim().toLowerCase();
      if (_searchQuery != q) {
        setState(() {
          _searchQuery = q;
        });
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadProducts({bool forceRefresh = false}) async {
    if (_products.isEmpty) {
      setState(() => _isLoading = true);
    }
    final list =
        await GoogleSheetsService().fetchProducts(forceRefresh: forceRefresh);
    if (mounted) {
      setState(() {
        _products = list;
        _isLoading = false;
      });
    }
  }

  List<ProductItem> get _filteredProducts {
    return _products.where((p) {
      final matchesQuery = _searchQuery.isEmpty ||
          p.productName.toLowerCase().contains(_searchQuery);
      final matchesStatus = _selectedStatus == 'All' ||
          p.stockStatus.toLowerCase() == _selectedStatus.toLowerCase();
      return matchesQuery && matchesStatus;
    }).toList();
  }

  List<double> _productSparkPoints(ProductItem p) {
    final s = p.startingStock.toDouble().clamp(1.0, double.infinity);
    final c = p.currentStock.toDouble().clamp(0.0, s);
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: AppColors.canvas(isDark),
      body: QuantixAmbientBackground(
        isDark: isDark,
        child: RefreshIndicator(
          onRefresh: () async {
            HapticFeedback.mediumImpact();
            await _loadProducts(forceRefresh: true);
            if (context.mounted) {
              TelegramToast.show(
                context,
                message: 'Master inventory balances updated',
                isSuccess: true,
                icon: Icons.sync_rounded,
              );
            }
          },
          color: AppColors.primary(isDark),
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: _StockCatalogSearchDelegate(
                  searchController: _searchController,
                  searchQuery: _searchQuery,
                  selectedStatus: _selectedStatus,
                  isDark: isDark,
                  totalProducts: _products.length,
                  onStatusSelected: (status) {
                    setState(() => _selectedStatus = status);
                  },
                  onClearSearch: () {
                    HapticFeedback.selectionClick();
                    _searchController.clear();
                  },
                ),
              ),
              if (_isLoading && _products.isEmpty)
                SliverPadding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: Column(
                          children: List.generate(
                            5,
                            (i) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: QuantixSurfaceCard(
                                padding: const EdgeInsets.all(16),
                                child: const Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          TelegramShimmer(
                                              width: 140,
                                              height: 18,
                                              borderRadius: 6),
                                          SizedBox(height: 8),
                                          TelegramShimmer(
                                              width: 220,
                                              height: 14,
                                              borderRadius: 4),
                                        ],
                                      ),
                                    ),
                                    TelegramShimmer(
                                        width: 70,
                                        height: 32,
                                        borderRadius: 8),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (_filteredProducts.isEmpty)
                SliverPadding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: QuantixSurfaceCard(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            children: [
                              QuantixVectorIcon(
                                kind: QuantixIconKind.catalog,
                                size: 40,
                                color: AppColors.textTertiary(isDark),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No products found matching filters',
                                style: AppTypography.body(
                                  isDark,
                                  size: 14,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 92),
                  sliver: SliverList.separated(
                    itemCount: _filteredProducts.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final product = _filteredProducts[index];
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 800),
                          child: RepaintBoundary(
                            child: QuantixEntrance(
                              index: index,
                              child: _buildProductCard(product, isDark),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProductCard(ProductItem product, bool isDark) {
    QuantixBadgeTone tone = QuantixBadgeTone.positive;
    Color statusColor = AppColors.successTone(isDark);
    IconData trendIcon = Icons.trending_up_rounded;

    if (product.currentStock <= 500) {
      tone = QuantixBadgeTone.negative;
      statusColor = AppColors.errorTone(isDark);
      trendIcon = Icons.trending_down_rounded;
    } else if (product.currentStock <= 2000) {
      tone = QuantixBadgeTone.warning;
      statusColor = AppColors.warningTone(isDark);
      trendIcon = Icons.trending_flat_rounded;
    }

    return QuantixSurfaceCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.surfaceNested(isDark),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border(isDark)),
                ),
                child: Center(
                  child: QuantixVectorIcon(
                    kind: QuantixIconKind.catalog,
                    size: 17,
                    color: AppColors.primary(isDark),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  product.productName,
                  style: AppTypography.heading(isDark, size: 15),
                ),
              ),
              const SizedBox(width: 8),
              QuantixStatusPill(
                label: product.stockStatus,
                tone: tone,
                icon: trendIcon,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    _metricSnippet(
                      'Starting',
                      product.startingStock,
                      isDark: isDark,
                    ),
                    _metricSnippet(
                      'Deducted',
                      product.totalDeducted,
                      isDark: isDark,
                    ),
                    _metricSnippet(
                      'Available',
                      product.currentStock,
                      isHighlight: true,
                      color: statusColor,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 68,
                child: QuantixSparkline(
                  points: _productSparkPoints(product),
                  color: product.currentStock <= 500
                      ? AppColors.errorTone(isDark)
                      : AppColors.primary(isDark),
                  height: 30,
                  animate: false,
                ),
              ),
              const SizedBox(width: 10),
              if (widget.onSelectProductForDeduction != null)
                TelegramBouncyButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    widget.onSelectProductForDeduction!(product.productName);
                  },
                  height: 34,
                  borderRadius: 9,
                  backgroundColor: AppColors.primary(isDark),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const QuantixVectorIcon(
                        kind: QuantixIconKind.deduct,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Deduct',
                        style: AppTypography.label(
                          isDark,
                          size: 12,
                          weight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricSnippet(
    String label,
    num value, {
    bool isHighlight = false,
    Color? color,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTypography.label(
            isDark,
            size: 10.5,
            weight: FontWeight.w500,
            color: AppColors.textTertiary(isDark),
          ),
        ),
        const SizedBox(height: 1),
        CountUp(
          to: value,
          duration: const Duration(milliseconds: 750),
          curve: Curves.easeOutCubic,
          separator: ',',
          style: AppTypography.numeric(
            isDark,
            size: isHighlight ? 14.5 : 13.5,
            weight: isHighlight ? FontWeight.w700 : FontWeight.w600,
            color: color ?? AppColors.textPrimary(isDark),
          ),
        ),
      ],
    );
  }
}

class _StockCatalogSearchDelegate extends SliverPersistentHeaderDelegate {
  final TextEditingController searchController;
  final String searchQuery;
  final String selectedStatus;
  final ValueChanged<String> onStatusSelected;
  final VoidCallback onClearSearch;
  final bool isDark;
  final int totalProducts;

  _StockCatalogSearchDelegate({
    required this.searchController,
    required this.searchQuery,
    required this.selectedStatus,
    required this.onStatusSelected,
    required this.onClearSearch,
    required this.isDark,
    required this.totalProducts,
  });

  @override
  double get minExtent => 100.0;

  @override
  double get maxExtent => 160.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final delta = maxExtent - minExtent;
    final progress = (shrinkOffset / delta).clamp(0.0, 1.0);

    final bgColor = progress > 0.08
        ? AppColors.surface(isDark).withValues(alpha: 0.96)
        : Colors.transparent;
    final borderColor = AppColors.border(isDark);

    final titleOpacity = (1.0 - progress * 1.35).clamp(0.0, 1.0);
    final titleHeight = (50.0 * (1.0 - progress)).clamp(0.0, 50.0);

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          bottom: BorderSide(
            color: progress > 0.08
                ? borderColor.withValues(alpha: progress)
                : Colors.transparent,
            width: 1.0,
          ),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (titleHeight > 1)
                  ClipRect(
                    child: SizedBox(
                      height: titleHeight,
                      child: Opacity(
                        opacity: titleOpacity,
                        child: OverflowBox(
                          minHeight: 0,
                          maxHeight: double.infinity,
                          alignment: Alignment.centerLeft,
                          child: Transform.scale(
                            scale: 1.0 - 0.10 * progress,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    QuantixGradientText(
                                      'Stock Catalog',
                                      isDark: isDark,
                                      style: AppTypography.display(
                                        isDark,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CountUp(
                                          to: totalProducts,
                                          duration:
                                              const Duration(milliseconds: 800),
                                          curve: Curves.easeOutCubic,
                                          style: AppTypography.numeric(
                                            isDark,
                                            size: 11.5,
                                            weight: FontWeight.w700,
                                            color: AppColors.primary(isDark),
                                          ),
                                        ),
                                        Text(
                                          ' Products Tracked • Offline Ready',
                                          style: AppTypography.label(
                                            isDark,
                                            size: 11,
                                            weight: FontWeight.w500,
                                            color: AppColors.textSecondary(
                                                isDark),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primarySoft(isDark),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: AppColors.primary(isDark)
                                          .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      QuantixLiveDot(
                                        color: AppColors.successTone(isDark),
                                        size: 5.5,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Live Cache',
                                        style: AppTypography.label(
                                          isDark,
                                          size: 11,
                                          weight: FontWeight.w700,
                                          color: AppColors.primary(isDark),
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
                if (titleHeight > 1) SizedBox(height: 6.0 * (1.0 - progress)),
                SizedBox(
                  height: 42,
                  child: TextField(
                    controller: searchController,
                    style: AppTypography.body(isDark, size: 13),
                    decoration: InputDecoration(
                      hintText: 'Search SKU (e.g. AZ - 100 mL, FM, Rx)...',
                      hintStyle: AppTypography.body(
                        isDark,
                        size: 13,
                        weight: FontWeight.w400,
                        color: AppColors.textTertiary(isDark),
                      ),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(11),
                        child: QuantixVectorIcon(
                          kind: QuantixIconKind.search,
                          size: 18,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                      suffixIcon: searchQuery.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                Icons.clear_rounded,
                                size: 18,
                                color: AppColors.textSecondary(isDark),
                              ),
                              onPressed: onClearSearch,
                            )
                          : null,
                      filled: true,
                      fillColor: AppColors.surface(isDark),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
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
                const SizedBox(height: 6),
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    children: [
                      _statusFilterChip('All'),
                      const SizedBox(width: 8),
                      _statusFilterChip('Adequate Stock'),
                      const SizedBox(width: 8),
                      _statusFilterChip('Monitor Stock'),
                      const SizedBox(width: 8),
                      _statusFilterChip('Low Stock'),
                      const SizedBox(width: 8),
                      _statusFilterChip('Critical Shortage'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusFilterChip(String label) {
    final isSelected = selectedStatus == label;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onStatusSelected(label);
      },
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primarySoft(isDark)
              : AppColors.surface(isDark),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected
                ? AppColors.primary(isDark).withValues(alpha: 0.65)
                : AppColors.border(isDark),
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: AppTypography.label(
              isDark,
              size: 11.5,
              weight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected
                  ? AppColors.primary(isDark)
                  : AppColors.textSecondary(isDark),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StockCatalogSearchDelegate oldDelegate) {
    return oldDelegate.searchQuery != searchQuery ||
        oldDelegate.selectedStatus != selectedStatus ||
        oldDelegate.isDark != isDark ||
        oldDelegate.totalProducts != totalProducts;
  }
}
