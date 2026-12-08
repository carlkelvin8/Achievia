import 'package:achievia/core/constants/routers/route_constants.dart';
import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class AffiliateWalletHubScreen extends ConsumerWidget {
  const AffiliateWalletHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final walletAsync = ref.watch(myWalletSummaryProvider);
    final settingsAsync = ref.watch(programSettingsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const CustomAppBar(title: 'Rewards & Wallet', centerTitle: true),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myWalletSummaryProvider);
          ref.invalidate(programSettingsProvider);
          await ref
              .read(myWalletSummaryProvider.future)
              .catchError((_) => WalletSummary.empty);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            walletAsync.when(
              loading: () => const Card(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
              error: (_, _) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text('Could not load wallet balances.'),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => ref.invalidate(myWalletSummaryProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (wallet) => _WalletOverviewCard(wallet: wallet),
            ),
            const SizedBox(height: 16),
            if (settingsAsync.value != null &&
                !settingsAsync.value!.affiliateEnabled &&
                !settingsAsync.value!.cashbackEnabled)
              Card(
                color: theme.colorScheme.surfaceContainerHighest,
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Affiliate and Cashback programs are currently paused by '
                    'administration. Existing balances remain safe.',
                  ),
                ),
              ),
            const SizedBox(height: 8),
            _HubTile(
              icon: Icons.group_add_outlined,
              title: 'Affiliate Dashboard',
              subtitle: 'Referral code, shareable link, referrals & commissions',
              onTap: () => context.push(RouteConstants.affiliateDashboard),
            ),
            _HubTile(
              icon: Icons.local_offer_outlined,
              title: 'Cashback & Campaigns',
              subtitle: 'Active promos, cashback balance & history',
              onTap: () => context.push(RouteConstants.cashbackDashboard),
            ),
            _HubTile(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Withdrawals',
              subtitle: 'Request payout & track withdrawal status',
              onTap: () => context.push(RouteConstants.affiliateWithdrawals),
            ),
            _HubTile(
              icon: Icons.receipt_long_outlined,
              title: 'Transaction Ledger',
              subtitle: 'Immutable history of credits, holds & reversals',
              onTap: () => context.push(RouteConstants.walletLedger),
            ),
            _HubTile(
              icon: Icons.description_outlined,
              title: 'Program Terms & Rules',
              subtitle: 'Eligibility, holding periods & reversal policy',
              onTap: () => context.push(RouteConstants.affiliateTerms),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletOverviewCard extends StatelessWidget {
  const _WalletOverviewCard({required this.wallet});

  final WalletSummary wallet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Available Affiliate Balance', style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(
              formatPesoFromCentavos(wallet.availableAffiliateCentavos),
              key: const ValueKey('wallet-available-affiliate'),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: 'Pending Affiliate',
                    value: formatPesoFromCentavos(wallet.pendingAffiliateCentavos),
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: 'Lifetime Affiliate',
                    value: formatPesoFromCentavos(wallet.lifetimeAffiliateCentavos),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: 'Available Cashback',
                    value: formatPesoFromCentavos(wallet.availableCashbackCentavos),
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: 'Pending Cashback',
                    value: formatPesoFromCentavos(wallet.pendingCashbackCentavos),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (wallet.outstandingLiabilityCentavos > 0) ...[
              Text(
                'Outstanding reversal recovery: ${formatPesoFromCentavos(wallet.outstandingLiabilityCentavos)} '
                '(automatically offset from future commissions).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              wallet.cashbackWithdrawable
                  ? 'Cashback withdrawals are enabled.'
                  : 'Cashback credits are non-withdrawable reward credits.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _HubTile extends StatelessWidget {
  const _HubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
