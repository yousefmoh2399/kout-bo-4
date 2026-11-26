import {
  createRemoteJWKSet,
  importPKCS8,
  jwtVerify,
  SignJWT,
} from "npm:jose@5.10.0";
import {
  admin,
  AppError,
  corsHeaders,
  errorResponse,
  fetchWithTimeout,
  json,
} from "../_shared/common.ts";

const issuer = "https://appleid.apple.com";
const appleKeys = createRemoteJWKSet(new URL(`${issuer}/auth/keys`));
const bundleId = Deno.env.get("APPLE_BUNDLE_ID") || "com.faisal.koutbo4";
const teamId = Deno.env.get("APPLE_SIGN_IN_TEAM_ID") || "9SGAUMPF23";

async function revokeApple(code: string, subjects: string[]): Promise<boolean> {
  const keyId = Deno.env.get("APPLE_SIGN_IN_KEY_ID");
  const pem = Deno.env.get("APPLE_SIGN_IN_PRIVATE_KEY");
  if (!keyId || !pem || !subjects.length) return false;

  try {
    const key = await importPKCS8(pem.trim().replace(/\\n/g, "\n"), "ES256");
    const clientSecret = await new SignJWT({})
      .setProtectedHeader({ alg: "ES256", kid: keyId })
      .setIssuer(teamId)
      .setSubject(bundleId)
      .setAudience(issuer)
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(key);

    const credentials = { client_id: bundleId, client_secret: clientSecret };
    const exchange = await fetchWithTimeout(`${issuer}/auth/token`, {
      method: "POST",
      body: new URLSearchParams({
        ...credentials,
        grant_type: "authorization_code",
        code,
      }),
    });
    if (!exchange.ok) {
      console.warn(
        "Apple account deletion token exchange failed",
        exchange.status,
      );
      return false;
    }
    const tokens = await exchange.json();
    if (typeof tokens.id_token !== "string") return false;
    const { payload } = await jwtVerify(tokens.id_token, appleKeys, {
      issuer,
      audience: bundleId,
      algorithms: ["RS256"],
    });
    if (!payload.sub || !subjects.includes(payload.sub)) {
      throw new AppError("apple_account_mismatch", 409);
    }
    const refreshToken = typeof tokens.refresh_token === "string"
      ? tokens.refresh_token
      : "";
    const accessToken = typeof tokens.access_token === "string"
      ? tokens.access_token
      : "";
    const token = refreshToken || accessToken;
    if (!token) return false;
    const revoke = await fetchWithTimeout(`${issuer}/auth/revoke`, {
      method: "POST",
      body: new URLSearchParams({
        ...credentials,
        token,
        token_type_hint: refreshToken ? "refresh_token" : "access_token",
      }),
    });
    if (!revoke.ok) {
      console.warn("Apple account deletion revoke failed", revoke.status);
    }
    return revoke.ok;
  } catch (error) {
    if (error instanceof AppError && error.code === "apple_account_mismatch") {
      throw error;
    }
    console.warn(
      "Apple account deletion could not verify or revoke the authorization",
    );
    return false;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const token = req.headers.get("Authorization")?.match(/^Bearer (\S+)$/i)
      ?.[1];
    if (!token) throw new AppError("not_authenticated", 401);
    const { data: { user }, error } = await admin.auth.getUser(token);
    if (error || !user) throw new AppError("not_authenticated", 401);
    const body = await req.json().catch(() => null);
    if (body?.confirm !== true) {
      throw new AppError("confirmation_required", 400);
    }

    const apple = user.identities?.filter((identity) =>
      identity.provider === "apple"
    ) ?? [];
    const usesApple = apple.length > 0 ||
      user.app_metadata.provider === "apple" ||
      user.app_metadata.providers?.includes("apple") === true;
    const subjects = apple.map((identity) => identity.identity_data?.sub)
      .filter((subject): subject is string =>
        typeof subject === "string" && subject.length > 0
      );
    const code = body.apple_authorization_code;
    const revoked = usesApple && typeof code === "string" && code.length > 0 &&
      code.length <= 2048 && await revokeApple(code, subjects);

    const deletion = await admin.auth.admin.deleteUser(user.id);
    if (deletion.error) {
      console.error("Account deletion failed", deletion.error.code);
      throw new AppError("account_delete_failed", 502);
    }
    return json({
      ok: true,
      apple_revocation: revoked ? "revoked" : usesApple ? "manual" : "none",
    });
  } catch (error) {
    return errorResponse(error);
  }
});
