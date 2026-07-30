---
slug: roblox-food-chain
status: reviewed-approved
intent: unclear
review-required: true
pending-action: await a later explicit execution request; do not begin Todo 1 during planning
approach: Build the approved two-phase game from the implementation-ready combat, full-round scenario, and economy contracts, with the English and Korean plans kept synchronized.
---

# Draft: roblox-food-chain

## Components (topology ledger)
<!-- Lock the SHAPE before depth. One row per top-level component that can succeed or fail independently. -->
<!-- id | outcome (one line) | status: active|deferred | evidence path -->

| ID | Outcome | Status | Evidence path |
| --- | --- | --- | --- |
| C1 | A 6-12 player server completes the approved two-phase round loop. | active | `.omo/drafts/roblox-food-chain-planning-brief.md` Detailed Design Revision |
| C2 | Free ingredients spawn fairly and feed atomic bag/altar/combination state. | active | `.omo/drafts/roblox-food-chain-planning-brief.md` Free Ingredient Spawn Contract |
| C3 | Third-person manual combat, respawns, score, and free common utilities work on desktop and touch. | active | `.omo/drafts/roblox-food-chain-planning-brief.md` Universal Combat Budget and Phase 2 Contract |
| C4 | Phase 1 supports only non-damaging traps, movement interference, protection, deception, and theft. | active | `.omo/drafts/roblox-food-chain-planning-brief.md` Phase 1 Conflict Contract |
| C5 | Persistence, premium Phase 1 gadget stock, and cosmetic purchases are server-authoritative and idempotent. | active | `.omo/drafts/roblox-food-chain-planning-brief.md` Free and Paid Item Boundary |
| C6 | Codex runs automated and repeatable Studio pre-QA; the user performs final feel and acceptance QA. | active | User approval on 2026-07-30 |
| C7 | Basic attack, dash, ten Active abilities, five utilities, and all status interactions have deterministic server-owned timing. | active | `.omo/drafts/roblox-food-chain-gameplay-scenarios.md` |
| C8 | The complete join-to-results journey has separate global phase, player substate, and UI overlay contracts. | active | `.omo/drafts/roblox-food-chain-gameplay-scenarios.md`; `.omo/drafts/roblox-food-chain-player-economy-contract.ko.md` |
| C9 | KO attribution, anti-farm rules, rewards, AFK eligibility, and paid-impact ceilings have executable numeric definitions. | active | `.omo/drafts/roblox-food-chain-gameplay-scenarios.md`; `.omo/drafts/roblox-food-chain-player-economy-contract.ko.md` |

## Open assumptions (announced defaults)
<!-- Record any default you adopt instead of asking, so the user can veto it at the gate. -->
<!-- assumption | adopted default | rationale | reversible? -->

| Assumption | Adopted default | Rationale | Reversible? |
| --- | --- | --- | --- |
| Script workflow | Strict Luau source synced with Rojo 7.7.0; Roblox Studio owns the place while the source tree owns scripts and generated world definitions. | Codex can reliably edit and test filesystem source while Studio remains the runtime/visual surface. | Yes |
| Toolchain | Pin Rojo 7.7.0, StyLua 2.5.2, and Selene 0.31.0 in `rokit.toml`. | These were the current stable releases verified on 2026-07-30. | Yes |
| Test strategy | Tests-after with a project-local table-driven Studio test runner; Studio multi-client pre-QA for engine integration. | TestEZ is archived, and the approved design needs only focused deterministic rules plus engine scenarios. | Yes |
| Studio automation | After the owner signs in once, launch local `.rbxlx` files with the official Studio CLI, enable/connect MCP to the already-open session, and use `StudioTestService` for 6/8-client runs; Codex never handles credentials. | Official Studio setup requires sign-in, MCP attaches to an active session rather than opening files, and scripted testing supports up to eight clients. | Yes |
| Map art | Greybox first, then readable original low-poly biomes and altar; no copied third-party game assets. | Makes gameplay verifiable before polish and avoids licensing risk. | Yes |
| User QA boundary | User reports final feel/visual acceptance issues; Codex converts each report into a reproducible fix and reruns pre-QA. | The user explicitly owns QA but does not need to edit code. | Yes |
| Combat coordinator | Resolve accepted actions, hit checks, damage packets, deaths, and score in one server-owned 60 Hz logical-tick coordinator. | Same-tick trades and deadline behavior cannot be deterministic when separate services mutate health independently. | No after combat implementation |
| Basic melee target | One target only, selected by smallest yaw error, then distance, then UserId inside a 7.5-stud, 70-degree server cone. | Keeps third-person manual aim readable in a crowded FFA without homing or multi-hit basic attacks. | Yes |
| Phase 2 jump | Disable voluntary jumping in Phase 2 while preserving gravity, ramps, falls, and server knockback. | Reduces mobile camera burden and vertical hit ambiguity for the grounded melee MVP. | Yes |
| Journey topology | Use the exhaustive phase-by-composite-substate legality matrix and one modal overlay instead of a flat state machine or unsupported view count. | Recipe, bag, shop, profile loading, and arena pressure can coexist with a match phase and must not pause the server clock. | No after UI/state implementation |
| Reconnect | A player who disconnects during a locked round cannot re-enter that round and waits for the next intermission after reconnecting. | Prevents inventory, cooldown, score, and spawn-reset exploits in the MVP. | Yes |
| Reward maximum | Correct the theoretical per-match maximum to 95 coins. | The earlier 89/94 figures omitted or mis-added the six-coin raw-ingredient conversion. | No |
| Local RC cloud boundary | Verify production-shaped profile, lease, receipt, and commerce-safety logic through a fully local `UpdateAsync`-compatible atomic backend; defer actual Roblox DataStore/Marketplace wiring to a separately approved post-RC test place. | An unpublished local place cannot honestly prove cloud integration, and no owner IDs are required for the technical candidate. | No for the local RC |
| Performance gates | Treat the exact server/client/memory/Remote/network budgets in the gameplay contract as hard local-RC pass/fail thresholds. | Technical completion cannot depend on a later unspecified budget approval. | Yes after measured beta evidence |
| Final evidence graph | Generate premanifest evidence and build first, manifest second, read-only attestation third; run F1-F4 in separate clean worktrees with immutable candidate copies. | Removes self-hashing cycles and parallel evidence races. | No |

## Findings (cited - path:lines)

- Approved design source: `.omo/drafts/roblox-food-chain-planning-brief.md`.
- Target execution path: `D:\develop\game\roblox`; it currently contains transferred planning artifacts only, with no Roblox product code or Git repository. Todo 1 must preserve those artifacts while performing the greenfield bootstrap.
- The source workspace also contains planning artifacts only; no implementation has started.
- Roblox server authority: https://create.roblox.com/docs/projects/client-server
- Client request validation and rate limiting: https://create.roblox.com/docs/scripting/security/client-server-boundary
- Developer Product receipt fulfillment: https://create.roblox.com/docs/production/monetization/developer-products
- Paid random item constraints: https://create.roblox.com/docs/production/monetization/paid-random-items
- Rojo 7.7.0 release: https://github.com/rojo-rbx/rojo/releases/tag/v7.7.0
- StyLua 2.5.2 release: https://github.com/JohnnyMorganz/StyLua/releases/tag/v2.5.2
- Selene 0.31.0 release: https://github.com/Kampfkarren/selene/releases/tag/0.31.0
- Roblox Studio MCP: https://create.roblox.com/docs/studio/mcp
- Roblox Studio sign-in setup: https://create.roblox.com/docs/studio/setup
- Local-file CLI launch: https://create.roblox.com/docs/studio/command-line-interface
- Programmatic 6/8-client testing: https://create.roblox.com/docs/reference/engine/classes/StudioTestService
- Studio multi-client, network, device, and scripted testing: https://create.roblox.com/docs/studio/testing-modes
- Real-hardware limitations: https://create.roblox.com/docs/performance-optimization/test-on-hardware
- Animation event markers: https://create.roblox.com/docs/animation/events
- Server-side overlap queries: https://create.roblox.com/docs/reference/engine/datatypes/OverlapParams
- Context-sensitive cross-device actions: https://create.roblox.com/docs/reference/engine/classes/ContextActionService
- Mobile input constraints: https://create.roblox.com/docs/input/mobile
- Server Authority mode is feature-gated and must remain optional: https://create.roblox.com/docs/projects/server-authority

## Decisions (with rationale)

- Camera: third-person Roblox camera, chosen by the user.
- Phase 1: no direct attacks, damage, or use of crafted combat abilities; only movement interference, traps, protection, deception, and raw-ingredient theft.
- Phase 2: fixed three-minute respawn-score FFA; knockouts score two and qualifying assists score one.
- MVP inventory: six unstacked raw ingredients, exactly two Active combination
  slots, no Passive slot, one Phase 1 altar gadget, and one Phase 2 common
  battle utility. All ten combinations are Active abilities.
- Phase 2 utility power is free and identical for every player; monetization may change only its presentation.
- Premium Phase 1 gadget stock may be earned or bought as a guaranteed named
  bundle. It may indirectly help a player enter Phase 2 with a better
  combination, as explicitly accepted by the owner, but server cooldowns,
  counters, stock consumption, and theft immunity constrain that advantage.
- The unpublished RC uses no Roblox cloud DataStore or Marketplace callbacks.
  A local atomic backend proves DataService, two-server lease, restart,
  receipt-idempotency, and commerce-safety semantics; cloud wiring stays
  `PendingExternal`.
- Human real-device, authenticated-purchase, 12-player beta, feel, cloud, and
  publication checklist results do not gate Todo 23 or F1-F4 technical
  completion.
- Phase 2 utilities remain free and identical for every player.
- Codex owns implementation, formatting, static analysis, rule tests, build/sync checks, and repeatable Studio pre-QA evidence.
- User owns final subjective feel, visual acceptance, and playtest feedback; no implementation task is assigned to the user.

## Scope IN

- Full project bootstrap under `D:\develop\game\roblox`.
- Rojo-synced strict Luau architecture, data-driven balance configs, and repeatable local commands.
- One complete playable map with four collection sectors, one four-faced central altar, and one score arena.
- Round, spawn, inventory, crafting, Phase 1 gadget, Phase 2 combat/respawn/score, reward, persistence, monetization, UI, input, audio/visual feedback, analytics, and launch-readiness systems.
- Desktop, gamepad, and landscape-touch controls.
- Automated rules tests and agent-executed Studio multi-client pre-QA.
- A user QA checklist and a defect-feedback loop that requires no user code changes.

## Scope OUT (Must NOT have)

- No direct Phase 1 attacks or health damage.
- No one-life/spectator-only Phase 2 mode.
- No direct paid Phase 2 power, paid ingredient, paid combination, extra combat slot, faster crafting, stronger variant, or cooldown bypass. Guaranteed premium Phase 1 gadget stock is allowed.
- No paid random boxes in the first release.
- No auto-attack, homing melee, execute, long hard stun, full invisibility, or paid revive.
- No copied map, code, models, sounds, thumbnails, or branding from another Roblox experience.
- No requirement that the user write scripts, configure source files, or debug implementation.
- No actual Roblox cloud DataStore/Marketplace integration in the unpublished
  local RC. Test-place integration, authenticated purchases, migration, and
  production activation require a separate post-RC owner gate.

## Open questions

None. The user approved the detailed combat and journey defaults on
2026-07-30, including Phase 2 jump suppression, the exact basic-attack timing,
reconnect exclusion, and the eligible-finisher 30-coin floor.

## Approval gate
status: approved
<!-- When exploration is exhausted and unknowns are answered, set status: awaiting-approval. -->
<!-- That durable record is the loop guard: on a later turn read it and resume at the gate instead of re-running exploration. -->

Approved on 2026-07-30. The approval covers third-person, two phases, Phase 1
non-damaging conflict, Phase 2 respawn-score FFA, two Active slots, bounded
earnable/purchasable Phase 1 stock, and the implementation-level combat,
scenario, anti-grief, scoring, and economy defaults in both detailed contract
drafts.

## High-accuracy review receipts

Independent CLI reviews used an ephemeral isolated workspace and `CODEX_HOME`,
a temporary authentication copy removed after each run, read-only sandboxing,
`gpt-5.6-sol`, and xhigh reasoning. Command form:

`codex exec --ephemeral --ignore-user-config --skip-git-repo-check -s read-only -m gpt-5.6-sol -c model_reasoning_effort="xhigh"`

| Round | Native reviewer | Independent CLI | Result and disposition |
| --- | --- | --- | --- |
| Metis | `019fb33a-58c0-7bd1-9b70-92d16e833334` | n/a | `ITERATE`; all 24 pre-plan gaps were integrated before the review loop. |
| R1 | Momus `019fb349-039d-7d82-9764-4cd98eed9349`: `REJECT` | `019fb34f-90d2-7d31-8c29-5abb9b974272`: `ITERATE` | Integrated the complete gameplay, journey, economy, evidence, and dependency contracts. |
| R2 | Momus `019fb362-8889-7012-be8b-032b13c17910`: `ITERATE` | `019fb362-d91d-7dd0-83f8-2121910924f0`: timeout/inconclusive | Fixed the three Momus findings; the CLI timeout was not accepted as a verdict, so both reviewers were replaced fresh. |
| R3 | Momus `019fb371-78a4-7da0-801c-93b8b3464691`: `OKAY` | `019fb371-cdf4-7651-aee0-3d63c5caf73a`: `ITERATE` | Integrated all seven CLI findings and reran both reviewers fresh. |
| R4 | Momus `019fb385-003f-7073-b796-9c2fe177c0ed`: `ITERATE` | `019fb385-71f1-7f43-939d-ee52877169b6`: `ITERATE` | Closed dependency, local backend, choice/disconnect, craft tick, spawn, receipt latch, manifest, final-lane, and performance/network gaps. |
| R5 | Momus `019fb3a1-f203-7263-b47d-55f7317aa2c8`: `ITERATE` | `019fb3a2-4281-7fc1-8b71-6a058beb6530`: `ITERATE` | Added exact seven-file C-to-D mapping, lossless planning-only replacement, status inclusion, and the explicit one-time owner Studio sign-in prerequisite. |
| R6 | Momus `019fb3b1-2cb2-7911-a88e-3ad83fcc20e3`: `ITERATE` | `019fb3b1-8b3f-7e72-a587-b8ed6e6ea548`: `ITERATE` | Made every Studio gate CLI-first, added the literal bootstrap oracle, bound Tasks 22/23/F3 to file/SHA/lane, and replaced cloud Marketplace QA with local injected receipts. |
| R7 | Momus `019fb3c3-1d1b-76f3-8ce1-5d0118b8ffbb`: `OKAY` | wrapper exit 1 after review; verdict unavailable | Temporary-directory cleanup ran while the shell still occupied that directory. The auth copy was safely removed; no CLI approval was claimed and both reviewers were replaced fresh. |
| R8 | Momus `019fb3ce-d655-7c72-9faa-f8f3867fe71f`: `OKAY` | `019fb3ce-eeee-7960-9f75-8c44ad8ef19a`: `ITERATE` | Assigned launcher/shared-oracle ownership to Task 1, aligned Task 22 order, split pre-manifest `studioCandidate` from post-manifest `<frozenCandidate>`, and made Tasks 22/23/F3 inherit the oracle. |
| R9 | Momus `019fb3d9-e47c-78f0-8425-12b9fe285249`: `ITERATE` | `019fb3da-0139-7c83-896b-6f36bed1c0ad`: `ITERATE` | Scoped 60/75 seconds to readiness, added 90/525/615-second scenario walls, and declared clean exact-SHA commit-before-QA exceptions for Tasks 1, 22, and 23. |
| R10 final | Momus `019fb3e8-6c19-71d1-ac7d-6a9dca63155d`: `OKAY` | `019fb3e8-892c-73a2-9627-84dda5075ecc`: `OKAY`, exit 0 | Unconditional dual approval on the same seven-file revision. |

Every cited finding was fixed before a fresh pair was dispatched. The final
approved state remains planning-only: no Todo, Git initialization, Roblox
source, Studio launch, cloud service, purchase, or publication action has
started.
