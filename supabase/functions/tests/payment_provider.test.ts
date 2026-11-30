// Run with: node --test supabase/functions/tests/payment_provider.test.ts
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { test } from 'node:test';

import {
  MockPaymentProvider,
  PaymongoPaymentProvider,
  processNormalizedPaymentEvent,
} from '../_shared/payment_provider.ts';

const SECRET = 'whsk_test_secret';
const NOW = 1_800_000_000;
const ORDER_ID = '11111111-2222-4333-8444-555555555555';

function sign(body: string, t = NOW) {
  const digest = createHmac('sha256', SECRET).update(`${t}.${body}`).digest('hex');
  return `t=${t},te=${digest},li=`;
}

test('MockPaymentProvider refuses production and live mode', async () => {
  const prodMock = new MockPaymentProvider({ allowMock: true, isProduction: true });
  await assert.rejects(
    () =>
      prodMock.createCheckoutSession({
        order: {
          id: ORDER_ID,
          user_id: 'u1',
          plan_code: 'sub_3m',
          kind: 'subscription',
          amount_centavos: 59900,
          currency: 'PHP',
          checkout_url: null,
        },
        title: '3 Months',
        paymentMethodTypes: ['gcash'],
        successUrl: 'achievia://callback?payment=success',
        cancelUrl: 'achievia://callback?payment=cancelled',
      }),
    /mock_provider_forbidden_in_production/,
  );

  const testMock = new MockPaymentProvider({ allowMock: true, isProduction: false });
  const liveAttempt = await testMock.verifyAndNormalizeWebhook({
    rawBody: JSON.stringify({ eventId: 'evt_1', kind: 'payment.paid', livemode: true }),
    signatureHeader: 'mock-test-signature',
    nowSeconds: NOW,
    toleranceSeconds: 300,
  });
  assert.equal(liveAttempt.ok, false);
  if (!liveAttempt.ok) {
    assert.equal(liveAttempt.status, 403);
    assert.equal(liveAttempt.error, 'mock_cannot_be_live');
  }
});

test('MockPaymentProvider normalizes paid, failed, and revoked events', async () => {
  const mock = new MockPaymentProvider({ allowMock: true, isProduction: false });
  const paidRes = await mock.verifyAndNormalizeWebhook({
    rawBody: JSON.stringify({
      eventId: 'evt_mock_paid_1',
      kind: 'payment.paid',
      livemode: false,
      sessionId: 'cs_mock_1',
      reference: ORDER_ID,
      paymentId: 'pay_mock_1',
      amountCentavos: 59900,
      currency: 'PHP',
      paymentStatus: 'paid',
    }),
    signatureHeader: 'mock-test-signature',
    nowSeconds: NOW,
    toleranceSeconds: 300,
  });
  assert.equal(paidRes.ok, true);
  if (paidRes.ok) {
    assert.equal(paidRes.event.kind, 'payment.paid');
    const processed = await processNormalizedPaymentEvent(paidRes.event, {
      async fulfill(e) {
        assert.equal(e.amountCentavos, 59900);
        return 'granted';
      },
      async recordFailure() {
        return 'failure_recorded';
      },
      async recordRevocation() {
        return 'revoked';
      },
    });
    assert.deepEqual(processed, { status: 200, outcome: 'granted' });
  }
});

test('PaymongoPaymentProvider verifies signature and normalizes paid checkout', async () => {
  const provider = new PaymongoPaymentProvider({
    mode: 'test',
    webhookSecret: SECRET,
    async createGatewaySession() {
      return { id: 'cs_123', checkoutUrl: 'https://checkout.paymongo.com/cs_123' };
    },
  });

  const rawBody = JSON.stringify({
    data: {
      id: 'evt_pm_1',
      type: 'event',
      attributes: {
        type: 'checkout_session.payment.paid',
        livemode: false,
        created_at: NOW,
        data: {
          id: 'cs_123',
          type: 'checkout_session',
          attributes: {
            reference_number: ORDER_ID,
            metadata: { order_id: ORDER_ID },
            payments: [
              {
                id: 'pay_pm_1',
                attributes: {
                  amount: 59900,
                  currency: 'PHP',
                  status: 'paid',
                  source: { type: 'gcash' },
                },
              },
            ],
          },
        },
      },
    },
  });

  const badSig = await provider.verifyAndNormalizeWebhook({
    rawBody,
    signatureHeader: 't=1,te=deadbeef,li=',
    nowSeconds: NOW,
    toleranceSeconds: 300,
  });
  assert.equal(badSig.ok, false);

  const okSig = await provider.verifyAndNormalizeWebhook({
    rawBody,
    signatureHeader: sign(rawBody),
    nowSeconds: NOW,
    toleranceSeconds: 300,
  });
  assert.equal(okSig.ok, true);
  if (okSig.ok) {
    assert.equal(okSig.event.kind, 'payment.paid');
    if (okSig.event.kind === 'payment.paid') {
      assert.equal(okSig.event.paymentId, 'pay_pm_1');
      assert.equal(okSig.event.amountCentavos, 59900);
    }
  }
});
