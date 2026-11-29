// DentPass held payments: opens a licensed gateway's checkout, and takes the gateway's word (signed) that money arrived.
//
// POST { action: 'checkout', booking_id }   with the member's sign-in  → { url }
// POST ?webhook=<gateway>                   from the gateway           → marks the payment paid or failed
// GET  ?test_pay=<payment>&sig=<signature>  test gateway only          → pays and returns to the app
//
// Nothing here decides who gets money: the database rules do (start_payment, payment_succeeded).
// This function only checks signatures and passes the result on.
//
// Settings (Supabase secrets):
//   PAYMENTS_WEBHOOK_SECRET   the real gateway's signing secret
//   PAYMENTS_TEST_MODE        'on' to allow the test gateway. The database only ever gives it to
//                             bookings between two admin-marked testers, and refuses it for anyone else.
//   PAYMENTS_TEST_SECRET      signs test checkouts (long random text, set by the deploy)
//   APP_URL                   where to send people back after paying
// And in the database: private.config payments_provider = <real gateway>, payments_ready = 'yes'.
import { createClient } from 'npm:@supabase/supabase-js@2';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const db = createClient(SUPABASE_URL, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
const ANON = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
const SECRET = Deno.env.get('PAYMENTS_WEBHOOK_SECRET') ?? '';
const TEST_SECRET = Deno.env.get('PAYMENTS_TEST_SECRET') ?? '';
const APP_URL = Deno.env.get('APP_URL') ?? 'https://hossamalmadhoon.github.io/dentpass/';
const SELF_URL = `${SUPABASE_URL}/functions/v1/payments`;

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'content-type, authorization, apikey, x-client-info',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};

export type CheckoutInput = { paymentId: string; amountEgp: number; email: string; name: string; phone: string; returnUrl: string };
export type WebhookResult = { paymentId: string; ref: string; amountEgp: number; ok: boolean };

/** One licensed payment gateway. Add Paymob, Kashier, Fawry… here when the contract and sandbox keys are in place. */
export interface Gateway {
  name: string;
  checkout(input: CheckoutInput): Promise<{ url: string; ref?: string }>;
  /** Returns null unless the request is genuinely from the gateway (signature checked). */
  webhook(req: Request, raw: string): Promise<WebhookResult | null>;
}

// ---------------------------------------------------------------------------
// Signing helpers
// ---------------------------------------------------------------------------
async function hmac(text: string, secret: string): Promise<string> {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(text));
  return Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, '0')).join('');
}
function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

// ---------------------------------------------------------------------------
// Test gateway: pays at once. Only when PAYMENTS_TEST_MODE = 'on'.
// ---------------------------------------------------------------------------
const testGateway: Gateway = {
  name: 'test',
  async checkout({ paymentId, amountEgp }) {
    const sig = await hmac(`${paymentId}:${amountEgp}`, TEST_SECRET);
    return { url: `${SELF_URL}?test_pay=${paymentId}&amount=${amountEgp}&sig=${sig}`, ref: `test-${paymentId}` };
  },
  async webhook(req) {
    const u = new URL(req.url);
    const paymentId = u.searchParams.get('test_pay') ?? '';
    const amount = Number(u.searchParams.get('amount') ?? '0');
    const sig = u.searchParams.get('sig') ?? '';
    if (!paymentId || !sameText(sig, await hmac(`${paymentId}:${amount}`, TEST_SECRET))) return null;
    return { paymentId, ref: `test-${paymentId}`, amountEgp: amount, ok: true };
  },
};

const gateways: Record<string, Gateway> = {};
if (Deno.env.get('PAYMENTS_TEST_MODE') === 'on' && TEST_SECRET.length >= 32) gateways.test = testGateway;

function gateway(name: string | null | undefined): Gateway | null {
  return name ? gateways[name] ?? null : null;
}

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------
async function startCheckout(req: Request): Promise<Response> {
  const auth = req.headers.get('authorization') ?? '';
  let bookingId = '';
  try {
    const body = await req.json();
    if (body.action !== 'checkout') return json({ error: 'bad request' }, 400);
    bookingId = String(body.booking_id ?? '');
  } catch {
    return json({ error: 'bad request' }, 400);
  }
  if (!auth.startsWith('Bearer ') || !/^[0-9a-f-]{36}$/.test(bookingId)) return json({ error: 'bad request' }, 400);

  // Run as the member: the database checks it's their booking, it's waiting for payment, and in time
  const asMember = createClient(SUPABASE_URL, ANON, {
    auth: { persistSession: false },
    global: { headers: { Authorization: auth } },
  });
  const { data: me } = await asMember.auth.getUser();
  if (!me?.user) return json({ error: 'not signed in' }, 401);
  const { data, error } = await asMember.rpc('start_payment', { p_booking: bookingId });
  if (error) return json({ error: error.message }, 400);
  const pay = Array.isArray(data) ? data[0] : data;
  const gw = gateway(pay?.provider);
  if (!gw) return json({ error: 'payments not set up' }, 503);

  const { data: profile } = await db.from('profiles').select('full_name, phone').eq('id', me.user.id).maybeSingle();
  const out = await gw.checkout({
    paymentId: pay.payment_id,
    amountEgp: pay.amount_egp,
    email: me.user.email ?? '',
    name: profile?.full_name ?? '',
    phone: profile?.phone ?? '',
    returnUrl: APP_URL,
  });
  if (out.ref) await db.rpc('payment_attach_ref', { p_payment: pay.payment_id, p_ref: out.ref });
  return json({ url: out.url });
}

async function settle(result: WebhookResult): Promise<string> {
  if (!result.ok) {
    await db.rpc('payment_failed', { p_payment: result.paymentId });
    return 'failed';
  }
  const { data, error } = await db.rpc('payment_succeeded', {
    p_payment: result.paymentId,
    p_ref: result.ref,
    p_amount_egp: result.amountEgp,
  });
  if (error) throw new Error(error.message);
  return String(data);
}

function json(body: unknown, status = 200): Response {
  return Response.json(body, { status, headers: cors });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  const u = new URL(req.url);
  try {
    // Test gateway "checkout page": pay and go back to the app
    if (req.method === 'GET' && u.searchParams.has('test_pay')) {
      const gw = gateway('test');
      const result = gw ? await gw.webhook(req, '') : null;
      if (!result) return new Response('not allowed', { status: 403 });
      await settle(result);
      return Response.redirect(APP_URL, 303);
    }
    // A gateway telling us about a payment
    if (req.method === 'POST' && u.searchParams.has('webhook')) {
      const gw = gateway(u.searchParams.get('webhook'));
      const raw = await req.text();
      const result = gw && SECRET ? await gw.webhook(req, raw) : null;
      if (!result) return new Response('not allowed', { status: 403 });
      return new Response(await settle(result));
    }
    if (req.method === 'POST') return await startCheckout(req);
    return new Response('not found', { status: 404 });
  } catch (e) {
    console.error(e);
    // 500 makes the gateway retry later; the database steps are safe to repeat
    return new Response('error', { status: 500 });
  }
});
