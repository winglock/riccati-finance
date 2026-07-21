import type { Metadata } from "next";
import { RiccatiApp } from "@/components/riccati-app";

export const metadata: Metadata = {
  title: "App",
  description: "Use the Riccati protocol on Arc Public Testnet.",
  alternates: { canonical: "/app" },
  robots: { index: false, follow: false },
  openGraph: {
    title: "Riccati App",
    description: "Programmable term capital on Arc Public Testnet.",
    url: "/app",
  },
};

export default function ProtocolPage() {
  return <RiccatiApp />;
}
