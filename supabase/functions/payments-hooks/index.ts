// نقاط الاستقبال من خارج التطبيق (بدون JWT) — كل شيء يُتحقق منه مباشرة من المصدر:
//   GET  ?type=mf_return&ref=<payment_id>&paymentId=...   ← رجوع العميل من صفحة ماي فاتورة
//   POST ?type=mf_webhook                                   ← Webhook ماي فاتورة (نعيد الاستعلام من API)
//   POST ?type=apple                                        ← App Store Server Notifications V2 (Refund/Revoke)
//   POST ?type=reconcile  + header x-cron-token             ← مطابقة دورية للفواتير المعلقة
//   POST ?type=selftest   + header x-cron-token             ← فحص الإعدادات
import {
  admin,
  AppError,
  corsHeaders,
  errorResponse,
  json,
} from "../_shared/common.ts";
import { syncMfPayment } from "../_shared/mf_sync.ts";
import { getStatus, isMfConfigured, mfEnv } from "../_shared/myfatoorah.ts";
import {
  appleRootFingerprint,
  BUNDLE_ID,
  hasServerApi,
  selfTestChain,
  verifyAppleJws,
} from "../_shared/apple.ts";

const text = (msg: string, status = 200) =>
  new Response(msg, {
    status,
    headers: { "Content-Type": "text/plain; charset=utf-8" },
  });

async function checkCron(req: Request) {
  const { data } = await admin.rpc("internal_cron_token");
  const got = req.headers.get("x-cron-token") ?? "";
  if (!data || got.length < 32 || got !== data) {
    throw new AppError("forbidden", 403);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const url = new URL(req.url);
  const type = url.searchParams.get("type") ?? "";
  if (req.method !== (type === "mf_return" ? "GET" : "POST")) {
    return text("method not allowed", 405);
  }
  try {
    switch (type) {
      case "mf_return":
        return await mfReturn(url);
      case "mf_webhook":
        return await mfWebhook(req);
      case "apple":
        return await appleNotification(req);
      case "reconcile":
        await checkCron(req);
        return json(await reconcile());
      case "selftest":
        await checkCron(req);
        return json({
          ok: true,
          myfatoorah_configured: isMfConfigured(),
          myfatoorah_env: mfEnv(),
          apple_server_api: hasServerApi(),
          bundle_id: BUNDLE_ID,
          apple_root: await appleRootFingerprint(),
          apple_chain_check: await selfTestChain(),
        });
      default:
        return text("not found", 404);
    }
  } catch (e) {
    if (type === "mf_return") {
      return text(
        "تعذر التحقق من الدفع الآن. ارجع للتطبيق — سيتم تحديث رصيدك تلقائياً عند تأكيد البوابة.",
      );
    }
    return errorResponse(e);
  }
});

async function mfReturn(url: URL) {
  const ref = url.searchParams.get("ref");
  const mfPaymentId = url.searchParams.get("paymentId") ??
    url.searchParams.get("PaymentId");
  let paymentRowId = ref;
  if (!paymentRowId && mfPaymentId) {
    const st = await getStatus(mfPaymentId, "PaymentId");
    paymentRowId = st.customerReference;
  }
  if (!paymentRowId || !/^[0-9a-f-]{36}$/i.test(paymentRowId)) {
    return text("رابط غير صالح", 400);
  }
  const r = await syncMfPayment(paymentRowId);
  if (r.status === "paid") {
    return text(
      `✅ تم الدفع بنجاح وأُضيفت ${r.coins} نقطة لرصيدك.\n\nارجع إلى تطبيق كوت بو ٤ الآن.`,
    );
  }
  return text(
    "حالة الدفع قيد المراجعة. ارجع إلى المتجر وحدّث الرصيد قبل تكرار المحاولة.",
  );
}

async function verifyMfSignature(
  req: Request,
  fields: Record<string, unknown>,
): Promise<void> {
  const secret = Deno.env.get("MYFATOORAH_WEBHOOK_SECRET");
  const encoded = req.headers.get("myfatoorah-signature");
  if (!secret || !encoded) throw new AppError("invalid_webhook_signature", 403);
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const message = Object.entries(fields).map(([k, v]) => `${k}=${v ?? ""}`)
    .join(",");
  const signature = Uint8Array.from(
    atob(encoded),
    (byte) => byte.charCodeAt(0),
  );
  if (
    !await crypto.subtle.verify("HMAC", key, signature, encoder.encode(message))
  ) {
    throw new AppError("invalid_webhook_signature", 403);
  }
}

async function mfWebhook(req: Request) {
  const body = await req.json();
  const d = body?.Data;
  const code = Number(body?.Event?.Code);
  if (code === 2) {
    const refundId = String(d?.Refund?.Id ?? "");
    const invoiceId = String(d?.ReferencedInvoice?.Id ?? "");
    const status = String(d?.Refund?.Status ?? "");
    const value = String(d?.Amount?.ValueInBaseCurrency ?? "");
    await verifyMfSignature(req, {
      "Refund.Id": refundId,
      "Refund.Status": status,
      "Amount.ValueInBaseCurrency": value,
      "ReferencedInvoice.Id": invoiceId,
    });
    if (status !== "REFUNDED") return json({ ok: true, ignored: true });
    if (
      !/^\d+$/.test(refundId) || !/^\d+$/.test(invoiceId) ||
      !/^\d+(\.\d{1,3})?$/.test(value) || Number(value) <= 0
    ) {
      throw new AppError("invalid_refund", 400);
    }
    const { data: row, error } = await admin.from("payments").select(
      "id,status",
    )
      .eq("provider", "myfatoorah").eq("environment", mfEnv())
      .eq("provider_ref", invoiceId).maybeSingle();
    if (error) throw new AppError("db_error", 500);
    if (!row) return json({ ok: true, ignored: true });
    if (row.status !== "paid" && row.status !== "refunded") {
      await syncMfPayment(row.id);
    }
    const { error: refundError } = await admin.rpc("apply_myfatoorah_refund", {
      p_payment_id: row.id,
      p_refund_id: refundId,
      p_amount: Number(value),
    });
    if (refundError) throw new AppError("refund_failed", 502);
    return json({ ok: true });
  }
  if (code !== 1) return json({ ok: true, ignored: true });
  const invoiceId = String(d?.Invoice?.Id ?? "");
  if (Deno.env.get("MYFATOORAH_WEBHOOK_SECRET")) {
    await verifyMfSignature(req, {
      "Invoice.Id": invoiceId,
      "Invoice.Status": d?.Invoice?.Status,
      "Transaction.Status": d?.Transaction?.Status,
      "Transaction.PaymentId": d?.Transaction?.PaymentId,
      "Invoice.ExternalIdentifier": d?.Invoice?.ExternalIdentifier,
    });
  }
  if (!/^\d+$/.test(invoiceId)) throw new AppError("invalid_invoice", 400);
  const { data: row, error } = await admin.from("payments").select("id")
    .eq("provider", "myfatoorah").eq("environment", mfEnv())
    .eq("provider_ref", invoiceId).maybeSingle();
  if (error) throw new AppError("db_error", 500);
  if (!row) return json({ ok: true, ignored: true });
  const status = await syncMfPayment(row.id);
  return json({ ok: true, status: status.status });
}

async function appleNotification(req: Request) {
  const body = await req.json();
  if (typeof body?.signedPayload !== "string") {
    return json({ ok: false, error: "missing_signed_payload" }, 400);
  }
  const notice = await verifyAppleJws(body.signedPayload);
  const type = String(notice.notificationType ?? "");
  const data = notice.data;
  if (
    !["REFUND", "REVOKE", "REFUND_REVERSED"].includes(type) ||
    data?.bundleId !== BUNDLE_ID || !data.signedTransactionInfo
  ) {
    return json({ ok: true, ignored: true });
  }
  const tx = await verifyAppleJws(data.signedTransactionInfo);
  if (
    tx.bundleId !== BUNDLE_ID || tx.environment !== data.environment ||
    !["Production", "Sandbox"].includes(tx.environment) ||
    !/^\d+$/.test(String(tx.transactionId)) ||
    !Number.isSafeInteger(notice.signedDate)
  ) {
    throw new AppError("invalid_apple_notification", 400);
  }
  const { error } = await admin.rpc("apply_apple_payment_event", {
    p_transaction_id: String(tx.transactionId),
    p_environment: tx.environment,
    p_signed_at: notice.signedDate,
    p_revoked: type !== "REFUND_REVERSED",
  });
  if (error) throw new AppError("apple_event_failed", 502);
  return json({ ok: true, type });
}

async function reconcile() {
  const now = Date.now();
  const { data: rows, error } = await admin.from("payments").select("id")
    .eq("provider", "myfatoorah").in("status", ["pending", "failed"])
    .not("provider_ref", "is", null)
    .lt("created_at", new Date(now - 2 * 60 * 1000).toISOString())
    .gt("created_at", new Date(now - 4 * 24 * 3600 * 1000).toISOString())
    .order("updated_at", { ascending: true })
    .limit(40);
  if (error) throw new AppError("db_error", 500);
  let paid = 0, checked = 0, errors = 0;
  for (const r of rows ?? []) {
    try {
      const s = await syncMfPayment(r.id);
      checked++;
      if (s.status === "paid") paid++;
    } catch (_) {
      errors++;
    }
  }
  // الفواتير المعلقة جداً → منتهية
  await admin.from("payments").update({
    status: "expired",
    updated_at: new Date().toISOString(),
  })
    .eq("provider", "myfatoorah").eq("status", "pending").lt(
      "created_at",
      new Date(now - 4 * 24 * 3600 * 1000).toISOString(),
    );
  return { ok: true, checked, paid, errors };
}
