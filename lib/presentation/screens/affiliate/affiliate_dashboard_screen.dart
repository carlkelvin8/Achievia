import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class AffiliateDashboardScreen extends ConsumerStatefulWidget {
  const AffiliateDashboardScreen({super.key});

  @override
  ConsumerState<AffiliateDashboardScreen> createState() =>
      _AffiliateDashboardScreenState();
}

class _AffiliateDashboardScreenState
    extends ConsumerState<AffiliateDashboardScreen> {
  final _preferredCodeController = TextEditingController();
  bool _enrolling = false;

  @override
  void dispose() {
    _preferredCodeController.dispose();
    super.dispose();
  }

  Future<void> _enroll() async {
    if (_enrolling) return;
    setState(() => _enrolling = true);
    try {
      final raw = _preferredCodeController.text.trim();
      await ref
          .read(affiliateRepositoryProvider)
          .enrollAffiliate(preferredCode: raw.isEmpty ? null : raw);
      ref.invalidate(myAffiliateProfileProvider);
      ref.invalidate(myWalletSummaryProvider);
      if (mounted) {
        AppToast.showSuccess(context, 'Affiliate profile activated!');
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().contains('referral_code_taken')
            ? 'That referral code is already taken.'
            : e.toString().contains('invalid_referral_code_format')
            ? 'Use 6–16 letters or numbers only.'
            : 'Unable to activate affiliate profile.';
        AppToast.showError(context, msg);
      }
    } finally {
      if (mounted) setState(() => _enrolling = false);
    }
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) AppToast.showSuccess(context, '$label copied to clipboard.');
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(myAffiliateProfileProvider);
    final walletAsync = ref.watch(myWalletSummaryProvider);
    final referralsAsync = ref.watch(myReferralsProvider);
    final commissionsAsync = ref.watch(myCommissionsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const CustomAppBar(
        title: 'Affiliate Dashboard',
        centerTitle: true,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myAffiliateProfileProvider);
          ref.invalidate(myWalletSummaryProvider);
          ref.invalidate(myReferralsProvider);
          ref.invalidate(myCommissionsProvider);
        },
        child: profileAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not load affiliate profile.'),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => ref.invalidate(myAffiliateProfileProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
          data: (profile) {
            if (profile == null) {
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Become an Achievia Affiliate',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Share your unique referral link with fellow MTLE '
                            'reviewees and earn commissions on verified '
                            'subscription purchases.',
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _preferredCodeController,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Preferred Referral Code (Optional)',
                              hintText: '6-16 letters/numbers, e.g. RMT2026',
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _enrolling ? null : _enroll,
                              child: _enrolling
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Join Affiliate Program'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            final referrals = referralsAsync.value ?? const [];
            final commissions = commissionsAsync.value ?? const [];
            final wallet = walletAsync.value ?? WalletSummary.empty;
            final convertedCount =
                referrals.where((r) => r.status == 'converted').length;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Your Referral Code', style: theme.textTheme.labelMedium),
                            Chip(
                              label: Text(profile.status.name.toUpperCase()),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          profile.referralCode,
                          key: const ValueKey('affiliate-referral-code'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          profile.shareUrl,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _copy(profile.referralCode, 'Referral code'),
                              icon: const Icon(Icons.copy, size: 18),
                              label: const Text('Copy Code'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _copy(profile.shareUrl, 'Referral link'),
                              icon: const Icon(Icons.link, size: 18),
                              label: const Text('Copy Link'),
                            ),
                            FilledButton.icon(
                              onPressed: () => _copy(
                                'Join Achievia for MTLE review using my code '
                                '${profile.referralCode}: ${profile.shareUrl}',
                                'Share message',
                              ),
                              icon: const Icon(Icons.share, size: 18),
                              label: const Text('Share'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _StatCard(
                        label: 'Referrals',
                        value: '${referrals.length}',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatCard(
                        label: 'Converted',
                        value: '$convertedCount',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatCard(
                        label: 'Available',
                        value: formatPesoFromCentavos(
                          wallet.availableAffiliateCentavos,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text('Commission History', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                if (commissions.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No commissions yet. Commissions are credited once '
                        'a referred user completes a verified payment.',
                      ),
                    ),
                  )
                else
                  for (final c in commissions)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          '${formatPesoFromCentavos(c.commissionCentavos)} · ${c.planCode}',
                        ),
                        subtitle: Text(
                          'Order ${formatPesoFromCentavos(c.orderAmountCentavos)}'
                          '${c.createdAt != null ? ' · ${DateFormat('MMM d, yyyy').format(c.createdAt!.toLocal())}' : ''}'
                          '${c.fraudFlagged ? ' · Flagged for review' : ''}',
                        ),
                        trailing: Chip(
                          label: Text(c.status.name.toUpperCase()),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                const SizedBox(height: 16),
                Text('Recent Referrals', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                if (referrals.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No referrals attributed yet.'),
                    ),
                  )
                else
                  for (final r in referrals)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: Text('Code ${r.referralCode} (${r.source})'),
                        subtitle: Text(
                          r.createdAt != null
                              ? DateFormat('MMM d, yyyy').format(r.createdAt!.toLocal())
                              : '',
                        ),
                        trailing: Chip(
                          label: Text(r.status.toUpperCase()),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        child: Column(
          children: [
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
