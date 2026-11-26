import Link from "next/link";
import {
  Activity, ArrowLeft, BarChart3, CircleDollarSign, Club, Coins, History,
  LayoutGrid, LogOut, Search, ShieldCheck, Store, Table2, Users, Wallet,
} from "lucide-react";
import { cell, filters, number, pageSize, sections, stamp, titles, type Overview, type Query, type RecordRow, type Section } from "@/lib/model";
import { logout } from "./actions";
import { NoteForm, ProductForm } from "./forms";

const icons = { overview: LayoutGrid, players: Users, rooms: Table2, payments: Wallet,
  ledger: Coins, catalog: Store, matches: Activity, audit: History };

function route(base: string, section: Section, query?: Query, page?: number) {
  const params = new URLSearchParams();
  if (section !== "overview") params.set("section", section);
  if (query?.q) params.set("q", query.q);
  if (query?.filter) params.set("filter", query.filter);
  if (page && page > 1) params.set("page", String(page));
  return params.size ? `${base}?${params.toString()}` : base;
}

export function Dashboard({ input, demo = false, canManageTeam = false, teamPage = false, children }: {
  input: Query; demo?: boolean; canManageTeam?: boolean; teamPage?: boolean; children: React.ReactNode;
}) {
  const base = demo ? "/demo" : "/";
  const title = teamPage ? "صلاحيات الفريق" : titles[input.section];
  return <div className="shell">
    <aside className="sidebar">
      <Link href={base} className="brand"><span><Club size={20} /></span><strong>كوت بو ٤</strong></Link>
      <nav aria-label="أقسام الإدارة">
        {sections.map(section => { const Icon = icons[section]; return <Link
          key={section} href={route(base, section)} aria-current={!teamPage && input.section === section ? "page" : undefined}>
          <Icon size={19} />{titles[section]}
        </Link>; })}
        {canManageTeam && <Link href="/access" aria-current={teamPage ? "page" : undefined}>
          <ShieldCheck size={19} />صلاحيات الفريق
        </Link>}
      </nav>
      {!demo && <form className="logout" action={logout}><button className="quiet"><LogOut size={18} /> تسجيل الخروج</button></form>}
    </aside>
    <main className="main">
      <header className="topbar">
        <span>إدارة اللعبة <span className="slash">/</span> {title}</span>
        <span className="status"><ShieldCheck size={16} />{demo ? "بيانات تجريبية" : "جلسة إدارة محمية"}</span>
      </header>
      <div className="workspace">
        <h1>{title}</h1>
        {children}
      </div>
    </main>
  </div>;
}

export function Summary({ data, demo }: { data: Overview; demo: boolean }) {
  const metrics = [
    { title: "الملفات الشخصية", value: data.players, icon: Users, className: "lavender", detail: "كل الحسابات المسجلة في اللعبة" },
    { title: "الديوانيات النشطة", value: data.rooms, icon: Table2, className: "mint", detail: "غرف جارية أو في الانتظار" },
    { title: "مدفوعات معلّقة", value: data.pending, icon: CircleDollarSign, className: "sand", detail: "معاملات الإنتاج قيد التحقق" },
    { title: "نتائج اللعب", value: data.results, icon: BarChart3, className: "blue", detail: "السجلات خلال آخر ٧ أيام" },
  ];
  const max = Math.max(1, ...data.days.map(day => day.count));
  return <>
    <section className="metrics" aria-label="مؤشرات اللعبة">
      {metrics.map(({title, value, icon: Icon, className, detail}) => <div className="metric panel" key={title}>
        <div className={`metric-icon ${className}`}><Icon size={21} /></div>
        <h2>{title}</h2><strong>{number(value)}</strong><small>{detail}</small>
      </div>)}
    </section>
    <section className="overview-grid">
      <div className="panel chart-panel">
        <h2>نشاط الدفع</h2><p className="muted">معاملات الإنتاج التي تأكد دفعها خلال آخر ٧ أيام، بتوقيت UTC</p>
        <div className="chart" role="group" aria-label="عدد المدفوعات المؤكدة لكل يوم">
          {data.days.map((day, index) => <div key={index} className="bar-column">
            <div className="bar-track"><div className="bar" style={{height: `${day.count / max * 100}%`}}>
              <span>{number(day.count)}</span>
            </div></div>
            <small>{day.label}</small>
          </div>)}
        </div>
      </div>
      <aside className="lounge panel">
        <div><h2>ديوانية كوت بو ٤</h2><Link className="lounge-link" href={route(demo ? "/demo" : "/", "rooms")}>عرض الغرف</Link></div>
      </aside>
    </section>
    <section className="panel records">
      <div className="section-head"><h2>أحدث المدفوعات</h2><Link href={route(demo ? "/demo" : "/", "payments")}>عرض الكل <ArrowLeft size={16} /></Link></div>
      <Records section="payments" rows={data.payments} demo compact />
    </section>
  </>;
}

const columns: Record<Exclude<Section, "overview">, [string, string][]> = {
  players: [["name","اللاعب"],["id","رقم الحساب"],["is_guest","نوع الحساب"],["coins","الرصيد"],["games_played","المباريات"],["wins","الفوز"]],
  rooms: [["code","الكود"],["status","الحالة"],["seats","اللاعبون"],["stake_points","رسم الغرفة"],["game_ends_at","نهاية الوقت"]],
  payments: [["provider","المزود"],["provider_ref","مرجع المزود"],["coins","النقاط"],["amount","المبلغ"],["status","الحالة"],["environment","البيئة"],["created_at","وقت الإنشاء"]],
  ledger: [["user_id","رقم الحساب"],["type","الحركة"],["amount","النقاط"],["balance_after","الرصيد بعدها"],["description","التفاصيل"],["created_at","الوقت"]],
  catalog: [["title","الباقة"],["product_id","معرّف المنتج"],["coins","النقاط"],["kwd_price","سعر الويب"],["active","الإتاحة"]],
  matches: [["player_name","اللاعب"],["room_code","الغرفة"],["game_mode","الوضع"],["won","النتيجة"],["score_us","له"],["score_them","عليه"],["created_at","الوقت"]],
  audit: [["action","الإجراء"],["target","السجل"],["actor_id","المدير"],["details","التفاصيل"],["created_at","الوقت"]],
};
const states: Record<string, string> = {
  paid: "مؤكدة", pending: "قيد التحقق", failed: "متعطلة", refunded: "مستردة", canceled: "ملغاة",
  expired: "منتهية", playing: "جارية", waiting: "بانتظار اللاعبين", finished: "منتهية",
  apple_purchase: "شراء Apple", myfatoorah_purchase: "شراء ماي فاتورة", purchase_refund: "استرداد",
  room_entry: "دخول غرفة", room_extend_time: "تمديد غرفة", room_refund: "استرجاع رسم", welcome_bonus: "ترحيب",
  production: "إنتاج", Production: "إنتاج", live: "إنتاج", Sandbox: "اختبار", test: "اختبار",
  support_note: "ملاحظة دعم", catalog_update: "تحديث باقة", owner_enrolled: "تفعيل المالك",
  admin_granted: "تفعيل مدير", admin_revoked: "سحب صلاحية مدير",
};
const noteKinds = { players: "player", rooms: "room", payments: "payment" } as const;

function ReadCell({ column, record, section }: { column: string; record: RecordRow; section: Section }) {
  const value = record[column];
  if (column === "provider") return <span className={`provider ${value === "apple" ? "apple" : "mf"}`}>{value === "apple" ? "Apple" : "ماي فاتورة"}</span>;
  if (column === "status") return <span className={`pill ${cell(value)}`}>{states[cell(value)] ?? cell(value)}</span>;
  if (column.endsWith("_at")) return stamp(value);
  if (column === "seats") return Array.isArray(value) ? `${number(value.filter(Boolean).length)} / ٤` : "—";
  if (column === "is_guest") return value ? "ضيف" : "عضو";
  if (column === "won") return value ? "فوز" : "خسارة";
  if (column === "active") return value ? "متاحة" : "متوقفة";
  if (column === "game_mode") return value === "online" ? "جماعي" : "فردي";
  if (column === "action") return states[cell(value)] ?? cell(value);
  if (column === "details" && value && typeof value === "object") {
    const details = value as RecordRow;
    if (typeof details.text === "string") return details.text;
    return record.action === "catalog_update"
      ? `سعر الويب ${number(details.previous_price)} ← ${number(details.price)} د.ك`
      : "—";
  }
  if (column === "kwd_price") return `${number(value)} د.ك`;
  if (column === "amount" && section === "payments") return value == null ? "—" : <bdi>{number(value)} {cell(record.currency)}</bdi>;
  if (["coins","games_played","wins","amount","balance_after","score_us","score_them","stake_points"].includes(column)) return number(value);
  if (column === "environment" || column === "type") return states[cell(value)] ?? cell(value);
  if (column === "id" || column.endsWith("_id") || column === "provider_ref" || column === "code") return <code dir="ltr">{cell(value)}</code>;
  return cell(value);
}

function Records({ section, rows, demo, compact = false }: { section: Exclude<Section,"overview">; rows: RecordRow[]; demo: boolean; compact?: boolean }) {
  const list = compact ? columns[section].filter(([key]) => key !== "provider_ref" && key !== "environment") : columns[section];
  const manage = !demo && !compact && (section === "catalog" || section in noteKinds);
  if (!rows.length) return <div className="empty"><Search size={23} /><p>لا توجد سجلات مطابقة.</p></div>;
  return <div className="table-scroll"><table>
    <thead><tr>{list.map(([key, label]) => <th key={key} scope="col">{label}</th>)}{manage && <th scope="col">إدارة</th>}</tr></thead>
    <tbody>{rows.map(record => {
      const id = cell(record.id ?? record.code ?? record.product_id);
      const kind = noteKinds[section as keyof typeof noteKinds];
      return <tr key={id}>
        {list.map(([key]) => <td key={key}><ReadCell column={key} record={record} section={section} /></td>)}
        {manage && <td>{section === "catalog"
          ? <ProductForm id={id} title={cell(record.title)} price={Number(record.kwd_price)} />
          : <NoteForm kind={kind} id={id} />}</td>}
      </tr>;
    })}</tbody>
  </table></div>;
}

const hints: Partial<Record<Section, string>> = {
  players: "الاسم أو معرّف الحساب", rooms: "كود الديوانية", payments: "معرّف الدفع أو مرجع المزود",
  ledger: "معرّف حساب اللاعب", catalog: "معرّف المنتج", matches: "كود الديوانية", audit: "معرّف السجل",
};

export function Register({ input, rows, count, demo }: { input: Query; rows: RecordRow[]; count: number; demo: boolean }) {
  if (input.section === "overview") return null;
  const base = demo ? "/demo" : "/";
  return <section className="panel records">
    <form action={base} className="toolbar" method="get">
      <input type="hidden" name="section" value={input.section} />
      <label className="search"><Search size={17} /><input aria-label="بحث" name="q" defaultValue={input.q} maxLength={120} placeholder={hints[input.section]} /></label>
      {filters[input.section] && <select aria-label="تصفية" name="filter" defaultValue={input.filter}><option value="">كل الحالات</option>
        {filters[input.section]?.map(([value,label]) => <option key={value} value={value}>{label}</option>)}</select>}
      <button className="primary">بحث</button>
      {input.q || input.filter ? <Link href={route(base, input.section)}>مسح التصفية</Link> : null}
    </form>
    {input.section === "catalog" && <p className="muted subline">أسعار iOS تُدار من App Store Connect. تعديل سعر الويب ينطبق على فواتير ماي فاتورة الجديدة.</p>}
    <Records section={input.section} rows={rows} demo={demo} />
    <footer className="pagination">
      <span>{number(count)} سجل</span>
      {input.page > 1 && <Link href={route(base, input.section, input, input.page - 1)}>السابق</Link>}
      {input.page * pageSize < count && <Link href={route(base, input.section, input, input.page + 1)}>التالي</Link>}
    </footer>
  </section>;
}
