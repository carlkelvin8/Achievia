import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class CashbackDashboardScreen extends ConsumerWidget {
  const CashbackDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final walletAsync = ref.watch(myWalletSummaryProvider);
    final campaignsAsync = ref.watch(activeCashbackCampaignsProvider);
    final txAsync = ref.watch(myCashbackTransactionsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const CustomAppBar(title: 'Cashback & Promos', centerTitle: true),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myWalletSummaryProvider);
          ref.invalidate(activeCashbackCampaignsProvider);
          ref.invalidate(myCashbackTransactionsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Available Cashback', style: theme.textTheme.labelMedium),
                          const SizedBox(height: 4),
                          Text(
                            formatPesoFromCentavos(
                              walletAsync.value?.availableCashbackCentavos ?? 0,
                            ),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Pending Cashback', style: theme.textTheme.labelMedium),
                          const SizedBox(height: 4),
                          Text(
                            formatPesoFromCentavos(
                              walletAsync.value?.pendingCashbackCentavos ?? 0,
                            ),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Active Campaigns', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            campaignsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => const Text('Could not load cashback campaigns.'),
              data: (campaigns) {
                if (campaigns.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No active cashback campaigns right now.'),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final c in campaigns)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(Icons.local_offer_outlined),
                          title: Text(c.title),
                          subtitle: Text(_campaignSubtitle(c)),
                          isThreeLine: true,
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Text('Cashback History', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            txAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => const Text('Could not load cashback history.'),
              data: (txs) {
                if (txs.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No cashback transactions yet. Qualifying paid '
                        'subscriptions automatically credit cashback.',
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final t in txs)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            '${formatPesoFromCentavos(t.cashbackCentavos)} · ${t.planCode}',
                          ),
                          subtitle: Text(
                            'Paid ${formatPesoFromCentavos(t.orderAmountCentavos)}'
                            '${t.createdAt != null ? ' · ${DateFormat('MMM d, yyyy').format(t.createdAt!.toLocal())}' : ''}',
                          ),
                          trailing: Chip(
                            label: Text(t.status.name.toUpperCase()),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  String _campaignSubtitle(CashbackCampaign c) {
    final reward = c.rewardType == CommissionType.percentage
        ? '${(c.rewardBps / 100).toStringAsFixed(1)}% cashback'
        : '${formatPesoFromCentavos(c.rewardCentavos)} fixed cashback';
    final cap = c.maxCashbackCentavos != null
        ? ' (max ${formatPesoFromCentavos(c.maxCashbackCentavos!)})'
        : '';
    final min = c.minAmountCentavos > 0
        ? ' · Min ${formatPesoFromCentavos(c.minAmountCentavos)}'
        : '';
    final ends = c.endsAt != null
        ? ' · Ends ${DateFormat('MMM d, yyyy').format(c.endsAt!.toLocal())}'
        : '';
    return '$reward$cap$min$ends';
  }
}
