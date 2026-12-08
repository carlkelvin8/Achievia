-- Rollback script for 20261130000000_affiliate_cashback_system.sql
-- Restores handle_new_user(), fulfill_payment(), and record_payment_revocation()
-- and removes affiliate/cashback tables and functions.
begin;
set local lock_timeout = '5s';

drop trigger if exists immutable_wallet_ledger on public.wallet_ledger_entries;
drop trigger if exists immutable_financial_audit_logs on public.financial_audit_logs;

drop function if exists public.settle_matured_rewards();
drop function if exists public.admin_reconciliation_summary();
drop function if exists public.admin_resolve_fraud_flag(uuid, text);
drop function if exists public.admin_process_withdrawal(uuid, text, text, text);
drop function if exists public.admin_upsert_cashback_campaign(jsonb);
drop function if exists public.admin_update_affiliate(uuid, text, text, integer, integer, text);
drop function if exists public.admin_update_program_settings(jsonb);
drop function if exists public.request_withdrawal(bigint, text, text, text, text, text);
drop function if exists public.get_my_wallet_summary();
drop function if exists public.enroll_affiliate(text);
drop function if exists public.apply_referral_code(text, text);
drop function if exists public.validate_referral_code(text);

drop table if exists public.financial_audit_logs;
drop table if exists public.affiliate_fraud_flags;
drop table if exists public.withdrawal_requests;
drop table if exists public.wallet_ledger_entries;
drop table if exists public.user_wallets;
drop table if exists public.cashback_transactions;
drop table if exists public.affiliate_commissions;
drop table if exists public.cashback_campaigns;
drop table if exists public.referral_attributions;
drop table if exists public.affiliate_profiles;
drop table if exists public.program_settings;

drop function if exists private.release_matured_rewards_for(uuid);
drop function if exists private.try_attribute_referral(uuid, text, text);
drop function if exists private.reverse_rewards_for_order(uuid, text, text);
drop function if exists private.process_rewards_for_paid_order(uuid);
drop function if exists private.apply_wallet_delta(uuid, text, text, bigint, text, uuid, text, text, uuid);
drop function if exists private.log_financial_audit(uuid, text, text, text, jsonb);
drop function if exists private.is_active_admin();
drop function if exists private.prevent_append_only_mutation();

alter table public.payment_orders drop column if exists provider;

notify pgrst, 'reload schema';
commit;
