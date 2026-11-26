import { owner } from "@/lib/session";
import { readQuery } from "@/lib/model";
import { Dashboard } from "../dashboard";
import { AdminInviteForm, AdminRevokeForm } from "../forms";

export const dynamic = "force-dynamic";

export default async function AccessPage() {
  const { client } = await owner();
  const team = await client.rpc("kout_dashboard_team");
  const admins = (team.data ?? []) as {user_id: string; email: string; role: string}[];
  return <Dashboard input={readQuery({})} canManageTeam teamPage>
    <section className="panel team-panel">
      <h2>إضافة مدير</h2>
      <p className="muted">المدير الجديد يسجّل بحساب اللعبة بنفس البريد ويدخل رمز التفعيل مرة واحدة.</p>
      <AdminInviteForm />
    </section>
    <section className="panel records">
      <div className="section-head"><h2>الحسابات المفعّلة</h2></div>
      {team.error ? <p className="subline error" role="alert">تعذر تحميل حسابات الفريق.</p>
        : <div className="table-scroll">
          <table>
            <thead><tr><th>البريد</th><th>الصلاحية</th><th>إدارة الوصول</th></tr></thead>
            <tbody>{admins.map(admin => <tr key={admin.user_id}>
              <td><bdi>{admin.email}</bdi></td>
              <td>{admin.role === "owner" ? "المالك" : "مدير"}</td>
              <td>{admin.role === "admin" && <AdminRevokeForm id={admin.user_id} />}</td>
            </tr>)}</tbody>
          </table>
        </div>}
    </section>
  </Dashboard>;
}
