// مزامنة حالة فاتورة ماي فاتورة مع سجل الدفع (تُستخدم من التطبيق والـ callback والـ webhook والـ cron).
import {
  admin,
  AppError,
  balanceOf,
  creditPayment,
  isTestUser,
} from "./common.ts";
import { getStatus, mfEnv } from "./myfatoorah.ts";

export async function syncMfPayment(paymentId: string, userId?: string) {
  let q = admin.from("payments").select("*").eq("id", paymentId).eq(
    "provider",
    "myfatoorah",
  );
  if (userId) q = q.eq("user_id", userId);
  const { data: p, error } = await q.maybeSingle();
  if (error) throw new AppError("db_error", 500);
  if (!p) throw new AppError("payment_not_found", 404);
  if (p.status === "paid" || p.status === "refunded" || !p.provider_ref) {
    return {
      ok: true,
      status: p.status,
      coins: p.coins,
      balance: await balanceOf(p.user_id),
      method: p.payment_method,
    };
  }

  if (
    p.environment !== mfEnv() ||
    (p.environment === "test" && !isTestUser(p.user_id))
  ) {
    throw new AppError("environment_mismatch", 409);
  }
  const st = await getStatus(p.provider_ref, "InvoiceId");
  if (st.state === "paid") {
    if (st.customerReference !== p.id || st.invoiceId !== p.provider_ref) {
      throw new AppError(
        "reference_mismatch",
        400,
        "invoice not linked to this payment",
        true,
      );
    }
    if (
      !Number.isFinite(st.value) || st.currency !== p.currency ||
      Math.round(st.value * 1000) !== Math.round(Number(p.amount) * 1000)
    ) {
      await admin.from("payments").update({
        error: `amount_mismatch ${st.value}`,
        updated_at: new Date().toISOString(),
      }).eq("id", p.id);
      throw new AppError(
        "amount_mismatch",
        400,
        "paid amount lower than price",
        true,
      );
    }
    await admin.from("payments").update({ provider_payment_id: st.paymentId })
      .eq("id", p.id);
    const balance = await creditPayment(p.id, st.method, st.raw);
    return {
      ok: true,
      status: "paid",
      coins: p.coins,
      balance,
      method: st.method,
    };
  }

  const ageMs = Date.now() - new Date(p.created_at).getTime();
  const newStatus = st.state === "pending" && ageMs > 3 * 24 * 3600 * 1000
    ? "expired"
    : st.state;
  await admin.from("payments").update({
    status: newStatus,
    error: st.error,
    provider_payment_id: st.paymentId ?? p.provider_payment_id,
    raw: st.raw,
    updated_at: new Date().toISOString(),
  }).eq("id", p.id).not("status", "in", "(paid,refunded)");
  return {
    ok: true,
    status: newStatus,
    coins: p.coins,
    balance: await balanceOf(p.user_id),
    error: st.error,
  };
}
