/// Domain entities for the Affiliate, Cashback, Wallet, and Admin systems.
/// All monetary amounts are stored and transmitted in integer minor units
/// (centavos, PHP) to prevent floating-point calculation errors.
library;

int _asInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? _asNullableInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _asDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  return null;
}

enum CommissionType { percentage, fixed }

enum AffiliateStatus { pending, active, suspended, rejected }

enum CommissionStatus { pending, approved, available, paid, reversed, rejected }

enum CashbackStatus { pending, available, reversed, rejected }

enum WithdrawalStatus { pending, approved, paid, rejected, cancelled }

enum PayoutMethod { gcash, maya, bankTransfer, manual }

enum FraudFlagStatus { open, reviewed, dismissed, confirmed }

extension PayoutMethodX on PayoutMethod {
  String get dbValue => switch (this) {
    PayoutMethod.gcash => 'gcash',
    PayoutMethod.maya => 'maya',
    PayoutMethod.bankTransfer => 'bank_transfer',
    PayoutMethod.manual => 'manual',
  };

  String get label => switch (this) {
    PayoutMethod.gcash => 'GCash',
    PayoutMethod.maya => 'Maya',
    PayoutMethod.bankTransfer => 'Bank Transfer',
    PayoutMethod.manual => 'Manual Payout',
  };

  static PayoutMethod fromDb(String? value) => switch (value) {
    'gcash' => PayoutMethod.gcash,
    'maya' => PayoutMethod.maya,
    'bank_transfer' => PayoutMethod.bankTransfer,
    _ => PayoutMethod.manual,
  };
}

class ProgramSettings {
  final bool affiliateEnabled;
  final bool cashbackEnabled;
  final bool allowCashbackWithAffiliate;
  final bool cashbackWithdrawable;
  final CommissionType defaultCommissionType;
  final int defaultCommissionBps;
  final int defaultCommissionCentavos;
  final bool commissionAppliesToRenewals;
  final int commissionHoldingDays;
  final int minWithdrawalCentavos;
  final bool payoutProviderEnabled;
  final bool autoApproveAffiliates;

  const ProgramSettings({
    required this.affiliateEnabled,
    required this.cashbackEnabled,
    required this.allowCashbackWithAffiliate,
    required this.cashbackWithdrawable,
    required this.defaultCommissionType,
    required this.defaultCommissionBps,
    required this.defaultCommissionCentavos,
    required this.commissionAppliesToRenewals,
    required this.commissionHoldingDays,
    required this.minWithdrawalCentavos,
    required this.payoutProviderEnabled,
    required this.autoApproveAffiliates,
  });

  factory ProgramSettings.fromJson(Map<String, dynamic> json) {
    return ProgramSettings(
      affiliateEnabled: json['affiliate_enabled'] == true,
      cashbackEnabled: json['cashback_enabled'] == true,
      allowCashbackWithAffiliate: json['allow_cashback_with_affiliate'] != false,
      cashbackWithdrawable: json['cashback_withdrawable'] == true,
      defaultCommissionType: json['default_commission_type'] == 'fixed'
          ? CommissionType.fixed
          : CommissionType.percentage,
      defaultCommissionBps: _asInt(json['default_commission_bps'], 1000),
      defaultCommissionCentavos: _asInt(json['default_commission_centavos'], 0),
      commissionAppliesToRenewals:
          json['commission_applies_to_renewals'] != false,
      commissionHoldingDays: _asInt(json['commission_holding_days'], 0),
      minWithdrawalCentavos: _asInt(json['min_withdrawal_centavos'], 10000),
      payoutProviderEnabled: json['payout_provider_enabled'] == true,
      autoApproveAffiliates: json['auto_approve_affiliates'] != false,
    );
  }
}

class AffiliateProfile {
  final String userId;
  final String referralCode;
  final AffiliateStatus status;
  final CommissionType? customCommissionType;
  final int? customCommissionBps;
  final int? customCommissionCentavos;
  final int fraudFlagCount;
  final String? notes;
  final DateTime? createdAt;

  const AffiliateProfile({
    required this.userId,
    required this.referralCode,
    required this.status,
    this.customCommissionType,
    this.customCommissionBps,
    this.customCommissionCentavos,
    this.fraudFlagCount = 0,
    this.notes,
    this.createdAt,
  });

  String get shareUrl => 'https://achievia.app/ref/$referralCode';
  String get deepLinkUrl => 'achievia://referral?code=$referralCode';

  factory AffiliateProfile.fromJson(Map<String, dynamic> json) {
    return AffiliateProfile(
      userId: (json['user_id'] ?? '').toString(),
      referralCode: (json['referral_code'] ?? '').toString(),
      status: switch (json['status']) {
        'pending' => AffiliateStatus.pending,
        'active' => AffiliateStatus.active,
        'suspended' => AffiliateStatus.suspended,
        _ => AffiliateStatus.rejected,
      },
      customCommissionType: switch (json['custom_commission_type']) {
        'percentage' => CommissionType.percentage,
        'fixed' => CommissionType.fixed,
        _ => null,
      },
      customCommissionBps: _asNullableInt(json['custom_commission_bps']),
      customCommissionCentavos: _asNullableInt(
        json['custom_commission_centavos'],
      ),
      fraudFlagCount: _asInt(json['fraud_flag_count']),
      notes: json['notes']?.toString(),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class ReferralAttribution {
  final String referredUserId;
  final String affiliateUserId;
  final String referralCode;
  final String source;
  final String status;
  final String? fraudReason;
  final DateTime? createdAt;

  const ReferralAttribution({
    required this.referredUserId,
    required this.affiliateUserId,
    required this.referralCode,
    required this.source,
    required this.status,
    this.fraudReason,
    this.createdAt,
  });

  factory ReferralAttribution.fromJson(Map<String, dynamic> json) {
    return ReferralAttribution(
      referredUserId: (json['referred_user_id'] ?? '').toString(),
      affiliateUserId: (json['affiliate_user_id'] ?? '').toString(),
      referralCode: (json['referral_code'] ?? '').toString(),
      source: (json['source'] ?? 'signup').toString(),
      status: (json['status'] ?? 'attributed').toString(),
      fraudReason: json['fraud_reason']?.toString(),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class AffiliateCommission {
  final String id;
  final String orderId;
  final String affiliateUserId;
  final String referredUserId;
  final String planCode;
  final int orderAmountCentavos;
  final CommissionType commissionType;
  final int? commissionBps;
  final int commissionCentavos;
  final CommissionStatus status;
  final bool isRenewal;
  final bool fraudFlagged;
  final String? fraudReason;
  final DateTime? availableAt;
  final DateTime? createdAt;

  const AffiliateCommission({
    required this.id,
    required this.orderId,
    required this.affiliateUserId,
    required this.referredUserId,
    required this.planCode,
    required this.orderAmountCentavos,
    required this.commissionType,
    this.commissionBps,
    required this.commissionCentavos,
    required this.status,
    this.isRenewal = false,
    this.fraudFlagged = false,
    this.fraudReason,
    this.availableAt,
    this.createdAt,
  });

  factory AffiliateCommission.fromJson(Map<String, dynamic> json) {
    return AffiliateCommission(
      id: (json['id'] ?? '').toString(),
      orderId: (json['order_id'] ?? '').toString(),
      affiliateUserId: (json['affiliate_user_id'] ?? '').toString(),
      referredUserId: (json['referred_user_id'] ?? '').toString(),
      planCode: (json['plan_code'] ?? '').toString(),
      orderAmountCentavos: _asInt(json['order_amount_centavos']),
      commissionType: json['commission_type'] == 'fixed'
          ? CommissionType.fixed
          : CommissionType.percentage,
      commissionBps: _asNullableInt(json['commission_bps']),
      commissionCentavos: _asInt(json['commission_centavos']),
      status: switch (json['status']) {
        'pending' => CommissionStatus.pending,
        'approved' => CommissionStatus.approved,
        'available' => CommissionStatus.available,
        'paid' => CommissionStatus.paid,
        'reversed' => CommissionStatus.reversed,
        _ => CommissionStatus.rejected,
      },
      isRenewal: json['is_renewal'] == true,
      fraudFlagged: json['fraud_flagged'] == true,
      fraudReason: json['fraud_reason']?.toString(),
      availableAt: _asDateTime(json['available_at']),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class CashbackCampaign {
  final String id;
  final String title;
  final String? description;
  final CommissionType rewardType;
  final int rewardBps;
  final int rewardCentavos;
  final int? maxCashbackCentavos;
  final int minAmountCentavos;
  final List<String> eligiblePlanCodes;
  final DateTime startsAt;
  final DateTime? endsAt;
  final bool isActive;
  final int priority;

  const CashbackCampaign({
    required this.id,
    required this.title,
    this.description,
    required this.rewardType,
    required this.rewardBps,
    required this.rewardCentavos,
    this.maxCashbackCentavos,
    this.minAmountCentavos = 0,
    this.eligiblePlanCodes = const [],
    required this.startsAt,
    this.endsAt,
    this.isActive = true,
    this.priority = 0,
  });

  factory CashbackCampaign.fromJson(Map<String, dynamic> json) {
    final rawPlans = json['eligible_plan_codes'];
    final plans = rawPlans is List
        ? rawPlans.map((e) => e.toString()).toList()
        : const <String>[];
    return CashbackCampaign(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: json['description']?.toString(),
      rewardType: json['reward_type'] == 'fixed'
          ? CommissionType.fixed
          : CommissionType.percentage,
      rewardBps: _asInt(json['reward_bps']),
      rewardCentavos: _asInt(json['reward_centavos']),
      maxCashbackCentavos: _asNullableInt(json['max_cashback_centavos']),
      minAmountCentavos: _asInt(json['min_amount_centavos']),
      eligiblePlanCodes: plans,
      startsAt: _asDateTime(json['starts_at']) ?? DateTime.now(),
      endsAt: _asDateTime(json['ends_at']),
      isActive: json['is_active'] != false,
      priority: _asInt(json['priority']),
    );
  }
}

class CashbackTransaction {
  final String id;
  final String orderId;
  final String userId;
  final String? campaignId;
  final String planCode;
  final int orderAmountCentavos;
  final int cashbackCentavos;
  final CashbackStatus status;
  final bool fraudFlagged;
  final String? fraudReason;
  final DateTime? createdAt;

  const CashbackTransaction({
    required this.id,
    required this.orderId,
    required this.userId,
    this.campaignId,
    required this.planCode,
    required this.orderAmountCentavos,
    required this.cashbackCentavos,
    required this.status,
    this.fraudFlagged = false,
    this.fraudReason,
    this.createdAt,
  });

  factory CashbackTransaction.fromJson(Map<String, dynamic> json) {
    return CashbackTransaction(
      id: (json['id'] ?? '').toString(),
      orderId: (json['order_id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      campaignId: json['campaign_id']?.toString(),
      planCode: (json['plan_code'] ?? '').toString(),
      orderAmountCentavos: _asInt(json['order_amount_centavos']),
      cashbackCentavos: _asInt(json['cashback_centavos']),
      status: switch (json['status']) {
        'pending' => CashbackStatus.pending,
        'available' => CashbackStatus.available,
        'reversed' => CashbackStatus.reversed,
        _ => CashbackStatus.rejected,
      },
      fraudFlagged: json['fraud_flagged'] == true,
      fraudReason: json['fraud_reason']?.toString(),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class WalletSummary {
  final int lifetimeAffiliateCentavos;
  final int pendingAffiliateCentavos;
  final int availableAffiliateCentavos;
  final int paidAffiliateCentavos;
  final int pendingCashbackCentavos;
  final int availableCashbackCentavos;
  final int outstandingLiabilityCentavos;
  final int minWithdrawalCentavos;
  final bool cashbackWithdrawable;
  final bool payoutProviderEnabled;

  const WalletSummary({
    this.lifetimeAffiliateCentavos = 0,
    this.pendingAffiliateCentavos = 0,
    this.availableAffiliateCentavos = 0,
    this.paidAffiliateCentavos = 0,
    this.pendingCashbackCentavos = 0,
    this.availableCashbackCentavos = 0,
    this.outstandingLiabilityCentavos = 0,
    this.minWithdrawalCentavos = 10000,
    this.cashbackWithdrawable = false,
    this.payoutProviderEnabled = false,
  });

  static const empty = WalletSummary();

  factory WalletSummary.fromJson(Map<String, dynamic> json) {
    return WalletSummary(
      lifetimeAffiliateCentavos: _asInt(json['lifetime_affiliate_centavos']),
      pendingAffiliateCentavos: _asInt(json['pending_affiliate_centavos']),
      availableAffiliateCentavos: _asInt(json['available_affiliate_centavos']),
      paidAffiliateCentavos: _asInt(json['paid_affiliate_centavos']),
      pendingCashbackCentavos: _asInt(json['pending_cashback_centavos']),
      availableCashbackCentavos: _asInt(json['available_cashback_centavos']),
      outstandingLiabilityCentavos: _asInt(
        json['outstanding_liability_centavos'],
      ),
      minWithdrawalCentavos: _asInt(json['min_withdrawal_centavos'], 10000),
      cashbackWithdrawable: json['cashback_withdrawable'] == true,
      payoutProviderEnabled: json['payout_provider_enabled'] == true,
    );
  }
}

class WalletLedgerEntry {
  final String id;
  final String userId;
  final String bucket;
  final String entryType;
  final int amountCentavos;
  final int balanceAfterCentavos;
  final String referenceType;
  final String? referenceId;
  final String description;
  final DateTime? createdAt;

  const WalletLedgerEntry({
    required this.id,
    required this.userId,
    required this.bucket,
    required this.entryType,
    required this.amountCentavos,
    required this.balanceAfterCentavos,
    required this.referenceType,
    this.referenceId,
    required this.description,
    this.createdAt,
  });

  factory WalletLedgerEntry.fromJson(Map<String, dynamic> json) {
    return WalletLedgerEntry(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      bucket: (json['bucket'] ?? '').toString(),
      entryType: (json['entry_type'] ?? '').toString(),
      amountCentavos: _asInt(json['amount_centavos']),
      balanceAfterCentavos: _asInt(json['balance_after_centavos']),
      referenceType: (json['reference_type'] ?? '').toString(),
      referenceId: json['reference_id']?.toString(),
      description: (json['description'] ?? '').toString(),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class WithdrawalRequest {
  final String id;
  final String userId;
  final int amountCentavos;
  final String sourceBucket;
  final PayoutMethod payoutMethod;
  final String payoutAccountName;
  final String payoutAccountNumber;
  final WithdrawalStatus status;
  final String? adminNotes;
  final String? payoutReference;
  final DateTime? reviewedAt;
  final DateTime? paidAt;
  final DateTime? createdAt;

  const WithdrawalRequest({
    required this.id,
    required this.userId,
    required this.amountCentavos,
    required this.sourceBucket,
    required this.payoutMethod,
    required this.payoutAccountName,
    required this.payoutAccountNumber,
    required this.status,
    this.adminNotes,
    this.payoutReference,
    this.reviewedAt,
    this.paidAt,
    this.createdAt,
  });

  factory WithdrawalRequest.fromJson(Map<String, dynamic> json) {
    return WithdrawalRequest(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      amountCentavos: _asInt(json['amount_centavos']),
      sourceBucket: (json['source_bucket'] ?? 'affiliate_available').toString(),
      payoutMethod: PayoutMethodX.fromDb(json['payout_method']?.toString()),
      payoutAccountName: (json['payout_account_name'] ?? '').toString(),
      payoutAccountNumber: (json['payout_account_number'] ?? '').toString(),
      status: switch (json['status']) {
        'pending' => WithdrawalStatus.pending,
        'approved' => WithdrawalStatus.approved,
        'paid' => WithdrawalStatus.paid,
        'rejected' => WithdrawalStatus.rejected,
        _ => WithdrawalStatus.cancelled,
      },
      adminNotes: json['admin_notes']?.toString(),
      payoutReference: json['payout_reference']?.toString(),
      reviewedAt: _asDateTime(json['reviewed_at']),
      paidAt: _asDateTime(json['paid_at']),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class AffiliateFraudFlag {
  final String id;
  final String? userId;
  final String? orderId;
  final String flagType;
  final String severity;
  final Map<String, dynamic> details;
  final FraudFlagStatus status;
  final DateTime? createdAt;

  const AffiliateFraudFlag({
    required this.id,
    this.userId,
    this.orderId,
    required this.flagType,
    required this.severity,
    this.details = const {},
    required this.status,
    this.createdAt,
  });

  factory AffiliateFraudFlag.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    return AffiliateFraudFlag(
      id: (json['id'] ?? '').toString(),
      userId: json['user_id']?.toString(),
      orderId: json['order_id']?.toString(),
      flagType: (json['flag_type'] ?? '').toString(),
      severity: (json['severity'] ?? 'medium').toString(),
      details: rawDetails is Map
          ? Map<String, dynamic>.from(rawDetails)
          : const {},
      status: switch (json['status']) {
        'reviewed' => FraudFlagStatus.reviewed,
        'dismissed' => FraudFlagStatus.dismissed,
        'confirmed' => FraudFlagStatus.confirmed,
        _ => FraudFlagStatus.open,
      },
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class FinancialAuditLog {
  final String id;
  final String? actorId;
  final String action;
  final String targetType;
  final String? targetId;
  final Map<String, dynamic> details;
  final DateTime? createdAt;

  const FinancialAuditLog({
    required this.id,
    this.actorId,
    required this.action,
    required this.targetType,
    this.targetId,
    this.details = const {},
    this.createdAt,
  });

  factory FinancialAuditLog.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    return FinancialAuditLog(
      id: (json['id'] ?? '').toString(),
      actorId: json['actor_id']?.toString(),
      action: (json['action'] ?? '').toString(),
      targetType: (json['target_type'] ?? '').toString(),
      targetId: json['target_id']?.toString(),
      details: rawDetails is Map
          ? Map<String, dynamic>.from(rawDetails)
          : const {},
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class AdminReconciliationSummary {
  final int totalPaidOrdersCentavos;
  final int totalCommissionsCentavos;
  final int totalCashbackCentavos;
  final int totalPendingWithdrawalsCentavos;
  final int totalPaidWithdrawalsCentavos;
  final int openFraudFlagsCount;
  final int walletAvailableAffiliateCentavos;
  final int walletPendingAffiliateCentavos;
  final int walletAvailableCashbackCentavos;
  final int walletOutstandingLiabilityCentavos;

  const AdminReconciliationSummary({
    this.totalPaidOrdersCentavos = 0,
    this.totalCommissionsCentavos = 0,
    this.totalCashbackCentavos = 0,
    this.totalPendingWithdrawalsCentavos = 0,
    this.totalPaidWithdrawalsCentavos = 0,
    this.openFraudFlagsCount = 0,
    this.walletAvailableAffiliateCentavos = 0,
    this.walletPendingAffiliateCentavos = 0,
    this.walletAvailableCashbackCentavos = 0,
    this.walletOutstandingLiabilityCentavos = 0,
  });

  factory AdminReconciliationSummary.fromJson(Map<String, dynamic> json) {
    return AdminReconciliationSummary(
      totalPaidOrdersCentavos: _asInt(json['total_paid_orders_centavos']),
      totalCommissionsCentavos: _asInt(json['total_commissions_centavos']),
      totalCashbackCentavos: _asInt(json['total_cashback_centavos']),
      totalPendingWithdrawalsCentavos: _asInt(
        json['total_pending_withdrawals_centavos'],
      ),
      totalPaidWithdrawalsCentavos: _asInt(
        json['total_paid_withdrawals_centavos'],
      ),
      openFraudFlagsCount: _asInt(json['open_fraud_flags_count']),
      walletAvailableAffiliateCentavos: _asInt(
        json['wallet_available_affiliate_centavos'],
      ),
      walletPendingAffiliateCentavos: _asInt(
        json['wallet_pending_affiliate_centavos'],
      ),
      walletAvailableCashbackCentavos: _asInt(
        json['wallet_available_cashback_centavos'],
      ),
      walletOutstandingLiabilityCentavos: _asInt(
        json['wallet_outstanding_liability_centavos'],
      ),
    );
  }
}

class ReferralValidationResult {
  final bool valid;
  final String? code;
  final String? reason;

  const ReferralValidationResult({
    required this.valid,
    this.code,
    this.reason,
  });

  factory ReferralValidationResult.fromJson(Map<String, dynamic> json) {
    return ReferralValidationResult(
      valid: json['valid'] == true,
      code: json['code']?.toString(),
      reason: json['reason']?.toString(),
    );
  }
}
