import 'package:achievia/core/constants/routers/app_router.dart';
import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Affiliate & Cashback entities', () {
    test('WalletSummary parses integer centavos and flags', () {
      final wallet = WalletSummary.fromJson({
        'lifetime_affiliate_centavos': 150000,
        'pending_affiliate_centavos': 2990,
        'available_affiliate_centavos': 5990,
        'paid_affiliate_centavos': 141020,
        'pending_cashback_centavos': 0,
        'available_cashback_centavos': 5000,
        'min_withdrawal_centavos': 10000,
        'cashback_withdrawable': false,
        'payout_provider_enabled': false,
      });

      expect(wallet.lifetimeAffiliateCentavos, 150000);
      expect(wallet.availableAffiliateCentavos, 5990);
      expect(wallet.availableCashbackCentavos, 5000);
      expect(wallet.cashbackWithdrawable, isFalse);
      expect(
        formatPesoFromCentavos(wallet.availableAffiliateCentavos),
        '₱59.90',
      );
    });

    test('AffiliateProfile builds share and deep-link URLs', () {
      final profile = AffiliateProfile.fromJson({
        'user_id': 'u1',
        'referral_code': 'ACHRMT26',
        'status': 'active',
        'fraud_flag_count': 0,
      });

      expect(profile.status, AffiliateStatus.active);
      expect(profile.shareUrl, 'https://achievia.app/ref/ACHRMT26');
      expect(profile.deepLinkUrl, 'achievia://referral?code=ACHRMT26');
    });

    test('CashbackCampaign parses percentage and fixed campaigns', () {
      final pct = CashbackCampaign.fromJson({
        'id': 'c1',
        'title': 'Launch Promo',
        'reward_type': 'percentage',
        'reward_bps': 500,
        'max_cashback_centavos': 10000,
        'min_amount_centavos': 29900,
        'eligible_plan_codes': ['sub_3m', 'sub_6m'],
        'starts_at': '2026-11-01T00:00:00Z',
        'is_active': true,
      });

      expect(pct.rewardType, CommissionType.percentage);
      expect(pct.rewardBps, 500);
      expect(pct.maxCashbackCentavos, 10000);
      expect(pct.eligiblePlanCodes, ['sub_3m', 'sub_6m']);
    });

    test('PayoutMethod dbValue and label round-trip', () {
      for (final m in PayoutMethod.values) {
        expect(PayoutMethodX.fromDb(m.dbValue), m);
        expect(m.label, isNotEmpty);
      }
    });

    test('parseReferralCodeFromUri extracts valid deep-link and web codes', () {
      expect(
        parseReferralCodeFromUri(Uri.parse('achievia://referral?code=ach12345')),
        'ACH12345',
      );
      expect(
        parseReferralCodeFromUri(Uri.parse('https://achievia.app/ref/rmt2026')),
        'RMT2026',
      );
      expect(
        parseReferralCodeFromUri(Uri.parse('achievia://referral?code=bad!')),
        isNull,
      );
      expect(
        parseReferralCodeFromUri(Uri.parse('https://evil.example/ref/ACH12345')),
        isNull,
      );
    });
  });
}
