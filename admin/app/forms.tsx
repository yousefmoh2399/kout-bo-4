"use client";
import { useActionState } from "react";
import { login, enroll, verify, saveNote, saveProduct, inviteAdmin, revokeAdmin, type Feedback } from "./actions";

function Message({ state }: { state: Feedback }) {
  return state.message ? <p role="status" className={state.ok ? "success" : "error"}>{state.message}</p> : null;
}

export function SignInForm({ ready }: { ready: boolean }) {
  const [state, action, pending] = useActionState(login, {});
  return <form action={action} className="form-stack">
    <label>البريد الإلكتروني<input name="email" type="email" autoComplete="username" maxLength={254} required /></label>
    <label>كلمة المرور<input name="password" type="password" autoComplete="current-password" maxLength={256} required /></label>
    <details className="editor"><summary>معك رمز تفعيل؟</summary>
      <label>رمز التفعيل لأول دخول<input name="activationCode" dir="ltr" autoComplete="off" maxLength={48} /></label>
    </details>
    <button className="primary" disabled={pending || !ready}>{pending ? "جارٍ تسجيل الدخول" : "تسجيل الدخول"}</button>
    <Message state={state} />
  </form>;
}

export function AdminInviteForm() {
  const [state, action, pending] = useActionState(inviteAdmin, {});
  return <form action={action} className="form-stack team-invite">
    <label>بريد المدير الجديد<input name="email" type="email" maxLength={254} required /></label>
    <div><button className="primary" disabled={pending}>أنشئ رمز تفعيل</button></div>
    <Message state={state} />
    {state.inviteCode && <label>رمز التفعيل<input readOnly dir="ltr" value={state.inviteCode} onFocus={event => event.currentTarget.select()} /></label>}
  </form>;
}

export function AdminRevokeForm({ id }: { id: string }) {
  const [state, action, pending] = useActionState(revokeAdmin, {});
  return <details className="editor"><summary>سحب الصلاحية</summary>
    <form action={action} className="form-stack">
      <input type="hidden" name="user" value={id} />
      <button className="quiet" disabled={pending}>أكّد سحب الصلاحية</button>
      <Message state={state} />
    </form>
  </details>;
}

export function TwoStepForm({ existingFactor }: { existingFactor?: string }) {
  const [setup, start, starting] = useActionState(enroll, {});
  const [state, action, pending] = useActionState(verify, {});
  const factor = existingFactor ?? setup.factor;
  if (!factor) return <form action={start} className="form-stack">
    <p>اربط حساب الإدارة بتطبيق مصادقة عشان تفتح اللوحة.</p>
    <button className="primary" disabled={starting}>{starting ? "جارٍ الإعداد" : "إعداد التحقق بخطوتين"}</button>
    <Message state={setup} />
  </form>;
  return <form action={action} className="form-stack">
    {setup.secret && <p>أضف المفتاح يدوياً في تطبيق المصادقة كحساب يعتمد على الوقت. <code dir="ltr">{setup.secret}</code></p>}
    <input type="hidden" name="factor" value={factor} />
    <label>رمز المصادقة<input name="code" inputMode="numeric" autoComplete="one-time-code" maxLength={6} minLength={6} required /></label>
    <button className="primary" disabled={pending}>{pending ? "جارٍ التحقق" : "تحقق وافتح اللوحة"}</button>
    <Message state={state} />
  </form>;
}

export function NoteForm({ kind, id }: { kind: string; id: string }) {
  const [state, action, pending] = useActionState(saveNote, {});
  return <details className="editor"><summary>أضف ملاحظة</summary>
    <form action={action} className="form-stack">
      <input type="hidden" name="kind" value={kind} />
      <input type="hidden" name="target" value={id} />
      <label>ملاحظة داخلية<textarea name="text" required minLength={3} maxLength={500} rows={3} /></label>
      <button className="primary" disabled={pending}>حفظ الملاحظة</button>
      <Message state={state} />
    </form>
  </details>;
}

export function ProductForm({ id, title, price }: { id: string; title: string; price: number }) {
  const [state, action, pending] = useActionState(saveProduct, {});
  return <details className="editor"><summary>تعديل باقة الويب</summary>
    <form action={action} className="form-stack">
      <input type="hidden" name="product" value={id} />
      <label>اسم الفاتورة<input name="title" defaultValue={title} minLength={2} maxLength={50} required /></label>
      <label>سعر ماي فاتورة بالدينار الكويتي<input name="price" type="number" min=".100" max="500" step=".001" defaultValue={price} required /></label>
      <button className="primary" disabled={pending}>حفظ الباقة</button>
      <Message state={state} />
    </form>
  </details>;
}
