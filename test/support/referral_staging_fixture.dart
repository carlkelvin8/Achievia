// Generated from docs/release-evidence/referral-staging.json. Synthetic data only.
const referralStagingSnapshotJson = r'''{
  "environment": "disposable PostgreSQL 16; Docker network none; synthetic accounts",
  "program_settings": {
    "id": 1,
    "affiliate_enabled": true,
    "cashback_enabled": true,
    "allow_cashback_with_affiliate": true,
    "cashback_withdrawable": false,
    "default_commission_type": "percentage",
    "default_commission_bps": 500,
    "default_commission_centavos": 0,
    "commission_applies_to_renewals": false,
    "commission_holding_days": 0,
    "cashback_holding_days": 0,
    "min_withdrawal_centavos": 10000,
    "payout_provider_enabled": false,
    "auto_approve_affiliates": true,
    "updated_by": null,
    "updated_at": "2026-11-30T15:06:20.531638+00:00"
  },
  "migration_sha256": "6b4aa714fcc49dfb83a32dbb3b6121b3a280fda727e29b5985c2979da6a61842",
  "computations": [
    {
      "user_id": "00000000-0000-0000-0000-000000000201",
      "plan": "sub_1m",
      "order_id": "0ee3ceab-e7d3-4bc9-9bfd-bb2f8d7fb9a5",
      "amount_centavos": 29900,
      "affiliate": 1495,
      "cashback": 1495,
      "campaign": null,
      "retained_centavos": 26910
    },
    {
      "user_id": "00000000-0000-0000-0000-000000000202",
      "plan": "sub_3m",
      "order_id": "9bca1c44-cb86-4171-8ee0-2098495d8798",
      "amount_centavos": 59900,
      "affiliate": 2995,
      "cashback": 2995,
      "campaign": null,
      "retained_centavos": 53910
    },
    {
      "user_id": "00000000-0000-0000-0000-000000000203",
      "plan": "sub_6m",
      "order_id": "81f10326-75a6-40f5-b58d-40766dde53e8",
      "amount_centavos": 99900,
      "affiliate": 4995,
      "cashback": 4995,
      "campaign": null,
      "retained_centavos": 89910
    },
    {
      "user_id": "00000000-0000-0000-0000-000000000204",
      "plan": "sub_12m",
      "order_id": "f020923a-54c7-45a4-ae71-c81cad1cb6bb",
      "amount_centavos": 169900,
      "affiliate": 8495,
      "cashback": 8495,
      "campaign": null,
      "retained_centavos": 152910
    }
  ],
  "affiliate_wallet": {
    "cashback_withdrawable": false,
    "min_withdrawal_centavos": 10000,
    "paid_affiliate_centavos": 0,
    "payout_provider_enabled": false,
    "pending_cashback_centavos": 0,
    "pending_affiliate_centavos": 0,
    "available_cashback_centavos": 0,
    "lifetime_affiliate_centavos": 23970,
    "available_affiliate_centavos": 23970,
    "outstanding_liability_centavos": 0
  },
  "buyer_wallet": {
    "cashback_withdrawable": false,
    "min_withdrawal_centavos": 10000,
    "paid_affiliate_centavos": 0,
    "payout_provider_enabled": false,
    "pending_cashback_centavos": 0,
    "pending_affiliate_centavos": 0,
    "available_cashback_centavos": 1495,
    "lifetime_affiliate_centavos": 0,
    "available_affiliate_centavos": 0,
    "outstanding_liability_centavos": 0
  },
  "affiliate_profile": {
    "user_id": "00000000-0000-0000-0000-000000000002",
    "referral_code": "ACHUSERA",
    "status": "active",
    "custom_commission_type": null,
    "custom_commission_bps": null,
    "custom_commission_centavos": null,
    "fraud_flag_count": 0,
    "notes": null,
    "approved_by": null,
    "approved_at": "2026-11-30T15:06:21.083222+00:00",
    "created_at": "2026-11-30T15:06:21.083222+00:00",
    "updated_at": "2026-11-30T15:06:21.083222+00:00"
  },
  "commissions": [
    {
      "id": "dbe0238a-2b55-4409-b76c-80882a705f44",
      "order_id": "f0fca654-c207-42e8-9d0d-cb88cb854f29",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referred_user_id": "00000000-0000-0000-0000-000000000200",
      "plan_code": "sub_3m",
      "order_amount_centavos": 59900,
      "commission_type": "percentage",
      "commission_bps": 1000,
      "commission_centavos": 5990,
      "status": "available",
      "is_renewal": false,
      "fraud_flagged": false,
      "fraud_reason": null,
      "available_at": "2026-11-30T15:06:21.462502+00:00",
      "approved_by": null,
      "reversed_at": null,
      "created_at": "2026-11-30T15:06:21.462502+00:00",
      "updated_at": "2026-11-30T15:06:21.462502+00:00"
    },
    {
      "id": "64ceaf60-69c4-4571-a69b-94ca9370f3d0",
      "order_id": "0ee3ceab-e7d3-4bc9-9bfd-bb2f8d7fb9a5",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referred_user_id": "00000000-0000-0000-0000-000000000201",
      "plan_code": "sub_1m",
      "order_amount_centavos": 29900,
      "commission_type": "percentage",
      "commission_bps": 500,
      "commission_centavos": 1495,
      "status": "available",
      "is_renewal": false,
      "fraud_flagged": false,
      "fraud_reason": null,
      "available_at": "2026-11-30T15:06:25.623211+00:00",
      "approved_by": null,
      "reversed_at": null,
      "created_at": "2026-11-30T15:06:25.623211+00:00",
      "updated_at": "2026-11-30T15:06:25.623211+00:00"
    },
    {
      "id": "0c5635a9-6029-4f41-8cde-71e0594de67a",
      "order_id": "9bca1c44-cb86-4171-8ee0-2098495d8798",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referred_user_id": "00000000-0000-0000-0000-000000000202",
      "plan_code": "sub_3m",
      "order_amount_centavos": 59900,
      "commission_type": "percentage",
      "commission_bps": 500,
      "commission_centavos": 2995,
      "status": "available",
      "is_renewal": false,
      "fraud_flagged": false,
      "fraud_reason": null,
      "available_at": "2026-11-30T15:06:25.763145+00:00",
      "approved_by": null,
      "reversed_at": null,
      "created_at": "2026-11-30T15:06:25.763145+00:00",
      "updated_at": "2026-11-30T15:06:25.763145+00:00"
    },
    {
      "id": "0ddb44cf-cb9b-4964-93f0-77e978a0a03e",
      "order_id": "81f10326-75a6-40f5-b58d-40766dde53e8",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referred_user_id": "00000000-0000-0000-0000-000000000203",
      "plan_code": "sub_6m",
      "order_amount_centavos": 99900,
      "commission_type": "percentage",
      "commission_bps": 500,
      "commission_centavos": 4995,
      "status": "available",
      "is_renewal": false,
      "fraud_flagged": false,
      "fraud_reason": null,
      "available_at": "2026-11-30T15:06:25.911451+00:00",
      "approved_by": null,
      "reversed_at": null,
      "created_at": "2026-11-30T15:06:25.911451+00:00",
      "updated_at": "2026-11-30T15:06:25.911451+00:00"
    },
    {
      "id": "6be69c92-97d0-4c0c-95b9-826679e5f33c",
      "order_id": "f020923a-54c7-45a4-ae71-c81cad1cb6bb",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referred_user_id": "00000000-0000-0000-0000-000000000204",
      "plan_code": "sub_12m",
      "order_amount_centavos": 169900,
      "commission_type": "percentage",
      "commission_bps": 500,
      "commission_centavos": 8495,
      "status": "available",
      "is_renewal": false,
      "fraud_flagged": false,
      "fraud_reason": null,
      "available_at": "2026-11-30T15:06:26.059496+00:00",
      "approved_by": null,
      "reversed_at": null,
      "created_at": "2026-11-30T15:06:26.059496+00:00",
      "updated_at": "2026-11-30T15:06:26.059496+00:00"
    }
  ],
  "referrals": [
    {
      "referred_user_id": "00000000-0000-0000-0000-000000000200",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referral_code": "ACHUSERA",
      "source": "signup",
      "status": "converted",
      "fraud_reason": null,
      "created_at": "2026-11-30T15:06:21.202881+00:00"
    },
    {
      "referred_user_id": "00000000-0000-0000-0000-000000000201",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referral_code": "ACHUSERA",
      "source": "link",
      "status": "converted",
      "fraud_reason": null,
      "created_at": "2026-11-30T15:06:23.111212+00:00"
    },
    {
      "referred_user_id": "00000000-0000-0000-0000-000000000202",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referral_code": "ACHUSERA",
      "source": "link",
      "status": "converted",
      "fraud_reason": null,
      "created_at": "2026-11-30T15:06:23.755279+00:00"
    },
    {
      "referred_user_id": "00000000-0000-0000-0000-000000000203",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referral_code": "ACHUSERA",
      "source": "link",
      "status": "converted",
      "fraud_reason": null,
      "created_at": "2026-11-30T15:06:24.399536+00:00"
    },
    {
      "referred_user_id": "00000000-0000-0000-0000-000000000204",
      "affiliate_user_id": "00000000-0000-0000-0000-000000000002",
      "referral_code": "ACHUSERA",
      "source": "link",
      "status": "converted",
      "fraud_reason": null,
      "created_at": "2026-11-30T15:06:25.018822+00:00"
    }
  ],
  "affiliate_ledger": [
    {
      "id": "73707c65-5259-49e2-8fed-338e5698c238",
      "user_id": "00000000-0000-0000-0000-000000000002",
      "bucket": "affiliate_available",
      "entry_type": "commission_credit",
      "amount_centavos": 5990,
      "balance_after_centavos": 5990,
      "reference_type": "affiliate_commission",
      "reference_id": "dbe0238a-2b55-4409-b76c-80882a705f44",
      "idempotency_key": "comm_credit:f0fca654-c207-42e8-9d0d-cb88cb854f29",
      "description": "Affiliate commission for order sub_3m",
      "created_by": null,
      "created_at": "2026-11-30T15:06:21.462502+00:00"
    },
    {
      "id": "2afa2882-19bc-452e-8511-4470f7c321f7",
      "user_id": "00000000-0000-0000-0000-000000000002",
      "bucket": "affiliate_available",
      "entry_type": "commission_credit",
      "amount_centavos": 1495,
      "balance_after_centavos": 7485,
      "reference_type": "affiliate_commission",
      "reference_id": "64ceaf60-69c4-4571-a69b-94ca9370f3d0",
      "idempotency_key": "comm_credit:0ee3ceab-e7d3-4bc9-9bfd-bb2f8d7fb9a5",
      "description": "Affiliate commission for order sub_1m",
      "created_by": null,
      "created_at": "2026-11-30T15:06:25.623211+00:00"
    },
    {
      "id": "f0fb3243-e281-4109-97e7-a72783dd2d22",
      "user_id": "00000000-0000-0000-0000-000000000002",
      "bucket": "affiliate_available",
      "entry_type": "commission_credit",
      "amount_centavos": 2995,
      "balance_after_centavos": 10480,
      "reference_type": "affiliate_commission",
      "reference_id": "0c5635a9-6029-4f41-8cde-71e0594de67a",
      "idempotency_key": "comm_credit:9bca1c44-cb86-4171-8ee0-2098495d8798",
      "description": "Affiliate commission for order sub_3m",
      "created_by": null,
      "created_at": "2026-11-30T15:06:25.763145+00:00"
    },
    {
      "id": "240a5745-67ca-484d-bf42-a1d407629fce",
      "user_id": "00000000-0000-0000-0000-000000000002",
      "bucket": "affiliate_available",
      "entry_type": "commission_credit",
      "amount_centavos": 4995,
      "balance_after_centavos": 15475,
      "reference_type": "affiliate_commission",
      "reference_id": "0ddb44cf-cb9b-4964-93f0-77e978a0a03e",
      "idempotency_key": "comm_credit:81f10326-75a6-40f5-b58d-40766dde53e8",
      "description": "Affiliate commission for order sub_6m",
      "created_by": null,
      "created_at": "2026-11-30T15:06:25.911451+00:00"
    },
    {
      "id": "8029de02-3fd3-45dc-9f04-c39094a2f3bc",
      "user_id": "00000000-0000-0000-0000-000000000002",
      "bucket": "affiliate_available",
      "entry_type": "commission_credit",
      "amount_centavos": 8495,
      "balance_after_centavos": 23970,
      "reference_type": "affiliate_commission",
      "reference_id": "6be69c92-97d0-4c0c-95b9-826679e5f33c",
      "idempotency_key": "comm_credit:f020923a-54c7-45a4-ae71-c81cad1cb6bb",
      "description": "Affiliate commission for order sub_12m",
      "created_by": null,
      "created_at": "2026-11-30T15:06:26.059496+00:00"
    }
  ],
  "buyer_cashback": [
    {
      "id": "e40346ee-d5cd-4730-9ef2-b7e1a7ad0386",
      "order_id": "0ee3ceab-e7d3-4bc9-9bfd-bb2f8d7fb9a5",
      "user_id": "00000000-0000-0000-0000-000000000201",
      "campaign_id": null,
      "plan_code": "sub_1m",
      "order_amount_centavos": 29900,
      "cashback_centavos": 1495,
      "status": "available",
      "fraud_flagged": false,
      "fraud_reason": null,
      "available_at": "2026-11-30T15:06:25.623211+00:00",
      "reversed_at": null,
      "created_at": "2026-11-30T15:06:25.623211+00:00",
      "updated_at": "2026-11-30T15:06:25.623211+00:00"
    }
  ],
  "buyer_ledger": [
    {
      "id": "7841d419-a26d-4840-a872-2f7c82869b98",
      "user_id": "00000000-0000-0000-0000-000000000201",
      "bucket": "cashback_available",
      "entry_type": "cashback_credit",
      "amount_centavos": 1495,
      "balance_after_centavos": 1495,
      "reference_type": "cashback_transaction",
      "reference_id": "e40346ee-d5cd-4730-9ef2-b7e1a7ad0386",
      "idempotency_key": "cb_credit:0ee3ceab-e7d3-4bc9-9bfd-bb2f8d7fb9a5",
      "description": "Referral subscription cashback (5%)",
      "created_by": null,
      "created_at": "2026-11-30T15:06:25.623211+00:00"
    }
  ],
  "admin_reconciliation": {
    "open_fraud_flags_count": 0,
    "total_cashback_centavos": 20975,
    "total_commissions_centavos": 23970,
    "total_paid_orders_centavos": 419500,
    "total_paid_withdrawals_centavos": 0,
    "wallet_pending_affiliate_centavos": 0,
    "total_pending_withdrawals_centavos": 0,
    "wallet_available_cashback_centavos": 20975,
    "wallet_available_affiliate_centavos": 23970,
    "wallet_outstanding_liability_centavos": 0
  },
  "signed_results": [
    {
      "eventId": "evt_stage_201",
      "status": 200,
      "outcome": "granted"
    },
    {
      "eventId": "evt_stage_202",
      "status": 200,
      "outcome": "granted"
    },
    {
      "eventId": "evt_stage_203",
      "status": 200,
      "outcome": "granted"
    },
    {
      "eventId": "evt_stage_204",
      "status": 200,
      "outcome": "granted"
    }
  ],
  "negative_results": [
    {
      "eventId": "evt_forged",
      "status": 401,
      "error": "invalid_signature"
    },
    {
      "eventId": "evt_unsigned",
      "status": 401,
      "error": "invalid_signature"
    },
    {
      "eventId": "evt_stale",
      "status": 401,
      "error": "invalid_signature"
    },
    {
      "eventId": "evt_live",
      "status": 200,
      "outcome": "ignored_mode_mismatch"
    }
  ],
  "duplicate_results": [
    {
      "eventId": "evt_stage_201",
      "status": 200,
      "outcome": "duplicate_event"
    },
    {
      "eventId": "evt_new_delivery",
      "status": 200,
      "outcome": "already_paid"
    }
  ],
  "merchant_integration": "BLOCKED: PayMongo test credentials and hosted staging endpoint unavailable",
  "rollback_rehearsal": "PASS: prior function definitions restored inside rolled-back transaction; data unchanged",
  "refund_result": [
    {
      "eventId": "evt_stage_refund",
      "status": 200,
      "outcome": "revoked"
    }
  ],
  "post_refund_affiliate_wallet": {
    "cashback_withdrawable": false,
    "min_withdrawal_centavos": 10000,
    "paid_affiliate_centavos": 0,
    "payout_provider_enabled": false,
    "pending_cashback_centavos": 0,
    "pending_affiliate_centavos": 0,
    "available_cashback_centavos": 0,
    "lifetime_affiliate_centavos": 22475,
    "available_affiliate_centavos": 22475,
    "outstanding_liability_centavos": 0
  },
  "rollback_after_rewards": "PASS: restored prior definitions and reapplied migration; financial records unchanged; no payment processed under old rules"
}
''';
