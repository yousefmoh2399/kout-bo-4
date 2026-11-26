import type { Metadata } from "next";
import "./styles.css";

export const metadata: Metadata = {
  title: "إدارة كوت بو ٤",
  robots: { index: false, follow: false },
};

export default function Layout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="ar" dir="rtl"><body>{children}</body></html>;
}
