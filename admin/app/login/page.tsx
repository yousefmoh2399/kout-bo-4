import { config } from "@/lib/session";
import { SignInForm } from "../forms";
import { Club, ShieldCheck } from "lucide-react";

export const dynamic = "force-dynamic";

export default async function Login({ searchParams }: { searchParams: Promise<{ reason?: string }> }) {
  const ready = config() !== null;
  const { reason } = await searchParams;
  return <main className="auth-shell">
    <section className="auth-art"><div className="brand"><Club /> كوت بو ٤</div></section>
    <section className="auth-panel">
      <div className="auth-content">
        <ShieldCheck size={28} className="accent" />
        <h1>دخول الإدارة</h1>
        {!ready && <p className="error">أضف عنوان Supabase والمفتاح القابل للنشر في إعدادات الخادم.</p>}
        {reason === "access" && <p className="error">الحساب الحالي غير معتمد لإدارة اللعبة.</p>}
        <SignInForm ready={ready} />
      </div>
    </section>
  </main>;
}
