import "server-only";
import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";

export function config() {
  const url = process.env.SUPABASE_URL;
  const key = process.env.SUPABASE_PUBLISHABLE_KEY;
  return url && key ? { url, key } : null;
}

export async function authClient() {
  const settings = config();
  if (!settings) throw new Error("Dashboard environment is missing");
  const jar = await cookies();
  return createServerClient(settings.url, settings.key, {
    cookies: {
      getAll: () => jar.getAll(),
      setAll: (values) => {
        try {
          for (const { name, value, options } of values) {
            jar.set(name, value, { ...options, httpOnly: true, sameSite: "lax", secure: process.env.NODE_ENV === "production" });
          }
        } catch {
          // The proxy refreshes cookies for Server Components.
        }
      },
    },
  });
}

export async function member(requireMfa = true) {
  if (!config()) redirect("/login");
  const client = await authClient();
  const { data, error } = await client.auth.getClaims();
  if (error || !data?.claims.sub) redirect("/login");
  const membership = await client.rpc("kout_dashboard_membership");
  if (membership.error || membership.data !== true) redirect("/login?reason=access");
  if (requireMfa && data.claims.aal !== "aal2") redirect("/verify");
  return { client, claims: data.claims };
}

export async function owner() {
  const session = await member();
  const status = await session.client.rpc("kout_dashboard_is_owner");
  if (status.error || status.data !== true) redirect("/");
  return session;
}
