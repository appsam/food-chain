# Ingredient supply

`SpawnService` owns free ingredient supply on the server. It observes
`RoundService` and creates pickups only during Phase 1. Transition, Phase 2,
results, cancellation, and service stop remove active supply and invalidate
pending replacement timers.

The locked supply rules are:

- Ten equal-rarity ingredient types are drawn from a seeded shuffled bag.
- The active target is `min(clamp(3 * lockedPlayers + 8, 26, 44), authored socket capacity)`.
- Missing types are repaired whenever an eligible empty socket exists.
- Placement chooses a least-populated sector, then a seeded eligible socket.
- Normal sockets require 25 studs of altar clearance and 12 studs of player
  clearance. Only trusted authored sockets with `AuthoredRiskSocket = true`
  bypass those checks.
- A successful claim schedules a 10-16 second replacement, or 7-10 seconds in
  frenzy. The replacement avoids the source socket when another socket works.
  If every eligible socket is temporarily unavailable, the typed demand remains
  pending and retries once per deterministic one-second backoff. Pending demand
  is bounded by the current target deficit and is invalidated at transition or
  round replacement.
- Untouched pickups relocate after 35 seconds and increment their generation.
- Selected-recipe compass requests return only the nearest active required
  ingredient, at most every 20 seconds normally and 10 seconds in frenzy.

Claims receive a server `Player`, validate active roster membership, range,
round state, pickup identity, and generation, and remove the pickup before one
immutable `IngredientGrantRequest` / `IngredientClaimReceipt` callback is
published. Inventory mutation remains the responsibility of Todo 9.

Clients cannot choose spawn type, socket, cooldown, relocation, claim identity,
or compass result. The only client-facing supply request is a payload-free
compass request; all inputs used to resolve it are server-owned.

The focused Studio suite is selected with `-Suite spawn`. Its deterministic
10,000-seed journey case rotates through 6-, 8-, and 12-player rosters on one
shared production `SpawnModel` per seed. It uses the real 72 authored sockets,
four sectors, altar center and face geometry, ten ingredients, ten recipes, and
round timings. Fixed-policy players travel authored distances at Roblox's
locked 16-stud walk speed with no distance multiplier, contend atomically for
pickup generations, hold at most six unstacked ingredients, and assign zero
elapsed interaction time to an instantaneous successful pickup claim. At an
altar arrival the model checks only current face state. A free face starts the
locked 150-tick channel; four busy faces return `FACE_BUSY` immediately with no
reservation or queue. The reactive bot leaves toward another authored face (or
the altar center in a one-face probe) and retries only at that geometry-derived
arrival event, without knowing any future release time. Same-time arrivals use
a seed-shuffled roster rank. Resource-RNG power is the fraction of the two
planned Active slots actually crafted. Sanity variants prove that increased
authored travel/channel time lowers completion, one-face contention cannot
improve it, zero craft opportunity completes nothing, and raw claims without an
altar visit complete nothing. The simulation result includes a machine-readable
constant provenance table; required baseline values are loaded from locked
shared config and absence or invalid values fail the run.
