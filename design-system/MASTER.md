# Riccati Design Harness

This file is the source of truth for Riccati product design. Page-specific files in
`design-system/pages/` may tighten these rules but must not silently contradict them.

## Product character

- Calm financial infrastructure, not speculative crypto theater.
- Editorial hierarchy plus instrument-grade data presentation.
- Explain the cash-flow logic before asking for a wallet connection.
- Use leverage language precisely: bounded, isolated, and backed by productive assets.

## Shared visual system

- Keep the Riccati orbit mark and dark green wordmark as the cross-route brand anchors.
- Mint identifies principal, safety, and healthy states. Peach/amber identifies yield or
  attention. Red remains reserved for failure and liquidation risk.
- Geist Sans carries interface and narrative copy; Geist Mono is limited to labels,
  addresses, indexes, and data.
- Default to one focal composition per section; avoid a wall of interchangeable cards.

## Route registers

- `/` is a soft brand surface: airy off-white, cool mint, organic color fields, rounded
  asymmetry, generous editorial type, and slow low-amplitude movement.
- `/app` is an operating surface: cool gray canvas, deep-navy navigation, white work
  panels, compact hierarchy, crisp boundaries, and functional blue selection states.
- `/docs` is an editorial reference surface: warm white reading canvas, sticky local
  navigation, short explanations first, and exact protocol parameters only where useful.
- Do not reuse the landing's explanatory capital map, oversized headlines, ambient color
  fields, or chapter layout inside the transaction app.
- Do not reuse the app's sidebar, metric strip, data panels, form controls, or dense status
  language on the landing page.
- Smoothness is calibrated by context: 180-320ms narrative movement on `/`, 160-240ms
  operational response on `/app`, with all nonessential motion removed for reduced motion.

## Interaction rules

- The public root route explains Riccati. The transaction product lives at `/app`.
- Documentation lives at `/docs` and is reachable from both `/` and `/app`.
- Every primary CTA says `Launch App` and targets `/app`.
- Interactive targets are at least 44px high on touch screens.
- Keyboard focus must remain visible and reduced-motion preferences are honored.
- Mobile keeps the brand and Launch App CTA; secondary anchor navigation may collapse.

## Copy rules

- Lead with the outcome, then reveal PT/YT notation.
- Never describe forecast revenue as yield. Cash flow exists only after token deposit.
- Never imply YT or cash-flow markets are loan collateral in v0.
- Never imply loops are risk-free or infinite.
- Avoid vague superlatives, fake metrics, fake partners, and unaudited security claims.

## Anti-patterns

- Purple/blue AI gradients, neon-on-black cyberpunk, glass-card stacks.
- Repeated icon cards, oversized pill UI, ornamental dashboard charts.
- Tiny body copy, excessive uppercase labels, or negative tracking below `-0.04em`.
- Animation that does not explain state or flow.

## Pre-delivery check

- Verify `/`, `/app`, and `/docs` at 1440px and 390px layouts.
- Verify `/ → Launch App → /app` using keyboard and pointer.
- Verify no horizontal scroll, clipped copy, missing focus, or console errors.
- Verify landing renders without wallet/RPC hooks and `/app` retains all protocol modules.
