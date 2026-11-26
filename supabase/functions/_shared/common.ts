// مشترك بين دوال الدفع: عميل Supabase بصلاحية السيرفر + أدوات الاستجابة والأخطاء.
import { createClient } from "npm:@supabase/supabase-js@2.49.4";

export const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

export const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

export const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-cron-token",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

/** خطأ معروف يُرجع للتطبيق برمز ثابت يمكن ترجمته لرسالة عربية. */
export class AppError extends Error {
  constructor(
    public code: string,
    public status = 400,
    message?: string,
    public permanent = false,
  ) {
    super(message ?? code);
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

export function isTestUser(id: string): boolean {
  return (Deno.env.get("PAYMENT_TEST_USER_IDS") ?? "").split(",")
    .some((value) => value.trim().toLowerCase() === id.toLowerCase());
}

export function errorResponse(e: unknown): Response {
  if (e instanceof AppError) {
    return json(
      { ok: false, error: e.code, permanent: e.permanent },
      e.status,
    );
  }
  console.error("[payments] unexpected", e);
  return json({ ok: false, error: "server_error" }, 500);
}

export interface Product {
  product_id: string;
  package_key: string;
  coins: number;
  kwd_price: number;
  usd_price: number | null;
  title: string;
  sort: number;
}

export async function listProducts(): Promise<Product[]> {
  const { data, error } = await admin
    .from("iap_products")
    .select("product_id, package_key, coins, kwd_price, usd_price, title, sort")
    .eq("active", true)
    .order("sort");
  if (error) throw new AppError("db_error", 500, error.message);
  // deno-lint-ignore no-explicit-any
  return (data ?? []).map((p: any) => ({
    ...p,
    kwd_price: Number(p.kwd_price),
  })) as Product[];
}

export async function getProduct(productId: string): Promise<Product> {
  const { data, error } = await admin
    .from("iap_products")
    .select("product_id, package_key, coins, kwd_price, usd_price, title, sort")
    .eq("product_id", productId)
    .eq("active", true)
    .maybeSingle();
  if (error) throw new AppError("db_error", 500, error.message);
  if (!data) {
    throw new AppError(
      "unknown_product",
      400,
      `unknown product ${productId}`,
      true,
    );
  }
  return { ...data, kwd_price: Number(data.kwd_price) } as Product;
}

export interface CallerUser {
  id: string;
  email: string | null;
  isAnonymous: boolean;
  name: string;
}

/** يقرأ المستخدم من توكن الجلسة ويتحقق منه عند Supabase Auth. */
export async function requireUser(req: Request): Promise<CallerUser> {
  const auth = req.headers.get("Authorization") ?? "";
  const token = auth.replace(/^Bearer\s+/i, "").trim();
  if (!token) throw new AppError("not_authenticated", 401);
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data?.user) throw new AppError("not_authenticated", 401);
  const u = data.user;
  const meta = (u.user_metadata ?? {}) as Record<string, unknown>;
  const name = typeof meta.display_name === "string" && meta.display_name.trim()
    ? meta.display_name.trim()
    : (u.email?.split("@")[0] ?? "لاعب");
  return {
    id: u.id,
    email: u.email ?? null,
    isAnonymous: u.is_anonymous ?? false,
    name,
  };
}

export async function creditPayment(
  paymentId: string,
  method?: string | null,
  raw?: unknown,
) {
  const { data, error } = await admin.rpc("credit_payment", {
    p_payment_id: paymentId,
    p_method: method ?? null,
    p_raw: raw ?? null,
  });
  if (error) throw new AppError("credit_failed", 500, error.message);
  return Number(data ?? 0);
}

export async function refundPayment(paymentId: string, reason: string) {
  const { data, error } = await admin.rpc("refund_payment", {
    p_payment_id: paymentId,
    p_reason: reason,
  });
  if (error) throw new AppError("refund_failed", 500, error.message);
  return Number(data ?? 0);
}

export async function balanceOf(userId: string): Promise<number> {
  const { data } = await admin.from("profiles").select("coins").eq("id", userId)
    .maybeSingle();
  return Number(data?.coins ?? 0);
}

export async function fetchWithTimeout(
  url: string,
  init: RequestInit,
  ms = 20000,
) {
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), ms);
  try {
    return await fetch(url, { ...init, signal: ctrl.signal });
  } catch (e) {
    throw new AppError("gateway_unreachable", 502, String(e));
  } finally {
    clearTimeout(t);
  }
}
