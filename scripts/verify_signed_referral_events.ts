// Local staging adapter: production signature verifier/dispatcher -> PostgreSQL.
// No network requests or merchant secrets. Accepts only our network-isolated container.
import { createHmac, randomBytes } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { PaymongoPaymentProvider, processNormalizedPaymentEvent } from '../supabase/functions/_shared/payment_provider.ts';

const container = process.argv[2];
if (!/^achievia-referral-stage-\d+$/.test(container ?? '')) throw new Error('staging_container_required');
const network = execFileSync('docker', ['inspect', '--format', '{{.HostConfig.NetworkMode}}', container], { encoding: 'utf8' }).trim();
if (network !== 'none') throw new Error('staging_container_must_be_isolated');
const cases = JSON.parse(readFileSync(0, 'utf8'));
const secret = randomBytes(32).toString('hex');
const now = Math.floor(Date.now() / 1000);
const q = (v: unknown) => v == null ? 'null' : "'" + String(v).replaceAll("'", "''") + "'";
const db = (statement: string) => {
  const output = execFileSync('docker', ['exec', '-i', container, 'psql', '-U', 'postgres', '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1'], {
    input: 'set role service_role;\n' + statement, encoding: 'utf8',
  });
  return JSON.parse(output.trim()).outcome;
};
const provider = new PaymongoPaymentProvider({ mode: 'test', webhookSecret: secret,
  async createGatewaySession() { throw new Error('no_gateway_access_in_local_staging'); },
});
const results = [];
for (const c of cases) {
  const type = c.refund ? 'payment.refunded' : 'checkout_session.payment.paid';
  const resource = c.refund ? {
    id: 'ref_' + c.eventId, type: 'refund', attributes: {
      payment_id: c.paymentId, amount: c.amount, currency: 'PHP', status: 'succeeded',
    },
  } : {
    id: c.sessionId, type: 'checkout_session', attributes: {
      reference_number: c.orderId, metadata: { order_id: c.orderId },
      payments: [{ id: c.paymentId, attributes: { amount: c.amount, currency: c.currency ?? 'PHP',
        status: c.paymentStatus ?? 'paid', source: { type: 'gcash' } } }],
    },
  };
  const body = JSON.stringify({ data: { id: c.eventId, type: 'event', attributes: {
    type, livemode: c.live ?? false, created_at: now, data: resource,
  } } });
  const timestamp = c.stale ? now - 7200 : now;
  const digest = createHmac('sha256', secret).update(`${timestamp}.${body}`).digest('hex');
  const signature = c.unsigned ? null : `t=${timestamp},te=${c.forged ? '0'.repeat(64) : digest},li=`;
  const verified = await provider.verifyAndNormalizeWebhook({
    rawBody: body, signatureHeader: signature, nowSeconds: now, toleranceSeconds: 300,
  });
  if (!verified.ok) {
    results.push({ eventId: c.eventId, status: verified.status, error: verified.error });
    continue;
  }
  const result = await processNormalizedPaymentEvent(verified.event, {
    async fulfill(e) {
      return db(`select public.fulfill_payment(${q(e.eventId)},${q(e.eventType)},${e.livemode},${q(e.sessionId)},${q(e.reference)},${q(e.paymentId)},${e.amountCentavos},${q(e.currency)},${q(e.paymentStatus)},${q(e.paymentMethod)});`);
    },
    async recordFailure(e) {
      return db(`select public.record_payment_failure(${q(e.eventId)},${q(e.eventType)},${e.livemode},${q(e.reference)},${q(e.reason)});`);
    },
    async recordRevocation(e) {
      return db(`select public.record_payment_revocation(${q(e.eventId)},${q(e.eventType)},${e.livemode},${q(e.paymentId)},${q(e.resourceId)},${e.amountCentavos},${q(e.currency)},${q(e.occurredAt)});`);
    },
  });
  results.push({ eventId: c.eventId, ...result });
}
process.stdout.write(JSON.stringify(results));
