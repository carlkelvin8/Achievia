import 'package:achievia/data/data_source/affiliate/affiliate_remote_datasource.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/home/daily_motivation_provider.dart';
import 'package:achievia/presentation/screens/admin/affiliate_admin_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_terms_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_wallet_hub_screen.dart';
import 'package:achievia/presentation/screens/affiliate/cashback_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/wallet_ledger_screen.dart';
import 'package:achievia/presentation/screens/affiliate/withdrawal_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _SmokeAffiliateRepo implements AffiliateRepository {
  AffiliateProfile? _profile = AffiliateProfile(
    userId: 'u_qa_1',
    referralCode: 'ACHQA2026',
    status: AffiliateStatus.active,
    createdAt: DateTime(2026, 11, 1),
  );

  @override
  Future<ReferralValidationResult> validateReferralCode(String code) async =>
      ReferralValidationResult(valid: true, code: code.toUpperCase());

  @override
  Future<bool> applyReferralCode(String code, {String source = 'link'}) async =>
      true;

  @override
  Future<ProgramSettings> getProgramSettings() async => const ProgramSettings(
    affiliateEnabled: true,
    cashbackEnabled: true,
    allowCashbackWithAffiliate: true,
    cashbackWithdrawable: false,
    defaultCommissionType: CommissionType.percentage,
    defaultCommissionBps: 1000,
    defaultCommissionCentavos: 0,
    commissionAppliesToRenewals: true,
    commissionHoldingDays: 7,
    minWithdrawalCentavos: 10000,
    payoutProviderEnabled: false,
    autoApproveAffiliates: true,
  );

  @override
  Future<AffiliateProfile?> getMyAffiliateProfile() async => _profile;

  @override
  Future<AffiliateProfile> enrollAffiliate({String? preferredCode}) async =>
      _profile!;

  @override
  Future<WalletSummary> getMyWalletSummary() async => const WalletSummary(
    lifetimeAffiliateCentavos: 119800,
    pendingAffiliateCentavos: 5990,
    availableAffiliateCentavos: 59900,
    paidAffiliateCentavos: 53910,
    pendingCashbackCentavos: 2995,
    availableCashbackCentavos: 8985,
    outstandingLiabilityCentavos: 0,
    minWithdrawalCentavos: 10000,
    cashbackWithdrawable: false,
    payoutProviderEnabled: false,
  );

  @override
  Future<List<ReferralAttribution>> getMyReferrals({
    int limit = 50,
    int offset = 0,
  }) async => [
    ReferralAttribution(
      referredUserId: 'u_ref_1',
      affiliateUserId: 'u_qa_1',
      referralCode: 'ACHQA2026',
      source: 'signup',
      status: 'converted',
      createdAt: DateTime(2026, 11, 15),
    ),
  ];

  @override
  Future<List<AffiliateCommission>> getMyCommissions({
    int limit = 50,
    int offset = 0,
  }) async => [
    AffiliateCommission(
      id: 'c_1',
      orderId: 'o_1',
      affiliateUserId: 'u_qa_1',
      referredUserId: 'u_ref_1',
      planCode: 'sub_3m',
      orderAmountCentavos: 59900,
      commissionType: CommissionType.percentage,
      commissionBps: 1000,
      commissionCentavos: 5990,
      status: CommissionStatus.available,
      createdAt: DateTime(2026, 11, 15),
    ),
  ];

  @override
  Future<List<CashbackCampaign>> getActiveCashbackCampaigns() async => [
    CashbackCampaign(
      id: 'cb_1',
      title: 'MTLE 5% Launch Cashback',
      rewardType: CommissionType.percentage,
      rewardBps: 500,
      rewardCentavos: 0,
      maxCashbackCentavos: 10000,
      minAmountCentavos: 29900,
      startsAt: DateTime(2026, 11, 1),
    ),
  ];

  @override
  Future<List<CashbackTransaction>> getMyCashbackTransactions({
    int limit = 50,
    int offset = 0,
  }) async => [
    CashbackTransaction(
      id: 'cbt_1',
      orderId: 'o_1',
      userId: 'u_qa_1',
      planCode: 'sub_3m',
      orderAmountCentavos: 59900,
      cashbackCentavos: 2995,
      status: CashbackStatus.available,
      createdAt: DateTime(2026, 11, 15),
    ),
  ];

  @override
  Future<List<WalletLedgerEntry>> getMyLedgerEntries({
    int limit = 50,
    int offset = 0,
  }) async => [
    WalletLedgerEntry(
      id: 'l_1',
      userId: 'u_qa_1',
      bucket: 'affiliate_available',
      entryType: 'commission_credit',
      amountCentavos: 5990,
      balanceAfterCentavos: 59900,
      referenceType: 'affiliate_commission',
      description: 'Commission for sub_3m',
      createdAt: DateTime(2026, 11, 15),
    ),
  ];

  @override
  Future<List<WithdrawalRequest>> getMyWithdrawals({
    int limit = 50,
    int offset = 0,
  }) async => [
    WithdrawalRequest(
      id: 'w_1',
      userId: 'u_qa_1',
      amountCentavos: 20000,
      sourceBucket: 'affiliate_available',
      payoutMethod: PayoutMethod.gcash,
      payoutAccountName: 'QA Affiliate',
      payoutAccountNumber: '09171234567',
      status: WithdrawalStatus.paid,
      payoutReference: 'GCASH-QA-001',
      createdAt: DateTime(2026, 11, 18),
    ),
  ];

  @override
  Future<WithdrawalRequest> requestWithdrawal({
    required int amountCentavos,
    required PayoutMethod payoutMethod,
    required String accountName,
    required String accountNumber,
    required String idempotencyKey,
    String sourceBucket = 'affiliate_available',
  }) async => WithdrawalRequest(
    id: 'w_new',
    userId: 'u_qa_1',
    amountCentavos: amountCentavos,
    sourceBucket: sourceBucket,
    payoutMethod: payoutMethod,
    payoutAccountName: accountName,
    payoutAccountNumber: accountNumber,
    status: WithdrawalStatus.pending,
    createdAt: DateTime.now(),
  );

  @override
  Future<ProgramSettings> adminUpdateProgramSettings(
    Map<String, dynamic> patch,
  ) => getProgramSettings();

  @override
  Future<List<AffiliateProfile>> adminListAffiliates({
    String? status,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async => [_profile!];

  @override
  Future<AffiliateProfile> adminUpdateAffiliate({
    required String affiliateUserId,
    required AffiliateStatus status,
    CommissionType? customCommissionType,
    int? customCommissionBps,
    int? customCommissionCentavos,
    String? notes,
  }) async => _profile!;

  @override
  Future<List<ReferralAttribution>> adminListReferrals({
    String? search,
    int limit = 50,
    int offset = 0,
  }) => getMyReferrals();

  @override
  Future<List<AffiliateCommission>> adminListCommissions({
    String? status,
    int limit = 50,
    int offset = 0,
  }) => getMyCommissions();

  @override
  Future<List<CashbackCampaign>> adminListCashbackCampaigns({
    int limit = 50,
    int offset = 0,
  }) => getActiveCashbackCampaigns();

  @override
  Future<CashbackCampaign> adminUpsertCashbackCampaign(
    Map<String, dynamic> payload,
  ) async => (await getActiveCashbackCampaigns()).first;

  @override
  Future<List<WithdrawalRequest>> adminListWithdrawals({
    String? status,
    int limit = 50,
    int offset = 0,
  }) => getMyWithdrawals();

  @override
  Future<WithdrawalRequest> adminProcessWithdrawal({
    required String withdrawalId,
    required String action,
    String? payoutReference,
    String? adminNotes,
  }) async => (await getMyWithdrawals()).first;

  @override
  Future<List<AffiliateFraudFlag>> adminListFraudFlags({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<AffiliateFraudFlag> adminResolveFraudFlag({
    required String flagId,
    required FraudFlagStatus status,
  }) async => const AffiliateFraudFlag(
    id: 'f_1',
    flagType: 'test',
    severity: 'low',
    status: FraudFlagStatus.dismissed,
  );

  @override
  Future<List<FinancialAuditLog>> adminListAuditLogs({
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<AdminReconciliationSummary> adminReconciliationSummary() async =>
      const AdminReconciliationSummary(
        totalPaidOrdersCentavos: 599000,
        totalCommissionsCentavos: 59900,
        totalCashbackCentavos: 29950,
        totalPendingWithdrawalsCentavos: 0,
        totalPaidWithdrawalsCentavos: 20000,
        openFraudFlagsCount: 0,
        walletAvailableAffiliateCentavos: 59900,
        walletPendingAffiliateCentavos: 5990,
        walletAvailableCashbackCentavos: 8985,
      );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Widget host(Widget child) {
    final repo = _SmokeAffiliateRepo();
    return ProviderScope(
      overrides: [
        affiliateRepositoryProvider.overrideWithValue(repo),
        activeAccountIdProvider.overrideWith((ref) => Stream.value('u_qa_1')),
        isAdminProvider.overrideWith((ref) async => true),
      ],
      child: MaterialApp(home: child),
    );
  }

  testWidgets('Affiliate, Cashback, Wallet, and Admin UI render cleanly on device', (
    tester,
  ) async {
    await tester.pumpWidget(host(const AffiliateWalletHubScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Rewards & Wallet'), findsOneWidget);
    expect(find.text('₱599'), findsOneWidget);

    await tester.pumpWidget(host(const AffiliateDashboardScreen()));
    await tester.pumpAndSettle();
    expect(find.text('ACHQA2026'), findsOneWidget);

    await tester.pumpWidget(host(const CashbackDashboardScreen()));
    await tester.pumpAndSettle();
    expect(find.text('MTLE 5% Launch Cashback'), findsOneWidget);

    await tester.pumpWidget(host(const WithdrawalScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Request Payout'), findsOneWidget);

    await tester.pumpWidget(host(const WalletLedgerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Commission for sub_3m'), findsOneWidget);

    await tester.pumpWidget(host(const AffiliateTermsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Affiliate & Cashback Terms'), findsOneWidget);

    await tester.pumpWidget(host(const AffiliateAdminScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Financial Reconciliation'), findsOneWidget);
  });
}
