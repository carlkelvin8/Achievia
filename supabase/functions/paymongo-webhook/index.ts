// POST /functions/v1/paymongo-webhook   (called by PayMongo, not by the app)
//
// Verifies the Paymongo-Signature header on the RAW body, then applies
// `checkout_session.payment.paid` through public.fulfill_payment, which
// matches the stored order and is idempotent. This is the only place that
// can grant access.
//
// PayMongo does not send a Supabase JWT, so JWT verification must be OFF:
//   supabase functions deploy paymongo-webhook --no-verify-jwt
// and register https://<project>.supabase.co/functions/v1/paymongo-webhook as
// the webhook endpoint (subscribe to checkout_session.payment.paid and
// payment.failed), once in test mode and once in live mode.

import { createClient } from 'npm:@supabase/supabase-js@2';
import { loadPaymentConfig } from '../_shared/config.ts';
import {
  PaymongoPaymentProvider,
  processNormalizedPaymentEvent,
} from '../_shared/payment_provider.ts';

Deno.serve(async (request: Request) => {
  if (request.method !== 'POST') {
    return json(405, { error: 'method_not_allowed' });
  }
  let config;
  try {
    config = loadPaymentConfig((name) => Deno.env.get(name));
  } catch (error) {
    console.error('payment configuration error', String(error));
    return json(500, { error: 'not_configured' });
  }

  const admin = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
    { auth: { persistSession: false } },
  );

  // PayMongo events are small. Bound the raw payload before parsing so an
  // unauthenticated request cannot make this function buffer an arbitrary body.
  const maxBodyBytes = 1_048_576;
  const contentLength = Number(request.headers.get('Content-Length'));
  if (Number.isFinite(contentLength) && contentLength > maxBodyBytes) {
    return json(413, { error: 'payload_too_large' });
  }
  let rawBody: string;
  try {
    rawBody = await readBoundedBody(request, maxBodyBytes);
  } catch {
    return json(413, { error: 'payload_too_large' });
  }

  const provider = new PaymongoPaymentProvider({
    mode: config.mode,
    webhookSecret: config.webhookSecret,
    async createGatewaySession() {
      throw new Error('not_used_in_webhook');
    },
  });

  const verified = await provider.verifyAndNormalizeWebhook({
    rawBody,
    signatureHeader: request.headers.get('Paymongo-Signature'),
    nowSeconds: Math.floor(Date.now() / 1000),
    toleranceSeconds: config.toleranceSeconds,
  });
  if (!verified.ok) {
    return json(verified.status, { error: verified.error });
  }

  try {
    const result = await processNormalizedPaymentEvent(verified.event, {
      async fulfill(args) {
        const { data, error } = await admin.rpc('fulfill_payment', {
          p_event_id: args.eventId,
          p_event_type: args.eventType,
          p_livemode: args.livemode,
          p_session_id: args.sessionId,
          p_reference: args.reference,
          p_payment_id: args.paymentId,
          p_amount: args.amountCentavos,
          p_currency: args.currency,
          p_payment_status: args.paymentStatus,
          p_payment_method: args.paymentMethod,
        });
        if (error) throw new Error(error.message);
        return String(data?.outcome ?? 'unknown');
      },
      async recordFailure(args) {
        const { data, error } = await admin.rpc('record_payment_failure', {
          p_event_id: args.eventId,
          p_event_type: args.eventType,
          p_livemode: args.livemode,
          p_reference: args.reference,
          p_reason: args.reason,
        });
        if (error) throw new Error(error.message);
        return String(data?.outcome ?? 'unknown');
      },
      async recordRevocation(args) {
        const { data, error } = await admin.rpc('record_payment_revocation', {
          p_event_id: args.eventId,
          p_event_type: args.eventType,
          p_livemode: args.livemode,
          p_payment_id: args.paymentId,
          p_resource_id: args.resourceId,
          p_amount: args.amountCentavos,
          p_currency: args.currency,
          p_occurred_at: args.occurredAt,
        });
        if (error) throw new Error(error.message);
        return String(data?.outcome ?? 'unknown');
      },
    });
    return json(result.status, { outcome: result.outcome });
  } catch (error) {
    console.error('webhook processing error', String(error));
    return json(500, { error: 'processing_failed' });
  }
});

async function readBoundedBody(request: Request, maxBytes: number): Promise<string> {
  if (!request.body) return '';
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new Error('payload_too_large');
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
}

function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}
