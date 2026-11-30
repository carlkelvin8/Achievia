import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AffiliateTermsScreen extends ConsumerWidget {
  const AffiliateTermsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(programSettingsProvider).value;
    final minWd = formatPesoFromCentavos(
      settings?.minWithdrawalCentavos ?? 10000,
    );
    final holdingDays = settings?.commissionHoldingDays ?? 0;

    return Scaffold(
      appBar: const CustomAppBar(
        title: 'Affiliate & Cashback Terms',
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _TermSection(
            title: '1. Referral Attribution & Eligibility',
            body:
                'Referrals must be attributed at registration or prior to a '
                'user\'s first verified purchase. Self-referrals, duplicate '
                'accounts, and artificial referral manipulation are strictly '
                'prohibited and will result in commission rejection.',
          ),
          const _TermSection(
            title: '2. Verified Payment Requirement',
            body:
                'Commissions and cashback are credited only after a qualifying '
                'subscription or Mother Notes payment is verified by our '
                'payment backend. Free trials, failed payments, and cancelled '
                'checkouts do not generate rewards.',
          ),
          _TermSection(
            title: '3. Holding Period & Withdrawals',
            body:
                '${holdingDays > 0 ? 'Approved commissions undergo a $holdingDays-day holding period before becoming withdrawable. ' : ''}'
                'The current minimum withdrawal amount is $minWd. Payouts are '
                'reviewed and recorded by Achievia administrators.',
          ),
          _TermSection(
            title: '4. Cashback Credits',
            body: settings?.cashbackWithdrawable == true
                ? 'Cashback credits are subject to active campaign limits and '
                    'minimum spend rules.'
                : 'Cashback credits are reward balances and are not '
                    'withdrawable as cash unless explicitly enabled by '
                    'Achievia program policy.',
          ),
          const _TermSection(
            title: '5. Refunds, Disputes & Reversals',
            body:
                'If a qualifying payment is refunded, charged back, or '
                'disputed, the corresponding affiliate commission and cashback '
                'are automatically reversed from the ledger. Repeated refund '
                'patterns are flagged for administrative review.',
          ),
        ],
      ),
    );
  }
}

class _TermSection extends StatelessWidget {
  const _TermSection({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(body, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
