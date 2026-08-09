# Atomic round inventory

InventoryService is the sole server authority for round-item mutation. It serializes each player while SpawnService arbitrates cross-player pickup ownership. A pickup claim is finalized only after a prepared InventoryModel transaction commits; full bags leave the pickup World and return one eight-second versioned offer.

The model owns six ordered unstacked raw slots, two distinct Active combination slots, one gadget type with stock, one free Phase 2 utility, craft reservations, and PendingChoice. Replacement drops are published once through SpawnService, reserved to their prior owner for three seconds, public afterward, and expire after twenty seconds.

Every boundary carries round, pickup generation/version, slot versions, server sequence, and a bounded per-round nonce. Replay returns the cached result. Phase transition converts remaining raw items to a 0..6 soft-coin output record without touching persistent economy; disconnect and round end remove all round-only state.
