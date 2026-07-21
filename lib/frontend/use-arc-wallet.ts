"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  createWalletClient,
  custom,
  type Address,
  type EIP1193Provider,
  type WalletClient,
} from "viem";
import {
  ARC_TESTNET_CHAIN_ID,
  arcTestnet,
  arcWalletParameters,
} from "./arc";

type ProviderEventHandler = (...args: unknown[]) => void;

type InjectedProvider = EIP1193Provider & {
  on?: (event: string, handler: ProviderEventHandler) => void;
  removeListener?: (event: string, handler: ProviderEventHandler) => void;
  providers?: InjectedProvider[];
};

type Eip6963ProviderDetail = {
  provider?: InjectedProvider;
};

const CHAIN_CHECK_DELAYS_MS = [0, 50, 100, 150, 250, 400, 600, 800] as const;

function isInjectedProvider(value: unknown): value is InjectedProvider {
  return Boolean(
    value &&
    typeof value === "object" &&
    typeof (value as { request?: unknown }).request === "function",
  );
}

function uniqueProviders(providers: Array<InjectedProvider | undefined>) {
  return providers.filter(
    (candidate, index): candidate is InjectedProvider =>
      Boolean(candidate) && providers.indexOf(candidate) === index,
  );
}

function legacyInjectedProviders() {
  if (typeof window === "undefined") return [];
  const ethereum = (window as typeof window & { ethereum?: InjectedProvider }).ethereum;
  if (!isInjectedProvider(ethereum)) return [];
  return uniqueProviders([
    ethereum,
    ...(Array.isArray(ethereum.providers)
      ? ethereum.providers.filter(isInjectedProvider)
      : []),
  ]);
}

function currentInjectedProvider(
  preferred?: InjectedProvider,
  discovered: InjectedProvider[] = [],
) {
  const current = legacyInjectedProviders();
  if (preferred && current.includes(preferred)) return preferred;
  return current[0] ?? discovered[0];
}

function parseChainId(value: unknown) {
  if (typeof value === "number") {
    return Number.isSafeInteger(value) && value >= 0 ? value : undefined;
  }
  if (typeof value === "bigint") {
    return value >= BigInt(0) && value <= BigInt(Number.MAX_SAFE_INTEGER)
      ? Number(value)
      : undefined;
  }
  if (typeof value !== "string" || !value.trim()) return undefined;
  const normalized = value.trim();
  const parsed = /^0x[0-9a-f]+$/i.test(normalized)
    ? Number.parseInt(normalized.slice(2), 16)
    : /^\d+$/.test(normalized)
      ? Number.parseInt(normalized, 10)
      : Number.NaN;
  return Number.isSafeInteger(parsed) ? parsed : undefined;
}

function providerErrorCodes(error: unknown, visited = new Set<object>()): number[] {
  if (!error) return [];
  if (typeof error === "string") {
    const serializedCode = error.match(/["']?code["']?\s*:\s*["']?(-?\d+)/i)?.[1];
    return serializedCode ? [Number(serializedCode)] : [];
  }
  if (typeof error !== "object" || visited.has(error)) return [];
  visited.add(error);

  const record = error as Record<string, unknown>;
  const direct = typeof record.code === "string" && /^-?\d+$/.test(record.code)
    ? Number(record.code)
    : record.code;
  const codes = typeof direct === "number" && Number.isInteger(direct) ? [direct] : [];

  for (const key of ["cause", "error", "data", "originalError"] as const) {
    codes.push(...providerErrorCodes(record[key], visited));
  }
  return [...new Set(codes)];
}

function providerErrorText(error: unknown, visited = new Set<object>()): string {
  if (!error) return "";
  if (typeof error === "string") return error;
  if (typeof error !== "object" || visited.has(error)) return "";
  visited.add(error);

  const record = error as Record<string, unknown>;
  const messages = [typeof record.message === "string" ? record.message : ""];
  for (const key of ["cause", "error", "data", "originalError"] as const) {
    messages.push(providerErrorText(record[key], visited));
  }
  return messages.filter(Boolean).join(" ");
}

function isUnknownChainError(error: unknown) {
  if (providerErrorCodes(error).includes(4902)) return true;
  return /(?:unrecognized|unknown|missing|not added|not configured|does not exist).{0,32}chain|chain.{0,32}(?:unrecognized|unknown|missing|not added|not configured|does not exist)/i
    .test(providerErrorText(error));
}

function walletMessage(error: unknown, fallback: string) {
  const codes = providerErrorCodes(error);
  if (codes.includes(4001)) {
    return "The Arc Testnet request was cancelled in your wallet.";
  }
  if (codes.includes(-32002)) {
    return "A wallet request is already open. Finish it in your wallet, then try again.";
  }
  if (codes.includes(-32601)) {
    return "This wallet does not support automatic network switching. Add Arc Testnet in the wallet, then retry.";
  }
  const message = providerErrorText(error).trim();
  return message || fallback;
}

function delay(milliseconds: number) {
  return new Promise<void>((resolve) => window.setTimeout(resolve, milliseconds));
}

async function readChainId(nextProvider: InjectedProvider) {
  return parseChainId(await nextProvider.request({ method: "eth_chainId" }));
}

async function waitForArcNetwork(nextProvider: InjectedProvider) {
  for (const milliseconds of CHAIN_CHECK_DELAYS_MS) {
    if (milliseconds > 0) await delay(milliseconds);
    try {
      if (await readChainId(nextProvider) === ARC_TESTNET_CHAIN_ID) return true;
    } catch {
      // A few extensions briefly reject reads while replacing their active transport.
    }
  }
  return false;
}

async function switchArcNetwork(nextProvider: InjectedProvider) {
  await nextProvider.request({
    method: "wallet_switchEthereumChain",
    params: [{ chainId: arcWalletParameters.chainId }],
  });
}

async function requestArcNetwork(nextProvider: InjectedProvider) {
  try {
    // Always issue an explicit switch on connect. A stale injected provider can report
    // the target chain before the wallet's active provider has actually selected it.
    await switchArcNetwork(nextProvider);
  } catch (error) {
    if (!isUnknownChainError(error)) throw error;
    await nextProvider.request({
      method: "wallet_addEthereumChain",
      params: [arcWalletParameters],
    });

    // EIP-3085 does not require a wallet to select a chain after adding it.
    await switchArcNetwork(nextProvider);
  }

  // Some injected wallets resolve the switch request before eth_chainId catches up.
  if (await waitForArcNetwork(nextProvider)) return;

  // One idempotent retry covers providers that ignored the first switch after an add.
  await switchArcNetwork(nextProvider);
  if (await waitForArcNetwork(nextProvider)) return;

  const reportedChain = await readChainId(nextProvider);
  throw new Error(
    `Your wallet connected, but did not select Arc Testnet${
      reportedChain === undefined ? "" : ` (reported chain ${reportedChain})`
    }.`,
  );
}

export function useArcWallet() {
  const [provider, setProvider] = useState<InjectedProvider | undefined>(() => currentInjectedProvider());
  const [address, setAddress] = useState<Address>();
  const [chainId, setChainId] = useState<number>();
  const [connecting, setConnecting] = useState(false);
  const [walletError, setWalletError] = useState<string>();
  const providerRef = useRef<InjectedProvider | undefined>(provider);
  const discoveredProvidersRef = useRef<InjectedProvider[]>([]);
  const networkRequestRef = useRef<{
    provider: InjectedProvider;
    promise: Promise<void>;
  } | undefined>(undefined);

  const syncWallet = useCallback(async (nextProvider: InjectedProvider) => {
    const [accounts, chain] = await Promise.all([
      nextProvider.request({ method: "eth_accounts" }) as Promise<string[]>,
      nextProvider.request({ method: "eth_chainId" }),
    ]);
    const nextAddress = accounts[0] as Address | undefined;
    const nextChainId = parseChainId(chain);
    setAddress(nextAddress);
    setChainId(nextChainId);
    return { address: nextAddress, chainId: nextChainId };
  }, []);

  const ensureArcNetwork = useCallback(async (nextProvider: InjectedProvider) => {
    const existing = networkRequestRef.current;
    if (existing?.provider === nextProvider) return existing.promise;

    const pending = requestArcNetwork(nextProvider);
    const request = { provider: nextProvider, promise: pending };
    networkRequestRef.current = request;
    try {
      await pending;
    } finally {
      if (networkRequestRef.current === request) networkRequestRef.current = undefined;
    }
  }, []);

  useEffect(() => {
    const handleProviderAnnouncement = (event: Event) => {
      const announced = (event as CustomEvent<Eip6963ProviderDetail>).detail?.provider;
      if (!isInjectedProvider(announced)) return;
      if (!discoveredProvidersRef.current.includes(announced)) {
        discoveredProvidersRef.current = [...discoveredProvidersRef.current, announced];
      }
      if (!providerRef.current && legacyInjectedProviders().length === 0) {
        providerRef.current = announced;
        setProvider(announced);
      }
    };

    window.addEventListener("eip6963:announceProvider", handleProviderAnnouncement);
    window.dispatchEvent(new Event("eip6963:requestProvider"));
    return () => window.removeEventListener("eip6963:announceProvider", handleProviderAnnouncement);
  }, []);

  useEffect(() => {
    const nextProvider = provider ?? currentInjectedProvider(undefined, discoveredProvidersRef.current);
    if (!nextProvider) return;
    if (nextProvider !== provider) {
      providerRef.current = nextProvider;
      setProvider(nextProvider);
      return;
    }
    providerRef.current = nextProvider;
    const initial = window.setTimeout(() => void syncWallet(nextProvider).catch(() => undefined), 0);

    const handleAccounts = (...args: unknown[]) => {
      const accounts = args[0] as string[] | undefined;
      setAddress(accounts?.[0] as Address | undefined);
    };
    const handleChain = (...args: unknown[]) => setChainId(parseChainId(args[0]));
    nextProvider.on?.("accountsChanged", handleAccounts);
    nextProvider.on?.("chainChanged", handleChain);
    return () => {
      window.clearTimeout(initial);
      nextProvider.removeListener?.("accountsChanged", handleAccounts);
      nextProvider.removeListener?.("chainChanged", handleChain);
    };
  }, [provider, syncWallet]);

  const switchToArc = useCallback(async (): Promise<boolean> => {
    const nextProvider = providerRef.current ?? currentInjectedProvider(undefined, discoveredProvidersRef.current);
    if (!nextProvider) {
      setWalletError("No EIP-1193 wallet was found in this browser.");
      return false;
    }
    providerRef.current = nextProvider;
    setProvider(nextProvider);
    setWalletError(undefined);
    try {
      await ensureArcNetwork(nextProvider);
      const synced = await syncWallet(nextProvider);
      if (synced.chainId !== ARC_TESTNET_CHAIN_ID) {
        throw new Error("Your wallet did not remain on Arc Testnet after switching.");
      }
      return true;
    } catch (error) {
      setWalletError(walletMessage(error, "Could not switch to Arc Testnet."));
      return false;
    }
  }, [ensureArcNetwork, syncWallet]);

  const connect = useCallback(async (): Promise<Address | undefined> => {
    // Resolve again at click time: extensions may replace window.ethereum after hydration.
    const nextProvider = currentInjectedProvider(
      providerRef.current,
      discoveredProvidersRef.current,
    );
    if (!nextProvider) {
      setWalletError("Install an EIP-1193 wallet such as MetaMask or Rabby to continue.");
      return undefined;
    }
    providerRef.current = nextProvider;
    setProvider(nextProvider);
    setConnecting(true);
    setWalletError(undefined);
    try {
      const accounts = await nextProvider.request({
        method: "eth_requestAccounts",
      }) as string[];
      if (!accounts[0]) throw new Error("Your wallet did not return an account.");
      setAddress(accounts[0] as Address);
      const currentChain = parseChainId(await nextProvider.request({ method: "eth_chainId" }));
      setChainId(currentChain);
      await ensureArcNetwork(nextProvider);
      const synced = await syncWallet(nextProvider);
      if (synced.chainId !== ARC_TESTNET_CHAIN_ID) {
        throw new Error("Your wallet did not remain on Arc Testnet after connecting.");
      }
      if (!synced.address) {
        throw new Error("Your wallet did not return an account after connecting.");
      }
      return synced.address;
    } catch (error) {
      setWalletError(walletMessage(error, "Wallet connection failed."));
      return undefined;
    } finally {
      setConnecting(false);
    }
  }, [ensureArcNetwork, syncWallet]);

  const disconnect = useCallback(() => {
    setAddress(undefined);
    setWalletError(undefined);
  }, []);

  const walletClient = useMemo<WalletClient | undefined>(() => {
    if (!provider || !address) return undefined;
    return createWalletClient({
      account: address,
      chain: arcTestnet,
      transport: custom(provider),
    });
  }, [address, provider]);

  return {
    address,
    chainId,
    connecting,
    walletError,
    walletClient,
    providerAvailable: Boolean(provider),
    isArcChain: chainId === ARC_TESTNET_CHAIN_ID,
    connect,
    disconnect,
    switchToArc,
  };
}
