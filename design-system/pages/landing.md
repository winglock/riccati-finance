# Landing page override

## Job

Give a first-time visitor a useful mental model in under one minute, then route them to
the transaction application. The page must answer: what is split, how credit is created,
how leverage repeats, and where the risk boundaries sit.

## Separation from the application

The landing page is a soft, marketing-first brand surface. It must not borrow the app's
dashboard grammar: no sidebar, tab rail, data table, compact metric grid, terminal-dark
panel, or transaction-form styling. `/app` is the focused operating surface; `/` is the
calm explanation that earns the click into it.

## Visual direction

- Airy off-white and cool-mint canvas with restrained blue, lilac, and warm-peach fields.
- Fluid asymmetric radii, soft color clouds, generous spacing, and diffuse shadows create
  depth. Avoid hard divider grids, neon, glassmorphism, and generic crypto gradients.
- Large humanist display type carries the narrative. Mono type is limited to small system
  labels, statuses, and step indexes.
- Diagrams are CSS-native and symbolic rather than acronym-shaped: a living source/seed
  represents productive capital, a stable foundation represents principal, and a flowing
  wave represents cash flow. Supporting copy may teach SY/PT/YT, but the illustration must
  remain legible before a visitor learns the notation. Decorative movement stays slow and
  low-amplitude.
- Every section should feel like a chapter, not another dashboard widget.

## Structure

1. Outcome-led hero with a soft live PT/YT capital map.
2. Four-step Deposit → Separate → Borrow → Compound story.
3. Bounded-loop field showing user limits and protocol limits.
4. Term, cash-flow, and RFQ market distinction.
5. Terra-informed risk boundary statement.
6. Focused final Launch App invitation.

## Interaction and accessibility

- All interactive targets are at least 44px tall, with visible keyboard focus.
- Anchor transitions scroll smoothly, while `prefers-reduced-motion` removes smooth scroll,
  reveal motion, drift, and hover movement.
- Section reveals use CSS view timelines only as progressive enhancement; content is fully
  visible where they are unsupported.
- The mobile experience preserves the narrative order and makes primary actions full width.

## Content constraints

- Do not connect a wallet, fetch RPC data, or display fabricated protocol metrics here.
- PT is the only lending collateral in v0; YT is delivered to the user.
- Cash-flow markets require rewards already deposited onchain and are not loopable in v0.
- All primary product actions must route to `/app`.
