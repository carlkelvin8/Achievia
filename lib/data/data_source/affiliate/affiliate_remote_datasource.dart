import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract class AffiliateRepository {
  // Public / Auth
  Future<ReferralValidationResult> validateReferralCode(String code);
  Future<bool> applyReferralCode(String code, {String source = 'link'});
  Future<ProgramSettings> getProgramSettings();

  // User Affiliate, Cashback, Wallet
  Future<AffiliateProfile?> getMyAffiliateProfile();
  Future<AffiliateProfile> enrollAffiliate({String? preferredCode});
  Future<WalletSummary> getMyWalletSummary();
  Future<List<ReferralAttribution>> getMyReferrals({
    int limit = 50,
    int offset = 0,
  });
  Future<List<AffiliateCommission>> getMyCommissions({
    int limit = 50,
    int offset = 0,
  });
  Future<List<CashbackCampaign>> getActiveCashbackCampaigns();
  Future<List<CashbackTransaction>> getMyCashbackTransactions({
    int limit = 50,
    int offset = 0,
  });
  Future<List<WalletLedgerEntry>> getMyLedgerEntries({
    int limit = 50,
    int offset = 0,
  });
  Future<List<WithdrawalRequest>> getMyWithdrawals({
    int limit = 50,
    int offset = 0,
  });
  Future<WithdrawalRequest> requestWithdrawal({
    required int amountCentavos,
    required PayoutMethod payoutMethod,
    required String accountName,
    required String accountNumber,
    required String idempotencyKey,
    String sourceBucket = 'affiliate_available',
  });

  // Admin
  Future<ProgramSettings> adminUpdateProgramSettings(
    Map<String, dynamic> patch,
  );
  Future<List<AffiliateProfile>> adminListAffiliates({
    String? status,
    String? search,
    int limit = 50,
    int offset = 0,
  });
  Future<AffiliateProfile> adminUpdateAffiliate({
    required String affiliateUserId,
    required AffiliateStatus status,
    CommissionType? customCommissionType,
    int? customCommissionBps,
    int? customCommissionCentavos,
    String? notes,
  });
  Future<List<ReferralAttribution>> adminListReferrals({
    String? search,
    int limit = 50,
    int offset = 0,
  });
  Future<List<AffiliateCommission>> adminListCommissions({
    String? status,
    int limit = 50,
    int offset = 0,
  });
  Future<List<CashbackCampaign>> adminListCashbackCampaigns({
    int limit = 50,
    int offset = 0,
  });
  Future<CashbackCampaign> adminUpsertCashbackCampaign(
    Map<String, dynamic> payload,
  );
  Future<List<WithdrawalRequest>> adminListWithdrawals({
    String? status,
    int limit = 50,
    int offset = 0,
  });
  Future<WithdrawalRequest> adminProcessWithdrawal({
    required String withdrawalId,
    required String action,
    String? payoutReference,
    String? adminNotes,
  });
  Future<List<AffiliateFraudFlag>> adminListFraudFlags({
    String? status,
    int limit = 50,
    int offset = 0,
  });
  Future<AffiliateFraudFlag> adminResolveFraudFlag({
    required String flagId,
    required FraudFlagStatus status,
  });
  Future<List<FinancialAuditLog>> adminListAuditLogs({
    int limit = 50,
    int offset = 0,
  });
  Future<AdminReconciliationSummary> adminReconciliationSummary();
}

class SupabaseAffiliateRepository implements AffiliateRepository {
  static const _timeout = Duration(seconds: 15);
  final SupabaseClient _client;

  SupabaseAffiliateRepository(this._client);

  String? get _uid => _client.auth.currentUser?.id;

  @override
  Future<ReferralValidationResult> validateReferralCode(String code) async {
    final json = await _client
        .rpc('validate_referral_code', params: {'p_code': code})
        .timeout(_timeout);
    if (json is Map) {
      return ReferralValidationResult.fromJson(Map<String, dynamic>.from(json));
    }
    return const ReferralValidationResult(valid: false, reason: 'invalid');
  }

  @override
  Future<bool> applyReferralCode(String code, {String source = 'link'}) async {
    final json = await _client
        .rpc(
          'apply_referral_code',
          params: {'p_code': code, 'p_source': source},
        )
        .timeout(_timeout);
    return json is Map && json['applied'] == true;
  }

  @override
  Future<ProgramSettings> getProgramSettings() async {
    final row = await _client
        .from('program_settings')
        .select()
        .eq('id', 1)
        .single()
        .timeout(_timeout);
    return ProgramSettings.fromJson(Map<String, dynamic>.from(row));
  }

  @override
  Future<AffiliateProfile?> getMyAffiliateProfile() async {
    final uid = _uid;
    if (uid == null) return null;
    final row = await _client
        .from('affiliate_profiles')
        .select()
        .eq('user_id', uid)
        .maybeSingle()
        .timeout(_timeout);
    if (row == null) return null;
    return AffiliateProfile.fromJson(Map<String, dynamic>.from(row));
  }

  @override
  Future<AffiliateProfile> enrollAffiliate({String? preferredCode}) async {
    final row = await _client
        .rpc('enroll_affiliate', params: {'p_preferred_code': preferredCode})
        .timeout(_timeout);
    return AffiliateProfile.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<WalletSummary> getMyWalletSummary() async {
    final json = await _client.rpc('get_my_wallet_summary').timeout(_timeout);
    return WalletSummary.fromJson(Map<String, dynamic>.from(json as Map));
  }

  @override
  Future<List<ReferralAttribution>> getMyReferrals({
    int limit = 50,
    int offset = 0,
  }) async {
    final uid = _uid;
    if (uid == null) return const [];
    final rows = await _client
        .from('referral_attributions')
        .select()
        .eq('affiliate_user_id', uid)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        ReferralAttribution.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<AffiliateCommission>> getMyCommissions({
    int limit = 50,
    int offset = 0,
  }) async {
    final uid = _uid;
    if (uid == null) return const [];
    final rows = await _client
        .from('affiliate_commissions')
        .select()
        .eq('affiliate_user_id', uid)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        AffiliateCommission.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<CashbackCampaign>> getActiveCashbackCampaigns() async {
    final rows = await _client
        .from('cashback_campaigns')
        .select()
        .eq('is_active', true)
        .order('priority', ascending: false)
        .timeout(_timeout);
    return [
      for (final r in rows)
        CashbackCampaign.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<CashbackTransaction>> getMyCashbackTransactions({
    int limit = 50,
    int offset = 0,
  }) async {
    final uid = _uid;
    if (uid == null) return const [];
    final rows = await _client
        .from('cashback_transactions')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        CashbackTransaction.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<WalletLedgerEntry>> getMyLedgerEntries({
    int limit = 50,
    int offset = 0,
  }) async {
    final uid = _uid;
    if (uid == null) return const [];
    final rows = await _client
        .from('wallet_ledger_entries')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        WalletLedgerEntry.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<WithdrawalRequest>> getMyWithdrawals({
    int limit = 50,
    int offset = 0,
  }) async {
    final uid = _uid;
    if (uid == null) return const [];
    final rows = await _client
        .from('withdrawal_requests')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        WithdrawalRequest.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<WithdrawalRequest> requestWithdrawal({
    required int amountCentavos,
    required PayoutMethod payoutMethod,
    required String accountName,
    required String accountNumber,
    required String idempotencyKey,
    String sourceBucket = 'affiliate_available',
  }) async {
    final row = await _client
        .rpc(
          'request_withdrawal',
          params: {
            'p_amount_centavos': amountCentavos,
            'p_payout_method': payoutMethod.dbValue,
            'p_account_name': accountName,
            'p_account_number': accountNumber,
            'p_idempotency_key': idempotencyKey,
            'p_source_bucket': sourceBucket,
          },
        )
        .timeout(_timeout);
    return WithdrawalRequest.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<ProgramSettings> adminUpdateProgramSettings(
    Map<String, dynamic> patch,
  ) async {
    final row = await _client
        .rpc('admin_update_program_settings', params: {'p_patch': patch})
        .timeout(_timeout);
    return ProgramSettings.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<AffiliateProfile>> adminListAffiliates({
    String? status,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('affiliate_profiles').select();
    if (status != null && status.isNotEmpty) {
      query = query.eq('status', status);
    }
    if (search != null && search.trim().isNotEmpty) {
      query = query.ilike('referral_code', '%${search.trim()}%');
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        AffiliateProfile.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<AffiliateProfile> adminUpdateAffiliate({
    required String affiliateUserId,
    required AffiliateStatus status,
    CommissionType? customCommissionType,
    int? customCommissionBps,
    int? customCommissionCentavos,
    String? notes,
  }) async {
    final row = await _client
        .rpc(
          'admin_update_affiliate',
          params: {
            'p_affiliate_user_id': affiliateUserId,
            'p_status': status.name,
            'p_custom_commission_type': customCommissionType?.name,
            'p_custom_commission_bps': customCommissionBps,
            'p_custom_commission_centavos': customCommissionCentavos,
            'p_notes': notes,
          },
        )
        .timeout(_timeout);
    return AffiliateProfile.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<ReferralAttribution>> adminListReferrals({
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('referral_attributions').select();
    if (search != null && search.trim().isNotEmpty) {
      query = query.ilike('referral_code', '%${search.trim()}%');
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        ReferralAttribution.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<AffiliateCommission>> adminListCommissions({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('affiliate_commissions').select();
    if (status != null && status.isNotEmpty) {
      query = query.eq('status', status);
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        AffiliateCommission.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<List<CashbackCampaign>> adminListCashbackCampaigns({
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = await _client
        .from('cashback_campaigns')
        .select()
        .order('priority', ascending: false)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        CashbackCampaign.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<CashbackCampaign> adminUpsertCashbackCampaign(
    Map<String, dynamic> payload,
  ) async {
    final row = await _client
        .rpc('admin_upsert_cashback_campaign', params: {'p_payload': payload})
        .timeout(_timeout);
    return CashbackCampaign.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<WithdrawalRequest>> adminListWithdrawals({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('withdrawal_requests').select();
    if (status != null && status.isNotEmpty) {
      query = query.eq('status', status);
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        WithdrawalRequest.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<WithdrawalRequest> adminProcessWithdrawal({
    required String withdrawalId,
    required String action,
    String? payoutReference,
    String? adminNotes,
  }) async {
    final row = await _client
        .rpc(
          'admin_process_withdrawal',
          params: {
            'p_withdrawal_id': withdrawalId,
            'p_action': action,
            'p_payout_reference': payoutReference,
            'p_admin_notes': adminNotes,
          },
        )
        .timeout(_timeout);
    return WithdrawalRequest.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<AffiliateFraudFlag>> adminListFraudFlags({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('affiliate_fraud_flags').select();
    if (status != null && status.isNotEmpty) {
      query = query.eq('status', status);
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        AffiliateFraudFlag.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<AffiliateFraudFlag> adminResolveFraudFlag({
    required String flagId,
    required FraudFlagStatus status,
  }) async {
    final row = await _client
        .rpc(
          'admin_resolve_fraud_flag',
          params: {'p_flag_id': flagId, 'p_status': status.name},
        )
        .timeout(_timeout);
    return AffiliateFraudFlag.fromJson(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<FinancialAuditLog>> adminListAuditLogs({
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = await _client
        .from('financial_audit_logs')
        .select()
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .timeout(_timeout);
    return [
      for (final r in rows)
        FinancialAuditLog.fromJson(Map<String, dynamic>.from(r)),
    ];
  }

  @override
  Future<AdminReconciliationSummary> adminReconciliationSummary() async {
    final json = await _client
        .rpc('admin_reconciliation_summary')
        .timeout(_timeout);
    return AdminReconciliationSummary.fromJson(
      Map<String, dynamic>.from(json as Map),
    );
  }
}
