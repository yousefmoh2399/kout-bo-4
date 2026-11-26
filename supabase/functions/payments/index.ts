// دالة الدفع الرئيسية (تتطلب تسجيل الدخول).
// actions:
//   catalog                         → قائمة الباقات من قاعدة البيانات
//   mf_create   {product_id, method, platform}   → فاتورة ماي فاتورة جديدة + رابط الدفع
//   mf_status   {payment_id}        → التحقق من حالة الفاتورة والشحن إن تم الدفع
//   apple_verify {product_id, transaction_id, verification_data} → التحقق من أبل والشحن
import {
  admin,
  AppError,
  corsHeaders,
  creditPayment,
  errorResponse,
  getProduct,
  isTestUser,
  json,
  listProducts,
  requireUser,
} from "../_shared/common.ts";
import {
  createInvoice,
  isMfConfigured,
  mfEnv,
  type MfMethod,
} from "../_shared/myfatoorah.ts";
import { syncMfPayment } from "../_shared/mf_sync.ts";
import { verifyApplePurchase } from "../_shared/apple.ts";

const MF_METHODS: MfMethod[] = ["knet", "card", "applepay", "googlepay", "all"];

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  try {
    // deno-lint-ignore no-explicit-any
    const body: any = await req.json().catch(() => ({}));
    if (req.method !== "POST") {
      return json({ ok: false, error: "method_not_allowed" }, 405);
    }
    const action = String(body?.action ?? "");
    const user = await requireUser(req);

    if (action === "catalog") {
      return json({
        ok: true,
        products: await listProducts(),
        myfatoorah: isMfConfigured() &&
          (mfEnv() === "live" || isTestUser(user.id)),
        myfatoorah_env: mfEnv(),
      });
    }

    if (user.isAnonymous) throw new AppError("guest_not_allowed", 403);

    switch (action) {
      case "mf_create":
        return json(await mfCreate(user, body));
      case "mf_status":
        return json(await mfStatus(user.id, String(body.payment_id ?? "")));
      case "apple_verify":
        return json(await appleVerify(user, body));
      default:
        throw new AppError("unknown_action", 400);
    }
  } catch (e) {
    return errorResponse(e);
  }
});

// ---------------------------------------------------------------- MyFatoorah
// deno-lint-ignore no-explicit-any
async function mfCreate(
  user: {
    id: string;
    email: string | null;
    isAnonymous: boolean;
    name: string;
  },
  body: any,
) {
  if (user.isAnonymous) {
    throw new AppError("guest_not_allowed", 403, "sign in first", true);
  }
  // App Store 3.1.1: النقاط الرقمية على iOS تُباع عبر أبل فقط
  const platform = String(body.platform ?? "").toLowerCase();
  if (platform !== "android" && platform !== "web") {
    throw new AppError(
      "use_apple_iap",
      403,
      "use In-App Purchase on iOS",
      true,
    );
  }
  if (!isMfConfigured()) throw new AppError("gateway_not_configured", 503);
  if (mfEnv() === "test" && !isTestUser(user.id)) {
    throw new AppError("sandbox_account_required", 403);
  }

  const product = await getProduct(String(body.product_id ?? ""));
  const method =
    (MF_METHODS.includes(body.method) ? body.method : "knet") as MfMethod;

  // حماية من الإغراق: حد أقصى للفواتير المعلقة
  const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
  const { count, error: limitsError } = await admin.from("payments").select(
    "id",
    { count: "exact", head: true },
  )
    .eq("user_id", user.id).eq("provider", "myfatoorah").gte(
      "created_at",
      since,
    );
  if (limitsError) throw new AppError("db_error", 500);
  if ((count ?? 0) >= 15) {
    throw new AppError("too_many_attempts", 429, "try later");
  }

  const { data: pay, error } = await admin.from("payments").insert({
    user_id: user.id,
    provider: "myfatoorah",
    product_id: product.product_id,
    coins: product.coins,
    amount: product.kwd_price,
    currency: "KWD",
    status: "pending",
    environment: mfEnv(),
    payment_method: method,
  }).select("id").single();
  if (error || !pay) throw new AppError("db_error", 500, error?.message);

  try {
    const inv = await createInvoice({
      paymentId: pay.id,
      userId: user.id,
      amount: product.kwd_price,
      method,
      customerName: user.name,
      customerEmail: user.email,
      productTitle: `${product.title} - ${product.coins} نقطة`,
    });
    if (
      !/^\d+$/.test(inv.invoiceId) || new URL(inv.url).protocol !== "https:"
    ) {
      throw new AppError("gateway_error", 502);
    }
    const { error: updateError } = await admin.from("payments")
      .update({
        provider_ref: inv.invoiceId,
        updated_at: new Date().toISOString(),
      })
      .eq("id", pay.id);
    if (updateError) throw new AppError("db_error", 500);
    return {
      ok: true,
      payment_id: pay.id,
      invoice_id: inv.invoiceId,
      url: inv.url,
      coins: product.coins,
      amount: product.kwd_price,
    };
  } catch (e) {
    await admin.from("payments").update({
      status: "failed",
      error: e instanceof Error ? e.message.slice(0, 300) : String(e),
      updated_at: new Date().toISOString(),
    }).eq("id", pay.id);
    throw e;
  }
}

async function mfStatus(userId: string, paymentId: string) {
  if (!paymentId) throw new AppError("payment_not_found", 404);
  return await syncMfPayment(paymentId, userId);
}

// ---------------------------------------------------------------- Apple
// deno-lint-ignore no-explicit-any
async function appleVerify(user: { id: string }, body: any) {
  const userId = user.id;
  const tx = await verifyApplePurchase({
    verificationData: body.verification_data ?? null,
    transactionId: body.transaction_id ? String(body.transaction_id) : null,
    productId: String(body.product_id ?? ""),
  });
  if (tx.appAccountToken && tx.appAccountToken !== userId.toLowerCase()) {
    throw new AppError(
      "account_mismatch",
      409,
      "purchase made by another account",
      true,
    );
  }

  const { data: existing, error: queryError } = await admin.from("payments")
    .select("*")
    .eq("provider", "apple").eq("provider_ref", tx.transactionId).maybeSingle();

  if (queryError) throw new AppError("db_error", 500);
  if (!tx.appAccountToken && !existing) {
    throw new AppError(
      "unbound_purchase",
      409,
      "manual purchase reconciliation required",
    );
  }
  if (tx.environment === "Sandbox" && !existing && !isTestUser(userId)) {
    throw new AppError("sandbox_account_required", 403);
  }
  if (
    existing &&
    (existing.user_id !== userId || existing.environment !== tx.environment)
  ) {
    throw new AppError(
      "already_credited_other",
      409,
      "transaction belongs to another account",
      true,
    );
  }

  const product = existing ?? await getProduct(tx.productId);
  let paymentId = existing?.id as string | undefined;
  if (!paymentId) {
    const { data: ins, error } = await admin.from("payments").insert({
      user_id: userId,
      provider: "apple",
      product_id: product.product_id,
      coins: product.coins,
      amount: tx.price,
      currency: tx.currency,
      status: "pending",
      provider_ref: tx.transactionId,
      payment_method: "App Store",
      environment: tx.environment,
      raw: tx,
    }).select("id").single();
    if (error) {
      // سباق: نفس العملية وصلت مرتين بنفس اللحظة
      const { data: again } = await admin.from("payments").select("id,user_id")
        .eq("provider", "apple").eq("provider_ref", tx.transactionId)
        .maybeSingle();
      if (!again || again.user_id !== userId) {
        throw new AppError("db_error", 500, error.message);
      }
      paymentId = again.id;
    } else {
      paymentId = ins.id;
    }
  }

  if (tx.revoked && tx.revocationDate) {
    const { error } = await admin.rpc("apply_apple_payment_event", {
      p_transaction_id: tx.transactionId,
      p_environment: tx.environment,
      p_signed_at: tx.revocationDate,
      p_revoked: true,
    });
    if (error) throw new AppError("refund_failed", 502);
  }
  if (tx.revoked || existing?.status === "refunded") {
    throw new AppError("revoked", 409, "payment refunded by Apple", true);
  }

  const balance = await creditPayment(paymentId!, "App Store", tx);
  return {
    ok: true,
    status: "paid",
    coins: product.coins,
    balance,
    transaction_id: tx.transactionId,
    environment: tx.environment,
    already: existing?.status === "paid",
  };
}
