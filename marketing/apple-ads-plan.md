# Hexadot — Apple Ads Campaign Plan

**App:** Hexadot (ASC app id `6791683864`, bundle `com.ianrichardson.cascadehex`)
**Platform:** Apple Ads **Advanced** (cost-per-tap) — not Basic, whose $5,000/month floor doesn't fit a $2.99 indie game.
**Budget:** ~$10/day (~$300/month; Apple bills at most daily cap × 30.4, and usually less)
**Storefront:** **United States only, to start** (see rationale)
**Focus:** Competitor interception · Category/generic keywords · Discovery mining · (+ optional Brand defense)
**Timing note:** It's Q3 (August) — historically the cheapest quarter for taps, before the Q4 holiday spike. Good moment to test.

---

## Why US-only to start

You picked "recommend for me." Start with the US alone because:

- It's the largest, highest-intent App Store storefront — the cleanest signal for what actually converts.
- At $10/day, one country keeps the data readable. Worldwide would burn the budget in hours with noisy, un-optimizable results.
- Tap costs in smaller geos run ~1.5× cheaper, so once US CPA is proven you expand to UK / Canada / Australia (same English creative and keywords) to stretch spend.

---

## Account structure

Apple Ads Advanced hierarchy: **Account → Campaign → Ad Group → Keywords.** All campaigns below use the **Search Results** placement (the high-intent slot at the top of a search). Budgets are daily caps; they sum to the ~$10/day total.

| Campaign | Daily cap | Default max CPT | Purpose |
|---|---|---|---|
| Competitor | $3.00 | $1.00 | Show Hexadot when people search rival chain-reaction games |
| Category / Generic (Exact) | $3.00 | $1.20 | Own genre terms — "chain reaction game", "hex strategy" |
| Discovery | $3.00 | $0.70 | Apple Search Match + broad match to mine new converting terms |
| Brand *(optional, recommended)* | $1.00 | $0.50 | Defend "hexadot" so competitors can't intercept your own searches |

Core three = **$9/day**. Adding the optional Brand campaign = **$10/day**.

> **On the Brand campaign:** you didn't pick it, so it's optional — but it's the cheapest, highest-converting dollar in the whole account (people typing "hexadot" already want you). At $1/day it's near-free insurance against a competitor bidding on your name. My recommendation is to include it. It's easy to drop.

Starting bids are deliberately conservative — the 2026 games-category average tap is ~$1.24 and the global median ~$0.92. We start below/near that and raise only where a keyword proves it converts.

---

## Keyword lists (copy-paste ready)

### 1. Competitor campaign — Ad group "Competitor Exact" (match type: **Exact**, Search Match: **OFF**)

```
atoms go
atomas
chain reaction pro
chainreaction
chain reaction online
a chain reaction
exploding atoms
filler game
```

Real App Store titles with your exact mechanic — Atoms GO!, Atomas, ChainReaction: A Better One, Chain Reaction Pro: Bombs, Chain Reaction (Online), A Chain Reaction. Bidding on competitor names is allowed. Keep bids modest; competitor traffic converts lower than your own.

### 2. Category / Generic campaign — Ad group "Generic Exact" (match type: **Exact**, Search Match: **OFF**)

```
chain reaction game
chain reaction strategy
hex game
hexagon game
hex strategy game
strategy game
turn based strategy
cascade game
dots strategy game
territory capture game
board game strategy
offline strategy game
2 player strategy game
tactics puzzle game
brain strategy game
```

### 3. Discovery campaign — two ad groups

- **Ad group "Search Match"** — Search Match **ON**, no keywords. Apple auto-matches your App Store listing to relevant searches. Max CPT $0.70.
- **Ad group "Broad Mining"** — match type **Broad**, max CPT $0.70. Paste the *same* generic terms from list #2; broad match catches plurals, synonyms, and long-tail phrasings you haven't thought of.

Discovery's job is a funnel: it finds search terms cheaply, you review them every few days, then **graduate winners into "Generic Exact"** (higher bid, tighter control) and **add losers as negatives**.

### 4. Brand campaign *(optional)* — Ad group "Brand Exact" (match type: **Exact**)

```
hexadot
hexa dot
hexadot game
```

---

## Negative keywords (block wasted taps)

Apply these at the **Discovery** and **Category/Generic** campaign level. "Chain reaction" has a lot of unrelated meanings that would otherwise eat budget:

```
chain reaction cycles
cycles
bike
bicycle
clothing
jersey
diana ross
song
lyrics
movie
film
physics
chemistry
nuclear
experiment
energy drink
roblox
minecraft
promo code
coupon
```

(Watch especially for **Chain Reaction Cycles**, a large bike retailer, and the **Diana Ross song** — both are common false positives.)

---

## Measurement & optimization

**Track:** Impressions → TTR (tap-through rate) → CR (install conversion) → CPT (cost/tap) → CPA (cost/install). Benchmark against the games-category average CPT of ~$1.24; strategy/puzzle titles typically show lower TTR but strong conversion.

**Cadence — first two weeks, check every 2–3 days:**

1. Move converting Discovery search terms into **Generic Exact**.
2. Add wasteful/irrelevant terms as **negatives**.
3. Nudge bids toward a target CPA — raise on winners, cut on terms spending with no installs.
4. Pause any keyword that spends ~2–3× a reasonable install cost with zero conversions.

**Later, once US CPA is proven:** duplicate the account into UK / CA / AU, and consider Custom Product Pages (tailored screenshots per theme) to lift conversion on specific keyword groups.

---

## Pre-flight (before launch)

- App Store listing polished — current screenshots, subtitle, and keyword field (organic ASO amplifies paid).
- Apple Ads account created at **ads.apple.com** and linked to the developer account (App id `6791683864`), with payment method and tax/business info confirmed.
- Confirm the optional Brand campaign: **in or out.**

---

## To build it live, I'll need

Since you chose **"plan then build,"** once you approve this I'll drive your browser into **ads.apple.com** and create everything above. For that I need:

1. You **signed in** to ads.apple.com in Chrome (I don't handle your Apple ID password).
2. A yes/no on the **optional Brand campaign** ($9/day without, $10/day with).
3. Any tweak to bids, budget split, or the keyword lists.

I'll build it in draft and **stop for your review before anything goes live** — no spend starts without your final click.
