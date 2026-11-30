import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final sql = File(
    'supabase/migrations/20261130000000_affiliate_cashback_system.sql',
  ).readAsStringSync();

  test('migration enables RLS and revokes direct writes on all new tables', () {
    for (final table in const [
      'program_settings',
      'affiliate_profiles',
      'referral_attributions',
      'cashback_campaigns',
      'affiliate_commissions',
      'cashback_transactions',
      'user_wallets',
      'wallet_ledger_entries',
      'withdrawal_requests',
      'affiliate_fraud_flags',
      'financial_audit_logs',
    ]) {
      expect(
        sql.contains('alter table public.$table enable row level security;'),
        isTrue,
        reason: 'RLS must be enabled on $table',
      );
      expect(
        sql.contains('grant select on public.$table to authenticated;'),
        isTrue,
        reason: 'Only SELECT should be granted on $table',
      );
    }
  });

  test('ledger and audit logs have append-only immutability triggers', () {
    expect(sql.contains('immutable_wallet_ledger'), isTrue);
    expect(sql.contains('immutable_financial_audit_logs'), isTrue);
    expect(sql.contains('before update or delete'), isTrue);
  });

  test('self-referral and mock-in-live guards are enforced in SQL', () {
    expect(sql.contains('check (referred_user_id <> affiliate_user_id)'), isTrue);
    expect(sql.contains("v_order.provider = 'mock' and p_livemode"), isTrue);
    expect(sql.contains('private.is_active_admin()'), isTrue);
  });

  test('fulfill_payment and record_payment_revocation integrate rewards', () {
    expect(
      sql.contains('perform private.process_rewards_for_paid_order(v_order.id);'),
      isTrue,
    );
    expect(
      sql.contains('perform private.reverse_rewards_for_order(v_order.id, v_kind, p_event_id);'),
      isTrue,
    );
  });
}
