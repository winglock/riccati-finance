import type { Metadata } from "next";
import Link from "next/link";
import styles from "./docs.module.css";

export const metadata: Metadata = {
  title: "Documentation",
  description:
    "A plain-language guide to Riccati term markets, isolated lending, bounded leverage, protocol fees, and the Arc Public Testnet.",
};

const contents = [
  ["overview", "Overview"],
  ["concepts", "Core concepts"],
  ["flows", "Using Riccati"],
  ["leverage", "Leverage & risk"],
  ["fees", "Fees & revenue"],
  ["network", "Arc Testnet"],
  ["readiness", "Release status"],
] as const;

const fees = [
  ["Term yield", "3%", "Yield actually realized"],
  ["Loan origination", "0.05%", "USDC borrowed"],
  ["Loop execution", "0.03%", "Borrow volume routed"],
  ["RFQ settlement", "0.10%", "Buy-token amount settled"],
  ["Lending reserve", "10%", "Interest accrued to lenders"],
] as const;

export default function DocsPage() {
  return (
    <div className={styles.page}>
      <header className={styles.header}>
        <div className={styles.headerInner}>
          <Link className={styles.wordmark} href="/" aria-label="Riccati home">
            RICCATI
            <span>Docs</span>
          </Link>
          <nav className={styles.headerNav} aria-label="Documentation navigation">
            <Link href="/">Home</Link>
            <a
              href="https://docs.arc.io/arc"
              target="_blank"
              rel="noreferrer"
            >
              Arc docs <span aria-hidden="true">↗</span>
            </a>
            <Link className={styles.launchButton} href="/app">
              Launch App <span aria-hidden="true">→</span>
            </Link>
          </nav>
        </div>
      </header>

      <main>
        <section className={styles.hero} aria-labelledby="docs-title">
          <p className={styles.kicker}>RICCATI DOCUMENTATION</p>
          <h1 id="docs-title">Term capital,<br />made understandable.</h1>
          <p className={styles.heroCopy}>
            Riccati turns a yield-bearing USDC position into two clear claims:
            principal at maturity and the yield earned along the way. Principal
            can then support an isolated loan, with leverage kept inside explicit
            limits.
          </p>

          <nav className={styles.topicFinder} aria-label="Find a topic">
            <span className={styles.searchMark} aria-hidden="true" />
            <strong>Find a topic</strong>
            <div>
              <a href="#concepts">Tokens</a>
              <a href="#flows">User flows</a>
              <a href="#leverage">Risk</a>
              <a href="#fees">Fees</a>
              <a href="#network">Network</a>
            </div>
            <span className={styles.shortcut} aria-hidden="true">⌘ K</span>
          </nav>

          <div className={styles.heroNotes}>
            <p><span /> Arc Public Testnet only</p>
            <p>Last protocol review: July 2026</p>
          </div>
        </section>

        <div className={styles.docsLayout}>
          <aside className={styles.sidebar}>
            <nav aria-label="On this page">
              <p>On this page</p>
              {contents.map(([id, label], index) => (
                <a href={`#${id}`} key={id}>
                  <span>{String(index + 1).padStart(2, "0")}</span>
                  {label}
                </a>
              ))}
            </nav>
            <div className={styles.sidebarStatus}>
              <span />
              <div>
                <strong>Public Testnet</strong>
                <small>Chain 5042002</small>
              </div>
            </div>
          </aside>

          <article className={styles.content}>
            <section id="overview" className={styles.docSection}>
              <p className={styles.sectionNumber}>01 / OVERVIEW</p>
              <h2>Future cash flow becomes usable capital today.</h2>
              <p className={styles.lead}>
                Deposit an approved ERC-4626 yield source into a fixed-maturity
                market. Riccati standardizes the position, separates principal from
                yield, and lets the principal claim secure a USDC loan in its own
                isolated lending market.
              </p>

              <div className={styles.principlePanel}>
                <p className={styles.principleLabel}>The protocol in one line</p>
                <p className={styles.equation}>
                  Yield source <span>→</span> principal + cash flow <span>→</span> finance
                </p>
                <p>
                  Riccati does not create value by minting an unbacked stablecoin.
                  Deposits, yield, debt, fees, and safety capital are accounted for
                  from assets that actually moved onchain.
                </p>
                <p>
                  The name comes from the Riccati equation, a classic tool in
                  term-structure models and risk-aware interest-rate control. It is
                  the protocol&apos;s design reference, not a claim that the contracts
                  predict or guarantee future rates.
                </p>
              </div>
            </section>

            <section id="concepts" className={styles.docSection}>
              <p className={styles.sectionNumber}>02 / CORE CONCEPTS</p>
              <h2>One position. Three useful forms.</h2>
              <div className={styles.conceptList}>
                <article>
                  <span className={styles.conceptIndex}>A</span>
                  <div>
                    <div className={styles.conceptHeading}>
                      <h3>Standardized Yield</h3>
                      <code>SY</code>
                    </div>
                    <p>
                      The approved yield-bearing deposit Riccati understands. In a
                      term market, it is the common source from which PT and YT are
                      created.
                    </p>
                  </div>
                </article>
                <article>
                  <span className={styles.conceptIndex}>B</span>
                  <div>
                    <div className={styles.conceptHeading}>
                      <h3>Principal Token</h3>
                      <code>PT</code>
                    </div>
                    <p>
                      A claim on principal at maturity. PT is the only split claim
                      accepted by Riccati isolated lending in v0, subject to the
                      market&apos;s oracle, caps, and LTV rules.
                    </p>
                  </div>
                </article>
                <article>
                  <span className={styles.conceptIndex}>C</span>
                  <div>
                    <div className={styles.conceptHeading}>
                      <h3>Yield Token</h3>
                      <code>YT</code>
                    </div>
                    <p>
                      A claim on yield until maturity. YT can be held, claimed, or
                      exchanged through an RFQ, but it is deliberately excluded
                      from lending collateral and recursive loops in v0.
                    </p>
                  </div>
                </article>
              </div>

              <aside className={styles.definitionNote}>
                <strong>Paired positions remain whole.</strong>
                <p>
                  The Pair Vault wraps exactly one PT with one YT. It cannot accept
                  unmatched YT, preserving the one-principal, one-yield relationship.
                </p>
              </aside>
            </section>

            <section id="flows" className={styles.docSection}>
              <p className={styles.sectionNumber}>03 / USING RICCATI</p>
              <h2>Choose the job you want the capital to do.</h2>

              <div className={styles.flowList}>
                <article>
                  <div className={styles.flowNumber}>1</div>
                  <div>
                    <h3>Earn or split</h3>
                    <p>
                      Deposit into an approved term market. Keep the paired
                      position for simple exposure, or split it into separate
                      principal and yield claims.
                    </p>
                  </div>
                  <small>SY → PT + YT</small>
                </article>
                <article>
                  <div className={styles.flowNumber}>2</div>
                  <div>
                    <h3>Borrow against principal</h3>
                    <p>
                      Supply PT to its isolated market and borrow USDC below the
                      maximum LTV. Interest accrues until repayment; unhealthy
                      positions can be liquidated.
                    </p>
                  </div>
                  <small>PT → USDC</small>
                </article>
                <article>
                  <div className={styles.flowNumber}>3</div>
                  <div>
                    <h3>Use a bounded loop</h3>
                    <p>
                      The router can repeat deposit, split, and borrow in one
                      transaction. You choose a target LTV and maximum added debt;
                      the router also enforces its own step limit.
                    </p>
                  </div>
                  <small>UP TO 8 STEPS</small>
                </article>
                <article>
                  <div className={styles.flowNumber}>4</div>
                  <div>
                    <h3>Settle and exit</h3>
                    <p>
                      Repay debt before withdrawing collateral. At maturity, settle
                      the term market, redeem PT for principal, and claim eligible
                      yield from YT.
                    </p>
                  </div>
                  <small>MATURITY</small>
                </article>
              </div>
            </section>

            <section id="leverage" className={`${styles.docSection} ${styles.riskSection}`}>
              <p className={styles.sectionNumber}>04 / LEVERAGE &amp; RISK</p>
              <h2>Leverage is a controlled path, not a promise.</h2>
              <p className={styles.lead}>
                Borrowing can amplify yield and losses. Riccati constrains the path
                onchain, but no interface can remove market, oracle, liquidity,
                liquidation, smart-contract, or external-vault risk.
              </p>

              <div className={styles.riskMetrics}>
                <div>
                  <span>Default max LTV</span>
                  <strong>60%</strong>
                  <small>Conservative canary default</small>
                </div>
                <div>
                  <span>Liquidation LTV</span>
                  <strong>70%</strong>
                  <small>5% default liquidation bonus</small>
                </div>
                <div>
                  <span>Router ceiling</span>
                  <strong>8</strong>
                  <small>Maximum loop steps</small>
                </div>
              </div>

              <div className={styles.boundaries}>
                <h3>Hard boundaries in v0</h3>
                <ul>
                  <li>Only Safe-approved term and lending markets can be looped.</li>
                  <li>YT, cash-flow markets, and jFLOW cannot be used as collateral.</li>
                  <li>Every loan remains inside one market with its own caps and oracle.</li>
                  <li>Borrowing stops before maturity; repayment and safe exits remain available.</li>
                  <li>Core contracts are non-upgradeable; changes require reviewed redeployment.</li>
                </ul>
              </div>

              <div className={styles.warning} role="note">
                <span aria-hidden="true">!</span>
                <p>
                  <strong>Testnet parameters are not a risk certification.</strong>
                  They are engineering defaults for canary testing. Independent
                  economic review, audits, production adapters, and launch caps are
                  required before real-value use.
                </p>
              </div>
            </section>

            <section id="fees" className={styles.docSection}>
              <p className={styles.sectionNumber}>05 / FEES &amp; REVENUE</p>
              <h2>Revenue follows usage and realized cash flow.</h2>
              <p className={styles.lead}>
                Riccati does not rely on issuing an unbacked protocol token. Launch
                fees are transparent, bounded in each contract, and collected only
                from the action or realized value shown below.
              </p>

              <div className={styles.feeTable} role="table" aria-label="Riccati launch fees">
                <div className={styles.feeHeader} role="row">
                  <span role="columnheader">Source</span>
                  <span role="columnheader">Launch fee</span>
                  <span role="columnheader">Applied to</span>
                </div>
                {fees.map(([source, fee, applied]) => (
                  <div role="row" key={source}>
                    <strong role="cell">{source}</strong>
                    <b role="cell">{fee}</b>
                    <span role="cell">{applied}</span>
                  </div>
                ))}
              </div>

              <p className={styles.feeFootnote}>
                Split, merge, principal redemption, yield claim, repayment,
                collateral withdrawal, paired-vault actions, and safety withdrawals
                have no additional Riccati action fee in v0. Network gas, borrowing
                interest, liquidation loss, slippage, and third-party costs may apply.
              </p>

              <div className={styles.distribution}>
                <div>
                  <span style={{ width: "50%" }}>50%</span>
                  <span style={{ width: "30%" }}>30%</span>
                  <span style={{ width: "20%" }}>20%</span>
                </div>
                <ul>
                  <li><i className={styles.safetyDot} /> Safety reserve <strong>50%</strong></li>
                  <li><i className={styles.treasuryDot} /> Operations treasury <strong>30%</strong></li>
                  <li><i className={styles.securityDot} /> Security fund <strong>20%</strong></li>
                </ul>
                <p>
                  Non-USDC revenue first goes to a treasury conversion Safe, then
                  returns as USDC before this distribution is applied. Safety capital
                  is first-loss capital, not insurance or a reimbursement guarantee.
                </p>
              </div>
            </section>

            <section id="network" className={styles.docSection}>
              <p className={styles.sectionNumber}>06 / ARC PUBLIC TESTNET</p>
              <h2>Network details, in one place.</h2>

              <dl className={styles.networkList}>
                <div><dt>Network</dt><dd>Arc Public Testnet</dd></div>
                <div><dt>Chain ID</dt><dd><code>5042002</code> <small>0x4CEF52</small></dd></div>
                <div><dt>Currency</dt><dd>USDC</dd></div>
                <div><dt>RPC</dt><dd><code>https://rpc.testnet.arc.network</code></dd></div>
                <div><dt>USDC ERC-20</dt><dd><code>0x3600000000000000000000000000000000000000</code></dd></div>
                <div><dt>CCTP V2 domain</dt><dd><code>26</code></dd></div>
              </dl>

              <div className={styles.networkNote}>
                <h3>USDC has two interfaces on Arc.</h3>
                <p>
                  Native balance and gas use 18-decimal precision. Riccati contract
                  interactions use the 6-decimal ERC-20 interface. They represent
                  the same underlying balance and must never be added together.
                </p>
              </div>

              <div className={styles.externalLinks}>
                <a href="https://docs.arc.io/arc" target="_blank" rel="noreferrer">
                  <span>Arc documentation</span><b>Read the network guide</b><i>↗</i>
                </a>
                <a href="https://testnet.arcscan.app" target="_blank" rel="noreferrer">
                  <span>Block explorer</span><b>Inspect Arc Testnet</b><i>↗</i>
                </a>
                <a href="https://status.arc.io" target="_blank" rel="noreferrer">
                  <span>Network status</span><b>Check service health</b><i>↗</i>
                </a>
              </div>
            </section>

            <section id="readiness" className={`${styles.docSection} ${styles.readinessSection}`}>
              <p className={styles.sectionNumber}>07 / RELEASE STATUS</p>
              <h2>Built for testing. Not yet for real funds.</h2>
              <p className={styles.lead}>
                Arc Public Testnet is the only live Arc network targeted by this
                release. Mainnet network metadata is intentionally unset, and
                changing an RPC URL is not enough to make Riccati production-ready.
              </p>
              <div className={styles.gateList}>
                <p><span>01</span> Independent smart-contract audits and remediation</p>
                <p><span>02</span> Production yield-source and oracle risk review</p>
                <p><span>03</span> Mainnet network values verified by two maintainers</p>
                <p><span>04</span> Monitoring, multisigs, incident drills, and bug bounty</p>
                <p><span>05</span> Legal review, public disclosures, and canary caps</p>
              </div>
            </section>
          </article>
        </div>

        <section className={styles.finalCta} aria-labelledby="cta-heading">
          <p className={styles.kicker}>READY TO EXPLORE?</p>
          <h2 id="cta-heading">See term capital in motion.</h2>
          <p>Connect on Arc Public Testnet and explore each module with test assets.</p>
          <Link href="/app">Launch Riccati <span aria-hidden="true">→</span></Link>
        </section>
      </main>

      <footer className={styles.footer}>
        <Link className={styles.wordmark} href="/">RICCATI</Link>
        <p>Programmable term capital on Arc.</p>
        <div>
          <Link href="/">Home</Link>
          <Link href="/app">App</Link>
          <a href="https://testnet.arcscan.app" target="_blank" rel="noreferrer">Explorer</a>
        </div>
      </footer>
    </div>
  );
}
