import { member } from "@/lib/session";
import { readOverview, readTable } from "@/lib/data";
import { readQuery } from "@/lib/model";
import { Dashboard, Summary, Register } from "./dashboard";

export const dynamic = "force-dynamic";

export default async function Page({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const { client } = await member();
  const input = readQuery(await searchParams);
  const team = await client.rpc("kout_dashboard_is_owner");
  let content;
  try {
    content = input.section === "overview"
      ? <Summary data={await readOverview(client)} demo={false} />
      : <Register input={input} {...await readTable(client, input)} demo={false} />;
  } catch {
    content = <div className="panel empty" role="alert">تعذر تحميل البيانات. تأكد من اتصال المشروع وحدّث الصفحة.</div>;
  }
  return <Dashboard input={input} canManageTeam={team.data === true}>{content}</Dashboard>;
}
