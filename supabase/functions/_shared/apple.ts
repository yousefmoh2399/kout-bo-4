// التحقق من مشتريات أبل في السيرفر:
//  1) StoreKit 2: توقيع JWS يُتحقق منه بسلسلة شهادات أبل حتى Apple Root CA G3 (بدون أي مفاتيح).
//  2) App Store Server API (اختياري لكن مستحسن): استعلام مباشر من أبل برقم العملية.
//     APPLE_IAP_ISSUER_ID, APPLE_IAP_KEY_ID, APPLE_IAP_PRIVATE_KEY (محتوى ملف .p8)
//  3) StoreKit 1 (إيصال base64): verifyReceipt مع تحويل تلقائي للـ Sandbox (لمراجعة أبل).
import * as x509 from "npm:@peculiar/x509@1.12.3";
import {
  CompactSign,
  compactVerify,
  decodeProtectedHeader,
  importPKCS8,
  importX509,
  SignJWT,
} from "npm:jose@5.9.6";
import { AppError, fetchWithTimeout } from "./common.ts";

x509.cryptoProvider.set(crypto);

export const BUNDLE_ID = Deno.env.get("APPLE_BUNDLE_ID") ??
  "com.faisal.koutbo4";
const ROOT_URL =
  "https://www.apple.com/certificateauthority/AppleRootCA-G3.cer";
// SHA-256 لشهادة Apple Root CA - G3 (تُستخدم إذا تعذر تنزيلها)
const ROOT_G3_SHA256 =
  "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";

let rootCache: Uint8Array | null = null;

const hex = (b: ArrayBuffer) =>
  [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");

async function isTrustedRoot(der: Uint8Array): Promise<boolean> {
  const fp = hex(await crypto.subtle.digest("SHA-256", der as BufferSource));
  if (fp === ROOT_G3_SHA256) return true;
  if (!rootCache) {
    try {
      const r = await fetchWithTimeout(ROOT_URL, {}, 8000);
      if (r.ok) rootCache = new Uint8Array(await r.arrayBuffer());
    } catch (_) { /* ignore */ }
  }
  if (!rootCache || rootCache.length !== der.length) return false;
  return rootCache.every((v, i) => v === der[i]);
}

export async function appleRootFingerprint(): Promise<
  { pinned: string; fetched: string | null }
> {
  rootCache = null;
  await isTrustedRoot(new Uint8Array([0]));
  return {
    pinned: ROOT_G3_SHA256,
    fetched: rootCache
      ? hex(await crypto.subtle.digest("SHA-256", rootCache as BufferSource))
      : null,
  };
}

function b64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export const looksLikeJws = (s: string | null | undefined) =>
  !!s && /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(s.trim());

/** يتحقق من توقيع أبل (JWS) وسلسلة الشهادات ويرجع البيانات الموثوقة. */
// deno-lint-ignore no-explicit-any
export async function verifyAppleJws(
  jws: string,
  trust: (der: Uint8Array) => Promise<boolean> = isTrustedRoot,
  // deno-lint-ignore no-explicit-any
): Promise<any> {
  const header = decodeProtectedHeader(jws);
  const x5c = header.x5c;
  if (header.alg !== "ES256" || !Array.isArray(x5c) || x5c.length < 3) {
    throw new AppError("invalid_signature", 400, "bad JWS header", true);
  }
  const ders = x5c.map(b64ToBytes);
  const [leaf, inter, root] = ders.map((d) =>
    new x509.X509Certificate(new Uint8Array(d))
  );
  if (!(await trust(ders[2]))) {
    throw new AppError("untrusted_root", 400, "not signed by Apple", true);
  }

  const leafOk = await leaf.verify({ publicKey: inter, signatureOnly: true });
  const interOk = await inter.verify({ publicKey: root, signatureOnly: true });
  if (!leafOk || !interOk) {
    throw new AppError(
      "invalid_signature",
      400,
      "broken certificate chain",
      true,
    );
  }
  if (
    !leaf.getExtension("1.2.840.113635.100.6.11.1") ||
    !inter.getExtension("1.2.840.113635.100.6.2.1")
  ) {
    throw new AppError("invalid_signature", 400, "missing Apple OIDs", true);
  }

  const key = await importX509(leaf.toString("pem"), "ES256");
  const { payload } = await compactVerify(jws, key);
  const data = JSON.parse(new TextDecoder().decode(payload));

  // صلاحية الشهادات وقت توقيع العملية (أبل تدوّر الشهادات)
  const at = new Date(
    typeof data.signedDate === "number" ? data.signedDate : Date.now(),
  );
  for (const c of [leaf, inter, root]) {
    if (at < c.notBefore || at > c.notAfter) {
      throw new AppError("expired_certificate", 400, "cert expired", true);
    }
  }
  return data;
}

export interface AppleTx {
  transactionId: string;
  originalTransactionId: string | null;
  productId: string;
  bundleId: string;
  environment: string;
  appAccountToken: string | null;
  revoked: boolean;
  revocationDate: number | null;
  purchaseDate: string | null;
  price: number | null;
  currency: string | null;
  storefront: string | null;
}

// deno-lint-ignore no-explicit-any
function fromJwsPayload(p: any): AppleTx {
  return {
    transactionId: String(p.transactionId),
    originalTransactionId: p.originalTransactionId
      ? String(p.originalTransactionId)
      : null,
    productId: String(p.productId),
    bundleId: String(p.bundleId),
    environment: String(p.environment ?? ""),
    appAccountToken: p.appAccountToken
      ? String(p.appAccountToken).toLowerCase()
      : null,
    revoked: !!p.revocationDate,
    revocationDate: Number.isSafeInteger(p.revocationDate)
      ? p.revocationDate
      : null,
    purchaseDate: p.purchaseDate
      ? new Date(p.purchaseDate).toISOString()
      : null,
    price: typeof p.price === "number" ? p.price / 1000 : null,
    currency: p.currency ?? null,
    storefront: p.storefront ?? null,
  };
}

// ---------------- App Store Server API (اختياري) ----------------
export const hasServerApi = () =>
  !!(Deno.env.get("APPLE_IAP_ISSUER_ID") && Deno.env.get("APPLE_IAP_KEY_ID") &&
    Deno.env.get("APPLE_IAP_PRIVATE_KEY"));

async function serverApiJwt(): Promise<string> {
  const pem = Deno.env.get("APPLE_IAP_PRIVATE_KEY")!.replace(/\\n/g, "\n")
    .trim();
  const key = await importPKCS8(pem, "ES256");
  return await new SignJWT({ bid: BUNDLE_ID })
    .setProtectedHeader({
      alg: "ES256",
      kid: Deno.env.get("APPLE_IAP_KEY_ID")!,
      typ: "JWT",
    })
    .setIssuer(Deno.env.get("APPLE_IAP_ISSUER_ID")!)
    .setIssuedAt()
    .setExpirationTime("10m")
    .setAudience("appstoreconnect-v1")
    .sign(key);
}

export async function lookupTransaction(
  transactionId: string,
): Promise<AppleTx | null> {
  if (!hasServerApi()) return null;
  const jwt = await serverApiJwt();
  for (
    const host of [
      "https://api.storekit.itunes.apple.com",
      "https://api.storekit-sandbox.itunes.apple.com",
    ]
  ) {
    const r = await fetchWithTimeout(
      `${host}/inApps/v1/transactions/${encodeURIComponent(transactionId)}`,
      {
        headers: { Authorization: `Bearer ${jwt}` },
      },
    );
    if (r.status === 404) continue;
    if (!r.ok) {
      throw new AppError(
        "apple_api_error",
        502,
        `App Store Server API ${r.status}`,
      );
    }
    const j = await r.json();
    const signed = await verifyAppleJws(j.signedTransactionInfo);
    if (signed.type !== "Consumable" || signed.quantity !== 1) {
      throw new AppError("unsupported_purchase", 400);
    }
    return fromJwsPayload(signed);
  }
  throw new AppError(
    "transaction_not_found",
    400,
    "Apple has no such transaction",
    true,
  );
}

// ---------------- StoreKit 1 receipt ----------------
async function verifyReceipt(
  receipt: string,
  transactionId: string | null,
  productId: string,
): Promise<AppleTx> {
  const body = JSON.stringify({
    "receipt-data": receipt,
    password: Deno.env.get("APPLE_SHARED_SECRET") ?? undefined,
    "exclude-old-transactions": false,
  });
  let env = "Production";
  let r = await fetchWithTimeout("https://buy.itunes.apple.com/verifyReceipt", {
    method: "POST",
    body,
  });
  let j = await r.json();
  if (j.status === 21007) {
    env = "Sandbox";
    r = await fetchWithTimeout(
      "https://sandbox.itunes.apple.com/verifyReceipt",
      { method: "POST", body },
    );
    j = await r.json();
  }
  if (j.status !== 0) {
    throw new AppError(
      "invalid_receipt",
      400,
      `receipt status ${j.status}`,
      j.status !== 21005,
    );
  }
  const items: Array<Record<string, string>> = j.receipt?.in_app ?? [];
  const it = items.find((
    x,
  ) => (transactionId
    ? x.transaction_id === transactionId
    : x.product_id === productId)
  );
  if (!it) {
    throw new AppError(
      "transaction_not_found",
      400,
      "transaction not in receipt",
      true,
    );
  }
  return {
    transactionId: String(it.transaction_id),
    originalTransactionId: it.original_transaction_id ?? null,
    productId: String(it.product_id),
    bundleId: String(j.receipt?.bundle_id ?? ""),
    environment: env,
    appAccountToken: null,
    revoked: !!it.cancellation_date,
    revocationDate: it.cancellation_date_ms
      ? Number(it.cancellation_date_ms)
      : null,
    purchaseDate: it.purchase_date_ms
      ? new Date(Number(it.purchase_date_ms)).toISOString()
      : null,
    price: null,
    currency: null,
    storefront: null,
  };
}

/** المدخل الموحد: يقبل JWS (StoreKit 2) أو إيصال (StoreKit 1) أو رقم العملية فقط. */
export async function verifyApplePurchase(input: {
  verificationData?: string | null;
  transactionId?: string | null;
  productId: string;
}): Promise<AppleTx> {
  const data = (input.verificationData ?? "").trim();
  let tx: AppleTx | null = null;
  if (looksLikeJws(data)) {
    const signed = await verifyAppleJws(data);
    if (signed.type !== "Consumable" || signed.quantity !== 1) {
      throw new AppError("unsupported_purchase", 400);
    }
    tx = fromJwsPayload(signed);
    if (hasServerApi()) tx = await lookupTransaction(tx.transactionId);
  } else if (input.transactionId && hasServerApi()) {
    tx = await lookupTransaction(input.transactionId);
  } else if (data.length > 100) {
    tx = await verifyReceipt(
      data,
      input.transactionId ?? null,
      input.productId,
    );
  }
  if (!tx) {
    throw new AppError(
      "missing_verification",
      400,
      "no verification data",
      true,
    );
  }
  if (tx.bundleId !== BUNDLE_ID) {
    throw new AppError("bundle_mismatch", 400, `bundle ${tx.bundleId}`, true);
  }
  if (
    !["Production", "Sandbox"].includes(tx.environment) ||
    !/^\d+$/.test(tx.transactionId) || tx.productId !== input.productId
  ) {
    throw new AppError("transaction_mismatch", 400);
  }
  if (input.transactionId && tx.transactionId !== String(input.transactionId)) {
    throw new AppError(
      "transaction_mismatch",
      400,
      "transaction id mismatch",
      true,
    );
  }
  return tx;
}

/** فحص ذاتي: يبني سلسلة شهادات تجريبية ويتأكد أن التحقق يقبل الصحيح ويرفض المزوّر. */
export async function selfTestChain(): Promise<Record<string, unknown>> {
  const alg = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
  const now = new Date(Date.now() - 3600_000),
    later = new Date(Date.now() + 86400_000);
  const rk = await crypto.subtle.generateKey(alg, true, [
    "sign",
    "verify",
  ]) as CryptoKeyPair;
  const ik = await crypto.subtle.generateKey(alg, true, [
    "sign",
    "verify",
  ]) as CryptoKeyPair;
  const lk = await crypto.subtle.generateKey(alg, true, [
    "sign",
    "verify",
  ]) as CryptoKeyPair;
  const root = await x509.X509CertificateGenerator.createSelfSigned({
    serialNumber: "01",
    name: "CN=Test Root",
    notBefore: now,
    notAfter: later,
    keys: rk,
    signingAlgorithm: alg,
  });
  const inter = await x509.X509CertificateGenerator.create({
    serialNumber: "02",
    subject: "CN=Test Inter",
    issuer: root.subject,
    notBefore: now,
    notAfter: later,
    publicKey: ik.publicKey,
    signingKey: rk.privateKey,
    signingAlgorithm: alg,
    extensions: [
      new x509.Extension(
        "1.2.840.113635.100.6.2.1",
        false,
        new Uint8Array([5, 0]),
      ),
    ],
  });
  const leaf = await x509.X509CertificateGenerator.create({
    serialNumber: "03",
    subject: "CN=Test Leaf",
    issuer: inter.subject,
    notBefore: now,
    notAfter: later,
    publicKey: lk.publicKey,
    signingKey: ik.privateKey,
    signingAlgorithm: alg,
    extensions: [
      new x509.Extension(
        "1.2.840.113635.100.6.11.1",
        false,
        new Uint8Array([5, 0]),
      ),
    ],
  });
  const b64 = (c: { rawData: ArrayBuffer }) =>
    btoa(String.fromCharCode(...new Uint8Array(c.rawData)));
  const payload = new TextEncoder().encode(
    JSON.stringify({
      transactionId: "T1",
      productId: "p",
      bundleId: BUNDLE_ID,
      signedDate: Date.now(),
    }),
  );
  const jws = await new CompactSign(payload)
    .setProtectedHeader({
      alg: "ES256",
      x5c: [b64(leaf), b64(inter), b64(root)],
    })
    .sign(lk.privateKey);
  const rootDer = new Uint8Array(root.rawData);
  const trustTest = async (d: Uint8Array) =>
    d.length === rootDer.length && d.every((v, i) => v === rootDer[i]);
  const out: Record<string, unknown> = {};
  try {
    out.valid = (await verifyAppleJws(jws, trustTest)).transactionId === "T1";
  } catch (e) {
    out.valid = String(e);
  }
  try {
    await verifyAppleJws(jws);
    out.rejects_non_apple_root = false;
  } catch (e) {
    out.rejects_non_apple_root = (e as AppError).code;
  }
  const parts = jws.split(".");
  const tampered = parts[0] + "." +
    btoa(JSON.stringify({ transactionId: "HACK", bundleId: BUNDLE_ID }))
      .replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_") +
    "." + parts[2];
  try {
    await verifyAppleJws(tampered, trustTest);
    out.rejects_tampered = false;
  } catch (e) {
    out.rejects_tampered = (e as Error).name || "rejected";
  }
  return out;
}
