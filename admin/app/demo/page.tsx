import { notFound } from "next/navigation";
import { Dashboard, Register, Summary } from "../dashboard";
import { readQuery, pageSize, type RecordRow } from "@/lib/model";

const created = "2026-11-25T09:25:00Z";
const samples: Record<string, RecordRow[]> = {
  players: [
    { id: "demo-player-01", name: "سالم العتيبي", coins: 750, games_played: 12, wins: 7, is_guest: false },
    { id: "demo-player-02", name: "فهد المطيري", coins: 1500, games_played: 23, wins: 15, is_guest: false },
  ],
  rooms: [
    { code: "KOUT7", status: "playing", stake_points: 500, seats: [{}, {}, {}, {}], game_ends_at: "2026-11-25T13:35:00Z" },
    { code: "KOUT8", status: "waiting", stake_points: 0, seats: [{}, {}, null, null] },
  ],
  payments: [
    { id: "demo-payment-01", provider: "apple", provider_ref: "DEMO-IAP-01", coins: 1000, amount: 2.99, currency: "USD", status: "paid", created_at: created, environment: "Sandbox" },
    { id: "demo-payment-02", provider: "myfatoorah", provider_ref: "DEMO-MF-02", coins: 500, amount: 0.5, currency: "KWD", status: "pending", created_at: created, environment: "test" },
    { id: "demo-payment-03", provider: "apple", provider_ref: "DEMO-IAP-03", coins: 5500, amount: 14.99, currency: "USD", status: "refunded", created_at: created, environment: "Sandbox" },
  ],
  ledger: [{ id: "demo-ledger", user_id: "demo-player-01", type: "room_entry", amount: -500, balance_after: 750, description: "حجز الديوانية", created_at: created }],
  catalog: [{ product_id: "com.faisal.koutbo4.coins_500", title: "صرة البداية", coins: 500, kwd_price: .5, active: true }],
  matches: [{ id: "demo-match", player_name: "سالم العتيبي", room_code: "KOUT7", game_mode: "online", won: true, score_us: 101, score_them: 89, created_at: created }],
  audit: [{ id: "demo-audit", actor_id: "demo-admin", action: "support_note", target: "KOUT7", details: { text: "تمت مراجعة حالة الغرفة." }, created_at: created }],
};

export default async function Demo({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  if (process.env.NODE_ENV !== "development" || process.env.ADMIN_DEMO !== "1") notFound();
  const input = readQuery(await searchParams);
  const matched = (samples[input.section] ?? []).filter(record => {
    const values = Object.values(record).filter(value => typeof value === "string").map(value => value.toLowerCase());
    const hasFilter = !input.filter || (input.section === "players"
      ? record.is_guest === (input.filter === "guest") : values.includes(input.filter));
    return hasFilter && (!input.q || values.some(value => value.includes(input.q.toLowerCase())));
  });
  const start = (input.page - 1) * pageSize;
  return <Dashboard input={input} demo>{input.section === "overview" ? <Summary demo data={{
    players: 1248, rooms: 18, pending: 7, results: 326,
    days: ["خميس","جمعة","سبت","أحد","اثنين","ثلاثاء","أربعاء"].map((label, i) => ({ label, count: [11,18,15,26,20,29,17][i] })),
    payments: samples.payments,
  }} /> : <Register input={input} rows={matched.slice(start, start + pageSize)} count={matched.length} demo />}</Dashboard>;
}
