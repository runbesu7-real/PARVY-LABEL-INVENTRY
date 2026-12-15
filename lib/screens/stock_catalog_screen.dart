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
  final double topOverlayInset;
  final double bottomOverlayInset;

  const StockCatalogScreen({
    super.key,
    this.onSelectProductForDeduction,
    this.topOverlayInset = 0.0,
    this.bottomOverlayInset = 0.0,
  });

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
      backgroundColor: widget.topOverlayInset > 0
          ? Colors.transparent
          : AppColors.canvas(isDark),
      body: QuantixAmbientBackground(
        isDark: isDark,
        enabled: widget.topOverlayInset == 0,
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
          child: QuantixScrollEdgeFade(
            axis: Axis.vertical,
            fadeLeading: false,
            fadeTrailing: true,
            fadeExtent: 24.0,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: 8 + widget.topOverlayInset,
                          bottom: 6,
                        ),
                        child: _StockCatalogHeaderBlock(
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
                  ),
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
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    24 + (widget.bottomOverlayInset > 0 ? widget.bottomOverlayInset : 68),
                  ),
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
      borderRadius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.glassControlFill(isDark),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.glassRimSoft(isDark)),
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
                  height: 36,
                  borderRadius: 999,
                  backgroundColor: AppColors.primary(isDark),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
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

class _StockCatalogHeaderBlock extends StatelessWidget {
  final TextEditingController searchController;
  final String searchQuery;
  final String selectedStatus;
  final ValueChanged<String> onStatusSelected;
  final VoidCallback onClearSearch;
  final bool isDark;
  final int totalProducts;

  const _StockCatalogHeaderBlock({
    required this.searchController,
    required this.searchQuery,
    required this.selectedStatus,
    required this.onStatusSelected,
    required this.onClearSearch,
    required this.isDark,
    required this.totalProducts,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        QuantixGradientText(
                          'Stock Catalog',
                          isDark: isDark,
                          style: AppTypography.display(isDark, size: 22),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CountUp(
                              to: totalProducts,
                              duration: const Duration(milliseconds: 800),
                              curve: Curves.easeOutCubic,
                              style: AppTypography.numeric(
                                isDark,
                                size: 11.5,
                                weight: FontWeight.w700,
                                color: AppColors.primary(isDark),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                ' Products Tracked • Offline Ready',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.label(
                                  isDark,
                                  size: 11,
                                  weight: FontWeight.w500,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft(isDark),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.primary(isDark).withValues(alpha: 0.35),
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
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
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
                      padding: const EdgeInsets.all(12),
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
                    fillColor: AppColors.glassFieldFill(isDark),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: AppColors.glassRimSoft(isDark),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: AppColors.glassRimSoft(isDark),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: AppColors.primary(isDark),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: QuantixScrollEdgeFade(
            axis: Axis.horizontal,
            fadeExtent: 14.0,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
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
        ),
      ],
    );
  }

  Widget _statusFilterChip(String label) {
    return QuantixLiquidFilterPill(
      label: label,
      selected: selectedStatus == label,
      onTap: () => onStatusSelected(label),
    );
  }
}
