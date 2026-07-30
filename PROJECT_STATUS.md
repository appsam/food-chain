# Roblox Food-Chain Project Status

Updated: 2026-07-30

## Project Root

`D:\develop\game\roblox`

## Current State

- Product design is locked.
- The execution-ready English and Korean plans passed the mandatory dual
  high-accuracy review on the same seven-file revision.
- Final native Momus session `019fb3e8-6c19-71d1-ac7d-6a9dca63155d` returned
  `OKAY`; independent isolated `gpt-5.6-sol`/xhigh CLI session
  `019fb3e8-892c-73a2-9627-84dda5075ecc` returned `OKAY` with exit code 0.
- No Roblox source code has been implemented yet.
- The project is stopped at the approved planning handoff and waits for a later
  explicit execution request; Todo 1 has not started.
- Codex owns implementation, automated checks, builds, and repeatable Roblox Studio pre-QA.
- The user owns final feel, real-device, authenticated-purchase, closed-beta, and production acceptance QA.
- Roblox officially requires the owner to sign in to Studio once before later
  execution. Codex never requests or handles account credentials; after that
  prerequisite Codex owns local-file CLI launch, MCP connection, and scripted
  6/8-client testing.

## Locked Game Direction

- 6-12 players, Roblox-style third-person camera.
- Phase 1: 210 seconds of free ingredient collection, altar crafting, and non-damaging conflict.
- Phase 2: 180-second shared respawn-score FFA with manual combat.
- MVP inventory: six raw ingredients and exactly two Active combinations. All
  ten combinations are Active; zero to two slots may be occupied and there is
  no Passive slot or fallback grant.
- Crafting with two occupied slots opens a choice to destroy slot 1, slot 2,
  or the newly crafted combination. Destroyed combinations disappear without
  a drop or refund.
- Premium Phase 1 gadget stock may be earned or purchased as guaranteed named bundles.
- Premium Phase 1 gadgets may indirectly help a player carry a better combination loadout into Phase 2.
- No direct sale of ingredients, combinations, Phase 2 combat power, stronger variants, cooldown resets, or paid random items.
- The unpublished local RC validates profile, lease, receipt, and commerce
  safety through a local `UpdateAsync`-compatible backend. Actual Roblox cloud
  DataStore/Marketplace wiring remains a post-RC owner-approved test-place
  task.

## Transferred Documents

- `PLAN_KO.md`: 사용자 열람용 전체 한국어 개발 계획.
- `.omo/plans/roblox-food-chain.md`: execution plan with 23 implementation tasks and F1-F4 verification.
- `.omo/drafts/roblox-food-chain.md`: canonical decisions and approval state.
- `.omo/drafts/roblox-food-chain-planning-brief.md`: complete detailed game design.
- `.omo/drafts/roblox-food-chain-gameplay-scenarios.md`: deterministic combat,
  spawn, transition, performance, and QA scenarios.
- `.omo/drafts/roblox-food-chain-player-economy-contract.ko.md`: Korean
  player-state, economy, persistence, and receipt contract.

## Next Execution Gate

1. Wait for a later explicit execution request.
2. Confirm the owner-authenticated
   Studio profile and start Todo 1.
3. Keep cloud services, live purchases, and publication behind their later
   owner approval gates.

No Git repository, Roblox source, production place, cloud DataStore,
Marketplace product ID, purchase, or publication action is authorized yet.
