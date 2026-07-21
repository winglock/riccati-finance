import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import "./globals.css";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  metadataBase: new URL("https://riccati.finance"),
  title: {
    default: "Riccati — Programmable Term Capital",
    template: "%s · Riccati",
  },
  description:
    "Split yield-bearing assets into principal and cash flow, borrow against PT, and build bounded yield leverage on Arc.",
  icons: {
    icon: "/favicon.svg",
    shortcut: "/favicon.svg",
  },
  openGraph: {
    title: "Riccati — Programmable Term Capital",
    description: "Separate the asset. Finance the future.",
    url: "https://riccati.finance",
    siteName: "Riccati",
    type: "website",
    images: [{ url: "/og-riccati.svg", width: 1200, height: 630, alt: "Riccati turns term yield into usable capital" }],
  },
  twitter: {
    card: "summary_large_image",
    title: "Riccati — Programmable Term Capital",
    description: "Separate the asset. Finance the future.",
    images: ["/og-riccati.svg"],
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" suppressHydrationWarning>
      <body
        className={`${geistSans.variable} ${geistMono.variable} antialiased`}
      >
        {children}
      </body>
    </html>
  );
}
