import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/deduction_entry.dart';
import '../services/google_sheets_service.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';
import '../theme/app_theme.dart';
import '../widgets/count_up.dart';

class DeductionHistoryScreen extends StatefulWidget {
  final VoidCallback? onAddDeductionPressed;

  const DeductionHistoryScreen({super.key, this.onAddDeductionPressed});

  @override
  State<DeductionHistoryScreen> createState() => _DeductionHistoryScreenState();
}

class _DeductionHistoryScreenState extends State<DeductionHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<DeductionEntry> _entries = [];
  bool _isLoading = true;
  String _filterQuery = '';

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _searchController.addListener(() {
      setState(() {
        _filterQuery = _searchController.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory({bool silent = false}) async {
    if (!silent && _entries.isEmpty) {
      setState(() => _isLoading = true);
    }
    await GoogleSheetsService().cleanInvalidAndDuplicateEntries();

    final list = await GoogleSheetsService().fetchRecentDeductions();
    if (mounted) {
      setState(() {
        _entries = list;
        _isLoading = false;
      });
    }
  }

  Future<void> _cleanInvalidLogs() async {
    HapticFeedback.mediumImpact();
    final count = await GoogleSheetsService().cleanInvalidAndDuplicateEntries();
    await _loadHistory(silent: true);
    if (mounted) {
      TelegramToast.show(
        context,
        message: count > 0
            ? 'Purged $count invalid & duplicate entries!'
            : 'Log is already clean! No invalid entries found.',
        isSuccess: true,
        icon: count > 0
            ? Icons.cleaning_services_rounded
            : Icons.check_circle_rounded,
      );
    }
  }

  Future<void> _confirmDeleteEntry(DeductionEntry item) async {
    HapticFeedback.selectionClick();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface(isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppColors.border(isDark)),
        ),
        title: Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: AppColors.errorTone(isDark),
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(
              'Delete Deduction?',
              style: AppTypography.heading(isDark, size: 16),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to delete this deduction entry for ${item.productName} (${item.batchId}, -${item.quantityDeducted} units)?\n\nThis will restore +${item.quantityDeducted} units back to local stock balance.',
          style: AppTypography.body(
            isDark,
            size: 13,
            color: AppColors.textSecondary(isDark),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: AppTypography.label(isDark, size: 13),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.errorTone(isDark),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Delete',
              style: AppTypography.label(
                isDark,
                size: 13,
                weight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final success = await GoogleSheetsService().deleteEntry(item.id);
      if (success) {
        await _loadHistory(silent: true);
        if (mounted) {
          TelegramToast.show(
            context,
            message: 'Deduction deleted and stock restored',
            isSuccess: true,
            icon: Icons.delete_outline_rounded,
          );
        }
      }
    }
  }

  List<DeductionEntry> get _filteredEntries {
    if (_filterQuery.isEmpty) return _entries;
    return _entries.where((e) {
      return e.batchId.toLowerCase().contains(_filterQuery) ||
          e.productName.toLowerCase().contains(_filterQuery) ||
          e.date.toLowerCase().contains(_filterQuery) ||
          e.operatorNotes.toLowerCase().contains(_filterQuery);
    }).toList();
  }

  int get _totalUnitsDeducted {
    return _entries.fold<int>(0, (sum, item) => sum + item.quantityDeducted);
  }

  void _copyEntryDetails(DeductionEntry item) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(
      text:
          '${item.date} | ${item.batchId} | ${item.productName} | ${item.quantityDeducted} units',
    ));
    TelegramToast.show(
      context,
      message: 'Copied ${item.batchId} to clipboard',
      isSuccess: true,
      icon: Icons.copy_rounded,
    );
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
            await _loadHistory(silent: true);
            if (context.mounted) {
              TelegramToast.show(
                context,
                message: 'Deduction log updated',
                isSuccess: true,
                icon: Icons.refresh_rounded,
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
                delegate: _DeductionHistorySearchDelegate(
                  searchController: _searchController,
                  filterQuery: _filterQuery,
                  isDark: isDark,
                  onAddDeductionPressed: widget.onAddDeductionPressed,
                  onCleanPressed: _cleanInvalidLogs,
                  entryCount: _entries.length,
                  totalUnitsDeducted: _totalUnitsDeducted,
                  syncedCount: _entries.where((e) => e.isSynced).length,
                  onClearSearch: () {
                    HapticFeedback.selectionClick();
                    _searchController.clear();
                  },
                ),
              ),
              if (_isLoading && _entries.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: Column(
                          children: List.generate(
                            4,
                            (i) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: QuantixSurfaceCard(
                                padding: const EdgeInsets.all(16),
                                child: const Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        TelegramShimmer(
                                            width: 90,
                                            height: 22,
                                            borderRadius: 6),
                                        TelegramShimmer(
                                            width: 70,
                                            height: 16,
                                            borderRadius: 4),
                                      ],
                                    ),
                                    SizedBox(height: 12),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        TelegramShimmer(
                                            width: 140,
                                            height: 18,
                                            borderRadius: 6),
                                        TelegramShimmer(
                                            width: 50,
                                            height: 24,
                                            borderRadius: 6),
                                      ],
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
                )
              else if (_filteredEntries.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: QuantixSurfaceCard(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              QuantixVectorIcon(
                                kind: QuantixIconKind.ledger,
                                size: 42,
                                color: AppColors.textTertiary(isDark),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No deductions match your search',
                                style: AppTypography.heading(isDark, size: 15),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Try clearing the search query or log a new deduction.',
                                textAlign: TextAlign.center,
                                style: AppTypography.body(
                                  isDark,
                                  size: 13,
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
                    itemCount: _filteredEntries.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = _filteredEntries[index];
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 800),
                          child: RepaintBoundary(
                            child: QuantixEntrance(
                              index: index,
                              child: _buildDeductionCard(item, index, isDark),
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

  Widget _buildDeductionCard(DeductionEntry item, int index, bool isDark) {
    final beakerColor =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final negFg = AppColors.errorTone(isDark);
    final negBg = AppColors.errorSoft(isDark);
    final subtitleText = item.remainingBalance.isNotEmpty
        ? 'Batch ${item.batchId} • ${item.remainingBalance} units left'
        : 'Batch ${item.batchId}';
    final footerText = item.operatorNotes.isNotEmpty
        ? '${item.operatorNotes}${item.date.isNotEmpty ? " • ${item.date}" : ""}'
        : '${item.isSynced ? "Synced to Sheet" : "Pending sync"}${item.date.isNotEmpty ? " • ${item.date}" : ""}';

    return InkWell(
      onLongPress: () => _copyEntryDetails(item),
      borderRadius: BorderRadius.circular(18),
      child: QuantixSurfaceCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        borderRadius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: #Rank + Batch Pill + (optional Unsynced) + Boxed 3-Dot Menu
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '#${index + 1}',
                        style: AppTypography.mono(
                          isDark,
                          size: 12,
                          weight: FontWeight.w600,
                          color: AppColors.textTertiary(isDark),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft(isDark),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.primary(isDark)
                                .withValues(alpha: isDark ? 0.40 : 0.30),
                          ),
                        ),
                        child: Text(
                          item.batchId,
                          style: AppTypography.mono(
                            isDark,
                            size: 12,
                            weight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFFA5ABFF)
                                : AppColors.primary(isDark),
                          ),
                        ),
                      ),
                      if (!item.isSynced) ...[
                        const SizedBox(width: 6),
                        const QuantixStatusPill(
                          label: 'Unsynced',
                          tone: QuantixBadgeTone.warning,
                          icon: Icons.cloud_off_rounded,
                          compact: true,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceNested(isDark),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border(isDark)),
                  ),
                  child: PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 17,
                      color: AppColors.textSecondary(isDark),
                    ),
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 34, minHeight: 34),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: AppColors.border(isDark)),
                    ),
                    color: AppColors.surface(isDark),
                    onSelected: (val) {
                      if (val == 'copy') {
                        _copyEntryDetails(item);
                      } else if (val == 'delete') {
                        _confirmDeleteEntry(item);
                      }
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: 'copy',
                        child: Row(
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 15,
                              color: AppColors.textPrimary(isDark),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Copy Details',
                              style: AppTypography.body(isDark, size: 12.5),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 15,
                              color: AppColors.errorTone(isDark),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Delete Entry',
                              style: AppTypography.body(
                                isDark,
                                size: 12.5,
                                color: AppColors.errorTone(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Middle Row: Glowing Beaker Icon + Product Title + Deduction Badge
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: isDark
                        ? [
                            BoxShadow(
                              color: beakerColor.withValues(alpha: 0.16),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: QuantixVectorIcon(
                      kind: QuantixIconKind.beaker,
                      color: beakerColor,
                      size: 26,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.productName,
                        style: AppTypography.heading(
                          isDark,
                          size: 16.5,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label(
                          isDark,
                          size: 12,
                          weight: FontWeight.w500,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: negBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: negFg.withValues(alpha: isDark ? 0.32 : 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.south_east_rounded,
                        size: 14,
                        color: negFg,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '-${item.quantityDeducted}',
                        style: AppTypography.numeric(
                          isDark,
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: negFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),
            Divider(
              height: 1,
              thickness: 1,
              color: AppColors.border(isDark),
            ),
            const SizedBox(height: 8),

            // Footer Row: Status Dot + Notes / Sync & Date Metadata
            Row(
              children: [
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: item.isSynced
                        ? AppColors.textTertiary(isDark)
                        : AppColors.warningTone(isDark),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    footerText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(
                      isDark,
                      size: 11.5,
                      weight: FontWeight.w500,
                      color: AppColors.textTertiary(isDark),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeductionHistorySearchDelegate extends SliverPersistentHeaderDelegate {
  final TextEditingController searchController;
  final String filterQuery;
  final VoidCallback onClearSearch;
  final VoidCallback? onAddDeductionPressed;
  final VoidCallback? onCleanPressed;
  final int entryCount;
  final int totalUnitsDeducted;
  final int syncedCount;
  final bool isDark;

  _DeductionHistorySearchDelegate({
    required this.searchController,
    required this.filterQuery,
    required this.onClearSearch,
    this.onAddDeductionPressed,
    this.onCleanPressed,
    required this.entryCount,
    required this.totalUnitsDeducted,
    required this.syncedCount,
    required this.isDark,
  });

  @override
  double get minExtent => 60.0;

  @override
  double get maxExtent => 200.0;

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

    final headerOpacity = (1.0 - progress * 1.35).clamp(0.0, 1.0);
    final gapHeight = 6.0 * (1.0 - progress);
    final currentExtent = (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    // Reserve 1px border + 14px vertical padding + 42px search bar = 57px
    final headerHeight = (currentExtent - 58.0 - gapHeight).clamp(0.0, 132.0);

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
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (headerHeight > 1)
                  ClipRect(
                    child: SizedBox(
                      height: headerHeight,
                      child: Opacity(
                        opacity: headerOpacity,
                        child: OverflowBox(
                          minHeight: 0,
                          maxHeight: double.infinity,
                          alignment: Alignment.topCenter,
                          child: Transform.scale(
                            scale: 1.0 - 0.06 * progress,
                            alignment: Alignment.topLeft,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          QuantixGradientText(
                                            'Deduction Log',
                                            isDark: isDark,
                                            style: AppTypography.display(
                                              isDark,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              QuantixLiveDot(
                                                color: AppColors.primary(isDark),
                                                size: 5,
                                              ),
                                              const SizedBox(width: 5),
                                              Flexible(
                                                child: Text(
                                                  'Live ledger updates',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppTypography.label(
                                                    isDark,
                                                    size: 11,
                                                    weight: FontWeight.w500,
                                                    color:
                                                        AppColors.textSecondary(
                                                            isDark),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (onCleanPressed != null) ...[
                                          TelegramBouncyButton(
                                            onPressed: onCleanPressed,
                                            height: 32,
                                            borderRadius: 9,
                                            backgroundColor:
                                                AppColors.surfaceNested(isDark),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.cleaning_services_rounded,
                                                  size: 13,
                                                  color: AppColors.textSecondary(
                                                      isDark),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  'Clean',
                                                  style: AppTypography.label(
                                                    isDark,
                                                    size: 11.5,
                                                    color: AppColors.textPrimary(
                                                        isDark),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        if (onAddDeductionPressed != null)
                                          TelegramBouncyButton(
                                            onPressed: onAddDeductionPressed,
                                            height: 32,
                                            borderRadius: 9,
                                            backgroundColor:
                                                AppColors.primary(isDark),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.add_rounded,
                                                    size: 15,
                                                    color: Colors.white),
                                                const SizedBox(width: 3),
                                                Text(
                                                  'New',
                                                  style: AppTypography.label(
                                                    isDark,
                                                    size: 11.5,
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
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _statPill(
                                        iconKind: QuantixIconKind.ledger,
                                        title: 'Logs',
                                        numericValue: entryCount,
                                        color: AppColors.primary(isDark),
                                        bg: AppColors.primarySoft(isDark),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _statPill(
                                        iconKind: QuantixIconKind.trends,
                                        title: 'Deducted',
                                        numericValue: totalUnitsDeducted,
                                        color: AppColors.infoTone(isDark),
                                        bg: AppColors.infoSoft(isDark),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _statPill(
                                        iconKind: QuantixIconKind.sync,
                                        title: 'Synced',
                                        numericValue: syncedCount,
                                        suffix: '/$entryCount',
                                        color: AppColors.successTone(isDark),
                                        bg: AppColors.successSoft(isDark),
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
                if (headerHeight > 1) SizedBox(height: gapHeight),
                SizedBox(
                  height: 42,
                  child: TextField(
                    controller: searchController,
                    style: AppTypography.body(isDark, size: 13),
                    decoration: InputDecoration(
                      hintText: 'Filter by Batch ID, Product, or Date...',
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
                      suffixIcon: filterQuery.isNotEmpty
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
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statPill({
    required QuantixIconKind iconKind,
    required String title,
    num? numericValue,
    String? suffix,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border(isDark)),
        boxShadow: AppColors.cardShadow(isDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: QuantixVectorIcon(
                  kind: iconKind,
                  color: color,
                  size: 13,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.label(
                    isDark,
                    size: 11,
                    color: AppColors.textSecondary(isDark),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: CountUp(
                  to: numericValue ?? 0,
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  style: AppTypography.numeric(
                    isDark,
                    size: 16,
                    weight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (suffix != null)
                Text(
                  suffix,
                  style: AppTypography.numeric(
                    isDark,
                    size: 11,
                    weight: FontWeight.w600,
                    color: AppColors.textTertiary(isDark),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _DeductionHistorySearchDelegate oldDelegate) {
    return oldDelegate.filterQuery != filterQuery ||
        oldDelegate.isDark != isDark ||
        oldDelegate.entryCount != entryCount ||
        oldDelegate.totalUnitsDeducted != totalUnitsDeducted ||
        oldDelegate.syncedCount != syncedCount;
  }
}
