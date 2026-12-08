import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import '../presentation/screens/affiliate/affiliate_screens_test.dart'
    show FakeAffiliateRepository;

// Synthetic records exported from the actual isolated staging database by
// scripts/verify_referral_staging.py, before its refund verification.
class StagingReferralRepository extends FakeAffiliateRepository {
  final Map<String, dynamic> data;
  final bool buyer;

  StagingReferralRepository(this.data, {this.buyer = false}) {
    wallet = WalletSummary.fromJson(
      data[buyer ? 'buyer_wallet' : 'affiliate_wallet'],
    );
    profile = AffiliateProfile.fromJson(data['affiliate_profile']);
    settings = ProgramSettings.fromJson(data['program_settings']);
  }

  List<T> rows<T>(String key, T Function(Map<String, dynamic>) decode) =>
      (data[key] as List)
          .map((row) => decode(Map<String, dynamic>.from(row)))
          .toList();

  @override
  Future<List<ReferralAttribution>> getMyReferrals({
    int limit = 50,
    int offset = 0,
  }) async => rows('referrals', ReferralAttribution.fromJson);

  @override
  Future<List<AffiliateCommission>> getMyCommissions({
    int limit = 50,
    int offset = 0,
  }) async => rows('commissions', AffiliateCommission.fromJson);

  @override
  Future<List<CashbackTransaction>> getMyCashbackTransactions({
    int limit = 50,
    int offset = 0,
  }) async => rows('buyer_cashback', CashbackTransaction.fromJson);

  @override
  Future<List<CashbackCampaign>> getActiveCashbackCampaigns() async => const [];

  @override
  Future<List<WalletLedgerEntry>> getMyLedgerEntries({
    int limit = 50,
    int offset = 0,
  }) async => rows(
    buyer ? 'buyer_ledger' : 'affiliate_ledger',
    WalletLedgerEntry.fromJson,
  );

  @override
  Future<AdminReconciliationSummary> adminReconciliationSummary() async =>
      AdminReconciliationSummary.fromJson(data['admin_reconciliation']);
}
