import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class WalletLedgerScreen extends ConsumerStatefulWidget {
  const WalletLedgerScreen({super.key});

  @override
  ConsumerState<WalletLedgerScreen> createState() => _WalletLedgerScreenState();
}

class _WalletLedgerScreenState extends ConsumerState<WalletLedgerScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final ledgerAsync = ref.watch(myLedgerEntriesProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const CustomAppBar(
        title: 'Transaction Ledger',
        centerTitle: true,
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                for (final item in const [
                  ('all', 'All'),
                  ('affiliate', 'Affiliate'),
                  ('cashback', 'Cashback'),
                  ('withdrawal', 'Withdrawals'),
                  ('reversal', 'Reversals'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(item.$2),
                      selected: _filter == item.$1,
                      onSelected: (_) => setState(() => _filter = item.$1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(myLedgerEntriesProvider),
              child: ledgerAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Could not load transaction ledger.'),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => ref.invalidate(myLedgerEntriesProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                data: (entries) {
                  final filtered = entries.where((e) {
                    return switch (_filter) {
                      'affiliate' => e.bucket.startsWith('affiliate_'),
                      'cashback' => e.bucket.startsWith('cashback_'),
                      'withdrawal' => e.entryType.startsWith('withdrawal_'),
                      'reversal' => e.entryType.contains('reversal'),
                      _ => true,
                    };
                  }).toList();

                  if (filtered.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No ledger entries match this filter.'),
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final entry = filtered[i];
                      final positive = entry.amountCentavos > 0;
                      final amountText = positive
                          ? '+${formatPesoFromCentavos(entry.amountCentavos)}'
                          : formatPesoFromCentavos(entry.amountCentavos);
                      return Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(entry.description),
                          subtitle: Text(
                            '${entry.bucket} · Balance: ${formatPesoFromCentavos(entry.balanceAfterCentavos)}'
                            '${entry.createdAt != null ? '\n${DateFormat('MMM d, yyyy HH:mm').format(entry.createdAt!.toLocal())}' : ''}',
                          ),
                          isThreeLine: true,
                          trailing: Text(
                            amountText,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: positive
                                  ? Colors.green.shade700
                                  : theme.colorScheme.error,
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
