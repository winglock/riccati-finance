import { formatUnits, parseUnits } from "viem";

export const USDC_DECIMALS = 6;
export const WAD = BigInt("1000000000000000000");

export function parseUsdc(value: string) {
  const normalized = value.trim();
  if (!normalized || !/^\d*(\.\d{0,6})?$/.test(normalized)) {
    throw new Error("Enter a valid USDC amount with up to 6 decimals.");
  }
  return parseUnits(normalized, USDC_DECIMALS);
}

export function formatToken(
  value: bigint | undefined,
  decimals = USDC_DECIMALS,
  maximumFractionDigits = 2,
) {
  if (value === undefined) return "—";
  const numeric = Number(formatUnits(value, decimals));
  if (!Number.isFinite(numeric)) return "—";
  return new Intl.NumberFormat("en-US", {
    minimumFractionDigits: 0,
    maximumFractionDigits,
  }).format(numeric);
}

export function formatUsd(value: bigint | undefined, decimals = USDC_DECIMALS) {
  if (value === undefined) return "$—";
  return `$${formatToken(value, decimals, 2)}`;
}

export function formatPercentFromWad(value: bigint | undefined, digits = 2) {
  if (value === undefined) return "—";
  const percent = Number(value) / 1e16;
  return `${percent.toFixed(digits)}%`;
}

export function formatBps(value: bigint | number | undefined, digits = 2) {
  if (value === undefined) return "—";
  return `${(Number(value) / 100).toFixed(digits)}%`;
}

export function formatHealthFactor(value: bigint | undefined) {
  if (value === undefined) return "—";
  if (value > BigInt("1000000000000000000000000000000")) return "∞";
  return (Number(value) / 1e18).toFixed(2);
}

export function compactAddress(value: string | undefined) {
  if (!value) return "Not configured";
  return `${value.slice(0, 6)}…${value.slice(-4)}`;
}

export function formatDate(timestamp: bigint | number | undefined) {
  if (!timestamp) return "—";
  return new Intl.DateTimeFormat("en-US", {
    month: "short",
    day: "numeric",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(Number(timestamp) * 1_000));
}

export function timeRemaining(timestamp: bigint | number | undefined, nowMs: number) {
  if (!timestamp) return "Awaiting market";
  if (!nowMs) return "Awaiting chain time";
  const seconds = Number(timestamp) - Math.floor(nowMs / 1_000);
  if (seconds <= 0) return "Matured";
  const days = Math.ceil(seconds / 86_400);
  return `${days} day${days === 1 ? "" : "s"} remaining`;
}

export function parsePositiveInteger(value: string, fallback: number) {
  const parsed = Number.parseInt(value, 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : fallback;
}

export function errorMessage(error: unknown) {
  if (error instanceof Error) {
    const details = error.message
      .replace(/^[\s\S]*Details:\s*/, "")
      .split("\n")[0]
      .trim();
    if (/user rejected|denied transaction|rejected the request/i.test(error.message)) {
      return "The wallet request was rejected.";
    }
    return details || "The transaction could not be completed.";
  }
  return "The transaction could not be completed.";
}
