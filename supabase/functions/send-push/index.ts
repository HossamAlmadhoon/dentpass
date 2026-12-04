// Delivers DentPass notifications to members' phones (web push).
//
// POST { notification_id }  from the database when a notification is created.
//   It only sends notifications that are new and not yet sent, so a request
//   from anywhere else can't create or repeat anything.
// GET                        returns the public key the app needs to subscribe.
//
// Settings (Supabase secrets): VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, optional VAPID_CONTACT.
import webpush from 'npm:web-push@3.6.7';
import { createClient } from 'npm:@supabase/supabase-js@2';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});

const publicKey = Deno.env.get('VAPID_PUBLIC_KEY') ?? '';
const privateKey = Deno.env.get('VAPID_PRIVATE_KEY') ?? '';
if (publicKey && privateKey) {
  webpush.setVapidDetails(`mailto:${Deno.env.get('VAPID_CONTACT') ?? 'support@dentpass.app'}`, publicKey, privateKey);
}

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'content-type, authorization, apikey, x-client-info',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};

type Lang = 'ar' | 'en';
type Text = { title: string; body: string };

function message(type: string, title: string, lang: Lang): Text {
  const q = (s: string) => (lang === 'ar' ? `«${s}»` : `"${s}"`);
  const ar: Record<string, Text> = {
    booking_requested: { title: 'طلب جديد', body: `طلب جديد على ${q(title)}` },
    booking_accepted: { title: 'تم قبول طلبك', body: `تم قبول طلبك على ${q(title)}` },
    booking_declined: { title: 'تم رفض طلبك', body: `تم رفض طلبك على ${q(title)}` },
    booking_cancelled: { title: 'إلغاء حجز', body: `تم إلغاء حجز على ${q(title)}` },
    booking_paid: { title: 'تم الدفع', body: `أكّد أحد الحاجزين أنه دفع لـ ${q(title)}` },
    booking_expired: { title: 'انتهى الطلب', body: `بدأ ${q(title)} قبل أن يرد المضيف على طلبك` },
    slot_updated: { title: 'تعديل موعد', body: `قام المضيف بتعديل ${q(title)}` },
    slot_cancelled: { title: 'إلغاء موعد', body: `تم إلغاء ${q(title)} من المضيف` },
    review_received: { title: 'تقييم جديد', body: `حصلت على تقييم جديد على ${q(title)}` },
    reminder: { title: 'تذكير', body: `موعدك ${q(title)} غدًا أو اليوم` },
    host_reminder: { title: 'تذكير', body: `أنت تستضيف ${q(title)} قريبًا` },
    new_slot: { title: 'موعد جديد قد يهمك', body: title },
    waitlist_spot: { title: 'توفر مكان', body: `توفر مكان في ${q(title)}. اطلبه الآن قبل غيرك` },
    report_received: { title: 'بلاغ جديد', body: 'وصل بلاغ جديد للمراجعة' },
    verification_approved: { title: 'دنت باس', body: 'تم توثيق أوراقك. يمكنك الآن النشر' },
    verification_rejected: { title: 'دنت باس', body: 'لم نتمكن من توثيق بياناتك' },
    account_suspended: { title: 'دنت باس', body: 'تم إيقاف حسابك' },
    account_reinstated: { title: 'دنت باس', body: 'تم تفعيل حسابك مرة أخرى' },
    slot_cancelled_by_host: { title: 'إلغاء موعد', body: `ألغى المضيف ${q(title)}. لو دفعت، سيعيد لك المبلغ` },
    slot_changed_confirm: { title: 'تغيّر الموعد', body: `تغيّر موعد أو مكان ${q(title)}. أكّد حضورك أو ألغِ مجانًا` },
    booking_released: { title: 'تم إلغاء حجزك', body: `لم تؤكد الموعد الجديد لـ ${q(title)}، فأُلغي حجزك` },
    refund_confirmed: { title: 'تم استلام المبلغ', body: `أكّد الحاجز استلام المبلغ المسترد لـ ${q(title)}` },
    strike_host: { title: 'دنت باس', body: 'سُجّل عليك إلغاء متأخر. إلغاءان آخر 90 يومًا يوقفان النشر' },
    paused_host: { title: 'دنت باس', body: 'تم إيقاف النشر مؤقتًا بسبب الإلغاءات المتأخرة' },
    strike_guest: { title: 'دنت باس', body: 'سُجّل عليك إلغاء متأخر. 3 إلغاءات آخر 90 يومًا توقف الحجز' },
    paused_guest: { title: 'دنت باس', body: 'تم إيقاف الحجز مؤقتًا بسبب الإلغاءات المتأخرة' },
    member_strike: { title: 'دنت باس', body: 'عضو سُجّل عليه إلغاء متأخر' },
    pause_lifted: { title: 'دنت باس', body: 'تم رفع الإيقاف عن حسابك' },
    booking_accepted_pay: { title: 'تم قبولك', body: `ادفع في التطبيق لتأكيد مكانك في ${q(title)}` },
    payment_received: { title: 'تم الدفع', body: `المبلغ لـ${q(title)} محفوظ لدى دنت باس` },
    payment_missed: { title: 'انتهى وقت الدفع', body: `لم تدفع لـ${q(title)} في الوقت، فأُلغي حجزك` },
    checked_in: { title: 'تم تسجيل الحضور', body: `تم تسجيل حضورك في ${q(title)}` },
    payment_released: { title: 'تم التحويل', body: `تم تحويل مبلغ ${q(title)} لك` },
    payout_sent: { title: 'تم إرسال مستحقاتك', body: `أرسلت دنت باس مستحقاتك عن ${q(title)}` },
    payment_disputed: { title: 'بلاغ عن مشكلة', body: `أبلغ حاجز عن مشكلة في ${q(title)}. وضّح موقفك` },
    dispute_closed: { title: 'تم حسم المشكلة', body: `حسمت دنت باس المشكلة في ${q(title)}` },
    refund_coming: { title: 'مبلغ مسترد', body: `مبلغ مسترد لـ${q(title)} في الطريق` },
    refund_sent: { title: 'تم إرسال المبلغ', body: `تم إرسال المبلغ المسترد لـ${q(title)}` },
    payout_details_changed: { title: 'دنت باس', body: 'تغيّر عنوان إنستاباي. إذا لم تكن أنت، تواصل معنا فورًا' },
    dispute_opened: { title: 'مشكلة تحتاج قرارًا', body: title },
    dispute_reply: { title: 'رد المضيف على مشكلة', body: title },
    refund_to_send: { title: 'مبلغ للإعادة', body: title },
    payout_to_send: { title: 'مستحقات للإرسال', body: title },
    payment_problem: { title: 'دفعة غير مطابقة', body: 'راجع تبويب الأموال' },
  };
  const en: Record<string, Text> = {
    booking_requested: { title: 'New request', body: `New request on ${q(title)}` },
    booking_accepted: { title: 'Request accepted', body: `Your request for ${q(title)} was accepted` },
    booking_declined: { title: 'Request declined', body: `Your request for ${q(title)} was declined` },
    booking_cancelled: { title: 'Booking cancelled', body: `A booking on ${q(title)} was cancelled` },
    booking_paid: { title: 'Payment sent', body: `Someone says they paid for ${q(title)}` },
    booking_expired: { title: 'Request expired', body: `${q(title)} started before the host answered` },
    slot_updated: { title: 'Slot changed', body: `The host changed ${q(title)}` },
    slot_cancelled: { title: 'Slot cancelled', body: `${q(title)} was cancelled by the host` },
    review_received: { title: 'New rating', body: `You received a new rating for ${q(title)}` },
    reminder: { title: 'Reminder', body: `${q(title)} is coming up soon` },
    host_reminder: { title: 'Reminder', body: `You're hosting ${q(title)} soon` },
    new_slot: { title: 'A new slot for you', body: title },
    waitlist_spot: { title: 'A place opened', body: `A place opened in ${q(title)}. Request it before someone else does` },
    report_received: { title: 'New report', body: 'A new report is waiting for review' },
    verification_approved: { title: 'DentPass', body: 'You are verified. You can now post slots' },
    verification_rejected: { title: 'DentPass', body: "We couldn't approve your details" },
    account_suspended: { title: 'DentPass', body: 'Your account was suspended' },
    account_reinstated: { title: 'DentPass', body: 'Your account is active again' },
    slot_cancelled_by_host: { title: 'Slot cancelled', body: `The host cancelled ${q(title)}. If you paid, they owe you a refund` },
    slot_changed_confirm: { title: 'Time or place changed', body: `${q(title)} changed. Confirm you're still coming, or cancel for free` },
    booking_released: { title: 'Booking cancelled', body: `You didn't confirm the new time for ${q(title)}, so your place was released` },
    refund_confirmed: { title: 'Refund received', body: `Your guest confirmed the refund for ${q(title)}` },
    strike_host: { title: 'DentPass', body: 'A late cancellation was recorded. 2 in 90 days pauses posting' },
    paused_host: { title: 'DentPass', body: 'Posting is paused because of late cancellations' },
    strike_guest: { title: 'DentPass', body: 'A late cancellation was recorded. 3 in 90 days pauses booking' },
    paused_guest: { title: 'DentPass', body: 'Booking is paused because of late cancellations' },
    member_strike: { title: 'DentPass', body: 'A member has a late cancellation' },
    pause_lifted: { title: 'DentPass', body: 'Your pause was lifted' },
    booking_accepted_pay: { title: 'Request accepted', body: `Pay in the app to confirm your place in ${q(title)}` },
    payment_received: { title: 'Payment received', body: `DentPass is holding your payment for ${q(title)}` },
    payment_missed: { title: 'Time to pay passed', body: `You didn't pay for ${q(title)} in time, so the place was released` },
    checked_in: { title: 'Checked in', body: `You're checked in for ${q(title)}` },
    payment_released: { title: 'Payment released', body: `The payment for ${q(title)} is released to you` },
    payout_sent: { title: 'Payout sent', body: `DentPass sent your payout for ${q(title)}` },
    payment_disputed: { title: 'Problem reported', body: `A guest reported a problem with ${q(title)}. Give your side` },
    dispute_closed: { title: 'Problem decided', body: `DentPass decided the problem on ${q(title)}` },
    refund_coming: { title: 'Refund on its way', body: `A refund for ${q(title)} is on its way` },
    refund_sent: { title: 'Refund sent', body: `Your refund for ${q(title)} was sent` },
    payout_details_changed: { title: 'DentPass', body: "Your InstaPay changed. If this wasn't you, contact us now" },
    dispute_opened: { title: 'Problem to decide', body: title },
    dispute_reply: { title: 'Host replied to a problem', body: title },
    refund_to_send: { title: 'Refund to send', body: title },
    payout_to_send: { title: 'Payout to send', body: title },
    payment_problem: { title: 'Payment mismatch', body: 'Check the Money tab' },
  };
  const table = lang === 'en' ? en : ar;
  return table[type] ?? { title: 'DentPass', body: title };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method === 'GET') {
    return Response.json({ publicKey }, { headers: cors });
  }
  if (!publicKey || !privateKey) return new Response('push keys not set', { status: 503, headers: cors });

  let id = '';
  try {
    id = String((await req.json()).notification_id ?? '');
  } catch {
    return new Response('bad request', { status: 400, headers: cors });
  }

  // Claim the notification: only new (last 10 minutes) and not yet sent
  const since = new Date(Date.now() - 10 * 60 * 1000).toISOString();
  const { data: n } = await db
    .from('notifications')
    .update({ pushed_at: new Date().toISOString() })
    .eq('id', id)
    .is('pushed_at', null)
    .gte('created_at', since)
    .select('id, user_id, type, slot_title')
    .maybeSingle();
  if (!n) return new Response('nothing to send', { headers: cors });

  const { data: profile } = await db.from('profiles').select('lang').eq('id', n.user_id).maybeSingle();
  const text = message(n.type, n.slot_title ?? '', profile?.lang === 'en' ? 'en' : 'ar');
  const payload = JSON.stringify({ ...text, tag: n.type, url: './' });

  const { data: devices } = await db.from('push_subscriptions').select('id, endpoint, p256dh, auth').eq('user_id', n.user_id);
  let delivered = 0;
  for (const d of devices ?? []) {
    try {
      await webpush.sendNotification({ endpoint: d.endpoint, keys: { p256dh: d.p256dh, auth: d.auth } }, payload, {
        TTL: 24 * 60 * 60,
        urgency: 'high',
      });
      delivered++;
      await db.from('push_subscriptions').update({ last_used_at: new Date().toISOString() }).eq('id', d.id);
    } catch (e) {
      const status = (e as { statusCode?: number }).statusCode;
      // The phone unsubscribed or the app was removed: forget this device
      if (status === 404 || status === 410) await db.from('push_subscriptions').delete().eq('id', d.id);
    }
  }
  return Response.json({ delivered }, { headers: cors });
});
