# Roblox Food-Chain Arena Planning Brief

Date: 2026-06-26

## Request

Create a proper development plan for a Roblox game project the user wants to run under:

- Project root: `D:\develop\game\roblox`
- Experience slug/internal name: `food-chain`

Current concept:

- One shared arena, not 1v1 rooms.
- Long collection phase.
- Players collect items on the map.
- Players combine items at an altar.
- Traps near the altar create risk and conflict.
- After collection, everyone fights manually in one arena.
- Goal is monetizable Roblox gameplay, not just a prototype.

## Skills Used

- `omo:ulw-plan`: required by user invocation; planner-only workflow, explore first, ask only genuine unknowns, wait for explicit approval before writing `.omo/plans/<slug>.md`.

## Workspace Findings

- Current workspace is `C:\Users\sdj11\Desktop\bitget`.
- `.omo/drafts` and `.omo/plans` exist.
- `git status --short` failed with `fatal: not a git repository` despite a `.git` directory being present. Treat git status as inconclusive until the execution workspace is established.
- `D:\develop\game\roblox` is the approved execution root. Plan finalization
  transfers the Korean plan as `PLAN_KO.md`, the English plan and four drafts at
  their `.omo` relative paths, and the deterministic status source as
  `PROJECT_STATUS.md`; Todo 1 verifies every source/target SHA-256 before Git.

## External Facts Verified

Roblox official docs checked on 2026-06-26:

- Studio setup requires the owner to sign in with a Roblox account. Codex must
  not request or handle those credentials.
- The official Studio CLI opens a local place with
  `--task EditFile --localPlaceFile <absolutePath>`.
- Studio MCP attaches to an already-open Studio session; it does not launch or
  open the place. `StudioTestService` programmatically runs up to eight local
  clients.
- DataStoreService is server-side only; Studio access must be explicitly enabled for published test experiences, and live data should not be touched from Studio. Use `UpdateAsync` for multi-server-safe updates and wrap calls in `pcall`.
- Developer Products are repeat-purchase items such as currency, ammo, or potions. Purchase handling must use `MarketplaceService.ProcessReceipt`; `PromptProductPurchaseFinished` is not proof of a successful developer-product purchase.
- Passes are one-time purchases for special privileges or permanent benefits. Pass ownership must be checked and privileges manually assigned.
- Paid random items bought directly or indirectly with Robux require outcome and numerical odds disclosure, and `PolicyService:GetPolicyInfoForPlayerAsync` must be used for restricted users.

Official sources:

- https://create.roblox.com/docs/studio/setup
- https://create.roblox.com/docs/studio/command-line-interface
- https://create.roblox.com/docs/studio/mcp
- https://create.roblox.com/docs/studio/testing-modes
- https://create.roblox.com/docs/reference/engine/classes/StudioTestService
- https://create.roblox.com/docs/cloud-services/data-stores
- https://create.roblox.com/docs/production/monetization/developer-products
- https://create.roblox.com/docs/production/monetization/passes
- https://create.roblox.com/docs/production/monetization/paid-random-items

Because the approved deliverable is an unpublished local candidate, it cannot
claim actual cloud DataStore or Marketplace integration. The local RC verifies
the production-shaped `ProfileStore`/receipt logic through a fully local
`UpdateAsync`-compatible atomic backend with two-server, outage, lease, and
snapshot-restart fixtures. Actual Roblox cloud adapters, authenticated
receipts, and migration run only in a separately owner-approved test place
after the local RC and F1-F4.

## Recommended Core Decisions

### Project naming

Experience slug/internal name: `food-chain`

Reason:

- The user changed the target project root to `D:\develop\game\roblox` on 2026-07-30.
- Clear, ASCII-safe, descriptive.
- Better than `muk-isaseul` transliteration because tools, URLs, and collaborators will understand it.

Target path:

```text
D:\develop\game\roblox
```

### Development workflow

Recommended workflow:

- Use Roblox Studio for map/model work.
- Use filesystem source + Rojo-style sync for scripts so Codex can edit the codebase.
- Keep game rules in data/config modules so item balance can change without rewriting combat logic.
- Treat one owner-authenticated Studio profile as an explicit pre-execution
  environment prerequisite. Codex launches local files through the documented
  CLI, enables/connects MCP to the active session, and runs 6/8-client checks
  through `StudioTestService`; no agent handles account credentials.
- Keep the unpublished local candidate offline from Roblox cloud services.
  After technical RC approval, use separate owner-approved test and live places
  before enabling DataStore or monetization.

### Game loop

Recommended MVP loop:

1. Lobby/intermission: 20 seconds.
2. Collection phase: 180 seconds.
3. Altar crafting phase: overlaps collection; no separate safe crafting period.
4. Arena collapse/teleport: 10 seconds.
5. Manual free-for-all battle: max 180 seconds.
6. Results/rewards: 20 seconds.
7. Repeat.

Reason:

- One shared arena reduces matchmaking complexity.
- Long collection gives players agency.
- Altar hotspots produce conflict before the final fight.
- FFA avoids low-player-count 1v1 bracket problems.

### First MVP size

Recommended:

- Players: 6-12 per server.
- Bag: 6 active slots.
- Base items: 10.
- Combos: 5.
- Traps: 3.
- Active combat skills: one combo skill + base attack + dash.
- Currency: soft coins only at first.
- Persistence: coins, wins, cosmetics, passes. Do not persist round inventory.

### Monetization stance

Recommended first release:

- Safe monetization first: cosmetics, 2x coins, VIP daily chest, preset slots.
- Developer products later: revive token, trap shield, reroll token, coin packs.
- Avoid paid random boxes in v1 because odds disclosure and per-user restrictions add complexity.

## Proposed Initial Item Set

Base items:

1. Claw - melee damage.
2. Fang - critical chance.
3. Venom Shroom - poison.
4. Shell - armor.
5. Wing - dash cooldown.
6. Meat - max health.
7. Berry - regeneration.
8. Bone - knockback/stun resistance.
9. Eye - detection/lock-on.
10. Tail - move speed/evasion.

Combos:

1. Predator = Claw + Fang: lunge slash.
2. Serpent = Fang + Venom Shroom: poison bite/cloud.
3. Turtle = Shell + Berry: shield and sustain.
4. Hawk = Wing + Eye: fast dash/mark.
5. Brute = Meat + Bone: slam/knockback.

Traps near altar:

1. Spike floor: timed damage.
2. Poison mist: poison stacks in pulses.
3. Falling rocks: warning telegraph then impact/knockback.

## Remaining Genuine Ambiguities

1. Combat camera and control style
   - Recommended: third-person Roblox default movement with one skill button.
   - Alternative: top-down arena camera, harder to make feel good on Roblox mobile.

2. Round failure experience
   - Recommended: eliminated players become spectators until result, but can earn small participation coins.
   - Alternative: respawn as weak scavenger during same round, more complex but reduces waiting.

3. Monetization strictness in v1
   - Recommended: no paid random items in v1; add direct purchases only.
   - Alternative: add chests early with odds disclosure and PolicyService, higher complexity.

4. Tooling assumption
   - Recommended: plan assumes Rojo-style local source sync.
   - Alternative: Studio-only scripts. Easier to start, worse for Codex-assisted development and versioning.

## Intended Plan Approach After Approval

The final `.omo/plans/roblox-food-chain.md` should include:

- Folder/project bootstrap for `D:\develop\game\roblox`.
- Roblox Studio + local source layout.
- Script architecture: shared config, server round service, inventory service, crafting service, trap service, combat service, reward service, monetization service, persistence service, UI controllers.
- MVP implementation waves with dependencies.
- Exact Roblox Studio manual QA scenarios for each milestone.
- Test strategy for pure Luau rule modules plus Studio playtest checklists for Roblox-only services.
- Monetization policy guardrails and launch checklist.

## Detailed Design Revision

Date: 2026-07-30

This revision supersedes every earlier recommendation in this draft when the
two sections disagree.

### Planning State

- Intent: UNCLEAR
- Review required: true
- Status: approved; high-accuracy review in progress
- Pending action: finish the mandatory review, then stop until a later explicit execution request
- Approval authorizes the plan artifact only, not implementation.

### Components Ledger

| ID | Component | Required outcome | Status |
| --- | --- | --- | --- |
| C1 | Round flow | One complete match moves through collection/crafting and shared manual PvP without a third gameplay phase. | Locked |
| C2 | World loot | Free ingredients remain available, distributed fairly, and reappear without fixed-point camping. | Locked |
| C3 | Inventory/crafting | Ingredients, completed combinations, and altar gadgets have separate capacity and atomic state changes. | Locked |
| C4 | Phase 1 conflict | The altar is contested without direct attacks, using movement traps, protection, deception, and ingredient theft. | Locked |
| C5 | Phase 2 combat | Players repeatedly respawn and score through manual combat without paid combat power. | Locked |
| C6 | Economy/authority/QA | Phase 1 premium gadget stock is server-authoritative, bounded by cooldowns and counters, and may indirectly improve the Phase 2 loadout. | Locked |

### Locked Product Requirements

- Two gameplay phases only.
- Phase 1 combines map exploration, free ingredient collection, altar crafting, and altar conflict.
- Phase 2 gathers all rostered, connected participants into one manually controlled free-for-all arena.
- The altar remains a meaningful conflict hotspot; crafting is not a separate safe phase.
- Ingredients and completed combinations use separate capacity.
- Free and paid item classes are explicit.
- Gameplay-affecting altar gadgets use time-based cooldowns, not a hard per-match activation counter.
- Phase 1 has no direct player attacks or damage; conflict uses movement
  interference, traps, protection, deception, and ingredient theft.
- Phase 2 uses respawns and a fixed-duration score competition.
- Phase 2 permits one reusable common battle utility with identical free
  gameplay values for every player.

### Recommended Match Contract

Target roster:

- 6-12 players.
- The roster locks when Phase 1 starts.
- Late joiners remain in the lobby and enter the next round.

Timeline:

| Time | State | Rules |
| --- | --- | --- |
| 0:00-0:20 | Intermission | Show prior results, choose one altar gadget, clear round-only state. |
| 0:20-0:50 | Phase 1 opening | Ingredients spawn; altar and player damage remain locked for 30 seconds. |
| 0:50-3:20 | Phase 1 main | Collection, crafting, movement traps, protection, deception, and theft are enabled; direct attacks remain disabled. |
| 3:20-3:50 | Phase 1 frenzy | Ingredient replacement cooldowns accelerate; recipe compass updates more often; altar remains contested. |
| 3:50-4:00 | Transition | Stop new interactions, resolve or cancel active crafts atomically, remove raw ingredients, reset health, lock the loadout, and teleport players. |
| 4:00-7:00 | Phase 2 | Shared manual respawn-score FFA with a shrinking arena and one free common battle utility per player. |
| 7:00-7:20 | Results | Grant rewards, show score, build, and placement, then clear all round combat items. |

Maximum normal round length is 7 minutes 20 seconds. Phase 1 lasts 210
seconds and Phase 2 lasts 180 seconds.

### Map and Altar Layout

- Four collection sectors surround one central altar complex.
- The altar is one landmark with four interaction faces, so four players can
  craft concurrently without a queue.
- Each collection sector contains 18 authored pickup sockets; the map has 72
  sockets total.
- The altar outer ring contains authored trap pads. Traps cannot be freely
  placed on the crafting faces, exits, teleport points, or mandatory walkways.
- At least one trap-free route to the altar must remain valid for every legal
  trap layout.

### Free Ingredient Spawn Contract

There are ten free ingredient types. All have equal base rarity. Sector
preferences make routes readable, but a server-owned shuffled type bag keeps
the global supply balanced.

For `P` locked players:

- Initial active target: `clamp(3 * P + 8, 26, 44)`.
- Each pickup is anchored and claimed by the server.
- After a successful claim, that socket enters a random 10-16 second cooldown.
- A replacement uses the least-populated sector and an eligible empty socket.
- Normal replacements must be at least 25 studs from the altar and 12 studs
  from a player. Authored risk sockets in the altar ring are the exception.
- An untouched pickup relocates after 35 seconds so one remote socket cannot
  hold supply indefinitely.
- During the final 30 seconds, replacement delay becomes 7-10 seconds.
- The selected recipe compass pings the nearest required ingredient at most
  once every 20 seconds, then once every 10 seconds during the frenzy.
- The server maintains a per-type floor so no ingredient type can remain absent
  from the world while eligible sockets exist.

Balance targets:

- At least 90% of active players can complete one combination by 120 seconds.
- At least 80% enter Phase 2 with two completed combinations.
- Resource RNG alone must not create more than a 15% modeled combat-power gap
  between the 90th and 10th percentile loadouts.

### Inventory Model

Four independent stores:

1. Ingredient bag: six unstacked slots.
2. Combination loadout: exactly two Active slots and no Passive slot.
3. Phase 1 altar gadget: one equipped gadget type plus its persistent stock
   count.
4. Phase 2 battle utility: one free reusable utility type with no stock count.

Rules:

- Raw ingredients grant no combat stats while they remain in the bag.
- A pickup enters the first empty ingredient slot.
- With a full bag, pickup is rejected until the player explicitly selects one
  ingredient to replace; the game never silently deletes or swaps an item.
- A replaced ingredient becomes a world drop reserved to its prior owner for
  three seconds, becomes public after that, and expires after 20 seconds.
- Completed combinations never occupy ingredient slots and cannot be dropped,
  traded, or stolen.
- When both Active slots are full, a completed craft enters `PendingChoice`.
  The player chooses to destroy Active slot 1, destroy Active slot 2, or destroy
  the newly crafted combination. Any destroyed combination disappears without
  a world drop, ingredient refund, coin conversion, or other compensation.
- The replacement choice remains open for 10 seconds. The player may keep
  moving but cannot start another craft. Timeout or transition destroys the
  newly crafted combination and preserves both existing slots. Disconnect
  destroys the new combination first, then DNF cleanup destroys both old
  round-only combinations with the player's remaining round state.
- At transition, remaining raw ingredients convert to one soft coin each,
  capped at six, then are destroyed. Only completed combinations enter Phase 2.
- All round ingredients and combinations are destroyed at round end and never
  persist between matches.

Item states:

`Pending -> World -> Bag -> ReservedForCraft -> Consumed`

Branches:

- World timeout: `World -> Relocating -> World`.
- Full-bag rejection: item remains `World`.
- Canceled craft: `ReservedForCraft -> Bag`.
- Successful craft with an open slot: ingredients become `Consumed` and the
  combination becomes `Equipped`.
- Successful craft with two occupied slots: ingredients become `Consumed` and
  the new combination becomes `PendingChoice`.
- Replacement choice: slot 1, slot 2, or the new combination becomes
  `Destroyed`; the other two combinations become or remain `Equipped`.
- Transition, disconnect, or round end sends all invalid round state to
  `Destroyed`.

### Crafting Contract

- Recipes are deterministic and visible from the first match.
- Every recipe consumes exactly two ingredients.
- Crafting requires a 2.5-second channel at an altar face.
- Inputs are reserved at channel start and consumed only on success.
- Only explicit cancel, leaving altar range, legal displacement/control,
  disconnect, or the transition lock cancels crafting and restores both inputs.
- New craft channels are disabled three seconds before Phase 1 ends.
- No recipe tiers or random quality rolls are included in the first version.
- The MVP loadout always contains at most two combinations. Extra successful
  crafts are replacement opportunities, not extra slots.

### Ingredient and Combination Catalog

Base ingredients:

`Claw`, `Fang`, `Venom`, `Shell`, `Bone`, `Meat`, `Wing`, `Eye`, `Tail`,
and `Berry`.

All MVP combinations are Active:

| Combination | Recipe | Effect | Cooldown |
| --- | --- | --- | --- |
| Predator | Claw + Fang | Lunge up to 18 studs and deal 18 damage to the first target. | 9s |
| Serpent | Fang + Venom | Deal 12 damage and 8 poison damage over four seconds. | 10s |
| Bulwark | Shell + Bone | Reduce frontal damage by 70% for 1.5s, then shove for 6 damage. | 14s |
| Brute | Meat + Bone | Deal 16 damage in a 9-stud area and apply knockback, with no stun. | 12s |
| Raptor | Wing + Claw | Dash 22 studs and deal 15 damage to the first target hit. | 9s |
| Tracker | Eye + Tail | Reveal the nearest enemy within 70 studs for 5s; next hit gains 6 damage. | 16s |
| Turtle | Shell + Berry | Gain 24 temporary shield health for 4s; if shield remains when it expires, restore 8 health. | 18s |
| Scavenger | Meat + Berry | Restore 16 health over 4s; taking damage cancels the remaining healing. | 18s |
| Stalker | Eye + Venom | Reveal enemies below 40% health within 80 studs for 6s; the next basic hit applies 6 poison damage over 3s. | 18s |
| Swift | Wing + Tail | Gain 15% movement speed and 4 extra dash studs for 4s without resetting dash cooldown. | 16s |

Every ingredient appears in exactly two recipes. A player may equip any two of
the ten Active combinations. The MVP has no Passive combinations or Passive
slot.

### Universal Combat Budget

- Recommended camera: Roblox-style third-person.
- Base health: 100. MVP combinations do not permanently modify maximum health.
- Manual basic attack: three-hit chain dealing 9, 9, and 14 damage.
- Universal dash: 12 studs, 0.12 seconds of invulnerability, 6-second cooldown.
- Phase 2 buttons: basic attack, dash, Active 1, Active 2, and one
  battle-utility button.
- Phase 1 shows one contextual altar-gadget button while every direct attack
  and Active-combination button remains disabled.
- No auto-attacks, homing melee, hard stun longer than one second, execute
  effect, or paid Phase 2 combat ability.
- Target duel time-to-defeat: 8-12 seconds between similarly skilled players.

### Phase 1 Conflict Contract

Phase 1 has no health combat:

- Basic attack, dash damage, Active-combination effects, projectiles, and
  player-to-player damage are disabled.
- Movement remains fully available, and the universal dash may be used only
  for movement with no hitbox or damage.
- Completed combinations cannot be activated until Phase 2 and never drop.
- Legal interference is limited to slowing, short rooting, pushing, revealing,
  creating decoys, protecting a raw ingredient, or stealing one raw
  ingredient.
- A player can have only one active placed trap. Placing a new trap removes the
  old one; this is an active-object rule, not a per-match usage limit.
- Overlapping trap effects do not stack.
- A slow cannot exceed 30% or 2.0 seconds.
- A root cannot exceed 0.75 seconds and grants three seconds of root immunity.
- A push cannot exceed eight studs and cannot push a player into an
  inaccessible or instant-failure area.
- Affected players retain at least one trap-free route to every altar face.
- Theft can remove only one unsealed raw ingredient from a target holding at
  least three. The victim gains 30 seconds of theft immunity.

### Phase 2 Contract

Locked outcome: three-minute respawn-score FFA.

- Players teleport to one of 12 equidistant arena spawns with line-of-sight
  blockers.
- Health resets, Active cooldowns become ready, raw ingredients disappear, and
  Phase 1 altar gadgets are disabled.
- Three seconds of spawn protection is removed early by attacking, dashing, or
  activating an ability or battle utility.
- At zero health, the player respawns after 3.5 seconds at the legal spawn
  maximizing distance from enemies and preferring no enemy line of sight.
- Respawn restores the server-calculated current maximum health and clears
  temporary buffs, debuffs, shields, marks, healing-over-time effects, and
  projectiles. Both equipped Active combinations and existing cooldown timers
  remain.
- A knockout grants two score points. A non-killer who dealt at least 20
  effective damage during the prior eight seconds receives one assist point.
- Death removes no score. A knockout grants no heal, stat increase, cooldown
  reset, loot, or extra slot.
- The safe arena begins shrinking after 60 seconds and reaches 55% radius at
  150 seconds. Outside damage is 12 health per second and bypasses shields.
- Highest score at 180 seconds wins. Ties resolve by knockouts, effective
  damage, fewer deaths, earliest time the final score was reached, then a
  round-seeded deterministic tie breaker.
- A player joining after roster lock remains in the lobby until the next round
  and cannot enter the score match.

### Phase 2 Common Battle Utilities

Every player selects one utility during intermission or the transition. These
utilities are reusable, consume no stock, and cannot be strengthened by
currency, passes, or Robux.

| Utility | Effect | Cooldown |
| --- | --- | --- |
| Rush Boots | Increase movement speed by 12% for four seconds. | 35s |
| Guard Shell | Gain 15 temporary shield health for four seconds; remaining shield then expires. | 40s |
| Cleanse Herb | Remove poison, slow, and tracking, then reduce new slow strength by 50% for two seconds. | 45s |
| Recovery Meat | Channel for 1.5s while moving at 50% speed, then restore 15 health; taking damage cancels it. | 45s |
| Smoke Veil | Remove tracking and hide the nameplate for three seconds without invisibility or invulnerability. | 40s |

Utility rules:

- Only one utility can be equipped and it cannot be swapped during Phase 2.
- Utility cooldown is enforced by the server and survives death.
- Repeated effects do not stack; a new use refreshes only its own duration.
- Utility use cannot reset Active abilities, grant damage, hard control, full
  invisibility, teleportation, or immunity.
- Monetization may sell utility skins, sounds, and effects only; gameplay
  values remain identical.

### Reward Contract

- Finish the round: 15 coins.
- Ingredients collected: 1 coin each, capped at 10.
- First two combinations successfully equipped: 5 coins each. Replacement
  crafts and a newly crafted combination that is discarded grant no craft
  coins.
- Phase 2 elimination: 8 coins each, capped at 24.
- Placement: first 30, second 20, third 12 coins.
- AFK protection: rewards require either one completed combination plus 25
  effective Phase 2 damage, or at least 100 effective Phase 2 damage.
- Wins, placements, coins, premium gadget stock, cosmetic ownership, and
  purchase receipts persist. Round ingredients, combinations, gadget choices,
  health, and cooldowns do not persist.

### Free and Paid Item Boundary

Free-only competitive core:

- All ten world ingredients.
- All ten deterministic combinations.
- Basic attack, dash, base health, ingredient capacity, combination capacity,
  pickup speed, crafting speed, and Phase 2 rules.
- All five Phase 2 common battle utilities at identical gameplay values.
- These cannot be purchased mid-round with Robux.

Free reusable Phase 1 gadgets:

| Gadget | Effect | Per-type cooldown |
| --- | --- | --- |
| Vine Snare | Apply a 30% slow for 1.5s after a visible one-second arm time. | 45s |
| Trap Detector | Reveal nearby traps for 12s within 30 studs. | 35s |
| Smoke Pouch | Break tracking and obscure the user for 2.5s without invisibility or invulnerability. | 50s |

Earnable and directly purchasable Phase 1 gadget stock:

| Gadget | Effect | Per-type cooldown |
| --- | --- | --- |
| Seal Charm | Protect one selected raw ingredient for 45s or until it is crafted. | 60s |
| Thief Glove | After a 0.8s close-range channel, steal one random unsealed ingredient from a target holding at least three. | 75s |
| Decoy Offering | Place a fake ingredient that reveals and slows the first enemy who claims it. | 50s |
| Push Plate | Place a 1s-telegraphed trap that pushes the first enemy up to eight studs without damage. | 60s |

Cooldown and fairness rules:

- One Phase 1 altar gadget type is equipped during intermission and cannot be
  swapped after Phase 1 starts.
- Free starter gadgets are reusable and consume no stock.
- Earnable/directly purchasable gadgets consume one named stock item per
  successful activation.
- Use of a gadget starts its own per-type server cooldown and an eight-second
  global gadget lock.
- There is no hard per-match use counter.
- Purchase, reconnect, inventory changes, or duplicate stock cannot reset or
  parallelize a cooldown.
- A victim of Thief Glove gains 30 seconds of theft immunity.
- Gadget effects are disabled during the final 10 transition seconds and all of
  Phase 2.
- Every premium gameplay gadget is also earnable with soft currency or quests.
  Robux buys a guaranteed named stock bundle, never a stronger version or a
  random outcome.
- Robux may additionally buy gadget skins, trap models, theft animations,
  sounds, and altar presentation.
- Phase 2 common battle utilities never consume paid or earned stock; only
  cosmetic presentation for them can be sold.
- The first version has no paid random boxes.
- Developer Product fulfillment uses server-side `ProcessReceipt`, and stock
  and cosmetic consumable grants are idempotent.

### Server Authority and Verification Constraints

- Test strategy: tests-after for pure Luau rule modules, plus agent-executed
  Roblox Studio multi-client QA for engine, network, input, and injected local
  receipt/commerce behavior. Actual MarketplaceService callback integration
  remains `PendingExternal` for the owner-approved post-RC test place.
- The server owns phase, deadlines, pickup lifecycle, claims, inventories,
  craft results, cooldowns, damage, rewards, and win conditions.
- Clients send action intent and render approved state.
- Every pickup, altar, gadget, and attack request validates player state,
  phase, distance, arguments, ownership, and rate limit on the server.
- Test with 6, 8, and 12 simulated players, plus 50-150ms inbound and outbound
  network delay.
- Mobile QA uses landscape touch controls and confirms all mandatory combat
  actions require no more than two simultaneous contacts.
- Transition tests cover open inventory, full bag, reserved ingredients,
  canceled craft, stagger, disconnect, and cooldown edge states with zero item
  duplication or silent loss.

Official constraints independently verified on 2026-07-30:

- https://create.roblox.com/docs/projects/client-server
- https://create.roblox.com/docs/scripting/security/client-server-boundary
- https://create.roblox.com/docs/production/monetization/developer-products
- https://create.roblox.com/docs/production/monetization/paid-random-items

### Surviving Owner Decisions

The user locked Phase 2 to respawn-score FFA, Phase 1 to no direct attacks, and
the camera to Roblox-style third-person. No owner decisions remain.

## Gameplay Scenario Expansion Gate

Date: 2026-07-30

Status: approved by owner on 2026-07-30

The owner subsequently requested implementation-level design for the basic
attack, all combat interactions, complete player journey, and reward economy.
The following approval drafts are the latest source for those details:

- `.omo/drafts/roblox-food-chain-gameplay-scenarios.md`
- `.omo/drafts/roblox-food-chain-player-economy-contract.ko.md`

Where those drafts conflict with an earlier recommendation in this planning
brief, the newer drafts are the announced default. The prior owner-locked
product scope remains unchanged. The theoretical reward maximum is corrected
to 95 coins because the six-coin raw-ingredient conversion is part of the
formula.

The owner explicitly approved these implementation-level defaults and asked
for the final English and Korean plans to be updated.

## Final Plan Review

Date: 2026-07-30

Status: `reviewed-approved`

The mandatory dual high-accuracy review completed on the same seven-file
revision. Native Momus session
`019fb3e8-6c19-71d1-ac7d-6a9dca63155d` returned unconditional `OKAY`.
The independent isolated `gpt-5.6-sol`/xhigh Codex CLI session
`019fb3e8-892c-73a2-9627-84dda5075ecc` returned unconditional `OKAY` with exit
code 0. Full retry and fix receipts are preserved in
`.omo/drafts/roblox-food-chain.md`.

Planning now stops. Todo 1 begins only after a later explicit execution request
and the announced one-time owner Studio sign-in prerequisite; Codex never
requests or handles credentials.
