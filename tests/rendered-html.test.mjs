import assert from "node:assert/strict";
import { access, readFile } from "node:fs/promises";
import test from "node:test";

const root = new URL("../", import.meta.url);

async function render(path = "/") {
  const workerUrl = new URL("../dist/server/index.js", import.meta.url);
  workerUrl.searchParams.set("test", `${process.pid}-${Date.now()}`);
  const { default: worker } = await import(workerUrl.href);

  return worker.fetch(
    new Request(`http://localhost${path}`, {
      headers: { accept: "text/html" },
    }),
    {
      ASSETS: {
        fetch: async () => new Response("Not found", { status: 404 }),
      },
    },
    {
      waitUntil() {},
      passThroughOnException() {},
    },
  );
}

test("server-renders an explanation-first Riccati landing page", async () => {
  const response = await render();
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);

  const html = await response.text();
  assert.match(html, /<title>[^<]*Riccati/i);
  assert.match(html, /Make future yield/i);
  assert.match(html, /Launch App/i);
  assert.match(html, /href="\/app"/i);
  assert.match(html, /href="\/docs"/i);
  assert.match(html, /One deposit\. Four useful moves/i);
  assert.doesNotMatch(html, /Connect wallet/i);
  assert.doesNotMatch(html, /role="tablist"/i);
  assert.doesNotMatch(html, /Codex is working|Your site is taking shape/i);
});

test("server-renders the transaction product at /app", async () => {
  const response = await render("/app");
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);

  const html = await response.text();
  assert.match(html, /Arc Testnet/i);
  assert.match(html, /Split/i);
  assert.match(html, /Borrow/i);
  assert.match(html, /Loop/i);
  assert.match(html, /Reserve/i);
  assert.match(html, /Connect wallet/i);
  assert.match(html, /Get test USDC/i);
  assert.match(html, /Put USDC to work/i);
  assert.match(html, /Preview mode/i);
  assert.match(html, /href="\/docs"/i);
  assert.doesNotMatch(html, /Make future yield|One deposit\. Four useful moves/i);
  assert.doesNotMatch(html, /Codex is working|Your site is taking shape/i);
});

test("server-renders a plain-language protocol guide at /docs", async () => {
  const response = await render("/docs");
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);

  const html = await response.text();
  assert.match(html, /Term capital,[\s\S]*made understandable/i);
  assert.match(html, /Core concepts/i);
  assert.match(html, /Leverage &amp; risk/i);
  assert.match(html, /Fees &amp; revenue/i);
  assert.match(html, /Arc Public Testnet/i);
  assert.match(html, /href="\/app"/i);
  assert.doesNotMatch(html, /Connect wallet/i);
});

test("ships separate landing, product, and docs surfaces with Arc wallet onboarding", async () => {
  const [page, appPage, docsPage, riccatiApp, wallet, layout, packageJson] = await Promise.all([
    readFile(new URL("../app/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/app/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/docs/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../components/riccati-app.tsx", import.meta.url), "utf8"),
    readFile(new URL("../lib/frontend/use-arc-wallet.ts", import.meta.url), "utf8"),
    readFile(new URL("../app/layout.tsx", import.meta.url), "utf8"),
    readFile(new URL("../package.json", import.meta.url), "utf8"),
  ]);

  assert.match(page, /Riccati/i);
  assert.match(page, /href="\/app"|href='\/app'/i);
  assert.doesNotMatch(page, /<RiccatiApp\s*\/>/i);
  assert.match(appPage, /<RiccatiApp\s*\/>/i);
  assert.match(riccatiApp, /product-overview/i);
  assert.match(riccatiApp, /href="\/docs"|href='\/docs'/i);
  assert.match(riccatiApp, /https:\/\/faucet\.circle\.com\//i);
  assert.match(riccatiApp, /Copy address & open faucet/i);
  assert.match(riccatiApp, /20 test USDC/i);
  assert.doesNotMatch(riccatiApp, /hero-grid|cashflow-visual/i);
  assert.match(docsPage, /Core concepts/i);
  assert.match(docsPage, /50%[\s\S]*30%[\s\S]*20%/i);
  assert.match(wallet, /wallet_switchEthereumChain/i);
  assert.match(wallet, /wallet_addEthereumChain/i);
  assert.match(wallet, /setChainId\(currentChain\);[\s\S]{0,160}await ensureArcNetwork\(nextProvider\)/i);
  assert.doesNotMatch(wallet, /if\s*\(currentChain !== ARC_TESTNET_CHAIN_ID\)/i);
  assert.match(wallet, /providerErrorCodes[\s\S]*originalError/i);
  assert.match(wallet, /eip6963:requestProvider/i);
  assert.match(wallet, /Promise<Address \| undefined>/i);
  assert.match(wallet, /Promise<boolean>/i);
  assert.match(layout, /riccati\.finance|Riccati/i);
  assert.doesNotMatch(page, /SkeletonPreview|codex-preview/i);
  assert.doesNotMatch(packageJson, /react-loading-skeleton/i);
  await assert.rejects(access(new URL("../app/_sites-preview", import.meta.url)));
  await access(new URL("../app/landing.module.css", import.meta.url));
  await access(new URL("../app/docs/docs.module.css", import.meta.url));
  await access(new URL("../design-system/MASTER.md", import.meta.url));
  await access(new URL("../public/favicon.svg", import.meta.url));
  await access(new URL("../public/og-riccati.svg", import.meta.url));
  await access(new URL(".openai/hosting.json", root));
});
