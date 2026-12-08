import 'package:achievia/core/constants/routers/route_constants.dart';
import 'package:achievia/presentation/provider/home/daily_motivation_provider.dart';
import 'package:achievia/presentation/widgets/settings/settings_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Entry point to Affiliate, Cashback, Wallet, and Admin Affiliate Dashboard.
class AffiliateSettingsSection extends ConsumerWidget {
  const AffiliateSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = ref.watch(isAdminProvider).value == true;
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        SettingsCard(
          onTap: () => context.push(RouteConstants.affiliateHub),
          child: SettingsItem(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Affiliate, Cashback & Wallet',
            trailing: Icon(Icons.arrow_forward_ios, color: primary, size: 16),
          ),
        ),
        if (isAdmin)
          SettingsCard(
            onTap: () => context.push(RouteConstants.adminAffiliate),
            child: SettingsItem(
              icon: Icons.admin_panel_settings_outlined,
              title: 'Admin: Affiliate & Cashback',
              trailing: Icon(Icons.arrow_forward_ios, color: primary, size: 16),
            ),
          ),
      ],
    );
  }
}
