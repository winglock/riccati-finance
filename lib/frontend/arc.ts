import { defineChain, getAddress, http, isAddress, zeroAddress } from "viem";
import { createPublicClient } from "viem";
import type { Address } from "viem";

export const ARC_TESTNET_CHAIN_ID = 5_042_002;
export const ARC_TESTNET_CHAIN_HEX = "0x4cef52";
export const ARC_TESTNET_RPC =
  process.env.NEXT_PUBLIC_ARC_RPC_URL ?? "https://rpc.testnet.arc.network";
export const ARC_TESTNET_EXPLORER =
  process.env.NEXT_PUBLIC_ARC_EXPLORER_URL ?? "https://testnet.arcscan.app";

export const arcTestnet = defineChain({
  id: ARC_TESTNET_CHAIN_ID,
  name: "Arc Testnet",
  nativeCurrency: {
    name: "USD Coin",
    symbol: "USDC",
    decimals: 18,
  },
  rpcUrls: {
    default: {
      http: [ARC_TESTNET_RPC],
      webSocket: ["wss://rpc.testnet.arc.network"],
    },
  },
  blockExplorers: {
    default: {
      name: "Arcscan",
      url: ARC_TESTNET_EXPLORER,
    },
  },
  testnet: true,
});

export const publicClient = createPublicClient({
  chain: arcTestnet,
  transport: http(ARC_TESTNET_RPC, { timeout: 12_000 }),
});

const configuredAddress = (value: string | undefined): Address | undefined => {
  if (!value || !isAddress(value) || value.toLowerCase() === zeroAddress) return undefined;
  return getAddress(value);
};

export const ARC_USDC_ADDRESS = configuredAddress(
  process.env.NEXT_PUBLIC_RICCATI_USDC_ADDRESS,
) ?? getAddress("0x3600000000000000000000000000000000000000");

export const protocolContracts = {
  termMarket: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_TERM_MARKET_ADDRESS),
  lendingMarket: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_LENDING_MARKET_ADDRESS),
  loopRouter: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_LOOP_ROUTER_ADDRESS),
  safetyModule: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_SAFETY_MODULE_ADDRESS),
  pairVault: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_PAIR_VAULT_ADDRESS),
  rfqSettlement: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_RFQ_SETTLEMENT_ADDRESS),
  cashflowMarket: configuredAddress(process.env.NEXT_PUBLIC_RICCATI_CASHFLOW_MARKET_ADDRESS),
} as const;

export type ProtocolContractKey = keyof typeof protocolContracts;
export type RequiredProtocolContractKey = Exclude<ProtocolContractKey, "cashflowMarket">;

export const requiredEnvironmentVariables: Record<RequiredProtocolContractKey, string> = {
  termMarket: "NEXT_PUBLIC_RICCATI_TERM_MARKET_ADDRESS",
  lendingMarket: "NEXT_PUBLIC_RICCATI_LENDING_MARKET_ADDRESS",
  loopRouter: "NEXT_PUBLIC_RICCATI_LOOP_ROUTER_ADDRESS",
  safetyModule: "NEXT_PUBLIC_RICCATI_SAFETY_MODULE_ADDRESS",
  pairVault: "NEXT_PUBLIC_RICCATI_PAIR_VAULT_ADDRESS",
  rfqSettlement: "NEXT_PUBLIC_RICCATI_RFQ_SETTLEMENT_ADDRESS",
};

export const missingContractKeys = (Object.keys(requiredEnvironmentVariables) as RequiredProtocolContractKey[])
  .filter((key) => !protocolContracts[key]);

export const isCoreDeploymentConfigured = missingContractKeys.length === 0;

export const arcWalletParameters = {
  chainId: ARC_TESTNET_CHAIN_HEX,
  chainName: "Arc Testnet",
  nativeCurrency: {
    name: "USD Coin",
    symbol: "USDC",
    decimals: 18,
  },
  rpcUrls: [ARC_TESTNET_RPC],
  blockExplorerUrls: [ARC_TESTNET_EXPLORER],
};

export function explorerTransaction(hash: string) {
  return `${ARC_TESTNET_EXPLORER}/tx/${hash}`;
}

export function explorerAddress(address: string) {
  return `${ARC_TESTNET_EXPLORER}/address/${address}`;
}
