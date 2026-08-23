--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local DataService = require(ServerScriptService.Services.DataService)
local MonetizationService = require(ServerScriptService.Services.MonetizationService)
local LocalAtomicUpdateBackend = require(ServerScriptService.Tests.Support.LocalAtomicUpdateBackend)

local TOKEN_A = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
local TOKEN_B = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
local TOKEN_C = "cccccccccccccccccccccccccccccccc"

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

local function receipt(
	purchaseId: string,
	productId: number,
	playerId: number,
	grantHash: string,
	phase: string?
)
	return {
		PurchaseId = purchaseId,
		ProductId = productId,
		PlayerId = playerId,
		GrantHash = grantHash,
		Phase = phase or "Round",
	}
end

local function profileRecord(receiptCount: number)
	local receipts: { [string]: { productId: string, grantHash: string, completedAt: number } } = {}
	for index = 1, receiptCount do
		receipts[`old-{index}`] = { productId = "1001", grantHash = "old", completedAt = index }
	end
	return {
		schemaVersion = 1,
		coins = 0,
		wins = 0,
		matches = 0,
		placements = 0,
		namedStock = {},
		phase1GadgetCooldownExpiresAtByType = {},
		cosmetics = {},
		equippedCosmetics = {},
		settings = { locale = "en-US" },
		processedReceiptIds = receipts,
		createdAt = 0,
		updatedAt = 0,
		lastCommittedEconomySeq = receiptCount,
		pendingGadgetOps = {},
		roundSettlements = {},
		sessionLease = nil,
	}
end

local tests = {
	{
		name = "fixture-products-grant-one-unit-once-and-survive-restart",
		class = "happy",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "happy", now = 12 })
			local data =
				DataService.new({ backend = backend, environment = "happy", ownerToken = TOKEN_A })
			expect(data:load(1801).ok, "load")
			local service = MonetizationService.new({ dataService = data })
			local fixtures = {
				{ 1001, "SealCharm", "SealCharm:1:fixture-v1" },
				{ 1002, "ThiefGlove", "ThiefGlove:1:fixture-v1" },
				{ 1003, "DecoyOffering", "DecoyOffering:1:fixture-v1" },
				{ 1004, "PushPlate", "PushPlate:1:fixture-v1" },
			}
			for index, fixture in ipairs(fixtures) do
				local result = service:processReceipt(
					receipt(`happy-{index}`, fixture[1] :: number, 1801, fixture[3] :: string)
				)
				equal(result.decision, "PurchaseGranted", `grant {index}`)
				equal(result.stock, 1, `stock {index}`)
				equal(result.availableAt, "NEXT_INTERMISSION", `availability {index}`)
			end
			local replay = service:processReceipt(
				receipt("happy-1", 1001, 1801, "SealCharm:1:fixture-v1", "Intermission")
			)
			equal(replay.reason, "EXACT_RECEIPT_REPLAY", "duplicate exact")
			equal(replay.stock, 1, "duplicate no grant")
			expect(data:release(1801).ok, "release")
			local restartedBackend = LocalAtomicUpdateBackend.fromSnapshot(backend:exportSnapshot())
			local restarted = DataService.new({
				backend = restartedBackend,
				environment = "happy",
				ownerToken = TOKEN_B,
			})
			local loaded = restarted:load(1801)
			expect(loaded.ok, "restart load")
			local profile = loaded.profile :: DataService.Profile
			equal(profile.namedStock.SealCharm, 1, "restart stock")
			equal(profile.namedStock.ThiefGlove, 1, "reordered stock")
			equal(#profile.recentReceiptAudit, 4, "audit view")
			return {
				grants = 4,
				duplicateStock = replay.stock,
				audit = #profile.recentReceiptAudit,
				restartStock = profile.namedStock.SealCharm,
			}
		end,
	},
	{
		name = "interrupted-receipt-retry-commits-before-purchase-granted",
		class = "happy",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "retry", now = 0 })
			local data =
				DataService.new({ backend = backend, environment = "retry", ownerToken = TOKEN_A })
			expect(data:load(1802).ok, "load")
			backend:interruptNext("commit", "BACKEND_TIMEOUT")
			local service = MonetizationService.new({ dataService = data })
			local result =
				service:processReceipt(receipt("retry-1", 1001, 1802, "SealCharm:1:fixture-v1"))
			equal(result.decision, "PurchaseGranted", "retry decision")
			equal(result.stock, 1, "retry stock")
			local stored = backend:read(data:recordKey(1802)) :: DataService.Profile
			expect(stored.processedReceiptIds["retry-1"] ~= nil, "durable before granted")
			return {
				decision = result.decision,
				stock = result.stock,
				durable = true,
				clock = backend:clock():now(),
			}
		end,
	},
	{
		name = "receipt-response-loss-retry-observes-durable-ledger-and-does-not-regrant",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "response-loss", now = 4 })
			local data = DataService.new({
				backend = backend,
				environment = "response-loss",
				ownerToken = TOKEN_A,
			})
			expect(data:load(1811).ok, "load")
			backend:responseLossNext("commit")
			local result = MonetizationService.new({ dataService = data }):processReceipt(
				receipt("response-loss", 1002, 1811, "ThiefGlove:1:fixture-v1")
			)
			equal(result.decision, "PurchaseGranted", "response loss decision")
			equal(result.reason, "EXACT_RECEIPT_REPLAY", "durable retry decision")
			local stored = backend:read(data:recordKey(1811)) :: DataService.Profile
			local ledgerCount = 0
			for _ in pairs(stored.processedReceiptIds) do
				ledgerCount += 1
			end
			equal(stored.namedStock.ThiefGlove, 1, "response loss exact stock")
			equal(ledgerCount, 1, "response loss exact ledger")
			return {
				decision = result.decision,
				reason = result.reason,
				stock = stored.namedStock.ThiefGlove,
				ledger = ledgerCount,
			}
		end,
	},
	{
		name = "exact-receipt-contention-replays-after-stale-precheck-without-safety-latch",
		class = "happy",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "exact-race", now = 20 })
			local dataA = DataService.new({
				backend = backend,
				environment = "exact-race",
				ownerToken = TOKEN_A,
			})
			local dataB = DataService.new({
				backend = backend:server(),
				environment = "exact-race",
				ownerToken = TOKEN_A,
			})
			expect(dataA:load(1807).ok, "A load")
			expect(dataB:load(1807).ok, "B load")
			local exact = {
				purchaseId = "exact-race-1",
				productId = "1001",
				grantHash = "SealCharm:1:fixture-v1",
			}
			local competing: DataService.Result? = nil
			backend:interleaveNext("commit", function()
				competing = dataB:commitEconomy(1807, {
					economySeq = 1,
					coinDelta = 0,
					stockDeltas = { SealCharm = 1 },
					receipt = exact,
				})
			end)
			local raced = dataA:commitEconomy(1807, {
				economySeq = 2,
				coinDelta = 0,
				stockDeltas = { SealCharm = 1 },
				receipt = exact,
			})
			expect(competing ~= nil and competing.ok, "competing durable commit")
			local safety = backend:read("commerce-safety:exact-race")
			expect(
				raced.ok and raced.replay == true,
				`stale precheck exact replay: reason={tostring(raced.reason)} digest={tostring(
					raced.conflictDigest
				)} safetyRecord={type(safety)}`
			)
			local replay = MonetizationService.new({ dataService = dataA }):processReceipt(
				receipt("exact-race-1", 1001, 1807, "SealCharm:1:fixture-v1")
			)
			equal(replay.decision, "PurchaseGranted", "exact contention decision")
			equal(replay.reason, "EXACT_RECEIPT_REPLAY", "exact contention reason")
			equal(replay.stock, 1, "exact contention stock")
			local stored = backend:read(dataA:recordKey(1807)) :: DataService.Profile
			local ledgerCount = 0
			for _ in pairs(stored.processedReceiptIds) do
				ledgerCount += 1
			end
			equal(ledgerCount, 1, "exact contention ledger count")
			equal(stored.namedStock.SealCharm, 1, "exact contention durable stock")
			equal(safety, nil, "exact contention safety disabled set empty")
			return {
				decision = replay.decision,
				reason = replay.reason,
				stock = replay.stock,
				ledger = ledgerCount,
				safetyDisabled = 0,
				retried = raced.retried,
			}
		end,
	},
	{
		name = "distinct-receipts-racing-from-stale-profile-views-both-commit-once",
		class = "happy",
		run = function(_seed: number): unknown
			local backend =
				LocalAtomicUpdateBackend.new({ environment = "receipt-queue", now = 30 })
			local dataA = DataService.new({
				backend = backend,
				environment = "receipt-queue",
				ownerToken = TOKEN_A,
			})
			local dataB = DataService.new({
				backend = backend:server(),
				environment = "receipt-queue",
				ownerToken = TOKEN_A,
			})
			expect(dataA:load(1810).ok, "A load")
			expect(dataB:load(1810).ok, "B load")
			local serviceA = MonetizationService.new({ dataService = dataA })
			local serviceB = MonetizationService.new({ dataService = dataB })
			local reordered: MonetizationService.ReceiptResult? = nil
			backend:interleaveNext("commit", function()
				reordered = serviceB:processReceipt(
					receipt("queue-second", 1001, 1810, "SealCharm:1:fixture-v1")
				)
			end)
			local delayed = serviceA:processReceipt(
				receipt("queue-first", 1001, 1810, "SealCharm:1:fixture-v1")
			)
			expect(reordered ~= nil, "reordered result")
			equal(
				(reordered :: MonetizationService.ReceiptResult).decision,
				"PurchaseGranted",
				"reordered"
			)
			equal(delayed.decision, "PurchaseGranted", "delayed")
			local duplicate = serviceA:processReceipt(
				receipt("queue-first", 1001, 1810, "SealCharm:1:fixture-v1")
			)
			equal(duplicate.decision, "PurchaseGranted", "duplicate")
			equal(duplicate.reason, "EXACT_RECEIPT_REPLAY", "duplicate replay")
			local stored = backend:read(dataA:recordKey(1810)) :: DataService.Profile
			local ledgerCount = 0
			for _ in pairs(stored.processedReceiptIds) do
				ledgerCount += 1
			end
			equal(stored.namedStock.SealCharm, 2, "exact stock")
			equal(ledgerCount, 2, "exact ledger")
			return {
				reordered = (reordered :: MonetizationService.ReceiptResult).reason,
				delayed = delayed.reason,
				duplicate = duplicate.reason,
				stock = stored.namedStock.SealCharm,
				ledger = ledgerCount,
			}
		end,
	},
	{
		name = "conflict-latches-both-ids-fleet-wide-without-unrelated-disable",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "conflict", now = 5 })
			local dataA = DataService.new({
				backend = backend,
				environment = "conflict",
				ownerToken = TOKEN_A,
			})
			expect(dataA:load(1803).ok, "A load")
			local serverA = MonetizationService.new({ dataService = dataA })
			equal(
				serverA:processReceipt(receipt("collision", 1001, 1803, "SealCharm:1:fixture-v1")).decision,
				"PurchaseGranted",
				"initial"
			)
			local before = dataA:readProfile(1803) :: DataService.Profile
			local conflict =
				serverA:processReceipt(receipt("collision", 1002, 1803, "ThiefGlove:1:fixture-v1"))
			equal(conflict.reason, "RECEIPT_ID_CONFLICT", "conflict")
			expect(conflict.conflictDigest ~= nil, "digest")
			local after = dataA:readProfile(1803) :: DataService.Profile
			equal(after.namedStock.SealCharm, before.namedStock.SealCharm, "seal unchanged")
			equal(after.namedStock.ThiefGlove, before.namedStock.ThiefGlove, "thief unchanged")
			local dataB = DataService.new({
				backend = backend:server(),
				environment = "conflict",
				ownerToken = TOKEN_B,
			})
			local serverB = MonetizationService.new({ dataService = dataB })
			equal(
				serverB:canPrompt(1803, 1001, false).reason,
				"PRODUCT_SAFETY_LATCHED",
				"B first id"
			)
			equal(
				serverB:canPrompt(1803, 1002, false).reason,
				"PRODUCT_SAFETY_LATCHED",
				"B second id"
			)
			equal(
				serverB:canPrompt(1803, 1003, false).reason,
				"PROFILE_NOT_LOADED",
				"unrelated reaches profile gate"
			)
			local restartedBackend = LocalAtomicUpdateBackend.fromSnapshot(backend:exportSnapshot())
			local dataC = DataService.new({
				backend = restartedBackend,
				environment = "conflict",
				ownerToken = TOKEN_C,
			})
			local serverC = MonetizationService.new({ dataService = dataC })
			equal(
				serverC:canPrompt(1803, 1001, false).reason,
				"PRODUCT_SAFETY_LATCHED",
				"C restart first"
			)
			equal(
				serverC:canPrompt(1803, 1002, false).reason,
				"PRODUCT_SAFETY_LATCHED",
				"C restart second"
			)
			local safety =
				restartedBackend:read("commerce-safety:conflict") :: DataService.CommerceSafety
			local hashBackend =
				LocalAtomicUpdateBackend.new({ environment = "hash-conflict", now = 7 })
			local hashData = DataService.new({
				backend = hashBackend,
				environment = "hash-conflict",
				ownerToken = TOKEN_A,
			})
			expect(hashData:load(1808).ok, "hash load")
			local hashService = MonetizationService.new({ dataService = hashData })
			equal(
				hashService:processReceipt(
					receipt("hash-collision", 1003, 1808, "DecoyOffering:1:fixture-v1")
				).decision,
				"PurchaseGranted",
				"hash initial"
			)
			local hashConflict = hashService:processReceipt(
				receipt("hash-collision", 1003, 1808, "DecoyOffering:1:different")
			)
			equal(hashConflict.reason, "RECEIPT_ID_CONFLICT", "different hash conflict")
			local hashProfile = hashData:readProfile(1808) :: DataService.Profile
			equal(hashProfile.namedStock.DecoyOffering, 1, "different hash no mutation")
			equal(
				hashProfile.processedReceiptIds["hash-collision"].grantHash,
				"DecoyOffering:1:fixture-v1",
				"different hash ledger unchanged"
			)
			local hashSafety =
				hashBackend:read("commerce-safety:hash-conflict") :: DataService.CommerceSafety
			equal(hashSafety.disabledProductIds["1003"], true, "different hash latched")
			return {
				reason = conflict.reason,
				digest = conflict.conflictDigest,
				disabled1001 = safety.disabledProductIds["1001"],
				disabled1002 = safety.disabledProductIds["1002"],
				unrelated = safety.disabledProductIds["1003"] == nil,
				differentHash = hashConflict.reason,
				differentHashLatched = hashSafety.disabledProductIds["1003"],
				differentHashStock = hashProfile.namedStock.DecoyOffering,
			}
		end,
	},
	{
		name = "malformed-outage-headroom-cooldown-and-safety-denials-are-explicit",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "denials", now = 0 })
			local data = DataService.new({
				backend = backend,
				environment = "denials",
				ownerToken = TOKEN_A,
			})
			expect(data:load(1804).ok, "load")
			local service = MonetizationService.new({ dataService = data })
			local beforeMalformed = data:readProfile(1804) :: DataService.Profile
			equal(
				service:processReceipt({ ProductId = 1001, PlayerId = 1804, GrantHash = "x" }).reason,
				"PURCHASE_ID_MISSING",
				"missing purchase"
			)
			equal(
				service:processReceipt({ PurchaseId = "x", PlayerId = 1804, GrantHash = "x" }).reason,
				"PRODUCT_ID_MISSING",
				"missing product"
			)
			equal(
				service:processReceipt(receipt("unknown", 1999, 1804, "unknown")).reason,
				"UNKNOWN_PRODUCT_ID",
				"unknown"
			)
			equal(
				service:processReceipt(receipt("bad-hash", 1001, 1804, "wrong")).reason,
				"GRANT_HASH_INVALID",
				"bad hash"
			)
			equal(
				service:processReceipt({
					PurchaseId = 18,
					ProductId = 1001,
					PlayerId = 1804,
					GrantHash = "SealCharm:1:fixture-v1",
				}).reason,
				"PURCHASE_ID_INVALID",
				"invalid purchase"
			)
			equal(
				service:processReceipt({
					PurchaseId = "invalid-product",
					ProductId = "1001",
					PlayerId = 1804,
					GrantHash = "SealCharm:1:fixture-v1",
				}).reason,
				"PRODUCT_ID_INVALID",
				"invalid product"
			)
			equal(
				service:processReceipt({
					PurchaseId = "missing-hash",
					ProductId = 1001,
					PlayerId = 1804,
				}).reason,
				"GRANT_HASH_MISSING",
				"missing hash"
			)
			local afterMalformed = data:readProfile(1804) :: DataService.Profile
			equal(
				afterMalformed.lastCommittedEconomySeq,
				beforeMalformed.lastCommittedEconomySeq,
				"malformed seq"
			)
			equal(next(afterMalformed.processedReceiptIds), nil, "malformed ledger")
			for gadgetId, amount in pairs(beforeMalformed.namedStock) do
				equal(afterMalformed.namedStock[gadgetId], amount, `malformed stock {gadgetId}`)
			end
			backend:setOutage(true)
			equal(
				service:processReceipt(receipt("outage", 1001, 1804, "SealCharm:1:fixture-v1")).reason,
				"PERSISTENCE_OUTAGE",
				"receipt outage"
			)
			equal(
				service:canPrompt(1804, 1001, false).reason,
				"SAFETY_STATE_UNAVAILABLE",
				"safety unavailable"
			)
			backend:setOutage(false)
			equal(service:canPrompt(1804, 1001, true).reason, "GADGET_COOLDOWN_ACTIVE", "cooldown")

			local headroomBackend =
				LocalAtomicUpdateBackend.new({ environment = "headroom18", now = 0 })
			headroomBackend:seed("FoodChainPlayer_v1_headroom18:player:1805", profileRecord(20000))
			local headroomData = DataService.new({
				backend = headroomBackend,
				environment = "headroom18",
				ownerToken = TOKEN_B,
			})
			expect(headroomData:load(1805).ok, "headroom load")
			local headroomService = MonetizationService.new({ dataService = headroomData })
			equal(
				headroomService:canPrompt(1805, 1001, false).reason,
				"COMMERCE_HEADROOM_LOW",
				"20000 headroom"
			)
			local oldVersion =
				MonetizationService.new({ dataService = headroomData, configVersion = "old-v0" })
			equal(
				oldVersion:canPrompt(1805, 1001, false).reason,
				"CONFIG_VERSION_STALE",
				"stale config"
			)
			return {
				malformed = 7,
				outage = "PERSISTENCE_OUTAGE",
				safety = "SAFETY_STATE_UNAVAILABLE",
				cooldown = "GADGET_COOLDOWN_ACTIVE",
				headroom = "COMMERCE_HEADROOM_LOW",
				stale = "CONFIG_VERSION_STALE",
			}
		end,
	},
	{
		name = "old-receipt-remains-authoritative-after-recent-audit-cap",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "audit18", now = 210 })
			backend:seed("FoodChainPlayer_v1_audit18:player:1806", profileRecord(205))
			local data = DataService.new({
				backend = backend,
				environment = "audit18",
				ownerToken = TOKEN_C,
			})
			local loaded = data:load(1806)
			expect(loaded.ok, "audit load")
			local profile = loaded.profile :: DataService.Profile
			local ledgerCount = 0
			for _ in pairs(profile.processedReceiptIds) do
				ledgerCount += 1
			end
			equal(ledgerCount, 205, "non-evicting ledger")
			equal(#profile.recentReceiptAudit, 200, "audit cap")
			local service = MonetizationService.new({ dataService = data })
			local replay = service:processReceipt(receipt("old-1", 1001, 1806, "old"))
			equal(replay.decision, "PurchaseGranted", "old exact replay decision")
			equal(replay.reason, "EXACT_RECEIPT_REPLAY", "old exact replay reason")
			local beforeConflict = data:readProfile(1806) :: DataService.Profile
			local conflict =
				service:processReceipt(receipt("old-2", 1002, 1806, "ThiefGlove:1:fixture-v1"))
			equal(conflict.reason, "RECEIPT_ID_CONFLICT", "old conflict")
			local afterConflict = data:readProfile(1806) :: DataService.Profile
			equal(
				afterConflict.lastCommittedEconomySeq,
				beforeConflict.lastCommittedEconomySeq,
				"old conflict seq"
			)
			equal(afterConflict.processedReceiptIds["old-2"].productId, "1001", "old record kept")
			equal(#afterConflict.recentReceiptAudit, 200, "audit still capped")
			return {
				ledger = ledgerCount,
				audit = #afterConflict.recentReceiptAudit,
				replay = replay.reason,
				conflict = conflict.reason,
			}
		end,
	},
}

return table.freeze({ tests = tests })
