--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local DataService = require(ServerScriptService.Services.DataService)
local LocalAtomicUpdateBackend = require(ServerScriptService.Tests.Support.LocalAtomicUpdateBackend)
local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)

local TOKEN_A = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
local TOKEN_B = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
local TOKEN_C = "cccccccccccccccccccccccccccccccc"
local TOKEN_D = "dddddddddddddddddddddddddddddddd"

local function expect(condition: boolean, message: string)
	if not condition then
		error(message)
	end
end

local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function expectOk(result: { ok: boolean, reason: string? }, label: string)
	expect(result.ok, `{label}:{tostring(result.reason)}`)
end

local function recordWithReceipts(count: number)
	local receipts: { [string]: { productId: string, grantHash: string, completedAt: number } } = {}
	for index = 1, count do
		receipts[`purchase-{index}`] = {
			productId = "1001",
			grantHash = "seal-v1",
			completedAt = index,
		}
	end
	return {
		schemaVersion = 1,
		coins = 0,
		wins = 0,
		matches = 0,
		placements = 0,
		namedStock = { SealCharm = 0, ThiefGlove = 0, DecoyOffering = 0, PushPlate = 0 },
		phase1GadgetCooldownExpiresAtByType = {},
		cosmetics = {},
		equippedCosmetics = {},
		settings = { locale = "en-US" },
		processedReceiptIds = receipts,
		createdAt = 0,
		updatedAt = 0,
		lastCommittedEconomySeq = count,
		pendingGadgetOps = {},
		roundSettlements = {},
		sessionLease = nil,
	}
end

local tests = {
	{
		name = "lease-timeline-takeover-and-pending-operation-reconciliation",
		class = "happy",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "lease", now = 0 })
			local clock = backend:clock()
			local serviceA =
				DataService.new({ backend = backend, environment = "lease", ownerToken = TOKEN_A })
			local first = serviceA:load(101)
			expectOk(first, "A load")
			equal(
				((first.profile :: DataService.Profile).sessionLease :: DataService.SessionLease).expiresAt,
				180,
				"A expiry"
			)
			expectOk(serviceA:save(101, { namedStock = { SealCharm = 1 } }), "seed stock")
			local operation = {
				opId = "op-101",
				roundId = 7,
				economySeq = 1,
				gadgetId = "SealCharm",
				stockBefore = 1,
				cooldownBefore = 0,
				cooldownAfter = 90,
				status = "PENDING" :: "PENDING",
			}
			expectOk(
				serviceA:commitEconomy(101, {
					economySeq = 1,
					coinDelta = 0,
					stockDeltas = { SealCharm = -1 },
					gadgetMutation = { kind = "reserve", operation = operation },
					receipt = nil,
				}),
				"reserve"
			)
			clock:set(60)
			local renewed = serviceA:renew(101)
			expectOk(renewed, "A renew")
			equal(
				((renewed.profile :: DataService.Profile).sessionLease :: DataService.SessionLease).expiresAt,
				240,
				"renew expiry"
			)
			clock:set(239)
			local serviceB = DataService.new({
				backend = backend:server(),
				environment = "lease",
				ownerToken = TOKEN_B,
			})
			local denied = serviceB:load(101)
			equal(denied.reason, "SESSION_LEASE_HELD", "B denial before expiry")
			clock:set(240)
			local takeover = serviceB:load(101)
			expectOk(takeover, "B takeover at expiry")
			local profile = takeover.profile :: DataService.Profile
			equal(
				(profile.sessionLease :: DataService.SessionLease).ownerToken,
				TOKEN_B,
				"takeover owner"
			)
			equal(profile.namedStock.SealCharm, 1, "pending stock refund")
			equal(
				profile.pendingGadgetOps["op-101"].status,
				"ABORT_REFUNDED",
				"pending op reconciled"
			)
			equal(profile.roundSettlements["7"], "ABORT_REFUNDED", "settlement reconciled")
			local oldWrite = serviceA:save(101, { coins = 10 })
			equal(oldWrite.reason, "OWNER_TOKEN_REJECTED", "old token rejected")
			return {
				initialExpiry = 180,
				renewedExpiry = 240,
				beforeExpiry = denied.reason,
				takeoverAt = 240,
				owner = profile.sessionLease :: DataService.SessionLease,
				pendingStatus = profile.pendingGadgetOps["op-101"].status,
				oldWrite = oldWrite.reason,
			}
		end,
	},
	{
		name = "migration-snapshot-restart-and-environment-isolation",
		class = "happy",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "prod", now = 10 })
			local service =
				DataService.new({ backend = backend, environment = "prod", ownerToken = TOKEN_C })
			expectOk(service:load(202), "prod load")
			expectOk(
				service:save(202, {
					coins = 12,
					namedStock = { SealCharm = 2, ThiefGlove = 1, DecoyOffering = 0, PushPlate = 0 },
					phase1GadgetCooldownExpiresAtByType = { SealCharm = 88 },
					cosmetics = { EmberAltar = true },
					equippedCosmetics = { altar = "EmberAltar" },
					settings = { locale = "ko-KR", reducedMotion = true },
				}),
				"save fields"
			)
			expectOk(
				service:commitEconomy(202, {
					economySeq = 1,
					coinDelta = 45,
					stockDeltas = { SealCharm = 1 },
					receipt = { purchaseId = "p-202", productId = "1001", grantHash = "seal-v1" },
				}),
				"receipt commit"
			)
			expectOk(service:release(202), "release before restart")
			local snapshot = backend:exportSnapshot()
			local restartedBackend = LocalAtomicUpdateBackend.fromSnapshot(snapshot)
			local restarted = DataService.new({
				backend = restartedBackend,
				environment = "prod",
				ownerToken = TOKEN_D,
			})
			local loaded = restarted:load(202)
			expectOk(loaded, "restart load")
			local profile = loaded.profile :: DataService.Profile
			equal(profile.coins, 57, "snapshot coins")
			equal(profile.namedStock.SealCharm, 3, "snapshot stock")
			equal(profile.phase1GadgetCooldownExpiresAtByType.SealCharm, 88, "snapshot cooldown")
			equal(profile.cosmetics.EmberAltar, true, "snapshot cosmetic")
			equal(profile.settings.locale, "ko-KR", "snapshot settings")
			expect(profile.processedReceiptIds["p-202"] ~= nil, "snapshot receipt")
			local isolated = DataService.new({
				backend = restartedBackend,
				environment = "other",
				ownerToken = TOKEN_A,
			})
			local isolatedLoad = isolated:load(202)
			expectOk(isolatedLoad, "isolated load")
			equal((isolatedLoad.profile :: DataService.Profile).coins, 0, "environment isolation")

			local legacyBackend = LocalAtomicUpdateBackend.new({ environment = "legacy", now = 4 })
			legacyBackend:seed("FoodChainPlayer_v1_legacy:player:55", {
				schemaVersion = 0,
				coins = 9,
				namedStock = { SealCharm = 1 },
				gadgetCooldowns = { SealCharm = 42 },
				lastCommittedEconomySeq = 2,
			})
			local legacyService = DataService.new({
				backend = legacyBackend,
				environment = "legacy",
				ownerToken = TOKEN_A,
			})
			local migrated = legacyService:load(55)
			expectOk(migrated, "legacy migration")
			expect(migrated.migrated == true, "migration marker")
			equal(
				(migrated.profile :: DataService.Profile).phase1GadgetCooldownExpiresAtByType.SealCharm,
				42,
				"legacy cooldown migration"
			)
			return {
				keyspace = restarted:keyspace(),
				snapshotCoins = profile.coins,
				snapshotReceipt = profile.processedReceiptIds["p-202"].grantHash,
				isolatedCoins = (isolatedLoad.profile :: DataService.Profile).coins,
				migrated = migrated.migrated,
			}
		end,
	},
	{
		name = "retry-outage-and-close-flush-are-explicit",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "failure", now = 0 })
			backend:conflictNext(1)
			local service = DataService.new({
				backend = backend,
				environment = "failure",
				ownerToken = TOKEN_A,
			})
			local loaded = service:load(303)
			expectOk(loaded, "conflict retry load")
			equal(loaded.retried, 1, "conflict retry count")
			equal(backend:clock():now(), 1, "first retry jitter")
			backend:throttleNext(2)
			local saved = service:save(303, { coins = 8 })
			expectOk(saved, "throttle retry save")
			equal(saved.retried, 2, "throttle retry count")
			equal(backend:clock():now(), 4, "second retry jitter")
			backend:setOutage(true)
			local outage = service:save(303, { coins = 99 })
			expect(outage.ok == false, "outage rejected")
			equal(outage.reason, "SAVE_FAILED:BACKEND_OUTAGE", "outage reason")
			equal((service:readProfile(303) :: DataService.Profile).coins, 8, "outage no mutation")
			backend:setOutage(false)
			local closed = service:flushClose()
			equal(#closed, 1, "close result count")
			expect(closed[1].ok, "close release")
			local afterClose = service:load(303)
			equal(afterClose.reason, "SERVICE_CLOSED", "closed service denial")
			return {
				loadRetries = loaded.retried,
				saveRetries = saved.retried,
				outage = outage.reason,
				close = closed[1].ok,
				afterClose = afterClose.reason,
			}
		end,
	},
	{
		name = "receipt-idempotency-and-commerce-headroom",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "commerce", now = 0 })
			local service = DataService.new({
				backend = backend,
				environment = "commerce",
				ownerToken = TOKEN_A,
			})
			expectOk(service:load(404), "commerce load")
			local first = service:commitEconomy(404, {
				economySeq = 1,
				coinDelta = 0,
				stockDeltas = { SealCharm = 1 },
				receipt = { purchaseId = "purchase-1", productId = "1001", grantHash = "seal-v1" },
			})
			expectOk(first, "first receipt")
			local replay = service:commitEconomy(404, {
				economySeq = 2,
				coinDelta = 0,
				stockDeltas = { SealCharm = 1 },
				receipt = { purchaseId = "purchase-1", productId = "1001", grantHash = "seal-v1" },
			})
			expect(replay.ok and replay.replay == true, "exact receipt replay")
			local conflict = service:commitEconomy(404, {
				economySeq = 2,
				coinDelta = 0,
				stockDeltas = { SealCharm = 1 },
				receipt = { purchaseId = "purchase-1", productId = "1002", grantHash = "thief-v1" },
			})
			equal(conflict.reason, "RECEIPT_ID_CONFLICT", "receipt conflict")
			equal(
				(service:readProfile(404) :: DataService.Profile).namedStock.SealCharm,
				1,
				"receipt no double grant"
			)

			local headroomBackend =
				LocalAtomicUpdateBackend.new({ environment = "headroom", now = 0 })
			headroomBackend:seed(
				"FoodChainPlayer_v1_headroom:player:405",
				recordWithReceipts(15000)
			)
			local headroomService = DataService.new({
				backend = headroomBackend,
				environment = "headroom",
				ownerToken = TOKEN_B,
			})
			expectOk(headroomService:load(405), "headroom load")
			local headroom = headroomService:commerceHeadroom(405, 1)
			equal(headroom.reason, "COMMERCE_HEADROOM_LOW", "75 percent headroom")
			local blocked = headroomService:commitEconomy(405, {
				economySeq = 15001,
				coinDelta = 0,
				stockDeltas = { SealCharm = 1 },
				receipt = { purchaseId = "blocked", productId = "1001", grantHash = "seal-v1" },
			})
			equal(blocked.reason, "COMMERCE_HEADROOM_LOW", "receipt headroom denial")
			return {
				firstGrant = first.ok,
				replay = replay.replay,
				conflict = conflict.reason,
				headroom = headroom.reason,
				blocked = blocked.reason,
			}
		end,
	},
	{
		name = "gadget-and-reward-mutation-parity-with-virtual-adapter",
		class = "happy",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "parity", now = 0 })
			local service =
				DataService.new({ backend = backend, environment = "parity", ownerToken = TOKEN_C })
			expectOk(service:load(505), "parity load")
			expectOk(service:save(505, { namedStock = { SealCharm = 1 } }), "parity stock")
			local operation = {
				opId = "parity-op",
				roundId = 9,
				economySeq = 1,
				gadgetId = "SealCharm",
				stockBefore = 1,
				cooldownBefore = 0,
				cooldownAfter = 30,
				status = "PENDING" :: "PENDING",
			}
			local dataResult = service:commitEconomy(505, {
				economySeq = 1,
				coinDelta = 0,
				stockDeltas = { SealCharm = -1 },
				gadgetMutation = { kind = "reserve", operation = operation },
			})
			expectOk(dataResult, "data gadget")
			local virtual = VirtualProfileStore.new()
			virtual:seed("player:505", TOKEN_C, {
				coins = 0,
				namedStock = { SealCharm = 1 },
				lastCommittedEconomySeq = 0,
				gadgetCooldowns = {},
				pendingGadgetOps = {},
				roundSettlements = {},
			})
			local virtualResult = virtual:compareUpdate({
				key = "player:505",
				expectedRevision = 1,
				ownerToken = TOKEN_C,
				economySeq = 1,
				coinDelta = 0,
				stockDeltas = { SealCharm = -1 },
				gadgetMutation = { kind = "reserve", operation = operation },
				onCommitted = nil,
			})
			expectOk(virtualResult, "virtual gadget")
			local dataProfile = dataResult.profile :: DataService.Profile
			local virtualProfile = (virtualResult.snapshot :: { profile: { [string]: unknown } }).profile
			equal(
				dataProfile.namedStock.SealCharm,
				virtualProfile.namedStock.SealCharm,
				"gadget stock parity"
			)
			equal(
				dataProfile.lastCommittedEconomySeq,
				virtualProfile.lastCommittedEconomySeq,
				"gadget seq parity"
			)
			equal(
				dataProfile.pendingGadgetOps["parity-op"].status,
				"PENDING",
				"data pending parity"
			)
			expectOk(
				service:commitEconomy(505, { economySeq = 2, coinDelta = 45, stockDeltas = {} }),
				"reward commit"
			)
			local virtualReward = virtual:compareUpdate({
				key = "player:505",
				expectedRevision = 2,
				ownerToken = TOKEN_C,
				economySeq = 2,
				coinDelta = 45,
				stockDeltas = {},
				gadgetMutation = nil,
				onCommitted = nil,
			})
			expectOk(virtualReward, "virtual reward")
			equal(
				(service:readProfile(505) :: DataService.Profile).coins,
				(virtualReward.snapshot :: { profile: { [string]: unknown } }).profile.coins,
				"reward coin parity"
			)
			return {
				stock = dataProfile.namedStock.SealCharm,
				pending = dataProfile.pendingGadgetOps["parity-op"].status,
				coins = (service:readProfile(505) :: DataService.Profile).coins,
				sequence = (service:readProfile(505) :: DataService.Profile).lastCommittedEconomySeq,
			}
		end,
	},
}

return table.freeze({ name = "persistence", tests = table.freeze(tests) })
