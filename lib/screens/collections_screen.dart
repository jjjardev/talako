import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/transactions_provider.dart';
import '../providers/customers_provider.dart';
import '../providers/inventory_provider.dart';
import '../utils/app_colors.dart';
import '../utils/backup_service.dart';
import '../utils/currency_format.dart';
import '../utils/date_format.dart';
import '../utils/pay_flow.dart';
import '../utils/snackbars.dart';
import 'add_credit_sheet.dart';
import 'customer_detail_screen.dart';
import 'customers_screen.dart';
import 'edit_transaction_sheet.dart';
import '../widgets/alphabet_strip.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading_state.dart';
import '../widgets/status_pill.dart';

class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({super.key});

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _alphaSort = false;
  bool _showFullyPaidHint = false;
  final Map<int, GlobalKey> _groupKeys = {};

  @override
  void dispose() {
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<TransactionsProvider>().loadActiveTransactions();
    });
    // DB-21: sort persists like grouping. DB-01: one-time swipe hint.
    SharedPreferences.getInstance()
        .then((p) {
          if (!mounted) return;
          setState(() {
            _alphaSort = p.getBool('credit_alpha_sort') ?? false;
            _showFullyPaidHint =
                !(p.getBool('hint_fully_paid_dismissed') ?? false);
          });
        })
        .catchError((_) {});
  }

  void _clearSearch() {
    _searchQuery = '';
    _searchController.clear();
  }

  void _dismissFullyPaidHint() {
    setState(() => _showFullyPaidHint = false);
    SharedPreferences.getInstance()
        .then((p) => p.setBool('hint_fully_paid_dismissed', true))
        .catchError((_) => true);
  }

  void _toggleAlphaSort(TransactionsProvider provider) {
    setState(() => _alphaSort = !_alphaSort);
    SharedPreferences.getInstance()
        .then((p) => p.setBool('credit_alpha_sort', _alphaSort))
        .catchError((_) => true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Credit Book'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.people_outline),
            tooltip: 'Customers',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CustomersScreen()),
            ),
          ),
        ],
      ),
      body: Consumer<TransactionsProvider>(
        builder: (context, provider, _) {
          return Column(
            children: [
              _filterRow(provider),
              _viewModeRow(provider),
              Expanded(child: _buildBody(context, provider)),
            ],
          );
        },
      ),
    );
  }

  Widget _filterRow(TransactionsProvider provider) {
    // DB-21/DB-24: caption explains the selected filter in plain words.
    final caption = switch (provider.filter) {
      CreditBookFilter.allOpen =>
        'Everything still owed, copied to the book or not',
      CreditBookFilter.active =>
        'Debts not yet copied to your physical notebook',
      CreditBookFilter.transcribed => 'Copied to your physical notebook',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              for (final filter in CreditBookFilter.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      filter == CreditBookFilter.transcribed &&
                              provider.transcribedCount > 0
                          ? '${filter.label} (${provider.transcribedCount})'
                          : filter.label,
                    ),
                    selected: provider.filter == filter,
                    onSelected: (_) {
                      setState(_clearSearch);
                      provider.setFilter(filter);
                    },
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
          child: Text(
            caption,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.of(context).subtleText,
            ),
          ),
        ),
      ],
    );
  }

  /// Labelled view controls (DB-12): no icon-only tooltips to decode.
  Widget _viewModeRow(TransactionsProvider provider) {
    if (provider.filter == CreditBookFilter.transcribed) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('Each receipt'),
              selected: !provider.isGrouped,
              onSelected: (_) => provider.setGrouped(false),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('By customer'),
              selected: provider.isGrouped,
              onSelected: (_) {
                provider.loadGroupedTransactions();
                provider.setGrouped(true);
              },
            ),
          ),
          if (provider.isGrouped) ...[
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: const Text('Oldest first'),
                selected: !_alphaSort,
                onSelected: (_) {
                  if (_alphaSort) _toggleAlphaSort(provider);
                },
              ),
            ),
            ChoiceChip(
              label: const Text('A–Z name'),
              selected: _alphaSort,
              onSelected: (_) {
                if (!_alphaSort) _toggleAlphaSort(provider);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, TransactionsProvider provider) {
    final grouped =
        provider.isGrouped && provider.filter != CreditBookFilter.transcribed;
    final hasData = switch (provider.filter) {
      CreditBookFilter.transcribed => _filteredTranscribed(provider).isNotEmpty,
      CreditBookFilter.allOpen || CreditBookFilter.active =>
        grouped
            ? _filteredGrouped(provider).isNotEmpty
            : _filteredIndividual(provider).isNotEmpty,
    };
    final totalRows = switch (provider.filter) {
      CreditBookFilter.transcribed => provider.transcribedTransactions.length,
      _ => provider.activeTransactions.length,
    };

    return Column(
      children: [
        _buildSummaryBar(provider),
        // Search stays visible even when nothing matches, so the user can
        // always edit or clear the query instead of hitting a dead end.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: TextField(
            key: const Key('credit_search_field'),
            controller: _searchController,
            decoration: InputDecoration(
              hintText:
                  grouped || provider.filter == CreditBookFilter.transcribed
                  ? 'Search customers...'
                  : 'Search customer or item...',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear search',
                      onPressed: () => setState(_clearSearch),
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
        ),
        if (_showFullyPaidHint &&
            !grouped &&
            provider.filter != CreditBookFilter.transcribed &&
            provider.activeTransactions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tip: swipe a receipt right — or tap ⋮ — to mark it Fully paid.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.of(context).subtleText,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'Dismiss tip',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: _dismissFullyPaidHint,
                ),
              ],
            ),
          ),
        Expanded(
          child: provider.isLoading
              ? const LoadingState(label: 'Loading credit book…')
              : provider.error != null
              ? _buildError(context, provider)
              : !hasData
              ? _searchQuery.isNotEmpty && totalRows > 0
                    ? _buildNoResults(context)
                    : _buildEmpty(context, provider)
              : RefreshIndicator(
                  onRefresh: provider.reload,
                  child: provider.filter == CreditBookFilter.transcribed
                      ? _buildTranscribedList(provider)
                      : grouped
                      ? _buildGroupedList(provider)
                      : _buildIndividualList(provider),
                ),
        ),
      ],
    );
  }

  Widget _buildNoResults(BuildContext context) {
    return EmptyState(
      icon: Icons.search_off,
      message: 'No results for "$_searchQuery"',
      actionLabel: 'Clear search',
      actionIcon: Icons.clear,
      onAction: () => setState(_clearSearch),
    );
  }

  Widget _buildError(BuildContext context, TransactionsProvider provider) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 56, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Could not load the Credit Book',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              provider.error ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.of(context).subtleText,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => provider.reload(),
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, TransactionsProvider provider) {
    final transcribed = provider.transcribedCount;
    final isTranscribed = provider.filter == CreditBookFilter.transcribed;
    return EmptyState(
      icon: isTranscribed
          ? Icons.menu_book_outlined
          : Icons.receipt_long_outlined,
      message: isTranscribed ? 'No transcribed entries yet' : 'No active debts',
      actionLabel: isTranscribed ? 'View active credits' : 'Record a credit',
      actionIcon: isTranscribed ? Icons.receipt_long : Icons.add,
      onAction: () => isTranscribed
          ? provider.setFilter(CreditBookFilter.active)
          : _openAddCredit(context),
      secondaryAction: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isTranscribed &&
              provider.filter == CreditBookFilter.active &&
              transcribed > 0)
            TextButton.icon(
              onPressed: () => provider.setFilter(CreditBookFilter.transcribed),
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: Text('View transcribed ($transcribed)'),
            ),
          TextButton.icon(
            onPressed: () => _restoreBackup(context, provider),
            icon: const Icon(Icons.restore, size: 18),
            label: const Text('Restore a backup'),
          ),
        ],
      ),
    );
  }

  /// Shared by swipe and the ⋮ menu (DB-01/DB-02): confirm, pay remaining
  /// in full, offer revalidated Undo. Always returns false (the provider
  /// reload re-renders the book; the tile itself is never dismissed).
  Future<bool> _markFullyPaid(
    BuildContext context,
    TransactionsProvider provider,
    ActiveTransaction t,
  ) async {
    final amountPaid = t.remaining;
    if (amountPaid <= 0) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mark ${t.customerName} fully paid?'),
        content: Text(
          'Remaining ${formatCurrency(amountPaid)} will be settled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, fully paid'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    final paidBefore = await provider.getPaidAmount(t.id);
    final success = await provider.processPayment(t.id, amountPaid);
    if (!context.mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    if (!success) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Could not record payment. Please try again.',
      );
      return false;
    }
    _dismissFullyPaidHint();
    showAutoDismissSnackBar(
      messenger,
      message: '${t.customerName} fully paid · ${formatCurrency(amountPaid)}',
      icon: Icons.check_circle,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          if (paidBefore == null) return;
          final reversed = await provider.reversePaymentIfUnchanged(
            t.id,
            amountPaid,
            paidBefore + amountPaid,
          );
          if (!reversed) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Receipt changed — undo unavailable.',
            );
          }
        },
      ),
    );
    return false;
  }

  Widget _buildIndividualList(TransactionsProvider provider) {
    final items = _filteredIndividual(provider);
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 80, left: 12, right: 12),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final t = items[index];
        return Dismissible(
          key: ValueKey(t.id),
          direction: DismissDirection.startToEnd,
          background: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 20),
            color: AppColors.of(context).paidSurface,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.payments, color: Colors.white),
                SizedBox(height: 2),
                Text(
                  'Fully paid',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
          confirmDismiss: (_) => _markFullyPaid(context, provider, t),
          child: _TransactionTile(
            t: t,
            showBadge: provider.filter == CreditBookFilter.allOpen,
            onLongPress: () => _showTransactionActions(context, t),
            onMore: () => _showTransactionActions(context, t),
            onOpenCustomer: () => _openCustomerDetail(
              context,
              GroupedCustomer(
                customerId: t.customerId,
                customerName: t.customerName,
                totalAmount: 0,
                paidAmount: 0,
                transactionCount: 0,
                oldestDate: t.date,
                latestDate: t.date,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTranscribedList(TransactionsProvider provider) {
    final items = _filteredTranscribed(provider);
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 80, left: 12, right: 12),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final t = items[index];
        return _TranscribedTile(
          t: t,
          onLongPress: () => _showTransactionActions(context, t),
          onMore: () => _showTransactionActions(context, t),
          onPay: t.isPaid
              ? null
              : () => openPayFlow(
                  context,
                  t,
                  onAfter: provider.loadActiveTransactions,
                ),
          onOpenCustomer: () {
            if (t.customerName.isEmpty) return;
            _openCustomerDetail(
              context,
              GroupedCustomer(
                customerId: t.customerId,
                customerName: t.customerName,
                totalAmount: 0,
                paidAmount: 0,
                transactionCount: 0,
                oldestDate: t.date,
                latestDate: t.date,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildGroupedList(TransactionsProvider provider) {
    final groups = _filteredGrouped(provider);
    // B-10: prune scroll keys for customers no longer in the book.
    final liveIds = groups.map((g) => g.customerId).toSet();
    _groupKeys.removeWhere((id, _) => !liveIds.contains(id));
    final sorted = _alphaSort
        ? ([...groups]..sort(
            (a, b) => a.customerName.toLowerCase().compareTo(
              b.customerName.toLowerCase(),
            ),
          ))
        : groups;
    final list = ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 80, left: 12, right: 32),
      itemCount: sorted.length,
      itemBuilder: (context, index) {
        final g = sorted[index];
        final key = _groupKeys.putIfAbsent(g.customerId, () => GlobalKey());
        return _GroupedTile(
          key: key,
          g: g,
          onOpen: () => _openCustomerDetail(context, g),
        );
      },
    );
    // D-R42/AC-R20: the fast-scroll strip is available whenever the book is
    // grouped by customer, regardless of the chosen sort order.
    if (sorted.isEmpty) return list;
    return Stack(
      children: [
        list,
        Positioned(
          right: 2,
          top: 0,
          bottom: 0,
          child: Center(
            child: AlphabetStrip(
              letters: AlphabetStrip.letterOffsets(
                sorted.map((g) => g.customerName).toList(),
              ).keys.toList(),
              onLetter: (letter) {
                final match = sorted.firstWhere(
                  (g) => AlphabetStrip.letterFor(g.customerName) == letter,
                  orElse: () => sorted.first,
                );
                final target = _groupKeys[match.customerId]?.currentContext;
                if (target != null) {
                  Scrollable.ensureVisible(
                    target,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                  );
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openAddCredit(BuildContext context) async {
    final provider = context.read<TransactionsProvider>();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const AddCreditSheet(),
    );
    if (context.mounted) await provider.loadActiveTransactions();
  }

  Future<void> _showTransactionActions(
    BuildContext context,
    ActiveTransaction t,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  t.customerName,
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
            ),
            if (!t.isPaid)
              ListTile(
                leading: Icon(
                  Icons.payments,
                  color: AppColors.of(ctx).paidSurface,
                ),
                title: Text('Mark fully paid ${formatCurrency(t.remaining)}'),
                onTap: () => Navigator.pop(ctx, 'payfull'),
              ),
            // Owner-use rows are not book debts (spec T5): never offer
            // transcription for them.
            if (!t.isOwnerConsumption)
              ListTile(
                leading: Icon(
                  t.transcribedToBook
                      ? Icons.menu_book
                      : Icons.menu_book_outlined,
                  color: Colors.teal,
                ),
                title: Text(
                  t.transcribedToBook
                      ? 'Untranscribe'
                      : 'Mark transcribed to book',
                ),
                onTap: () => Navigator.pop(ctx, 'toggle'),
              ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit receipt'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final provider = context.read<TransactionsProvider>();
    if (action == 'payfull') {
      await _markFullyPaid(context, provider, t);
      return;
    }
    if (action == 'edit') {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => EditTransactionSheet(transaction: t),
      );
      return;
    }
    final wasTranscribed = t.transcribedToBook;
    final success = wasTranscribed
        ? await provider.unmarkTranscribed(t.id)
        : await provider.markTranscribed(t.id);
    final transcribedAtAfter = await provider.getTranscribedAt(t.id);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!success) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Transcription could not be updated. Please try again.',
      );
      return;
    }
    showAutoDismissSnackBar(
      messenger,
      message: wasTranscribed
          ? 'Removed transcription mark'
          : 'Marked transcribed to book',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          // Revalidate both the flag and its timestamp: an edit made in the
          // Undo window clears the flag AND the timestamp, so a flag-only check
          // could re-assert an "in book" mark on changed receipt content.
          final current = await provider.getTranscribedAt(t.id);
          final expected = wasTranscribed ? null : transcribedAtAfter;
          if (current != expected) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Receipt changed — undo unavailable.',
            );
            return;
          }
          final ok = wasTranscribed
              ? await provider.markTranscribed(t.id)
              : await provider.unmarkTranscribed(t.id);
          if (!ok) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Undo failed. Please try again.',
            );
          }
        },
      ),
    );
  }

  Future<void> _restoreBackup(
    BuildContext context,
    TransactionsProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore a backup?'),
        content: const Text('This will replace all current data.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    // B-03: a cancelled picker is not a successful restore.
    final outcome = await BackupService.pickAndImportJsonDetailed();
    if (!context.mounted) return;
    if (outcome.isCancelled) return;
    if (!outcome.isSuccess) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: outcome.errorMessage ?? 'Import failed. Please try again.',
      );
      return;
    }
    await Future.wait([
      context.read<CustomersProvider>().loadCustomers(),
      context.read<InventoryProvider>().loadInventory(),
      provider.loadActiveTransactions(),
    ]);
    if (context.mounted) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Backup restored successfully',
        icon: Icons.check_circle,
      );
    }
  }

  bool _matchesSearch(ActiveTransaction t) {
    // DB-20: search matches customer name or any sold item name.
    final q = _searchQuery.toLowerCase();
    return t.customerName.toLowerCase().contains(q) ||
        t.items.any((i) => i.itemName.toLowerCase().contains(q));
  }

  List<ActiveTransaction> _filteredIndividual(TransactionsProvider provider) {
    if (_searchQuery.isEmpty) return provider.activeTransactions;
    return provider.activeTransactions.where(_matchesSearch).toList();
  }

  List<ActiveTransaction> _filteredTranscribed(TransactionsProvider provider) {
    if (_searchQuery.isEmpty) return provider.transcribedTransactions;
    return provider.transcribedTransactions.where(_matchesSearch).toList();
  }

  List<GroupedCustomer> _filteredGrouped(TransactionsProvider provider) {
    if (_searchQuery.isEmpty) return provider.groupedCustomers;
    return provider.groupedCustomers
        .where(
          (g) =>
              g.customerName.toLowerCase().contains(_searchQuery.toLowerCase()),
        )
        .toList();
  }

  void _openCustomerDetail(BuildContext context, GroupedCustomer g) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerDetailScreen(
          customerId: g.customerId,
          customerName: g.customerName,
        ),
      ),
    );
    if (context.mounted) {
      context.read<TransactionsProvider>().loadActiveTransactions();
    }
  }

  Widget _buildSummaryBar(TransactionsProvider provider) {
    final overdueTotal = provider.totalOverdueAll;
    final total = provider.totalOutstandingAll;

    return Container(
      padding: const EdgeInsets.all(12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              if (overdueTotal > 0)
                Builder(
                  builder: (context) {
                    final c = AppColors.of(context);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: c.overdueSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: c.overdueForeground.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning,
                            color: c.overdueForeground,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Overdue: ${formatCurrency(overdueTotal)}'
                              '${provider.overdueCountAll > 0 ? ' · ${provider.overdueCountAll} receipt(s)' : ''}',
                              style: TextStyle(
                                color: c.overdueForeground,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Total Outstanding',
                    style: TextStyle(fontSize: 16),
                  ),
                  Text(
                    formatCurrency(total),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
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
}

class _TransactionTile extends StatelessWidget {
  final ActiveTransaction t;
  final VoidCallback? onOpenCustomer;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;
  final bool showBadge;

  const _TransactionTile({
    required this.t,
    this.onOpenCustomer,
    this.onLongPress,
    this.onMore,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    // B-13: a malformed imported date must never crash tile build.
    final txnDate = DateTime.tryParse(t.date) ?? DateTime(1970);
    final daysAgo = calendarDaysAgoIso(t.date);
    final todayDay = dateOnly(DateTime.now());
    final cutoff14 = todayDay.subtract(const Duration(days: kOverdueDays));
    final cutoff7 = todayDay.subtract(const Duration(days: 7));
    final txnDay = dateOnly(txnDate);

    final c = AppColors.of(context);
    Color bgColor;
    Color textColor;
    String statusLabel;
    String daysLabel;
    final formattedDate = formatDate(t.date);
    if (txnDay.isBefore(cutoff14)) {
      bgColor = c.overdueSurface;
      textColor = c.overdueForeground;
      statusLabel = 'Overdue';
      daysLabel = '$daysAgo days ago - $formattedDate';
    } else if (txnDay.isBefore(cutoff7)) {
      bgColor = c.watchSurface;
      textColor = c.watchForeground;
      statusLabel = 'Watch';
      daysLabel = '$daysAgo days ago - $formattedDate';
    } else {
      bgColor = c.recentSurface;
      textColor = c.recentForeground;
      statusLabel = 'Recent';
      daysLabel = daysAgo == 0
          ? 'Today - $formattedDate'
          : '$daysAgo days ago - $formattedDate';
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: bgColor,
      child: InkWell(
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: onOpenCustomer != null,
                      label: '${t.customerName} details',
                      child: GestureDetector(
                        onTap: onOpenCustomer,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showBadge && t.transcribedToBook) ...[
                              const TranscribedMark(),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                t.customerName,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: textColor,
                                ),
                              ),
                            ),
                            if (onOpenCustomer != null)
                              Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: textColor.withValues(alpha: 0.6),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  StatusPill(
                    label: statusLabel,
                    surface: bgColor,
                    foreground: textColor,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    daysLabel,
                    style: TextStyle(fontSize: 12, color: textColor),
                  ),
                  if (onMore != null)
                    IconButton(
                      icon: const Icon(Icons.more_vert),
                      tooltip: 'More actions for ${t.customerName}',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      color: textColor,
                      onPressed: onMore,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: FlexColumnWidth(2),
                  2: FlexColumnWidth(2),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  for (final item in t.items)
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            item.itemName,
                            style: TextStyle(fontSize: 13, color: textColor),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '${item.quantity} x ${formatCurrency(item.price)}',
                            style: TextStyle(fontSize: 13, color: textColor),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            formatCurrency(item.subtotal),
                            style: TextStyle(
                              fontSize: 13,
                              color: textColor,
                              fontWeight: FontWeight.w500,
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const Divider(height: 8),
              Row(
                children: [
                  Text(
                    'Paid: ${formatCurrency(t.paidAmount)} of ${formatCurrency(t.totalAmount)}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    formatCurrency(t.remaining),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label:
                        'Pay ${formatCurrency(t.remaining)} for ${t.customerName}',
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.payments, size: 18),
                        label: const Text(
                          'Pay',
                          style: TextStyle(fontSize: 14),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.paidSurface,
                          foregroundColor: c.paidForeground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        onPressed: () => openPayFlow(context, t),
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
}

class _TranscribedTile extends StatelessWidget {
  final ActiveTransaction t;
  final VoidCallback onLongPress;
  final VoidCallback onOpenCustomer;
  final VoidCallback? onPay;
  final VoidCallback? onMore;

  const _TranscribedTile({
    required this.t,
    required this.onLongPress,
    required this.onOpenCustomer,
    this.onPay,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final name = t.customerName.isEmpty ? '—' : t.customerName;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        onLongPress: onLongPress,
        onTap: onOpenCustomer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.menu_book, size: 20, color: Colors.teal),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Transcribed ${t.transcribedAt == null ? '' : formatDateShort(t.transcribedAt!)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.of(context).subtleText,
                      ),
                    ),
                  ],
                ),
              ),
              if (onMore != null)
                IconButton(
                  icon: const Icon(Icons.more_vert),
                  tooltip: 'More actions for $name',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: onMore,
                ),
              if (t.isPaid)
                StatusPill(
                  label: 'Paid',
                  surface: AppColors.of(context).successSurface,
                  foreground: AppColors.of(context).successForeground,
                  bordered: false,
                )
              else ...[
                Text(
                  formatCurrency(t.remaining),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Pay ${formatCurrency(t.remaining)} for $name',
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.payments, size: 18),
                      label: const Text('Pay', style: TextStyle(fontSize: 14)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.of(context).paidSurface,
                        foregroundColor: AppColors.of(context).paidForeground,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: onPay,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupedTile extends StatelessWidget {
  final GroupedCustomer g;
  final VoidCallback onOpen;

  const _GroupedTile({super.key, required this.g, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final oldestDate = DateTime.tryParse(g.oldestDate) ?? DateTime(1970);
    final todayDay = dateOnly(DateTime.now());
    final cutoff14 = todayDay.subtract(const Duration(days: kOverdueDays));
    final cutoff7 = todayDay.subtract(const Duration(days: 7));
    final oldestDay = dateOnly(oldestDate);

    final c = AppColors.of(context);
    Color bgColor;
    Color textColor;
    String statusLabel;
    if (oldestDay.isBefore(cutoff14)) {
      bgColor = c.overdueSurface;
      textColor = c.overdueForeground;
      statusLabel = 'Overdue';
    } else if (oldestDay.isBefore(cutoff7)) {
      bgColor = c.watchSurface;
      textColor = c.watchForeground;
      statusLabel = 'Watch';
    } else {
      bgColor = c.recentSurface;
      textColor = c.recentForeground;
      statusLabel = 'Recent';
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: bgColor,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      g.customerName,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                  ),
                  Text(
                    '${g.transactionCount} receipts',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // DB-15: text status, never color alone.
              Row(
                children: [
                  StatusPill(
                    label: statusLabel,
                    surface: bgColor,
                    foreground: textColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Oldest: ${formatDateShort(g.oldestDate)}',
                      style: TextStyle(fontSize: 13, color: textColor),
                    ),
                  ),
                ],
              ),
              const Divider(height: 8),
              Row(
                children: [
                  Text(
                    'Paid: ${formatCurrency(g.paidAmount)} of ${formatCurrency(g.totalAmount)}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    formatCurrency(g.remaining),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, color: textColor),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
