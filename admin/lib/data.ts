import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { pageSize, type Overview, type Query, type RecordRow } from "./model";

const sources = {
  players: ["profiles", "id,name,is_guest,coins,games_played,wins,created_at", "created_at", "id"],
  rooms: ["rooms", "code,status,seats,stake_points,game_ends_at,created_at", "created_at", "code"],
  payments: ["payments", "id,provider,product_id,coins,amount,currency,status,provider_ref,environment,created_at", "created_at", "id"],
  ledger: ["coin_transactions", "id,user_id,amount,type,balance_after,description,created_at", "created_at", "id"],
  catalog: ["kout_admin_packages", "product_id,title,coins,kwd_price,active,sort", "sort", "product_id"],
  matches: ["game_results", "id,player_name,room_code,game_mode,won,score_us,score_them,duration_seconds,created_at", "created_at", "id"],
  audit: ["kout_admin_audit", "id,actor_id,action,target,details,created_at", "created_at", "id"],
} as const;
const uuid = /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i;
const like = (input: string) => "%" + input.replace(/[\\%_]/g, "\\$&") + "%";

export async function readTable(client: SupabaseClient, input: Query) {
  if (input.section === "overview") return { rows: [], count: 0 };
  const [table, fields, order, identity] = sources[input.section];
  const columns: string = fields;
  let query = client.from(table).select(columns, { count: "exact" });
  if (input.filter) {
    if (input.section === "players") query = query.eq("is_guest", input.filter === "guest");
    if (input.section === "rooms") query = query.eq("status", input.filter);
    if (input.section === "matches") query = query.eq("game_mode", input.filter);
    if (input.section === "payments") query = query.eq(["apple", "myfatoorah"].includes(input.filter) ? "provider" : "status", input.filter);
  }
  const { q } = input;
  if (q) {
    switch (input.section) {
      case "players": query = uuid.test(q) ? query.eq("id", q) : query.ilike("name", like(q)); break;
      case "rooms": query = query.eq("code", q.toUpperCase()); break;
      case "payments": query = uuid.test(q) ? query.eq("id", q) : query.eq("provider_ref", q); break;
      case "ledger": if (!uuid.test(q)) return { rows: [], count: 0 }; query = query.eq("user_id", q); break;
      case "matches": query = query.eq("room_code", q.toUpperCase()); break;
      case "catalog": query = query.ilike("product_id", like(q)); break;
      case "audit": query = query.eq("target", q); break;
    }
  }
  const start = (input.page - 1) * pageSize;
  const { data, error, count } = await query.order(order, { ascending: input.section === "catalog" })
    .order(identity).range(start, start + pageSize - 1);
  if (error) throw new Error("تعذر تحميل السجلات.");
  return { rows: (data ?? []) as unknown as RecordRow[], count: count ?? 0 };
}

export async function readOverview(client: SupabaseClient): Promise<Overview> {
  const now = new Date();
  const midnight = new Date(now);
  midnight.setUTCHours(0, 0, 0, 0);
  const dates = Array.from({length: 7}, (_, i) => new Date(midnight.getTime() - (6 - i) * 86_400_000));
  const count = (table: string, field: string) => client.from(table).select(field, { count: "exact", head: true });
  const [players, rooms, pending, results, payments, series] = await Promise.all([
    count("profiles", "id"),
    count("rooms", "code").in("status", ["waiting", "playing"]),
    count("payments", "id").eq("status", "pending").in("environment", ["Production", "live"]),
    count("game_results", "id").gte("created_at", dates[0].toISOString()),
    client.from("payments").select(sources.payments[1]).order("created_at", { ascending: false }).limit(5),
    Promise.all(dates.map(date => count("payments", "id").in("environment", ["Production", "live"])
      .gte("paid_at", date.toISOString()).lt("paid_at", new Date(date.getTime() + 86_400_000).toISOString()))),
  ]);
  if ([players, rooms, pending, results, payments, ...series].some(result => result.error)) throw new Error("تعذر تحميل مؤشرات المشروع.");
  return {
    players: players.count ?? 0, rooms: rooms.count ?? 0, pending: pending.count ?? 0, results: results.count ?? 0,
    days: dates.map((date, i) => ({
      label: new Intl.DateTimeFormat("ar-KW", { weekday: "short", timeZone: "UTC" }).format(date),
      count: series[i].count ?? 0,
    })),
    payments: (payments.data ?? []) as unknown as RecordRow[],
  };
}
