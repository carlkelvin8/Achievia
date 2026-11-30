import 'package:achievia/data/data_source/affiliate/affiliate_remote_datasource.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final affiliateRepositoryProvider = Provider<AffiliateRepository>(
  (ref) => SupabaseAffiliateRepository(Supabase.instance.client),
);

/// Referral code captured from an incoming deep link (e.g. `achievia://referral?code=XYZ`)
/// before or during signup.
class PendingReferralCodeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setCode(String? code) {
    final trimmed = code?.trim().toUpperCase();
    state = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  void clear() => state = null;
}

final pendingReferralCodeProvider =
    NotifierProvider<PendingReferralCodeNotifier, String?>(
      PendingReferralCodeNotifier.new,
    );

final programSettingsProvider = FutureProvider.autoDispose<ProgramSettings>(
  (ref) => ref.watch(affiliateRepositoryProvider).getProgramSettings(),
);

final myWalletSummaryProvider = FutureProvider.autoDispose<WalletSummary>((
  ref,
) async {
  final accountId = await ref.watch(activeAccountIdProvider.future);
  if (accountId == null) return WalletSummary.empty;
  return ref.watch(affiliateRepositoryProvider).getMyWalletSummary();
}, retry: (_, _) => null);

final myAffiliateProfileProvider =
    FutureProvider.autoDispose<AffiliateProfile?>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return null;
      return ref.watch(affiliateRepositoryProvider).getMyAffiliateProfile();
    });

final myReferralsProvider =
    FutureProvider.autoDispose<List<ReferralAttribution>>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return const [];
      return ref.watch(affiliateRepositoryProvider).getMyReferrals();
    });

final myCommissionsProvider =
    FutureProvider.autoDispose<List<AffiliateCommission>>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return const [];
      return ref.watch(affiliateRepositoryProvider).getMyCommissions();
    });

final activeCashbackCampaignsProvider =
    FutureProvider.autoDispose<List<CashbackCampaign>>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return const [];
      return ref
          .watch(affiliateRepositoryProvider)
          .getActiveCashbackCampaigns();
    });

final myCashbackTransactionsProvider =
    FutureProvider.autoDispose<List<CashbackTransaction>>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return const [];
      return ref.watch(affiliateRepositoryProvider).getMyCashbackTransactions();
    });

final myLedgerEntriesProvider =
    FutureProvider.autoDispose<List<WalletLedgerEntry>>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return const [];
      return ref.watch(affiliateRepositoryProvider).getMyLedgerEntries();
    });

final myWithdrawalsProvider =
    FutureProvider.autoDispose<List<WithdrawalRequest>>((ref) async {
      final accountId = await ref.watch(activeAccountIdProvider.future);
      if (accountId == null) return const [];
      return ref.watch(affiliateRepositoryProvider).getMyWithdrawals();
    });

// Admin providers
final adminReconciliationProvider =
    FutureProvider.autoDispose<AdminReconciliationSummary>(
      (ref) =>
          ref.watch(affiliateRepositoryProvider).adminReconciliationSummary(),
    );

final adminAffiliatesProvider =
    FutureProvider.autoDispose<List<AffiliateProfile>>(
      (ref) => ref.watch(affiliateRepositoryProvider).adminListAffiliates(),
    );

final adminReferralsProvider =
    FutureProvider.autoDispose<List<ReferralAttribution>>(
      (ref) => ref.watch(affiliateRepositoryProvider).adminListReferrals(),
    );

final adminCommissionsProvider =
    FutureProvider.autoDispose<List<AffiliateCommission>>(
      (ref) => ref.watch(affiliateRepositoryProvider).adminListCommissions(),
    );

final adminCashbackCampaignsProvider =
    FutureProvider.autoDispose<List<CashbackCampaign>>(
      (ref) =>
          ref.watch(affiliateRepositoryProvider).adminListCashbackCampaigns(),
    );

final adminWithdrawalsProvider =
    FutureProvider.autoDispose<List<WithdrawalRequest>>(
      (ref) => ref.watch(affiliateRepositoryProvider).adminListWithdrawals(),
    );

final adminFraudFlagsProvider =
    FutureProvider.autoDispose<List<AffiliateFraudFlag>>(
      (ref) => ref.watch(affiliateRepositoryProvider).adminListFraudFlags(),
    );

final adminAuditLogsProvider =
    FutureProvider.autoDispose<List<FinancialAuditLog>>(
      (ref) => ref.watch(affiliateRepositoryProvider).adminListAuditLogs(),
    );
