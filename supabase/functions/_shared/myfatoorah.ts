// ربط ماي فاتورة من السيرفر فقط — المفتاح السري لا يخرج أبداً للتطبيق.
// الأسرار المطلوبة (Supabase → Edge Functions → Secrets):
//   MYFATOORAH_TOKEN   مفتاح API (من بوابة ماي فاتورة)
//   MYFATOORAH_ENV     live (افتراضي) أو test
import { AppError, fetchWithTimeout, SUPABASE_URL } from "./common.ts";

export const mfEnv = () =>
  (Deno.env.get("MYFATOORAH_ENV") ?? "live").toLowerCase() === "test"
    ? "test"
    : "live";

const baseUrl = () =>
  mfEnv() === "test"
    ? "https://apitest.myfatoorah.com"
    : "https://api.myfatoorah.com";

function token(): string {
  const t = (Deno.env.get("MYFATOORAH_TOKEN") ?? "").trim();
  if (!t) {
    throw new AppError(
      "gateway_not_configured",
      503,
      "MYFATOORAH_TOKEN is not set",
    );
  }
  return t;
}

export const isMfConfigured = () =>
  (Deno.env.get("MYFATOORAH_TOKEN") ?? "").trim().length > 0;

// deno-lint-ignore no-explicit-any
async function call(path: string, body: unknown): Promise<any> {
  const res = await fetchWithTimeout(`${baseUrl()}${path}`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token()}`,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  // deno-lint-ignore no-explicit-any
  let j: any = null;
  try {
    j = JSON.parse(text);
  } catch {
    throw new AppError(
      "gateway_error",
      502,
      `MyFatoorah HTTP ${res.status}: ${text.slice(0, 200)}`,
    );
  }
  if (res.status === 401) {
    throw new AppError("gateway_auth_failed", 502, "MyFatoorah token rejected");
  }
  if (!res.ok || j?.IsSuccess !== true) {
    const v = Array.isArray(j?.ValidationErrors)
      ? j.ValidationErrors.map((e: { Error?: string }) => e?.Error).filter(
        Boolean,
      ).join(" - ")
      : "";
    throw new AppError(
      "gateway_error",
      502,
      v || j?.Message || `MyFatoorah error (${res.status})`,
    );
  }
  return j.Data;
}

export type MfMethod = "knet" | "card" | "applepay" | "googlepay" | "all";

const METHOD_CODES: Record<Exclude<MfMethod, "all">, string[]> = {
  knet: ["kn"],
  card: ["vm", "vms", "md", "mc", "v", "m"],
  applepay: ["ap"],
  googlepay: ["gp"],
};

export interface CreatedInvoice {
  invoiceId: string;
  url: string;
  methodName: string;
}

export async function createInvoice(opts: {
  paymentId: string;
  userId: string;
  amount: number;
  method: MfMethod;
  customerName: string;
  customerEmail?: string | null;
  productTitle: string;
}): Promise<CreatedInvoice> {
  const callback =
    `${SUPABASE_URL}/functions/v1/payments-hooks?type=mf_return&ref=${opts.paymentId}`;
  const common: Record<string, unknown> = {
    InvoiceValue: opts.amount,
    DisplayCurrencyIso: "KWD",
    CustomerName: (opts.customerName || "لاعب كوت بو").slice(0, 40),
    CustomerReference: opts.paymentId, // نربط الفاتورة بسجل الدفع عندنا
    UserDefinedField: opts.userId,
    CallBackUrl: callback,
    ErrorUrl: callback,
    Language: "ar",
    InvoiceItems: [{
      ItemName: opts.productTitle.slice(0, 60),
      Quantity: 1,
      UnitPrice: opts.amount,
    }],
  };
  const email = (opts.customerEmail ?? "").trim();
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) common.CustomerEmail = email;

  if (opts.method === "all") {
    const d = await call("/v2/SendPayment", {
      ...common,
      NotificationOption: "LNK",
    });
    return {
      invoiceId: String(d.InvoiceId),
      url: String(d.InvoiceURL),
      methodName: "MyFatoorah",
    };
  }

  // اختيار وسيلة الدفع المفعّلة فعلياً على حسابك (المعرفات تختلف من حساب لآخر)
  const init = await call("/v2/InitiatePayment", {
    InvoiceAmount: opts.amount,
    CurrencyIso: "KWD",
  });
  const methods: Array<
    {
      PaymentMethodId: number;
      PaymentMethodCode?: string;
      PaymentMethodEn?: string;
    }
  > = init?.PaymentMethods ?? [];
  const wanted = METHOD_CODES[opts.method];
  const m = methods.find((x) =>
    wanted.includes(String(x.PaymentMethodCode ?? "").toLowerCase())
  );
  if (!m) {
    // الوسيلة غير مفعلة على الحساب → نرجع لصفحة ماي فاتورة الشاملة بدل الفشل
    const d = await call("/v2/SendPayment", {
      ...common,
      NotificationOption: "LNK",
    });
    return {
      invoiceId: String(d.InvoiceId),
      url: String(d.InvoiceURL),
      methodName: "MyFatoorah",
    };
  }
  const d = await call("/v2/ExecutePayment", {
    ...common,
    PaymentMethodId: m.PaymentMethodId,
  });
  return {
    invoiceId: String(d.InvoiceId),
    url: String(d.PaymentURL),
    methodName: m.PaymentMethodEn ?? opts.method,
  };
}

export interface MfStatus {
  state: "paid" | "pending" | "failed" | "canceled" | "expired";
  invoiceId: string;
  paymentId: string | null;
  method: string | null;
  value: number;
  currency: string | null;
  customerReference: string | null;
  error: string | null;
  // deno-lint-ignore no-explicit-any
  raw: any;
}

export async function getStatus(
  key: string,
  keyType: "InvoiceId" | "PaymentId",
): Promise<MfStatus> {
  const d = await call("/v2/GetPaymentStatus", { Key: key, KeyType: keyType });
  const tx: Array<Record<string, unknown>> =
    Array.isArray(d?.InvoiceTransactions) ? d.InvoiceTransactions : [];
  const okTx = tx.find((t) =>
    ["succss", "success"].includes(
      String(t.TransactionStatus ?? "").toLowerCase(),
    )
  );
  const lastTx = tx.length ? tx[tx.length - 1] : undefined;
  const inv = String(d?.InvoiceStatus ?? "Pending").toLowerCase();

  let state: MfStatus["state"] = "pending";
  if (inv === "paid" && okTx) state = "paid";
  else if (inv === "expired") state = "expired";
  else if (inv === "canceled" || inv === "cancelled") state = "canceled";
  else if (
    lastTx && /fail|cancel/i.test(String(lastTx.TransactionStatus ?? ""))
  ) state = "failed";

  const t = okTx ?? lastTx;
  const displayed = /^([0-9]+(?:\.[0-9]{1,3})?)\s+(KD|KWD)$/i.exec(
    String(d?.InvoiceDisplayValue ?? "").trim(),
  );
  return {
    state,
    invoiceId: String(d?.InvoiceId ?? ""),
    paymentId: t?.PaymentId ? String(t.PaymentId) : null,
    method: t?.PaymentGateway ? String(t.PaymentGateway) : null,
    value: displayed ? Number(displayed[1]) : NaN,
    currency: displayed ? "KWD" : null,
    customerReference: d?.CustomerReference
      ? String(d.CustomerReference)
      : null,
    error: lastTx?.Error ? String(lastTx.Error) : null,
    raw: {
      InvoiceId: d?.InvoiceId,
      InvoiceStatus: d?.InvoiceStatus,
      InvoiceValue: d?.InvoiceValue,
      CustomerReference: d?.CustomerReference,
      Transactions: tx.map((x) => ({
        PaymentId: x.PaymentId,
        TransactionStatus: x.TransactionStatus,
        PaymentGateway: x.PaymentGateway,
        Error: x.Error,
        TransactionDate: x.TransactionDate,
      })),
    },
  };
}
