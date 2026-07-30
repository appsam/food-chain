# Roblox Food-Chain Gameplay Scenarios

Status: approved by owner on 2026-07-30.

This contract is authoritative for implementation details but does not itself
authorize implementation. Execution requires a later explicit request.

## 1. Match Clock And State Topology

One match lasts at most 440 seconds:

| Clock | Global phase | Server-owned rules |
| --- | --- | --- |
| 0-20s | Intermission | Load profiles, show the shop, select one Phase 1 gadget and one free Phase 2 utility, then lock the roster. |
| 20-50s | Phase1Opening | Spawn ingredients and enable movement/pickups. Altar, gadgets, attacks, damage, and Active abilities remain disabled. |
| 50-200s | Phase1Main | Enable collection, altar crafting, non-damaging gadgets, theft, and movement-only dash. |
| 200-230s | Phase1Frenzy | Keep the same permissions; use 7-10s ingredient respawns and 10s recipe-compass refresh. |
| 230-240s | Transition | Reject new interactions, resolve inventory atomically, clear raw items/gadgets, lock zero to two equipped Actives in the two slots, and teleport. |
| 240-420s | Phase2 | Run third-person respawn-score FFA. |
| 420-440s | Results | Freeze combat, rank, grant one idempotent reward, show the build, then clear round state. |

Implementation uses three top-level axes:

- `GlobalPhase`: untimed `WAITING_FOR_6` plus the seven timed rows above. The
  440-second round clock never pauses after intermission begins.
- `PlayerSubstate`: a composite
  `{Participation, Interaction, CombatLife}`. Each component is validated
  independently using the state tables in the Korean player/economy contract.
- `ModalOverlay`: at most one of `PROFILE_STATUS`, `RESULTS`,
  `NEXT_ROUND_WAIT`, `RESPAWN`, `ACTIVE_REPLACE`, `AFK_WARNING`,
  `FULL_BAG_OFFER`, `CRAFT_PROGRESS`, `INVENTORY_RECIPE`, or `SHOP`, selected
  by the priority table in the Korean player/economy contract.

`PHASE_HUD` is a non-modal layer. `RecipeCompass` is a view within
`INVENTORY_RECIPE`. Closing an overlay never mutates game state unless the
server accepts its versioned request.

Late joiners and players reconnecting after roster lock enter `Waiting` and
join the next intermission. They cannot re-enter the current round.

## 2. Phase 1 Player Scenario

1. The new player enters intermission with `Vine Snare` and `Rush Boots`
   selected by default. All ten recipes are visible immediately.
2. During the 30-second opening, the player follows the recipe compass and
   collects ingredients. Each of the six ordered bag slots holds one raw item;
   items do not stack and duplicates are legal.
3. A normal pickup fills the lowest empty slot. With a full bag, the player
   receives one live eight-second replacement overlay. The world pickup remains
   claimable. The offer carries `pickupId`, `pickupVersion`, `expiresAt`, and
   all six per-slot versions. Confirmation sends the selected slot and those
   expected versions; the server locks the pickup and inventory together and
   rechecks phase, range within 10 studs, pickup identity/version/world state,
   expiry, and, only when no slot is empty, the selected-slot version.
4. A replaced ingredient becomes a world drop reserved to its prior owner
   for 3s, becomes public afterward, and expires 20s after creation.
5. If theft created an empty slot before confirmation, the server inserts the
   pickup into the lowest empty slot and preserves the selected slot. Otherwise
   it requires the selected-slot version and swaps atomically. A claimed,
   moved, expired, pickup-version-changed, or required-slot-version-changed
   target closes the offer with no inventory or world mutation.
6. At one of four altar faces, selecting a valid recipe reserves two bag
   slots and starts a 2.5-second channel under a three-second face lease.
   Busy faces have no queue. Voluntary cancel, legal displacement,
   disconnect, or transition restores reserved inputs unchanged.
7. Crafting an already equipped recipe is rejected before reservation.
   The first distinct recipe equips slot 1 and the second equips slot 2.
8. A third distinct craft consumes its ingredients and creates a
   ten-second `PendingChoice`. The player destroys slot 1 and equips the new
   item, destroys slot 2 and equips the new item, or destroys the new item.
   Every destroyed combination vanishes without drop, refund, or coin.
9. Timeout or transition destroys only the pending new combination and
   preserves both old slots. Disconnect first destroys the pending new
   combination, then the DNF/PlayerRemoving cleanup destroys both old
   round-only combinations with the rest of that player's round state. No new
   2.5-second channel may begin at or after Phase 1 tick 12420
   (`207.000s`).

### Altar Anti-Grief Contract

- Character-to-character collision is disabled inside the altar inner ring.
- A player may own one placed trap. Placing another removes the old trap.
- A slow is at most 30% for 2s, a root at most 0.75s followed by 3s root
  immunity, and a push at most 8 studs.
- The first hostile displacement that cancels a craft works normally. It
  grants an eight-second protection token. The next craft begun in that
  window consumes the token and cannot be canceled by player-created
  movement; slow/reveal feedback may still apply.
- Void contact in Phase 1 is relocation, not death. The server cancels the
  craft, restores reserved inputs, preserves inventory/cooldown state, and
  returns the player to the sector safe anchor after 1s.

| Class | Gadget | Exact effect | CD | Coin price |
| --- | --- | --- | ---: | ---: |
| Free reusable | Vine Snare | After a visible 1s arm time, slow the first enemy by 30% for 1.5s. | 45s | - |
| Free reusable | Trap Detector | Reveal traps within 30 studs for 12s. | 35s | - |
| Free reusable | Smoke Pouch | Remove tracking and hide name/outline for 2.5s; no invisibility or invulnerability. | 50s | - |
| Named stock | Seal Charm | Protect one selected unsealed raw ingredient for 45s or until crafted. | 60s | 45 |
| Named stock | Thief Glove | Channel 0.8s at close range, then steal one server-random unsealed, unreserved raw item from a target holding at least three; victim gains 30s immunity. | 75s | 60 |
| Named stock | Decoy Offering | Place a false ingredient for 20s; its first enemy claimant is revealed for 8s and slowed 30% for 1.5s. | 50s | 45 |
| Named stock | Push Plate | After a visible 1s arm time, push the first enemy up to 8 studs with zero damage. | 60s | 45 |

One type is equipped for the round. Vine, Decoy, and Push share the
one-active-placed-object limit. Successful named-stock activation consumes one
owned unit and starts its type cooldown plus the eight-second global gadget
lock. Invalid target or placement consumes neither stock nor cooldown. There
is no separate per-match activation cap, and every named stock item is
earnable with coins.

## 3. Phase 2 Combat Contract

### Basic Attack

Base health is 100. One press starts B1; holding never auto-repeats.

| Stage | Damage | Start | Startup | Active | Accepted next tap |
| --- | ---: | ---: | ---: | ---: | --- |
| B1 | 9 | 0.00s | 0.18s | 0.10s | B2 at 0.28-0.50s |
| B2 | 9 | 0.50s | 0.20s | 0.10s | B3 at 0.80-1.05s |
| B3 | 14 | 1.05s | 0.25s | 0.12s | none |

Missing an input window ends the chain. Hit or miss does not change the
accepted stage. The next B1 gate is 0.90s after B1 only, 1.80s after B2, or
2.70s after B3. A perfect basic-only sequence defeats 100 HP on the fourth
chain's B1 at approximately 8.3 seconds.

Each stage can hit exactly one target. The server checks root centers inside
7.5 horizontal studs, a 70-degree full cone, 4.5 studs of vertical
difference, and line of sight. It chooses smallest yaw error, then horizontal
distance, then UserId. There is no lock-on, aim assist, homing, forced lunge,
or basic multi-hit.

B1/B2 cause presentation-only flinch. B3 applies a 0.20s action lock and a
5-stud swept horizontal push only when it removes positive shield or HP.
From startup through active end, another basic, dash, Active, or utility
cannot begin. Movement and camera remain available.

### Universal Dash

- Travel 12 studs over 0.24s in camera-yaw direction.
- Phase 2 combat invulnerability covers the first 0.12s.
- Recovery is 0.38s after travel and cooldown is 6s from accepted activation.
- The server sweeps the character capsule and stops before geometry.
- Phase 1 uses the same travel/recovery/cooldown with no combat hitbox,
  invulnerability, or trap immunity.

Voluntary jump is disabled in Phase 2 on client and server. Gravity, ramps,
falls, and server-owned knockback remain legal.

### Active Ability Timing

| Active | Accepted effect | Startup / recovery | CD |
| --- | --- | --- | ---: |
| Predator | Sweep-dash 18 studs over 0.24s, full width 5, hit first target for 18. | 0.22 / 0.32s | 9s |
| Serpent | One basic-geometry target takes 12, then 2 poison at +1/+2/+3/+4s. | 0.24 / 0.30s | 10s |
| Bulwark | Frontal +/-60 degrees direct damage -70% for up to 1.5s; release after 0.4s or auto-release deals 6 and pushes 6 in a 100-degree, 7.5-stud cone. | 0.10 / 0.30s | 14s |
| Brute | All LOS enemies within horizontal radius 9 and vertical 4.5 take 16 and push 8; no stun. | 0.50 / 0.45s | 12s |
| Raptor | Sweep-dash 22 studs over 0.28s, full width 5, first target takes 15. | 0.14 / 0.28s | 9s |
| Tracker | Nearest LOS enemy within 70 is marked 5s; next direct hit on that target gains 6 and consumes mark. | 0.20 / 0.20s | 16s |
| Turtle | Gain 24 shield for 4s; natural expiry with shield remaining heals up to 8. | 0.15 / 0.20s | 18s |
| Scavenger | Heal 4 at +1/+2/+3/+4s; any positive shield or HP damage cancels future ticks. | 0.25 / 0.15s | 18s |
| Stalker | Mark all non-Smoked enemies below 40% HP within 80 for 6s; first basic hit on a marked target poisons 2 at +1/+2/+3s and consumes all marks. | 0.20 / 0.20s | 18s |
| Swift | Gain 15% speed and +4 dash distance for 4s without changing the dash deadline. | 0.10 / 0.10s | 16s |

Tracker and Stalker reject with no cooldown when no eligible target exists.
Every other accepted Active starts cooldown immediately even if it later
misses or is interrupted. Cooldown deadlines continue through death.

Positive speed uses only the strongest bonus and negative speed only the
strongest slow: `base * (1 + maxBonus) * (1 - maxSlow)`. Bulwark caps final
speed at 60% base. One poison may exist on a victim; a new poison replaces it
only when its unticked total is strictly greater. One shield pool may exist;
a new shield is rejected without cooldown when its nominal value is not
greater than the current remaining shield. Replacement never triggers
Turtle's expiry heal.

`Cleanse` removes poison, slow, and Tracker/Stalker marks. `Smoke` removes
those marks and prevents new marks for 3s, but is not invisibility. The five
common utilities remain free and identical for all players.

| Utility | Exact effect | CD |
| --- | --- | ---: |
| Rush Boots | Increase movement speed 12% for 4s. | 35s |
| Guard Shell | Gain 15 shield for 4s; any remainder expires with no heal. | 40s |
| Cleanse Herb | Remove poison, slow, and tracking; new slow strength is halved for 2s. | 45s |
| Recovery Meat | Channel 1.5s at 50% speed, then heal 15; positive shield/HP damage cancels. | 45s |
| Smoke Veil | Remove tracking and hide the nameplate for 3s; no invisibility or invulnerability. | 40s |

### Cancellation Contract

- Rejected, duplicate, stale, or rate-limited requests change nothing.
- An accepted dash, Active, or utility starts cooldown immediately. A later
  miss, collision, B3 interruption, death, or deadline does not refund it.
- Death, disconnect, transition, or Results cancels startup, queued strikes,
  channels, root movement, hitboxes, and owned projectiles. Poison already
  attached to another living target continues with its original attribution.
- B3 action lock can cancel startup or a channel but never rewinds damage or
  movement that became active in an earlier tick.
- Positive shield or HP damage cancels only effects explicitly marked
  damage-interruptible. Protected or zero damage does not.
- Starting an accepted non-basic action after a basic stage's active interval
  closes any queued continuation, but the deepest committed B1 gate remains.

### Server Resolution And Network Contract

- A fixed-step 60 Hz coordinator owns action acceptance, hit evaluation,
  damage packets, deaths, and score. Durations round upward to integer ticks.
- Clients send only action ID, monotonic sequence, client timestamp, and
  camera yaw. They never send target, hit, damage, cooldown, or score.
- Rewind allowance is
  `clamp(smoothedRTT / 2 + 50ms, 100ms, 150ms)`. Historical geometry and LOS
  must pass, while current LOS, spawn protection, and dash invulnerability
  may still veto the hit.
- All hits on one tick evaluate against one pre-damage alive snapshot, damage
  applies as a batch, and deaths resolve afterward. Committed same-tick lethal
  attacks may therefore trade.
- Direct damage resolves through invulnerability, geometry/LOS, bonuses,
  Bulwark, shield, HP, ledger, then death/reaction. Attached damage-over-time
  no longer checks geometry. Arena pressure respects spawn protection but
  bypasses dash invulnerability, Bulwark, and shields.
- Phase 2 deadline rejects impacts and DOT ticks at or after the end tick,
  cancels pending actions, and freezes one score snapshot.

## 4. Death, Spawn, And Score

Death clears the victim's actions, temporary buffs/debuffs, shield, marks,
healing, and owned in-flight attacks. It preserves the two-slot loadout with
its zero to two equipped Actives and all absolute cooldown deadlines. Respawn
occurs after 3.5s at full current max HP.
Poison already attached to another player survives its source's death.

The arena is 240 studs in diameter with a starting safe-circle radius of 120.
It has exactly 12 authored spawn directions at radius 90, each with a validated
walkable radial corridor from radius 40 through 90. At each spawn evaluation,
project direction `Axx` to radius `min(90, currentSafeRadius - 8)` before
testing it; at the final safe radius 66 every candidate is therefore at radius
58. A candidate must be 6 studs from any character, 32 studs from every enemy,
and outside enemy LOS within 55 studs. Choose greatest minimum enemy distance,
oldest last use, then anchor ID. If none qualifies, choose fewest LOS enemies,
then greatest distance/oldest use/anchor ID and grant 5s rather than 3s
protection.

Spawn allocation is tick-batched and deterministic:

- Initial Phase 2 allocation sorts the locked roster by
  `hash(roundSeed, UserId)`, then UserId.
- Respawns due on the same tick sort by respawn-due tick, death-accepted tick,
  then UserId.
- Each selected projected anchor is reserved immediately until the batch ends.
  Later players in that batch treat every reservation as an enemy character
  for 6-stud occupancy, minimum-distance, and LOS tests, and the anchor's
  `lastUsedTick` becomes the allocation tick.
- With zero live enemies and zero earlier reservations, minimum enemy distance
  is positive infinity and LOS count is zero; the oldest last-use value, then
  anchor ID, breaks the tie. The algorithm never evaluates an empty minimum
  as zero.

Protected players do not collide with characters. Only a server-accepted
basic, dash, Active, or utility removes protection, immediately before that
action starts. A rejected request or ordinary movement does not.

The arena starts shrinking at Phase 2 second 60 and reaches 55% of its
starting radius at second 150. Outside pressure is 12 HP/s. Spawn anchors are
always chosen inside the current safe boundary; if a runtime map fault places
a protected player outside, protection wins and the server relocates them.

For one death, let `D` be each opponent's player-authored effective damage in
the preceding eight seconds and `T` the total. Effective damage is actual HP
loss plus enemy shield removed after mitigation, capped by available
HP/shield; zone, fall, expiry, overkill, blocked packets, and future DOT are
excluded.

- KO qualification: `D >= max(20, 0.25 * T)`.
- A qualifying direct lethal dealer receives the KO. Otherwise choose highest
  qualifying `D`, latest contribution, then lowest UserId.
- With no qualifier, a direct player lethal falls back to its dealer; an
  environmental lethal has no KO.
- Exactly one non-KO player may assist:
  `D >= max(20, 0.20 * T)`, using the same tie order.
- KO gives 2 score; assist gives 1. One death creates at most 3 total points.

To suppress arranged farming, track unordered player pairs. Their third and
later death inside a rolling 45s window yields no score or KO coin when the
life lasted under 12s, the victim dealt under 20 effective damage to any
third player since spawn, and no third party qualified on that death.

Match ties resolve by score, KOs, effective damage, fewer deaths, earliest
time the final score was reached, then round-seeded order.

Disconnect closes the current life and runs environmental attribution exactly
once so a recent qualified attacker cannot be denied a KO. The disconnected
player receives no round reward and cannot re-enter combat that round.

## 5. Reward And Monetization Contract

Eligible reward:

`15 finish + min(real pickups, 10) + 5 * min(first empty-slot equips, 2) + 8 * min(scored KOs, 3) + placement + min(raw slots at transition, 6)`

Placement is 30/20/12 for first/second/third. Thief transfers do not count as
pickups, replacement crafts do not repeat equip coins, assists do not count
as KOs, and remaining raw items convert once before destruction. The
theoretical maximum is `15 + 10 + 10 + 24 + 30 + 6 = 95`, not 89 or 94.

A production economy round requires at least six rostered players. Reward
eligibility requires connection at Results, at least 90 server-observed active
seconds, and either (a) at least one first-empty-slot Active craft plus 25
effective Phase 2 damage or (b) 100 effective Phase 2 damage.

The server accumulates at most one active second per player per server second
during Phase 1 or Phase 2 when it observes either self-propelled movement or at
least one accepted gameplay action in that second. Forced movement,
camera-only movement, rejected requests, shop/loading/waiting/respawn time, and
`AFK_SUSPENDED` time add zero. Qualifying ingredient collections count only the
first normal acquisition of each server-natural-spawn lineage; replacement-drop
reacquisition, theft, decoys, and recirculation of the same lineage add zero.

At 45s without self-propelled server-observed movement or an accepted gameplay
action, Phase 2 shows a 15s AFK warning. At 60s it removes the avatar from
combat so it cannot be farmed for score. A later meaningful action returns the
player through the normal 3.5s respawn path. This runtime protection does not
itself satisfy reward eligibility.

Announced default: an eligible finisher receives at least 30 coins. This makes
the most expensive 60-coin named stock reachable in at most two completed
eligible matches while preserving the 95 maximum. This floor is reversible
before implementation and must be tested against inflation.

Suggested one-unit soft-currency prices are Seal 45, Thief 60, Decoy 45, and
Push 45. The same named stock may be sold directly for Robux in guaranteed
bundles, but never with stronger values, extra Active slots, Phase 2 power,
cooldown resets, random outcomes, or paid revives. Every external product entry
remains `Enabled=false` and `ExternalProductId=null`; its prompt and purchase UI
stay disabled until the owner supplies and separately approves a real test or
production ID.

Release cohorts must keep premium-stock effects within all limits:

- two-Active completion rate increase at most 8 percentage points;
- Phase 2 damage per 60 active seconds increase at most 5%;
- Phase 2 mean score increase at most 5%;
- win-odds ratio at most 1.15.

Run four matched experiments, one for each named gadget, and use the same
10,000 round seeds in every experiment. Both cohorts use identical bot policy
`BotPolicy_v1`, skill parameters, spawn RNG, recipes, utility, equipped named
gadget, and one earned unit of that gadget; all other named stock is zero. The
premium cohort alone receives one additional purchased unit at intermission
tick 0 before roster lock. Both policies attempt the equipped gadget on the
first deterministic policy opportunity after cooldown/global-lock expiry; the
source of a unit never affects policy or targeting. Thus the only variable is
usable quantity 1 versus 2 for the tested gadget, independent of any eventual
bundle size or Robux price. Reports calculate per-gadget and worst-case
two-Active completion-rate difference, damage per 60 active seconds, mean
score, and wins/nonwins odds. A zero denominator invalidates the fixture
instead of passing it.

All 45 distinct Active pairs across five utilities are tested. No pair may
exceed median mean score by more than 10% or median top-three odds by more
than 1.25 times.

## 6. Cross-Device Controls

| Action | Keyboard/mouse | Gamepad | Landscape touch |
| --- | --- | --- | --- |
| Move/camera | WASD/mouse | sticks | joystick/camera drag |
| Interact | F | X | 64px context button |
| Basic | LMB | RT | 72px attack |
| Dash | Shift | B | 56px dash |
| Active 1 / 2 | Q / E | LB / RB | two 56px buttons |
| Phase 1 gadget | G | D-pad Down | 56px gadget button |
| Phase 2 utility | R | Y | 56px utility button |
| Recipe compass | C | D-pad Up | 48px compass |
| Bag | Tab | View | 48px bag |

Phase-invalid actions stay visible only when they help explain the locked
loadout; otherwise the HUD swaps Phase 1 and Phase 2 controls. Every mandatory
action requires at most two simultaneous touch contacts. All feedback uses
localized server reason codes and must fit Korean text inside safe-area,
chat, and top-bar bounds.

## 7. Local RC Performance And Network Gates

Measure after a 60-second warmup. The 12-player synthetic case runs for 30
minutes; the 6-client full round and 8-client Studio stress round use the
complete 440-second lifecycle. These are hard local-candidate gates:

The shared Studio multiplayer runner separates startup from scenario runtime.
Its readiness gate has a 60-second inner deadline and a 75-second watchdog to
observe exactly N Players and N unique one-time ready clients with no extra,
duplicate, or project-error signal. Those limits stop at readiness. Bootstrap
ends there and has a 90-second launch-to-cleanup wall. Every full 6/8-client
case then receives a separate 525-second post-readiness window: 60 seconds of
warmup, the complete 440-second lifecycle, and 25 seconds of scheduling and
evidence allowance. Terminal cleanup has 15 seconds, so the full process wall
is 615 seconds from launch through return to Edit mode with zero child
processes. `EndTest` occurs exactly once at whole-case success or failure;
readiness, scenario, or process timeout/error invokes `LeaveTest` when
`CanLeaveTest()` before the bounded cleanup. The 10Hz and accepted-action
sample minima below are collected during the post-readiness warmup/lifecycle,
never inside the readiness deadline.

- Server frame time: p95 at most 16.7ms and p99 at most 33.3ms; fixed-step
  combat backlog never exceeds two ticks.
- Memory: server Lua heap grows at most 16 MiB and total server memory at most
  64 MiB over the 30-minute window. Within 10 seconds after Results, live
  round-owned Instance count returns to warm baseline plus at most 2%.
- Application Remote traffic per player: inbound p95 at most 8 KiB/s,
  outbound p95 at most 24 KiB/s, and no one-second combined burst above
  64 KiB/s. Rejected fuzz traffic is counted before throttling.
- With symmetric 50ms and 150ms injected one-way delay, accepted input to
  authoritative acknowledgement p95 is at most 180ms and 380ms respectively.
  Authoritative state converges on every connected client within 700ms p99 at
  the 150ms profile.
- Client frame time: desktop/gamepad p95 at most 25ms; phone/tablet landscape
  emulator p95 at most 33.3ms; every target p99 is at most 50ms.
- Frame metrics sample every frame; memory/Instance/Remote throughput use a
  rolling one-second window sampled at 10Hz; acknowledgement/convergence
  fixtures generate at least 1,000 accepted actions per latency profile. Each
  reported metric therefore requires at least 1,000 samples after warmup.
  Missing samples, NaN, zero denominators, project-owned errors, phase
  deadlock, duplicate mutation, or threshold excess fails the gate rather than
  becoming a limitation note.

Real-device performance remains later human QA, but does not make these local
budgets conditional.

## 8. Deterministic Acceptance Scenarios

All combat traces use 60 Hz integer ticks and `10 HealthUnits = 1 HP`.
Durations round upward to ticks. Percentage mitigation uses
`floor(rawUnits * multiplier + 0.5)`, then shield loss, then HP loss. Each
fixture asserts the complete ordered event ledger, not only the final state.

### `combat_trade_rewind`

- Seed `41001`; players A/UserId 101 and B/UserId 202 start at `(0,0,0)` and
  `(0,0,6)`, face each other, have 90 HealthUnits, and have no effects.
- At server tick 600 both submit sequence 1, B1, client timestamp tick 594,
  with smoothed RTT 100ms. The rewind allowance is exactly 6 ticks.
- Both requests are accepted at tick 600. B1 startup is 11 ticks, so both hit
  at tick 611. Historical range/cone/LOS at tick 594 and current LOS at tick
  611 pass. One pre-damage snapshot yields two 90-unit packets in one batch.
- At tick 611 both reach 0 once. Each direct lethal dealer receives one scored
  KO, 2 score, and one KO reward-ledger increment; neither receives an assist.
- Variant `current_los_blocked` inserts an opaque wall before tick 611:
  both packets are rejected and health remains 90/90.
- Variant `dash_iframe` gives B an accepted dash at tick 604. Its 8-tick
  invulnerability interval is `[604,612)`, so A's tick-611 packet deals zero.

### `transition_atomic`

- Seed `41002`; Phase 1 local tick 0 is the start of `P1_OPENING`; transition
  starts at local tick 12600. New crafts are rejected from tick 12420
  (`207.000s`) onward.
- Player A begins a valid `Claw:c1 + Fang:f1 -> Predator` craft at the last
  legal start tick 12419 (`206.983333...s`). Its 150-tick channel completes at
  tick 12569 (`209.483333...s`), consumes exactly
  `c1/f1`, releases the face lease, and equips Predator once.
- Player B enters transition with old slots `Turtle/Swift` and pending
  `Serpent`. At tick 12600 only pending Serpent is destroyed; the old slots
  remain unchanged.
- Player C has six raw item identities in six slots. Transition records exactly
  six raw-conversion coins, then destroys all six once. All live offers,
  reservations, placed gadgets, Phase 1 effects, HP, and round-only objects are
  cleared once; the two equipped Actives are locked for Phase 2.
- Player D starts a craft with identities `bone:d1/meat:d2`, touches the Phase
  1 void at tick 12000, and is relocated at tick 12060. The craft is canceled,
  the identical two inputs return to their original slots, inventory and
  persistent gadget cooldown deadlines remain unchanged, and no death occurs.

### `ability_pipeline`

| Case | Initial state and action | Exact oracle |
| --- | --- | --- |
| Bulwark/B3 | Bulwark guard active; raw B3 is 140 units | `floor(140*0.30+0.5)=42` units pass; positive damage triggers B3 push/action lock |
| Turtle/Guard reject | Turtle shield has 240 units; use 150-unit Guard Shell | Guard rejects, starts no cooldown, and shield remains 240 |
| Turtle/Guard replace | Turtle shield has 100 units; use 150-unit Guard Shell | Shield becomes 150; replaced Turtle never grants expiry heal |
| Poison dominance | Serpent has 80 unticked units in four 20-unit ticks; Stalker proposes 60 | Stalker rejects at remaining 80 and 60; after two Serpent ticks leave 40, Stalker replaces it with 60 |
| Cleanse/Smoke | Target has poison plus Tracker/Stalker marks | Cleanse removes poison, slow, and all marks; Smoke removes and prevents marks for exactly 180 ticks |
| Scavenger cancel | Start at 700 HP units; Scavenger accepted at tick 0 | Heal 40 at tick 60; a 10-unit damage packet at tick 61 cancels ticks 120/180/240 |
| Arena pressure | Unprotected target is outside the ring | Lose 2 units every tick, 120 units per second; shield, Bulwark, and dash iframe are bypassed; spawn protection prevents all pressure |

### `spawn_fallback`

Seed `41004` uses safe radius 120 and these 12 authored anchors. Every anchor
is threatened, so normal eligibility fails.

| ID | X | Z | LOS enemies | Minimum enemy distance | Last-used tick |
| --- | ---: | ---: | ---: | ---: | ---: |
| A01 | 90 | 0 | 3 | 18 | 90 |
| A02 | 78 | 45 | 2 | 24 | 80 |
| A03 | 45 | 78 | 3 | 28 | 70 |
| A04 | 0 | 90 | 2 | 26 | 60 |
| A05 | -45 | 78 | 2 | 29 | 50 |
| A06 | -78 | 45 | 3 | 31 | 40 |
| A07 | -90 | 0 | 1 | 30 | 100 |
| A08 | -78 | -45 | 1 | 27 | 20 |
| A09 | -45 | -78 | 2 | 31 | 10 |
| A10 | 0 | -90 | 4 | 20 | 0 |
| A11 | 45 | -78 | 2 | 25 | 30 |
| A12 | 78 | -45 | 3 | 22 | 110 |

Fallback order is fewest LOS enemies, greatest minimum distance, oldest
last-use, then anchor ID, so every repeat selects A07. The spawn is
non-colliding and protected for 300 ticks. A stale/rejected utility request at
spawn+30 does not break protection; an accepted utility at spawn+60 breaks it
immediately before the utility resolves.

Variant `spawn_late_shrink` runs at Phase 2 tick 9000 with safe radius 66.
All 12 directions project from radius 90 to radius 58 on their validated
corridors. After projection, the fixed enemy/blocker fixture must produce this
separate server raycast/distance oracle:

| ID | Projected X | Projected Z | LOS enemies within 55 | Minimum enemy distance | Walkable |
| --- | ---: | ---: | ---: | ---: | --- |
| A01 | 58 | 0 | 3 | 16 | yes |
| A02 | 50 | 29 | 2 | 21 | yes |
| A03 | 29 | 50 | 3 | 27 | yes |
| A04 | 0 | 58 | 2 | 25 | yes |
| A05 | -29 | 50 | 2 | 28 | yes |
| A06 | -50 | 29 | 3 | 30 | yes |
| A07 | -58 | 0 | 1 | 29 | yes |
| A08 | -50 | -29 | 1 | 26 | yes |
| A09 | -29 | -50 | 2 | 30 | yes |
| A10 | 0 | -58 | 4 | 19 | yes |
| A11 | 29 | -50 | 2 | 24 | yes |
| A12 | 50 | -29 | 3 | 20 | yes |

Every projected candidate remains over 6 studs from a character but fails
normal eligibility because it is under 32 studs from an enemy and/or has LOS.
Fallback ordering therefore selects projected A07 at exactly `(-58,0)` over
A08 by greater minimum distance, proves radius `safeRadius-8`, and grants the
same 300-tick non-colliding protection.

Variant `initial_spawn_batch` starts with zero live enemies, all 12
`lastUsedTick=-infinity`, and the round-seeded roster ordering above. For
6/8/12 players, the first N reserved directions must be the prefix of
`A01,A07,A04,A10,A02,A03,A05,A06,A08,A09,A11,A12`; the first player observes
minimum distance `+infinity`, and later players treat earlier reservations as
enemies.

Variant `simultaneous_respawn_batch` gives two players the same respawn-due
tick and no live enemies. Lower death-accepted tick, then lower UserId, is
allocated first at A01; the second sees A01 reserved and receives A07. Reversing
request arrival order does not change either result, and no same-tick player
shares a projected anchor.

### `score_ledger`

All contributions are inside the preceding 480 ticks unless stated otherwise.

| Case | Contributions and lethal event | Exact oracle |
| --- | --- | --- |
| Qualified direct | A101=30 HP, B202=25 HP and B is direct lethal; `T=55` | B gets KO/2, A gets the sole assist/1 |
| Environmental attribution | A101=30 HP, B202=10 HP, then zone lethal; `T=40` | A is the only qualifier and gets KO/2; no assist |
| Direct fallback | C303 deals only 5 HP as direct lethal; `T=5` | C gets fallback KO/2; no assist |
| Full tie chain | A101 and B202 each deal 25 HP at the same latest tick, then zone lethal | A wins by lower UserId and gets KO/2; B gets assist/1 |
| Rapid-pair suppression | Same pair deaths occur at ticks 100, 1000, 1910; after the fixed respawn at tick 1210 the third life is 700 ticks, victim dealt 19 HP to a third player, no third party qualifies | Third death grants zero KO, assist, score, and KO coin |

Only an accepted `scoredKO` increments the KO component of the reward ledger.
Every death emits at most one KO, one assist, and three total score.
