export const sections = ["overview", "players", "rooms", "payments", "ledger", "catalog", "matches", "audit"] as const;
export type Section = typeof sections[number];
export type RecordRow = Record<string, unknown>;
export type Query = { section: Section; page: number; q: string; filter: string };

export const titles: Record<Section, string> = {
  overview: "نظرة عامة", players: "اللاعبون", rooms: "الديوانيات", payments: "المدفوعات",
  ledger: "سجل النقاط", catalog: "باقات المتجر", matches: "نتائج اللعب", audit: "سجل الإدارة",
};

export const filters: Partial<Record<Section, [string, string][]>> = {
  rooms: [["waiting", "بانتظار اللاعبين"], ["playing", "جارية"], ["finished", "منتهية"]],
  payments: [["apple", "Apple"], ["myfatoorah", "ماي فاتورة"], ["pending", "قيد التحقق"], ["paid", "مؤكدة"], ["refunded", "مستردة"], ["failed", "متعثرة"]],
  players: [["member", "أعضاء"], ["guest", "ضيوف"]],
  matches: [["online", "جماعي"], ["solo", "فردي"]],
};

export function readQuery(params: Record<string, string | string[] | undefined>): Query {
  const section = sections.find(item => item === params.section) ?? "overview";
  const page = typeof params.page === "string" && /^\d{1,4}$/.test(params.page) ? Math.max(1, Number(params.page)) : 1;
  return {
    section, page,
    q: typeof params.q === "string" ? params.q.trim().slice(0, 120) : "",
    filter: filters[section]?.find(([value]) => value === params.filter)?.[0] ?? "",
  };
}

export const pageSize = 15;
export type Overview = { players: number; rooms: number; pending: number; results: number; days: { label: string; count: number }[]; payments: RecordRow[] };

export const number = (value: unknown) => typeof value === "number" || (typeof value === "string" && value !== "" && Number.isFinite(Number(value)))
  ? new Intl.NumberFormat("ar-KW").format(Number(value)) : "—";
export const stamp = (value: unknown) => {
  if (typeof value !== "string" || Number.isNaN(Date.parse(value))) return "—";
  return new Intl.DateTimeFormat("ar-KW", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kuwait" }).format(new Date(value));
};
export const cell = (value: unknown) => typeof value === "string" || typeof value === "number" ? String(value) : "—";
