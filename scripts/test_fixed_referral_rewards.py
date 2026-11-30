"""Disposable PostgreSQL 16 verification; no hosted URL or credentials accepted."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import json
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
NAME = 'achievia-referral-test-' + str(time.time_ns())
ADMIN = '00000000-0000-0000-0000-000000000001'
AFF = '00000000-0000-0000-0000-000000000002'
MIGRATION = 'supabase/migrations/20261130020000_fixed_referral_rewards.sql'


def command(args, **kwargs):
    return subprocess.run(args, text=True, capture_output=True, encoding='utf-8', **kwargs)


def sql(statement):
    result = command(['docker', 'exec', '-i', NAME, 'psql', '-U', 'postgres',
                      '-v', 'ON_ERROR_STOP=1', '-X', '-q', '-t', '-A'], input=statement)
    if result.returncode:
        raise RuntimeError(result.stderr.strip())
    return result.stdout.strip()


def check_failure(statement, text='permission denied'):
    try:
        sql(statement)
    except RuntimeError as error:
        assert text in str(error), str(error)
        return
    raise AssertionError('Expected denial: ' + statement)


def buyer(n, referred=True):
    uid = f'00000000-0000-0000-0000-{n:012d}'
    meta = '{"referral_code":"ACHUSERA"}' if referred else '{}'
    sql(f"insert into auth.users(id,email,raw_user_meta_data) values ('{uid}','u{n}@example.test','{meta}');")
    return uid


def order(uid, n, amount=59900, status='pending'):
    # Use existing subscription plan identity, vary verified amount dynamically.
    return sql(f"""insert into public.payment_orders(user_id,plan_code,kind,
      amount_centavos,duration_months,mode,provider,checkout_session_id,status)
      values ('{uid}','sub_3m','subscription',{amount},3,'test','paymongo','cs_{n}','{status}') returning id;""")


def pay(oid, n, amount=59900, event=None, status='paid', payment=None):
    return json.loads(sql(f"""select public.fulfill_payment('{event or 'evt_'+str(n)}',
      'checkout_session.payment.paid',false,'cs_{n}','{oid}',
      '{payment or 'pay_'+str(n)}',{amount},'PHP','{status}','gcash');"""))['outcome']


def wallet(uid):
    return json.loads(sql(f"set role authenticated; set request.jwt.claim.sub='{uid}'; select public.get_my_wallet_summary();"))


def main():
    start = command(['docker', 'run', '--rm', '-d', '--network', 'none', '--name', NAME,
                     '-e', 'POSTGRES_HOST_AUTH_METHOD=trust', 'postgres:16-alpine'])
    if start.returncode:
        raise RuntimeError(start.stderr)
    try:
        for _ in range(60):
            # TCP becomes ready only after the temporary init server exits.
            if command(['docker', 'exec', NAME, 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres']).returncode == 0:
                break
            time.sleep(0.5)
        else:
            raise RuntimeError('Disposable PostgreSQL did not become ready')
        sql((ROOT / 'scripts/referral_rewards_fixture.sql').read_text())
        for name in ['20261129000000_paymongo_payments.sql', '20261129100000_free_trial.sql',
                     '20261129130000_payment_revocations.sql', '20261130000000_affiliate_cashback_system.sql',
                     '20261130010000_fix_reward_and_signup_logic.sql']:
            sql((ROOT / 'supabase/migrations' / name).read_text())
        sql("""create trigger on_auth_user_created after insert on auth.users
          for each row execute function public.handle_new_user();
          update public.program_settings set affiliate_enabled=true,cashback_enabled=false,
          commission_applies_to_renewals=false;
          insert into public.affiliate_profiles(user_id,referral_code,status,
            custom_commission_type,custom_commission_bps,custom_commission_centavos)
          values ('""" + AFF + """','ACHUSERA','active','fixed',9000,99999);""")
        # Preserve a pre-migration earned balance and immutable historical record.
        historical = buyer(90)
        old_order = order(historical, 90)
        assert pay(old_order, 90) == 'granted'
        before = sql("select row_to_json(c) from public.affiliate_commissions c;")
        before_wallet = wallet(AFF)
        sql((ROOT / MIGRATION).read_text())
        sql((ROOT / MIGRATION).read_text())
        assert before == sql("select row_to_json(c) from public.affiliate_commissions c;")
        assert before_wallet == wallet(AFF)
        print('PASS historical rewards/balances preserved and migration rerunnable')
        expected_total = before_wallet['available_affiliate_centavos']
        for n, amount, reward, retained in [(100,29900,1495,26910),(101,59900,2995,53910),
                                           (102,99900,4995,89910),(103,169900,8495,152910)]:
            uid = buyer(n)
            assert sql(f"select count(*) from public.cashback_transactions where user_id='{uid}'") == '0'
            oid = order(uid,n,amount)
            assert pay(oid,n,amount) == 'granted'
            assert pay(oid,n,amount) == 'duplicate_event'
            assert pay(oid,n,amount,event=f'evt_retry_{n}') == 'already_paid'
            row = json.loads(sql(f"""select json_build_object('commission',c.commission_centavos,
              'bps',c.commission_bps,'cashback',b.cashback_centavos,'campaign',b.campaign_id)
              from public.affiliate_commissions c join public.cashback_transactions b using(order_id)
              where c.order_id='{oid}';"""))
            assert row == dict(commission=reward,bps=500,cashback=reward,campaign=None), row
            assert amount-row['commission']-row['cashback'] == retained
            expected_total += reward
            assert wallet(AFF)['available_affiliate_centavos'] == expected_total
            assert wallet(uid)['available_cashback_centavos'] == reward
            print(f'PASS PHP {amount/100:.2f}: {reward/100:.2f} + {reward/100:.2f}, retained {retained/100:.2f}')
        # Overlapping active campaign cannot create a second or larger referral reward.
        sql("""update public.program_settings set cashback_enabled=true;
          insert into public.cashback_campaigns(title,reward_type,reward_bps,is_active)
          values ('Unrelated campaign','percentage',2000,true);""")
        u = buyer(104); oid = order(u,104)
        assert pay(oid,104) == 'granted'
        assert wallet(u)['available_cashback_centavos'] == 2995
        assert sql(f"select count(*) from public.cashback_transactions where order_id='{oid}'") == '1'
        # Non-referral campaign functionality survives.
        u2=buyer(105,False); o2=order(u2,105)
        assert pay(o2,105) == 'granted'
        assert wallet(u2)['available_cashback_centavos'] == 11980
        print('PASS referral precedence and unrelated campaign cashback')
        # Concurrent same-buyer orders: only one initial referral commission.
        sql('update public.program_settings set cashback_enabled=false;')
        u3=buyer(106); orders=[order(u3,n) for n in (106,107)]
        with ThreadPoolExecutor(2) as pool:
            outcomes=list(pool.map(lambda pair: pay(pair[0],pair[1]),zip(orders,(106,107))))
        assert outcomes == ['granted','granted'], outcomes
        assert sql(f"select count(*) from public.affiliate_commissions where referred_user_id='{u3}'") == '1'
        assert sql(f"select count(*) from public.cashback_transactions where user_id='{u3}'") == '1'
        assert sql(f"select count(*) from public.subscription_grants where user_id='{u3}'") == '2'
        # Existing approved renewal switch continues to work, at the new fixed rate.
        sql('update public.program_settings set commission_applies_to_renewals=true;')
        o3=order(u3,108); assert pay(o3,108) == 'granted'
        assert wallet(u3)['available_cashback_centavos'] == 5990
        print('PASS concurrent eligibility, subscription grants and renewal policy')
        # Independent buyers concurrently accumulate into one affiliate wallet.
        buyers=[buyer(n) for n in (109,110)]
        orders=[order(uid,n) for uid,n in zip(buyers,(109,110))]
        total=wallet(AFF)['available_affiliate_centavos']
        with ThreadPoolExecutor(2) as pool:
            assert list(pool.map(lambda p: pay(p[0],p[1]),zip(orders,(109,110)))) == ['granted','granted']
        assert wallet(AFF)['available_affiliate_centavos'] == total+5990
        # Two connections deliver the same payment concurrently.
        uid=buyer(111); oid=order(uid,111)
        with ThreadPoolExecutor(2) as pool:
            outcomes=list(pool.map(lambda _: pay(oid,111),range(2)))
        assert sorted(outcomes)==['duplicate_event','granted'],outcomes
        assert wallet(uid)['available_cashback_centavos']==2995
        print('PASS concurrent accumulation and duplicate delivery')
        uid=buyer(112)
        for n,status in enumerate(['pending','failed','cancelled'],start=112):
            oid=order(uid,n)
            assert pay(oid,n,status=status)=='rejected_not_paid'
        assert pay(oid,114,event='evt_bad_amount',amount=1)=='rejected_amount_mismatch'
        assert sql(f"select count(*) from public.affiliate_commissions where referred_user_id='{uid}'")=='0'
        assert sql(f"select count(*) from public.cashback_transactions where user_id='{uid}'")=='0'
        print('PASS unsuccessful and amount-mismatched events generate no rewards')
        # Percent overrides, fractional cents, held rewards and inactive affiliates.
        sql(f"update public.affiliate_profiles set custom_commission_type='percentage',custom_commission_bps=9000 where user_id='{AFF}';")
        uid_fraction=buyer(120); of=order(uid_fraction,120,29919)
        assert pay(of,120,29919)=='granted'
        assert wallet(uid_fraction)['available_cashback_centavos']==1495
        assert sql(f"select commission_centavos from public.affiliate_commissions where order_id='{of}'")=='1495'
        sql('update public.program_settings set commission_holding_days=7,cashback_holding_days=7;')
        uh=buyer(121); oh=order(uh,121); assert pay(oh,121)=='granted'
        assert wallet(uh)['pending_cashback_centavos']==2995
        assert wallet(uh)['available_cashback_centavos']==0
        assert sql(f"select status from public.affiliate_commissions where order_id='{oh}'")=='pending'
        sql(f"update public.affiliate_profiles set status='suspended' where user_id='{AFF}';")
        ui=buyer(122); oi=order(ui,122); assert pay(oi,122)=='granted'
        assert sql(f"select count(*) from public.affiliate_commissions where order_id='{oi}'")=='0'
        assert sql(f"select count(*) from public.cashback_transactions where order_id='{oi}'")=='0'
        sql(f"update public.affiliate_profiles set status='active' where user_id='{AFF}';")
        no_ref=buyer(123,False)
        invalid=json.loads(sql(f"set role authenticated; set request.jwt.claim.sub='{no_ref}'; select public.apply_referral_code('INVALID');"))
        assert invalid['reason']=='not_found'
        self_ref=json.loads(sql(f"set role authenticated; set request.jwt.claim.sub='{AFF}'; select public.apply_referral_code('ACHUSERA');"))
        assert self_ref['reason']=='self_referral'
        print('PASS percentage override, fractional-cent policy, holding periods and invalid/self referrals')
        # Reward failure rolls back the paid order and subscription grant too.
        ua=buyer(124); oa=order(ua,124)
        sql("""create function public.test_fail_reward() returns trigger language plpgsql as $$
          begin raise exception 'controlled_reward_failure'; end; $$;
          create trigger test_fail_reward before insert on public.cashback_transactions
          for each row execute function public.test_fail_reward();""")
        try:
            pay(oa,124)
            raise AssertionError('Expected atomic reward failure')
        except RuntimeError as error:
            assert 'controlled_reward_failure' in str(error)
        assert sql(f"select status from public.payment_orders where id='{oa}'")=='pending'
        assert sql(f"select count(*) from public.subscription_grants where order_id='{oa}'")=='0'
        assert sql(f"select count(*) from public.affiliate_commissions where order_id='{oa}'")=='0'
        sql('drop trigger test_fail_reward on public.cashback_transactions; drop function public.test_fail_reward();')
        assert pay(oa,124)=='granted'
        # Repeated refund history keeps both rewards unavailable for review.
        uf=buyer(125)
        for n in (125,126):
            op=order(uf,n); assert pay(op,n)=='granted'
            sql(f"select public.record_payment_revocation('evt_ref{n}','payment.refunded',false,'pay_{n}','ref_{n}',59900,'PHP',now());")
        op=order(uf,127); assert pay(op,127)=='granted'
        assert sql(f"select fraud_flagged and available_at is null and status='pending' from public.affiliate_commissions where order_id='{op}'")=='t'
        assert sql(f"select fraud_flagged and available_at is null and status='pending' from public.cashback_transactions where order_id='{op}'")=='t'
        print('PASS atomic rollback/retry and existing fraud holds')
        # Existing refund integration reverses both new reward records.
        original=sql("select id from public.payment_orders where checkout_session_id='cs_100'")
        sql("select public.record_payment_revocation('evt_ref100','payment.refunded',false,'pay_100','ref_100',29900,'PHP',now());")
        assert sql(f"select status from public.affiliate_commissions where order_id='{original}'")=='reversed'
        assert sql(f"select status from public.cashback_transactions where order_id='{original}'")=='reversed'
        assert wallet('00000000-0000-0000-0000-000000000100')['available_cashback_centavos']==0
        for role in ['anon','authenticated']:
            check_failure(f"set role {role}; update public.user_wallets set available_affiliate_centavos=999999;")
            check_failure(f"set role {role}; select private.process_rewards_for_paid_order('{original}');")
            check_failure(f"set role {role}; select public.fulfill_payment('hack','checkout_session.payment.paid',false,'cs_100','{original}','pay_hack',29900,'PHP','paid','gcash');")
        check_failure(f"set role authenticated; select public.admin_update_program_settings('{{}}');",'admin_required')
        assert sql(f"set role authenticated; set request.jwt.claim.sub='{uid}'; select count(*) from public.affiliate_commissions where affiliate_user_id='{AFF}';")=='0'
        summary=wallet(AFF)
        assert summary['available_affiliate_centavos']==int(sql(f"select coalesce(sum(amount_centavos),0) from public.wallet_ledger_entries where user_id='{AFF}' and bucket='affiliate_available'"))
        assert summary['pending_affiliate_centavos']==int(sql(f"select coalesce(sum(amount_centavos),0) from public.wallet_ledger_entries where user_id='{AFF}' and bucket='affiliate_pending'"))
        recon=json.loads(sql(f"set role authenticated; set request.jwt.claim.sub='{ADMIN}'; select public.admin_reconciliation_summary();"))
        assert recon['wallet_available_affiliate_centavos']==summary['available_affiliate_centavos']
        print('PASS refunds, financial RPC/table permissions and cross-user RLS')
        print('ALL FIXED REFERRAL REWARD CHECKS PASSED')
    finally:
        command(['docker','rm','-f',NAME])


if __name__ == '__main__':
    main()
