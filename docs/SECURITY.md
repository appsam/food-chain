# Authoritative Boundary Threat Model

## Trust and invariants

Clients are untrusted and may send malformed, oversized, duplicated, reordered, delayed, or forged Remote payloads. The server owns phase, roster, position, line of sight, hit selection, inventory versions, cooldowns, score, profile ownership, receipt grants, and cleanup. A rejected request changes none of those values. One malformed packet is denied without kicking the player or exposing an internal error.

Per-player intent sequences are monotonic. Gameplay bursts use a 24 request/second token bucket with capacity 48, which admits the pinned desktop rate (12/s), touch burst (18), and gamepad burst (20). Transactions additionally use their model's idempotency key/version and execute through the existing per-player model/update queue. Retrying a response-lost operation therefore returns the prior outcome rather than compensating with another item.

## Remote inventory

| Remote | Client authority | Server checks | Mutation |
| --- | --- | --- | --- |
| `FoodChainInputIntent` | command/state/sequence/tick/yaw/claimed coarse phase | exact tuple, finite ranges, authoritative phase, monotonic sequence, token bucket; combat performs authoritative range, current/historical LOS raycasts, state and cooldown checks | accepted action only |
| `FoodChainRoundIntent` | snapshot request/sequence | exact tuple, monotonic sequence, 4/s snapshot limiter, membership | none; server snapshot response |
| `FoodChainCompassRequest` | request only | live player and phase | none; server compass response |
| `FoodChainCraftRequest` | recipe/face/slots/versions/sequence | strict decoder, roster/phase, <=10 studs, altar lease, slot and pickup versions, atomic inventory reservation | reserved inputs/craft |
| `FoodChainCraftCancel` | cancel only | live owned channel | restores the exact reservation once |
| `FoodChainCraftChoice` | choice/sequence | strict decoder, owner, pending version and phase | exact-once choice |
| `FoodChainGadgetRequest` | sequence and declared test-only fixture fields | strict decoder, equipped server state, range, phase, cooldown, stock reservation; placement/hit uses server geometry | exact-once activation |
| `Todo12CombatReady` | own user id | equality with `Player.UserId`, live roster | readiness only |
| `Todo12CombatControl` | Studio-only case acknowledgements | active profile, semantic driver/role, expected case/index/tick | test state only |
| `Todo12CombatMetrics` | Studio-only bounded observations | active profile/player mapping, finite bounded samples | test evidence only |

Snapshot/transition/result Remotes are server-to-client only. Test Remotes are created only by their Studio harness and destroyed with it.

## Transaction and lifecycle inventory

Inventory/crafting operations use expected versions and atomic reservations. Gadget stock and rewards use profile ownership tokens plus monotonic/idempotency keys. Profile persistence uses `UpdateAsync` semantics through the atomic backend and fails closed during timeout/throttle/outage. Marketplace receipts keep an authoritative processed-receipt ledger: replay returns the already-decided result and never grants twice. Backend recovery resumes the same operation key; it never fabricates compensation.

`PlayerRemoving` clears per-player sequences, queues, channels, offers, combat state, and profile ownership in service order. `BindToClose` drains the persistence/receipt queue within its bounded deadline, releases owned sessions, and rejects new writes. Round teardown cancels startups/projectiles and returns round-owned Instances to the warm baseline. Every task-owned QA process, watchdog, fixture, and session is registered before creation and removed without touching pre-existing Studio sessions or unrelated dirty files.

## Abuse and privacy response

Malformed corpus entries, stale sequences, and floods are bounded denials. They do not mutate authoritative state, throw server errors, or kick on a single packet. Diagnostics use stable reason codes and aggregate counts; credentials, auth headers, receipt identifiers, profile tokens, PII, internal stack traces, and unbounded payloads are never recorded.
