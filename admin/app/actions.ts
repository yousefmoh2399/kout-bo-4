"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { createHash, randomBytes } from "node:crypto";
import { authClient, config, member, owner } from "@/lib/session";

export type Feedback = { message?: string; ok?: boolean; secret?: string; factor?: string; inviteCode?: string };

export async function login(_: Feedback, form: FormData): Promise<Feedback> {
  if (!config()) return { message: "إعدادات الاتصال بقاعدة البيانات غير مكتملة." };
  const email = String(form.get("email") ?? "").trim();
  const password = String(form.get("password") ?? "");
  const code = String(form.get("activationCode") ?? "").trim().toLowerCase();
  if (email.length > 254 || !email.includes("@") || !password || password.length > 256) {
    return { message: "تحقق من البريد وكلمة المرور." };
  }
  const client = await authClient();
  const result = await client.auth.signInWithPassword({ email, password });
  if (result.error) return { message: "تعذر تسجيل الدخول. تحقق من بيانات الحساب." };
  if (code) {
    const claim = /^[0-9a-f]{48}$/.test(code)
      ? await client.rpc("kout_dashboard_claim_enrollment", { p_code: code })
      : null;
    if (claim?.data !== true) {
      await client.auth.signOut({ scope: "local" });
      return { message: "رمز التفعيل غير صالح لهذا الحساب أو انتهت صلاحيته." };
    }
  }
  const access = await client.rpc("kout_dashboard_membership");
  if (access.error || access.data !== true) {
    await client.auth.signOut({ scope: "local" });
    return { message: "هذا الحساب لا يملك صلاحية إدارة اللعبة." };
  }
  redirect("/verify");
}

export async function logout() {
  if (config()) {
    const client = await authClient();
    await client.auth.signOut({ scope: "local" });
  }
  redirect("/login");
}

export async function enroll(): Promise<Feedback> {
  const { client } = await member(false);
  const factors = await client.auth.mfa.listFactors();
  if (factors.error || factors.data.totp.length) return { message: "حدّث الصفحة واستخدم تطبيق المصادقة المرتبط." };
  for (const factor of factors.data.all) {
    if (factor.factor_type === "totp" && factor.status === "unverified") {
      const result = await client.auth.mfa.unenroll({ factorId: factor.id });
      if (result.error) return { message: "تعذر إكمال إعداد المصادقة." };
    }
  }
  const { data, error } = await client.auth.mfa.enroll({ factorType: "totp", issuer: "Kout Bo 4 Admin" });
  if (error || !data) return { message: "تعذر بدء إعداد المصادقة." };
  return { secret: data.totp.secret, factor: data.id };
}

export async function verify(_: Feedback, form: FormData): Promise<Feedback> {
  const { client } = await member(false);
  const factorId = String(form.get("factor") ?? "");
  const code = String(form.get("code") ?? "").trim().replace(/[٠-٩]/g, char => String(char.charCodeAt(0) - 1632));
  if (!/^[a-f0-9-]{36}$/i.test(factorId) || !/^\d{6}$/.test(code)) {
    return { message: "أدخل رمز المصادقة المكوّن من ستة أرقام." };
  }
  const result = await client.auth.mfa.challengeAndVerify({ factorId, code });
  if (result.error) return { message: "تعذر التحقق. استخدم آخر رمز في تطبيق المصادقة." };
  redirect("/");
}

export async function saveNote(_: Feedback, form: FormData): Promise<Feedback> {
  const { client } = await member();
  const kind = String(form.get("kind") ?? "");
  const target = String(form.get("target") ?? "");
  const text = String(form.get("text") ?? "").trim();
  if (!["player", "payment", "room"].includes(kind) || !target || target.length > 120 ||
      text.length < 3 || text.length > 500) return { message: "اكتب ملاحظة من 3 إلى 500 حرف." };
  const result = await client.rpc("kout_add_admin_note", { p_kind: kind, p_target: target, p_text: text });
  if (result.error) return { message: "تعذر حفظ الملاحظة. تأكد من أن السجل ما زال موجوداً." };
  revalidatePath("/");
  return { ok: true, message: "اتحفظت الملاحظة في سجل الإدارة." };
}

export async function saveProduct(_: Feedback, form: FormData): Promise<Feedback> {
  const { client } = await member();
  const product = String(form.get("product") ?? "");
  const title = String(form.get("title") ?? "").trim();
  const price = String(form.get("price") ?? "");
  if (!product || product.length > 120 || title.length < 2 || title.length > 50 ||
      !/^\d{1,3}(\.\d{1,3})?$/.test(price) || Number(price) < .1 || Number(price) > 500) {
    return { message: "أدخل اسماً وسعراً صالحين بالدينار الكويتي." };
  }
  const result = await client.rpc("kout_update_catalog", {
    p_product: product, p_title: title, p_kwd_price: price,
  });
  if (result.error) return { message: "تعذر تحديث الباقة." };
  revalidatePath("/");
  return { ok: true, message: "اتحفظ اسم الباقة وسعر ماي فاتورة." };
}

export async function inviteAdmin(_: Feedback, form: FormData): Promise<Feedback> {
  const { client } = await owner();
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  if (email.length > 254 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
    return { message: "أدخل بريداً إلكترونياً صالحاً." };
  }
  const code = randomBytes(24).toString("hex");
  const hash = createHash("sha256").update(code).digest("hex");
  const result = await client.rpc("kout_dashboard_invite_admin", { p_email: email, p_hash: hash });
  if (result.error || result.data !== true) return { message: "تعذر إنشاء الدعوة. راجع صلاحيات الحساب." };
  return { inviteCode: code, ok: true, message: "اتعمل رمز تفعيل خاص بالبريد لمدة يومين. شاركه مع الشخص على الخاص." };
}

export async function revokeAdmin(_: Feedback, form: FormData): Promise<Feedback> {
  const { client } = await owner();
  const id = String(form.get("user") ?? "");
  if (!/^[a-f0-9-]{36}$/i.test(id)) return { message: "معرّف المدير غير صالح." };
  const result = await client.rpc("kout_dashboard_revoke_admin", { p_user: id });
  if (result.error || result.data !== true) return { message: "تعذر سحب الصلاحية." };
  revalidatePath("/access");
  return { ok: true, message: "اتسحبت صلاحية الإدارة." };
}
