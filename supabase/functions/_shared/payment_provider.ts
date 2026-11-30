// Payment provider abstraction for Achievia.
//
// Compatible with PayMongo (production/test) and a local-only MockPaymentProvider
// for automated testing while PayMongo merchant approval is pending.
// MockPaymentProvider strictly refuses live mode and cannot grant real
// production subscription access, affiliate commissions, or cashback.

import {
  buildCheckoutSessionBody,
  extractFailedPayment,
  extractPaidCheckout,
  extractPaymentRevocation,
  parseWebhookEvent,
  verifyWebhookSignature,
  type OrderRow,
  type PaymongoMode,
} from './paymongo.ts';

export type PaymentProviderName = 'paymongo' | 'mock';

export type NormalizedPaymentEvent =
  | {
      kind: 'payment.paid';
      provider: PaymentProviderName;
      eventId: string;
      eventType: string;
      livemode: boolean;
      sessionId: string;
      reference: string | null;
      paymentId: string | null;
      amountCentavos: number;
      currency: string;
      paymentStatus: string;
      paymentMethod: string | null;
    }
  | {
      kind: 'payment.failed';
      provider: PaymentProviderName;
      eventId: string;
      eventType: string;
      livemode: boolean;
      reference: string | null;
      reason: string;
    }
  | {
      kind: 'payment.revoked';
      provider: PaymentProviderName;
      eventId: string;
      eventType: string;
      livemode: boolean;
      paymentId: string | null;
      resourceId: string | null;
      amountCentavos: number | null;
      currency: string | null;
      occurredAt: string | null;
    }
  | {
      kind: 'ignored';
      provider: PaymentProviderName;
      eventId: string;
      eventType: string;
      reason: string;
    };

export interface CheckoutSessionResult {
  sessionId: string;
  checkoutUrl: string;
}

export interface PaymentProvider {
  readonly name: PaymentProviderName;
  createCheckoutSession(options: {
    order: OrderRow;
    title: string;
    paymentMethodTypes: string[];
    successUrl: string;
    cancelUrl: string;
  }): Promise<CheckoutSessionResult>;
  verifyAndNormalizeWebhook(options: {
    rawBody: string;
    signatureHeader: string | null;
    nowSeconds: number;
    toleranceSeconds: number;
  }): Promise<
    | { ok: true; event: NormalizedPaymentEvent }
    | { ok: false; status: number; error: string }
  >;
}

export class PaymongoPaymentProvider implements PaymentProvider {
  readonly name: PaymentProviderName = 'paymongo';
  private readonly config: {
    mode: PaymongoMode;
    webhookSecret: string;
    createGatewaySession: (
      body: unknown,
      idempotencyKey: string,
    ) => Promise<{ id: string; checkoutUrl: string }>;
  };

  constructor(config: {
    mode: PaymongoMode;
    webhookSecret: string;
    createGatewaySession: (
      body: unknown,
      idempotencyKey: string,
    ) => Promise<{ id: string; checkoutUrl: string }>;
  }) {
    this.config = config;
  }

  async createCheckoutSession(options: {
    order: OrderRow;
    title: string;
    paymentMethodTypes: string[];
    successUrl: string;
    cancelUrl: string;
  }): Promise<CheckoutSessionResult> {
    const body = buildCheckoutSessionBody({
      order: options.order,
      title: options.title,
      paymentMethodTypes: options.paymentMethodTypes,
      successUrl: options.successUrl,
      cancelUrl: options.cancelUrl,
    });
    const session = await this.config.createGatewaySession(body, options.order.id);
    return { sessionId: session.id, checkoutUrl: session.checkoutUrl };
  }

  async verifyAndNormalizeWebhook(options: {
    rawBody: string;
    signatureHeader: string | null;
    nowSeconds: number;
    toleranceSeconds: number;
  }): Promise<
    | { ok: true; event: NormalizedPaymentEvent }
    | { ok: false; status: number; error: string }
  > {
    if (!this.config.webhookSecret) {
      return { ok: false, status: 500, error: 'not_configured' };
    }
    const sig = await verifyWebhookSignature({
      rawBody: options.rawBody,
      header: options.signatureHeader,
      secret: this.config.webhookSecret,
      nowSeconds: options.nowSeconds,
      toleranceSeconds: options.toleranceSeconds,
    });
    if (!sig.ok) {
      return { ok: false, status: 401, error: 'invalid_signature' };
    }
    const parsed = parseWebhookEvent(options.rawBody);
    if (!parsed) {
      return { ok: false, status: 400, error: 'malformed_event' };
    }
    const eventMode: PaymongoMode = parsed.livemode ? 'live' : 'test';
    if (sig.mode !== eventMode || eventMode !== this.config.mode) {
      return {
        ok: true,
        event: {
          kind: 'ignored',
          provider: 'paymongo',
          eventId: parsed.eventId,
          eventType: parsed.type,
          reason: 'mode_mismatch',
        },
      };
    }

    if (parsed.type === 'checkout_session.payment.paid') {
      const paid = extractPaidCheckout(parsed);
      if (!paid) {
        return {
          ok: true,
          event: {
            kind: 'ignored',
            provider: 'paymongo',
            eventId: parsed.eventId,
            eventType: parsed.type,
            reason: 'unusable_paid_payload',
          },
        };
      }
      return {
        ok: true,
        event: {
          kind: 'payment.paid',
          provider: 'paymongo',
          eventId: parsed.eventId,
          eventType: parsed.type,
          livemode: parsed.livemode,
          sessionId: paid.sessionId,
          reference: paid.referenceNumber,
          paymentId: paid.paymentId,
          amountCentavos: paid.amount,
          currency: paid.currency,
          paymentStatus: paid.paymentStatus,
          paymentMethod: paid.paymentMethod,
        },
      };
    }

    if (parsed.type === 'payment.failed') {
      const failed = extractFailedPayment(parsed);
      return {
        ok: true,
        event: {
          kind: 'payment.failed',
          provider: 'paymongo',
          eventId: parsed.eventId,
          eventType: parsed.type,
          livemode: parsed.livemode,
          reference: failed.reference,
          reason: failed.reason,
        },
      };
    }

    if (
      ['payment.refund.updated', 'payment.refunded', 'dispute.created'].includes(
        parsed.type,
      )
    ) {
      const rev = extractPaymentRevocation(parsed);
      if (!rev) {
        return {
          ok: true,
          event: {
            kind: 'ignored',
            provider: 'paymongo',
            eventId: parsed.eventId,
            eventType: parsed.type,
            reason: 'nonfinal_reversal',
          },
        };
      }
      return {
        ok: true,
        event: {
          kind: 'payment.revoked',
          provider: 'paymongo',
          eventId: parsed.eventId,
          eventType: parsed.type,
          livemode: parsed.livemode,
          paymentId: rev.paymentId,
          resourceId: rev.resourceId,
          amountCentavos: rev.amount,
          currency: rev.currency,
          occurredAt: rev.occurredAt,
        },
      };
    }

    return {
      ok: true,
      event: {
        kind: 'ignored',
        provider: 'paymongo',
        eventId: parsed.eventId,
        eventType: parsed.type,
        reason: 'unsupported_event_type',
      },
    };
  }
}

/**
 * Local/automated testing provider only.
 * Strictly forbids live mode so mock events can never affect production.
 */
export class MockPaymentProvider implements PaymentProvider {
  readonly name: PaymentProviderName = 'mock';
  private readonly options: { allowMock: boolean; isProduction: boolean };

  constructor(options: { allowMock: boolean; isProduction: boolean }) {
    this.options = options;
  }

  async createCheckoutSession(options: {
    order: OrderRow;
    title: string;
    paymentMethodTypes: string[];
    successUrl: string;
    cancelUrl: string;
  }): Promise<CheckoutSessionResult> {
    if (!this.options.allowMock || this.options.isProduction) {
      throw new Error('mock_provider_forbidden_in_production');
    }
    const sessionId = `cs_mock_${options.order.id.slice(0, 8)}`;
    return {
      sessionId,
      checkoutUrl: `https://mock.achievia.local/checkout/${sessionId}`,
    };
  }

  async verifyAndNormalizeWebhook(options: {
    rawBody: string;
    signatureHeader: string | null;
    nowSeconds: number;
    toleranceSeconds: number;
  }): Promise<
    | { ok: true; event: NormalizedPaymentEvent }
    | { ok: false; status: number; error: string }
  > {
    if (!this.options.allowMock || this.options.isProduction) {
      return { ok: false, status: 403, error: 'mock_provider_forbidden' };
    }
    if (options.signatureHeader !== 'mock-test-signature') {
      return { ok: false, status: 401, error: 'invalid_mock_signature' };
    }
    let payload: Record<string, unknown>;
    try {
      payload = JSON.parse(options.rawBody);
    } catch {
      return { ok: false, status: 400, error: 'malformed_event' };
    }
    if (payload.livemode === true) {
      return { ok: false, status: 403, error: 'mock_cannot_be_live' };
    }
    const eventId = String(payload.eventId ?? '');
    const kind = String(payload.kind ?? '');
    if (!eventId) {
      return { ok: false, status: 400, error: 'missing_event_id' };
    }

    if (kind === 'payment.paid') {
      return {
        ok: true,
        event: {
          kind: 'payment.paid',
          provider: 'mock',
          eventId,
          eventType: 'checkout_session.payment.paid',
          livemode: false,
          sessionId: String(payload.sessionId ?? ''),
          reference: typeof payload.reference === 'string' ? payload.reference : null,
          paymentId: typeof payload.paymentId === 'string' ? payload.paymentId : null,
          amountCentavos: Number(payload.amountCentavos ?? 0),
          currency: String(payload.currency ?? 'PHP'),
          paymentStatus: String(payload.paymentStatus ?? 'paid'),
          paymentMethod:
            typeof payload.paymentMethod === 'string' ? payload.paymentMethod : 'mock_gcash',
        },
      };
    }

    if (kind === 'payment.failed') {
      return {
        ok: true,
        event: {
          kind: 'payment.failed',
          provider: 'mock',
          eventId,
          eventType: 'payment.failed',
          livemode: false,
          reference: typeof payload.reference === 'string' ? payload.reference : null,
          reason: String(payload.reason ?? 'mock_failed'),
        },
      };
    }

    if (kind === 'payment.revoked') {
      return {
        ok: true,
        event: {
          kind: 'payment.revoked',
          provider: 'mock',
          eventId,
          eventType: String(payload.eventType ?? 'payment.refunded'),
          livemode: false,
          paymentId: typeof payload.paymentId === 'string' ? payload.paymentId : null,
          resourceId: typeof payload.resourceId === 'string' ? payload.resourceId : null,
          amountCentavos: Number.isInteger(payload.amountCentavos)
            ? Number(payload.amountCentavos)
            : null,
          currency: typeof payload.currency === 'string' ? payload.currency : 'PHP',
          occurredAt:
            typeof payload.occurredAt === 'string'
              ? payload.occurredAt
              : new Date(options.nowSeconds * 1000).toISOString(),
        },
      };
    }

    return {
      ok: true,
      event: {
        kind: 'ignored',
        provider: 'mock',
        eventId,
        eventType: kind || 'unknown',
        reason: 'unsupported_mock_kind',
      },
    };
  }
}

export interface NormalizedEventProcessorDeps {
  fulfill(event: Extract<NormalizedPaymentEvent, { kind: 'payment.paid' }>): Promise<string>;
  recordFailure(
    event: Extract<NormalizedPaymentEvent, { kind: 'payment.failed' }>,
  ): Promise<string>;
  recordRevocation(
    event: Extract<NormalizedPaymentEvent, { kind: 'payment.revoked' }>,
  ): Promise<string>;
}

export async function processNormalizedPaymentEvent(
  event: NormalizedPaymentEvent,
  deps: NormalizedEventProcessorDeps,
): Promise<{ status: number; outcome: string }> {
  if (event.kind === 'ignored') {
    return { status: 200, outcome: `ignored_${event.reason}` };
  }
  if (event.kind === 'payment.paid') {
    const outcome = await deps.fulfill(event);
    return { status: 200, outcome };
  }
  if (event.kind === 'payment.failed') {
    const outcome = await deps.recordFailure(event);
    return { status: 200, outcome };
  }
  const outcome = await deps.recordRevocation(event);
  return { status: 200, outcome };
}
