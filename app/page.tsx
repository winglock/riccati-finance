/* eslint-disable @next/next/no-html-link-for-pages -- vinext currently mis-bundles next/link during client hydration. */
import type { Metadata } from "next";
import styles from "./landing.module.css";

export const metadata: Metadata = {
  title: "Programmable Term Capital",
  description:
    "Split productive assets into principal and yield, finance PT, and build bounded leverage on Arc.",
  alternates: { canonical: "/" },
};

const Arrow = () => <span aria-hidden="true">↗</span>;

export default function Home() {
  return (
    <main className={styles.page}>
      <a className={styles.skipLink} href="#main-content">
        Skip to content
      </a>

      <div className={styles.ambient} aria-hidden="true">
        <i className={styles.auraOne} />
        <i className={styles.auraTwo} />
        <i className={styles.auraThree} />
      </div>

      <header className={styles.siteHeader}>
        <div className={styles.headerInner}>
          <a className={styles.brand} href="/" aria-label="Riccati home">
            <span className={styles.brandMark} aria-hidden="true">
              <i />
            </span>
            <span>RICCATI</span>
          </a>

          <nav className={styles.nav} aria-label="Primary navigation">
            <a href="#mechanics">How it works</a>
            <a href="#markets">Markets</a>
            <a href="#risk">Risk design</a>
            <a href="/docs">Docs</a>
          </nav>

          <a className={styles.headerCta} href="/app">
            Launch App <Arrow />
          </a>
        </div>
      </header>

      <div id="main-content">
        <section className={styles.hero} aria-labelledby="hero-title">
          <div className={styles.heroCopy}>
            <p className={styles.eyebrow}>
              <span aria-hidden="true" />
              Programmable term capital on Arc
            </p>
            <h1 id="hero-title">
              Make future yield
              <span>useful today.</span>
            </h1>
            <p className={styles.lede}>
              Riccati turns one productive asset into two clear choices: stable principal
              and future cash flow. Hold either side, trade it, or finance PT inside
              explicit risk limits.
            </p>

            <div className={styles.heroActions}>
              <a className={styles.primaryCta} href="/app">
                Launch App <Arrow />
              </a>
              <a className={styles.textCta} href="#mechanics">
                See how it flows <span aria-hidden="true">↓</span>
              </a>
            </div>

            <ul className={styles.assuranceList} aria-label="Protocol properties">
              <li>Non-custodial</li>
              <li>Isolated debt</li>
              <li>Bounded loops</li>
            </ul>
          </div>

          <figure className={styles.capitalCanvas} aria-labelledby="capital-map-title">
            <div className={styles.canvasGlow} aria-hidden="true" />
            <figcaption id="capital-map-title" className={styles.canvasLabel}>
              <span>One source, two paths</span>
              <small>ARC TESTNET</small>
            </figcaption>

            <div className={styles.assetOrb}>
              <span className={styles.sourceSymbol} aria-hidden="true"><i /><i /><i /></span>
              <small>YIELD SOURCE</small>
              <strong>Productive reserve</strong>
              <span>Capital that keeps working</span>
            </div>

            <div className={styles.splitPath} aria-hidden="true">
              <i />
              <span>split</span>
              <i />
            </div>

            <div className={styles.claimPair}>
              <div className={styles.principalClaim}>
                <span className={`${styles.claimSymbol} ${styles.foundationSymbol}`} aria-hidden="true">
                  <i /><i /><i />
                </span>
                <div>
                  <small>FOUNDATION</small>
                  <strong>Principal</strong>
                  <p>Redeems at maturity</p>
                </div>
              </div>
              <div className={styles.yieldClaim}>
                <span className={`${styles.claimSymbol} ${styles.flowSymbol}`} aria-hidden="true">
                  <i /><i /><i />
                </span>
                <div>
                  <small>FLOW</small>
                  <strong>Cash flow</strong>
                  <p>Receives realized yield</p>
                </div>
              </div>
            </div>

            <div className={styles.borrowRibbon}>
              <span>Principal claim</span>
              <i aria-hidden="true">→</i>
              <strong>Borrow USDC</strong>
              <i aria-hidden="true">→</i>
              <span>Repeat within limits</span>
            </div>
          </figure>
        </section>

        <div className={styles.signalBar} aria-label="Protocol facts">
          <p><span>01</span>Approved yield sources</p>
          <p><span>02</span>PT-backed isolated credit</p>
          <p><span>03</span>Capital-light RFQ settlement</p>
          <p><span>04</span>Real USDC safety reserve</p>
        </div>

        <section
          className={`${styles.story} ${styles.reveal}`}
          id="mechanics"
          aria-labelledby="mechanics-title"
        >
          <div className={styles.sectionHeading}>
            <p className={styles.eyebrow}>The protocol, without the jargon</p>
            <h2 id="mechanics-title">One deposit. Four useful moves.</h2>
            <p>
              The same term position can serve saving, trading, credit, and controlled
              leverage—without pretending risk has disappeared.
            </p>
          </div>

          <ol className={styles.storySteps}>
            <li>
              <span className={styles.stepNumber}>01</span>
              <div className={styles.stepSymbol} aria-hidden="true">○</div>
              <h3>Deposit</h3>
              <p>USDC enters an approved yield source and becomes standardized SY.</p>
              <small>WRAP</small>
            </li>
            <li>
              <span className={styles.stepNumber}>02</span>
              <div className={styles.stepSymbol} aria-hidden="true">⑂</div>
              <h3>Separate</h3>
              <p>One SY creates equal units of PT and YT: principal here, yield there.</p>
              <small>SPLIT</small>
            </li>
            <li>
              <span className={styles.stepNumber}>03</span>
              <div className={styles.stepSymbol} aria-hidden="true">↗</div>
              <h3>Borrow</h3>
              <p>PT secures an isolated USDC loan with its own caps and risk settings.</p>
              <small>FINANCE</small>
            </li>
            <li>
              <span className={styles.stepNumber}>04</span>
              <div className={styles.stepSymbol} aria-hidden="true">∞</div>
              <h3>Compound</h3>
              <p>The router repeats only up to your step, LTV, debt, and slippage limits.</p>
              <small>LOOP</small>
            </li>
          </ol>
        </section>

        <section className={`${styles.leverage} ${styles.reveal}`} aria-labelledby="leverage-title">
          <div className={styles.leverageCopy}>
            <p className={styles.eyebrow}>Leverage with a ceiling</p>
            <h2 id="leverage-title">
              More exposure.
              <span>Known boundaries.</span>
            </h2>
            <p>
              The router borrows against PT, returns every YT to you, and redeploys the
              borrowed USDC. Every pass must satisfy both your settings and the
              protocol&apos;s market limits.
            </p>
            <a className={styles.softCta} href="/app">
              Open the loop interface <Arrow />
            </a>
          </div>

          <div className={styles.loopCanvas} aria-label="Bounded leverage path">
            <div className={styles.loopHeader}>
              <span>BOUNDED LOOP</span>
              <small>Principal-backed only</small>
            </div>

            <div className={styles.loopOrbit}>
              <div className={`${styles.loopNode} ${styles.nodeDeposit}`}>
                <small>01</small><i className={styles.nodeGlyph} aria-hidden="true" /><strong>Capital</strong><span>deposit</span>
              </div>
              <div className={`${styles.loopNode} ${styles.nodeSplit}`}>
                <small>02</small><i className={styles.nodeGlyph} aria-hidden="true" /><strong>Separate</strong><span>two paths</span>
              </div>
              <div className={`${styles.loopNode} ${styles.nodeFinance}`}>
                <small>03</small><i className={styles.nodeGlyph} aria-hidden="true" /><strong>Foundation</strong><span>finance</span>
              </div>
              <div className={`${styles.loopNode} ${styles.nodeYield}`}>
                <small>+</small><i className={styles.nodeGlyph} aria-hidden="true" /><strong>Flow</strong><span>to you</span>
              </div>
              <i className={styles.orbitLine} aria-hidden="true" />
            </div>

            <div className={styles.limitClouds}>
              <p><small>YOUR LIMITS</small> Steps · target LTV · slippage</p>
              <p><small>MARKET LIMITS</small> LTV · debt cap · liquidity</p>
            </div>
            <p className={styles.loopNote}>
              YT is delivered to you and is not accepted as lending collateral in v0.
            </p>
          </div>
        </section>

        <section
          className={`${styles.markets} ${styles.reveal}`}
          id="markets"
          aria-labelledby="markets-title"
        >
          <div className={styles.sectionHeading}>
            <p className={styles.eyebrow}>Built for more than one kind of yield</p>
            <h2 id="markets-title">Finance yield. Tokenize real cash flow.</h2>
          </div>

          <div className={styles.marketClouds}>
            <article className={styles.termMarket}>
              <span className={styles.marketIndex}>01</span>
              <span className={styles.marketFoundation} aria-hidden="true"><i /><i /><i /></span>
              <small>TERM MARKETS</small>
              <h3>Turn productive USDC into dated claims.</h3>
              <p>
                Approved yield-bearing sources become maturity-dated PT and YT. PT can
                enter the isolated lending and looping engine.
              </p>
              <b>BORROWABLE PT</b>
            </article>
            <article className={styles.cashflowMarket}>
              <span className={styles.marketIndex}>02</span>
              <small>CASH-FLOW MARKETS</small>
              <h3>Tokenize rewards that actually arrived.</h3>
              <p>
                A project or community asset separates principal from cash flow only
                after real reward tokens are deposited onchain—not from a forecast.
              </p>
              <b>NOT LOOPABLE IN V0</b>
            </article>
            <article className={styles.rfqMarket}>
              <span className={styles.marketIndex}>03</span>
              <small>RFQ TRADING</small>
              <h3>Start trading without renting liquidity.</h3>
              <p>
                Signed PT and YT orders settle peer to peer, so Riccati does not need to
                subsidize a deep AMM on day one.
              </p>
              <b>CAPITAL-LIGHT</b>
            </article>
          </div>
        </section>

        <section
          className={`${styles.risk} ${styles.reveal}`}
          id="risk"
          aria-labelledby="risk-title"
        >
          <div className={styles.riskCopy}>
            <p className={styles.eyebrow}>A lesson built into the system</p>
            <h2 id="risk-title">
              Leverage is a tool,
              <span>not the collateral.</span>
            </h2>
            <p>
              Riccati does not use a reflexive protocol token to defend a stablecoin peg.
              Growth comes from productive assets and paid cash flow, not circular
              demand.
            </p>
          </div>

          <dl className={styles.riskRules}>
            <div><dt>Collateral</dt><dd>PT only in v0 lending markets</dd></div>
            <div><dt>Cash-flow PT / YT</dt><dd>Never lending collateral</dd></div>
            <div><dt>Loop depth</dt><dd>Explicitly capped per transaction</dd></div>
            <div><dt>Safety capital</dt><dd>Junior reserve funded with real USDC</dd></div>
          </dl>
        </section>

        <section className={`${styles.finalCta} ${styles.reveal}`} aria-labelledby="final-title">
          <div className={styles.finalHalo} aria-hidden="true" />
          <p className={styles.eyebrow}>Arc Public Testnet</p>
          <h2 id="final-title">Separate the asset. Finance the future.</h2>
          <p>Explore every live module from one focused interface.</p>
          <a className={styles.primaryCta} href="/app">
            Launch App <Arrow />
          </a>
        </section>
      </div>

      <footer className={styles.footer}>
        <a className={styles.brand} href="/" aria-label="Riccati home">
          <span className={styles.brandMark} aria-hidden="true"><i /></span>
          <span>RICCATI</span>
        </a>
        <p>Programmable term capital on Arc.</p>
        <div>
          <a href="/docs">Docs</a>
          <a href="https://docs.arc.io/arc/references/connect-to-arc" target="_blank" rel="noreferrer">Arc network</a>
          <a href="https://testnet.arcscan.app" target="_blank" rel="noreferrer">Explorer</a>
          <a href="/app">Launch App</a>
        </div>
      </footer>
    </main>
  );
}
