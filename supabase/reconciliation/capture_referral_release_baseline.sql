-- READ ONLY. Run only after confirming the authorized target database.
-- Save output securely before deployment; function definitions are the rollback
-- source of truth. This script does not apply or undo a migration.
begin read only;
select current_database() as database_name, version() as postgres_version;

select p.oid::regprocedure as function_identity,
       pg_get_functiondef(p.oid) as function_definition,
       p.proacl as existing_acl
from pg_proc p
where p.oid in (
  'private.process_rewards_for_paid_order(uuid)'::regprocedure,
  'public.fulfill_payment(text,text,boolean,text,text,text,integer,text,text,text)'::regprocedure,
  'public.apply_referral_code(text,text)'::regprocedure
);

select column_default
from information_schema.columns
where table_schema = 'public' and table_name = 'program_settings'
  and column_name = 'default_commission_bps';
select * from public.program_settings where id = 1;
select count(*) as commission_records, sum(commission_centavos) as commissions_centavos
from public.affiliate_commissions;
select count(*) as cashback_records, sum(cashback_centavos) as cashback_centavos
from public.cashback_transactions;
select count(*) as immutable_ledger_records, sum(amount_centavos) as ledger_net_centavos
from public.wallet_ledger_entries;
select sum(available_affiliate_centavos) as available_affiliate_centavos,
       sum(pending_affiliate_centavos) as pending_affiliate_centavos,
       sum(available_cashback_centavos) as available_cashback_centavos,
       sum(pending_cashback_centavos) as pending_cashback_centavos
from public.user_wallets;
commit;
