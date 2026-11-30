"""Signed-event lifecycle on disposable PostgreSQL staging. Never accepts a hosted URL."""
from pathlib import Path
import hashlib
import json
import time
import test_fixed_referral_rewards as h

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / 'docs/release-evidence/referral-staging.json'


def rpc(uid, expression, role='authenticated'):
    return json.loads(h.sql(f"set role {role}; set request.jwt.claim.sub='{uid}'; select {expression};"))


def snapshot():
    return h.sql("""select json_build_object(
      'commissions',(select json_agg(c order by id) from public.affiliate_commissions c),
      'cashback',(select json_agg(c order by id) from public.cashback_transactions c),
      'wallets',(select json_agg(c order by user_id) from public.user_wallets c),
      'ledger',(select json_agg(c order by id) from public.wallet_ledger_entries c),
      'campaigns',(select json_agg(c order by id) from public.cashback_campaigns c),
      'grants',(select json_agg(c order by order_id) from public.subscription_grants c),
      'codes',(select json_agg(referral_code order by user_id) from public.affiliate_profiles));""")


def signed(cases):
    result = h.command(['node', 'scripts/verify_signed_referral_events.ts', h.NAME],
                       cwd=ROOT, input=json.dumps(cases))
    if result.returncode:
        raise RuntimeError(result.stderr)
    return json.loads(result.stdout)


def main():
    h.NAME = 'achievia-referral-stage-' + str(time.time_ns())
    result = h.command(['docker','run','--rm','-d','--network','none','--name',h.NAME,
                        '-e','POSTGRES_HOST_AUTH_METHOD=trust','postgres:16-alpine'])
    if result.returncode:
        raise RuntimeError(result.stderr)
    try:
        for _ in range(60):
            if h.command(['docker','exec',h.NAME,'pg_isready','-h','127.0.0.1','-U','postgres']).returncode == 0:
                break
            time.sleep(.5)
        else:
            raise RuntimeError('PostgreSQL startup timeout')
        h.sql((ROOT/'scripts/referral_rewards_fixture.sql').read_text())
        for name in ['20261129000000_paymongo_payments.sql','20261129100000_free_trial.sql',
                     '20261129130000_payment_revocations.sql','20261130000000_affiliate_cashback_system.sql',
                     '20261130010000_fix_reward_and_signup_logic.sql']:
            h.sql((ROOT/'supabase/migrations'/name).read_text())
        h.sql("""create trigger on_auth_user_created after insert on auth.users
          for each row execute function public.handle_new_user();
          update public.program_settings set affiliate_enabled=true, cashback_enabled=true,
            commission_applies_to_renewals=false;
          insert into public.cashback_campaigns(title,reward_type,reward_bps,is_active)
            values ('Preserved historical campaign','percentage',500,true);""")
        rpc(h.AFF,"to_jsonb(public.enroll_affiliate('ACHUSERA'))")
        prior=h.buyer(200); old=h.order(prior,200)
        assert h.pay(old,200)=='granted'
        historical=snapshot()
        h.sql((ROOT/'supabase/reconciliation/capture_referral_release_baseline.sql').read_text())
        functions=h.sql("""select string_agg(pg_get_functiondef(oid), E';\n') || ';' from pg_proc
          where oid in ('private.process_rewards_for_paid_order(uuid)'::regprocedure,
          'public.fulfill_payment(text,text,boolean,text,text,text,integer,text,text,text)'::regprocedure,
          'public.apply_referral_code(text,text)'::regprocedure);""")
        settings=h.sql('select row_to_json(s) from public.program_settings s where id=1;')
        migration=(ROOT/h.MIGRATION).read_text()
        h.sql(migration)
        assert snapshot()==historical
        previous_settings=json.loads(settings)
        current_settings=rpc(h.ADMIN,'(select row_to_json(s) from public.program_settings s where id=1)')
        for key,value in previous_settings.items():
            if key not in ('default_commission_type','default_commission_bps'):
                assert current_settings[key]==value,(key,value,current_settings[key])
        print('PASS staging migration preserves historical financial records, access, campaigns and codes')
        # Rehearse definition rollback in a transaction, retaining all financial data.
        current_functions=h.sql("select pg_get_functiondef('private.process_rewards_for_paid_order(uuid)'::regprocedure);")
        h.sql('begin; '+functions+' rollback;')
        assert current_functions==h.sql("select pg_get_functiondef('private.process_rewards_for_paid_order(uuid)'::regprocedure);")
        assert snapshot()==historical
        print('PASS transactional function rollback rehearsal preserves data and current definitions')
        h.sql('update public.cashback_campaigns set is_active=false;')
        rows=[]; cases=[]
        for n,plan in enumerate(['sub_1m','sub_3m','sub_6m','sub_12m'],start=201):
            uid=h.buyer(n,False)
            attribution=rpc(uid,"public.apply_referral_code('ACHUSERA')")
            assert attribution['applied']
            order=rpc(h.ADMIN,f"to_jsonb(public.create_payment_order('{uid}','{plan}','test'))",role='service_role')
            oid=order['id']; amount=order['amount_centavos']
            h.sql(f"set role service_role; select public.attach_checkout_session('{oid}','cs_{n}','https://checkout.example.test/{n}');")
            assert not rpc(uid,'public.get_my_access()')['subscription_active']
            cases.append(dict(eventId=f'evt_stage_{n}',sessionId=f'cs_{n}',orderId=oid,
                              paymentId=f'pay_stage_{n}',amount=amount))
            rows.append(dict(user_id=uid,plan=plan,order_id=oid,amount_centavos=amount))
        results=signed(cases)
        assert [r['outcome'] for r in results]==['granted']*4,results
        rewards=[]
        for row in rows:
            uid=row['user_id']; oid=row['order_id']; amount=row['amount_centavos']
            entry=json.loads(h.sql(f"""select json_build_object('affiliate',c.commission_centavos,
              'cashback',b.cashback_centavos,'campaign',b.campaign_id)
              from public.affiliate_commissions c join public.cashback_transactions b using(order_id)
              where c.order_id='{oid}';"""))
            assert entry==dict(affiliate=amount//20,cashback=amount//20,campaign=None)
            assert rpc(uid,'public.get_my_access()')['subscription_active']
            assert h.wallet(uid)['available_cashback_centavos']==amount//20
            rewards.append({**row,**entry,'retained_centavos':amount-2*(amount//20)})
        assert sum(r['affiliate'] for r in rewards)==17980
        assert h.wallet(h.AFF)['available_affiliate_centavos']==5990+17980
        print('PASS four catalogue plans, signed verifier-to-database lifecycle and PHP 179.80 new accumulated commission')
        # Fresh random signing key per batch; original verified order identities remain fixed.
        negative=[{**cases[0], 'forged':True, 'eventId':'evt_forged'},
                  {**cases[0], 'unsigned':True,'eventId':'evt_unsigned'},
                  {**cases[0], 'stale':True,'eventId':'evt_stale'},
                  {**cases[0], 'live':True,'eventId':'evt_live'}]
        financial=snapshot()
        denied=signed(negative)
        assert all(r.get('outcome')!='granted' for r in denied)
        assert all(r.get('status')==401 for r in denied[:3]),denied
        assert snapshot()==financial
        duplicate=signed([cases[0],{**cases[0],'eventId':'evt_new_delivery'}])
        assert [r['outcome'] for r in duplicate]==['duplicate_event','already_paid']
        assert snapshot()==financial
        print('PASS forged, unsigned, stale, mode-mismatched and duplicate signed events')
        # Export actual staging data for the existing Flutter screens to consume in tests.
        def own_rows(uid,table):
            return json.loads(h.sql(f"set role authenticated; set request.jwt.claim.sub='{uid}'; select coalesce(json_agg(t),'[]'::json) from public.{table} t;"))
        evidence=dict(environment='disposable PostgreSQL 16; Docker network none; synthetic accounts',
          program_settings=rpc(h.ADMIN,'(select row_to_json(s) from public.program_settings s where id=1)'),
          migration_sha256=hashlib.sha256(migration.encode()).hexdigest(),
          computations=rewards,affiliate_wallet=h.wallet(h.AFF),
          buyer_wallet=h.wallet(rows[0]['user_id']),
          affiliate_profile=rpc(h.AFF,"(select row_to_json(p) from public.affiliate_profiles p where user_id=auth.uid())"),
          commissions=own_rows(h.AFF,'affiliate_commissions'),
          referrals=own_rows(h.AFF,'referral_attributions'),
          affiliate_ledger=own_rows(h.AFF,'wallet_ledger_entries'),
          buyer_cashback=own_rows(rows[0]['user_id'],'cashback_transactions'),
          buyer_ledger=own_rows(rows[0]['user_id'],'wallet_ledger_entries'),
          admin_reconciliation=rpc(h.ADMIN,'public.admin_reconciliation_summary()'),
          signed_results=results,negative_results=denied,duplicate_results=duplicate,
          merchant_integration='BLOCKED: PayMongo test credentials and hosted staging endpoint unavailable',
          rollback_rehearsal='PASS: prior function definitions restored inside rolled-back transaction; data unchanged')
        assert len(evidence['commissions'])==5
        assert len(evidence['buyer_cashback'])==1
        assert evidence['admin_reconciliation']['total_commissions_centavos']==23970
        assert evidence['admin_reconciliation']['total_cashback_centavos']==20975
        # Real signed refund goes through the same verifier/dispatcher and reverses access/rewards.
        refund=signed([{**cases[0],'refund':True,'eventId':'evt_stage_refund'}])
        assert h.wallet(rows[0]['user_id'])['available_cashback_centavos']==0,refund
        assert h.wallet(h.AFF)['available_affiliate_centavos']==23970-1495
        assert not rpc(rows[0]['user_id'],'public.get_my_access()')['subscription_active']
        for row in rows[1:]:
            assert rpc(row['user_id'],'public.get_my_access()')['subscription_active']
            assert h.wallet(row['user_id'])['available_cashback_centavos']==row['amount_centavos']//20
        evidence['refund_result']=refund
        evidence['post_refund_affiliate_wallet']=h.wallet(h.AFF)
        # Roll back function definitions AFTER new rewards: retain records; reapply before resuming.
        financial=snapshot()
        h.sql(functions)
        assert snapshot()==financial
        h.sql(migration)
        assert snapshot()==financial
        evidence['rollback_after_rewards']='PASS: restored prior definitions and reapplied migration; financial records unchanged; no payment processed under old rules'
        EVIDENCE.parent.mkdir(parents=True,exist_ok=True)
        EVIDENCE.write_text(json.dumps(evidence,indent=2)+'\n')
        print('PASS signed refund reverses rewards/access; rollback/reapply retains post-cutover ledger')
        print('STAGING VERIFICATION PASSED; evidence: docs/release-evidence/referral-staging.json')
    finally:
        h.command(['docker','rm','-f',h.NAME])


if __name__=='__main__':
    main()
