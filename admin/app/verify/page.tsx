import { redirect } from "next/navigation";
import { ShieldCheck } from "lucide-react";
import { member } from "@/lib/session";
import { TwoStepForm } from "../forms";
import { logout } from "../actions";

export const dynamic = "force-dynamic";

export default async function Verification() {
  const { client, claims } = await member(false);
  if (claims.aal === "aal2") redirect("/");
  const factors = await client.auth.mfa.listFactors();
  return <main className="verify-shell"><section className="panel auth-content">
    <ShieldCheck className="accent" />
    <h1>التحقق بخطوتين</h1>
    {factors.error ? <p className="error">تعذر الاتصال بخدمة المصادقة. حدّث الصفحة.</p>
      : <TwoStepForm existingFactor={factors.data.totp[0]?.id} />}
    <form action={logout}><button className="quiet">تسجيل الخروج</button></form>
  </section></main>;
}
