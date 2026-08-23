# Balance gates and telemetry

Run the release gate from the repository root:

```text
./.tools/pwsh/pwsh -NoProfile -File scripts/qa.ps1 -Suite balance -Seed 7302026 -OutputDir <evidence-directory>
```

The report is deterministic: it has no clock, machine path, or unordered fields. A repeat with the same seed must match byte-for-byte. It loads the production Combat, Economy, Gadgets, Items, Recipes, Round, and WorldConfig modules through strict source contracts and records every file hash plus one aggregate configuration hash. Missing fields, missing catalog entries, and stale expected identities fail closed. Each of Seal Charm, Thief Glove, Decoy Offering, and Push Plate uses the same 10,000 round seeds and `BotPolicy_v1`. Earned and premium cohorts share skill, spawn RNG, recipes, utility, equipped gadget, one earned unit, zero other named stock, cooldowns, targeting, and the first legal policy opportunity. The premium cohort differs only by one purchased extra unit granted at intermission tick 0.

Release requires at least 90% one-combination completion at 120 seconds, at least 80% two-combination completion at Phase 2, at most a 15% p90/p10 RNG power gap, 8–12 second equal-build TTK, all 12 authored spawns legal with three-second protection and 3.5-second respawn, reward floor 30 and maximum 95, and the 60-coin stock reachable in two eligible rounds. These are calculated from seeded supply draws and the production spawn, recipe, combat, reward, and price values. Every one of the 45 distinct production Active pairs is simulated with all five production utilities (225 scenarios). No pair may exceed 1.10× median mean score or 1.25× median top-three odds.

For each named gadget, premium minus earned two-Active completion must be at most eight percentage points; damage per 60 active seconds and mean score ratios must each be at most 1.05; wins/nonwins odds ratio must be at most 1.15. Every damage, score, wins, and nonwins denominator must be nonzero. A zero denominator invalidates the run.

`AnalyticsService` accepts only the fixed schemas for phase funnel, pickup/craft timing, recipe/loadout distribution, gadget source/use/counter/success, purchase prompt/result, combat/utility, retention proxies, and bounded error categories. All fields are required. Unknown fields, unknown categories, out-of-range buckets, and PII-like field names are rejected before reaching the sink. Never add chat, player names, user IDs, contact data, receipt identifiers, secrets, or free-form error text.

Tune player-facing configuration first, rerun the same seed, then test at least one additional seed. Do not tune cohort-only parameters or source-aware bot decisions. Record the changed public value, before/after reports, and why the target remains readable to players.
