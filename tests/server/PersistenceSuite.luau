--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataService = require(ServerScriptService.Services.DataService)
local LocalAtomicUpdateBackend = require(ServerScriptService.Tests.Support.LocalAtomicUpdateBackend)
local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)
local GadgetSuite = require(ServerScriptService.Tests.Gadgets.GadgetSuite)
local RewardSuite = require(ServerScriptService.Tests.Server.RewardSuite)
local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)

local TOKEN_A = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
local TOKEN_B = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
local TOKEN_C = "cccccccccccccccccccccccccccccccc"
local TOKEN_D = "dddddddddddddddddddddddddddddddd"

type ProfileStore = ProfileStorePort.ProfileStore
type ProfileSnapshot = ProfileStorePort.Snapshot
type UpdateRequest = ProfileStorePort.UpdateRequest
type UpdateResult = ProfileStorePort.UpdateResult
type ExistingCase = { name: string, class: string, run: (number) -> unknown }
type ExistingSuite = { tests: { ExistingCase } }
type LocalStore = ProfileStore & {
	_service: DataService.DataService,
	_key: string,
	_ownerToken: string,
	_revision: number,
}

local LocalStoreModel = {}
LocalStoreModel.__index = LocalStoreModel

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

local function profileSnapshot(
	profile: DataService.Profile,
	revision: number,
	ownerToken: string
): ProfileSnapshot
	return {
		revision = revision,
		ownerToken = ownerToken,
		profile = {
			coins = profile.coins,
			wins = profile.wins,
			matches = profile.matches,
			placements = profile.placements,
			namedStock = table.clone(profile.namedStock),
			lastCommittedEconomySeq = profile.lastCommittedEconomySeq,
			gadgetCooldowns = table.clone(profile.phase1GadgetCooldownExpiresAtByType),
			pendingGadgetOps = table.clone(profile.pendingGadgetOps),
			roundSettlements = table.clone(profile.roundSettlements),
		},
	}
end

function LocalStoreModel.read(self: LocalStore, key: string): ProfileSnapshot?
	if key ~= self._key then
		return nil
	end
	local profile = self._service:readProfile(606)
	return if profile == nil
		then nil
		else profileSnapshot(profile, self._revision, self._ownerToken)
end

function LocalStoreModel.compareUpdate(self: LocalStore, request: UpdateRequest): UpdateResult
	if request.key ~= self._key or request.expectedRevision ~= self._revision then
		return { ok = false, reason = "CONFLICT" }
	end
	if request.ownerToken ~= self._ownerToken then
		return { ok = false, reason = "OWNER_TOKEN_REJECTED" }
	end
	local result = self._service:commitEconomy(606, {
		economySeq = request.economySeq,
		coinDelta = request.coinDelta,
		winDelta = request.winDelta,
		matchDelta = request.matchDelta,
		placementDelta = request.placementDelta,
		stockDeltas = request.stockDeltas,
		gadgetMutation = request.gadgetMutation,
	})
	if not result.ok or result.profile == nil or result.revision == nil then
		return { ok = false, reason = result.reason }
	end
	self._revision = result.revision
	local snapshot = profileSnapshot(result.profile, self._revision, self._ownerToken)
	if request.onCommitted ~= nil then
		request.onCommitted(snapshot)
	end
	return { ok = true, snapshot = snapshot }
end

local function newLocalStore(): ProfileStore
	local backend = LocalAtomicUpdateBackend.new({ environment = "oracle-local", now = 0 })
	local service = DataService.new({
		backend = backend,
		environment = "oracle-local",
		ownerToken = TOKEN_C,
	})
	local loaded = service:load(606)
	expectOk(loaded, "oracle local load")
	local seeded = service:save(606, {
		coins = 200,
		namedStock = { SealCharm = 2, ThiefGlove = 2, DecoyOffering = 2, PushPlate = 2 },
		phase1GadgetCooldownExpiresAtByType = {},
	})
	expectOk(seeded, "oracle local seed")
	return setmetatable({
		_service = service,
		_key = "player:606",
		_ownerToken = TOKEN_C,
		_revision = seeded.revision :: number,
	}, LocalStoreModel) :: LocalStore
end

local function newVirtualStore(): ProfileStore
	local store = VirtualProfileStore.new()
	store:seed("player:606", TOKEN_C, {
		coins = 200,
		wins = 0,
		matches = 0,
		placements = 0,
		namedStock = { SealCharm = 2, ThiefGlove = 2, DecoyOffering = 2, PushPlate = 2 },
		lastCommittedEconomySeq = 0,
		gadgetCooldowns = {},
		pendingGadgetOps = {},
		roundSettlements = {},
	})
	return store
end

local function canonicalSnapshot(snapshot: ProfileSnapshot): string
	local profile = snapshot.profile
	local cooldowns = profile.gadgetCooldowns or {}
	local pending = profile.pendingGadgetOps or {}
	local settlements = profile.roundSettlements or {}
	local operations = {}
	for operationId, operation in pairs(pending) do
		table.insert(
			operations,
			`{operationId}:{operation.gadgetId}:{operation.roundId}:{operation.economySeq}:{operation.stockBefore}:{operation.cooldownBefore}:{operation.cooldownAfter}:{operation.status}`
		)
	end
	table.sort(operations)
	local settlementRows = {}
	for roundId, status in pairs(settlements) do
		table.insert(settlementRows, `{roundId}:{status}`)
	end
	table.sort(settlementRows)
	return table.concat({
		`coins={profile.coins}`,
		`wins={profile.wins or 0}`,
		`matches={profile.matches or 0}`,
		`placements={profile.placements or 0}`,
		`seq={profile.lastCommittedEconomySeq}`,
		`stock={profile.namedStock.SealCharm or 0},{profile.namedStock.ThiefGlove or 0},{profile.namedStock.DecoyOffering or 0},{profile.namedStock.PushPlate or 0}`,
		`cooldowns={cooldowns.SealCharm or 0},{cooldowns.ThiefGlove or 0},{cooldowns.DecoyOffering or 0},{cooldowns.PushPlate or 0}`,
		`operations={table.concat(operations, ";")}`,
		`settlements={table.concat(settlementRows, ";")}`,
	}, "|")
end

local function runTransactionOracle(store: ProfileStore): { state: string, events: string }
	local events = {}
	local function update(label: string, request: UpdateRequest): UpdateResult
		local result = store:compareUpdate(request)
		table.insert(events, `{label}:{tostring(result.ok)}:{tostring(result.reason)}`)
		return result
	end
	local function revision(): number
		local snapshot = store:read("player:606")
		if snapshot == nil then
			error("ORACLE_PROFILE_MISSING")
		end
		return snapshot.revision
	end
	local reserve = {
		opId = "606:17:1",
		roundId = 17,
		economySeq = 1,
		gadgetId = "SealCharm",
		stockBefore = 2,
		cooldownBefore = 0,
		cooldownAfter = 3700,
		status = "PENDING" :: "PENDING",
	}
	expectOk(
		update("todo11-reserve", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 1,
			coinDelta = 0,
			stockDeltas = { SealCharm = -1 },
			gadgetMutation = { kind = "reserve", operation = reserve },
		}),
		"oracle reserve"
	)
	local replay = update("todo11-replay", {
		key = "player:606",
		expectedRevision = revision(),
		ownerToken = TOKEN_C,
		economySeq = 1,
		coinDelta = 0,
		stockDeltas = { SealCharm = -1 },
		gadgetMutation = { kind = "reserve", operation = reserve },
	})
	equal(replay.reason, "ECONOMY_SEQ_DUPLICATE", "oracle reserve replay")
	expectOk(
		update("todo11-abort-refund", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 1,
			coinDelta = 0,
			stockDeltas = {},
			gadgetMutation = { kind = "abortOperation", opId = reserve.opId },
		}),
		"oracle abort"
	)
	local finalized = table.clone(reserve)
	finalized.opId = "606:18:2"
	finalized.roundId = 18
	finalized.economySeq = 2
	finalized.gadgetId = "PushPlate"
	finalized.cooldownAfter = 3800
	expectOk(
		update("todo11-response-loss-reserve", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 2,
			coinDelta = 0,
			stockDeltas = { PushPlate = -1 },
			gadgetMutation = { kind = "reserve", operation = finalized },
		}),
		"oracle second reserve"
	)
	expectOk(
		update("todo11-dnf-finalize", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 3,
			coinDelta = 0,
			stockDeltas = {},
			gadgetMutation = { kind = "finalizeRound", roundId = 18 },
		}),
		"oracle finalize"
	)
	expectOk(
		update("todo11-late-abort-no-refund", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 4,
			coinDelta = 0,
			stockDeltas = {},
			gadgetMutation = { kind = "reconcileAbort", roundId = 18 },
		}),
		"oracle finalized reconciliation"
	)
	expectOk(
		update("todo16-stock-purchase", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 5,
			coinDelta = -60,
			stockDeltas = { ThiefGlove = 1 },
		}),
		"oracle purchase"
	)
	expectOk(
		update("todo16-round-reward", {
			key = "player:606",
			expectedRevision = revision(),
			ownerToken = TOKEN_C,
			economySeq = 6,
			coinDelta = 45,
			winDelta = 1,
			matchDelta = 1,
			placementDelta = 1,
			stockDeltas = {},
		}),
		"oracle reward"
	)
	local stale = update("todo16-stale-sequence", {
		key = "player:606",
		expectedRevision = revision(),
		ownerToken = TOKEN_C,
		economySeq = 5,
		coinDelta = 45,
		stockDeltas = {},
	})
	equal(stale.reason, "ECONOMY_SEQ_NON_MONOTONIC", "oracle stale reward")
	local snapshot = store:read("player:606")
	if snapshot == nil then
		error("ORACLE_FINAL_PROFILE_MISSING")
	end
	return { state = canonicalSnapshot(snapshot), events = table.concat(events, "|") }
end

local function runExistingSuite(suite: ExistingSuite, seed: number): { string }
	local invoked = {}
	for _, testCase in ipairs(suite.tests) do
		if string.sub(testCase.name, 1, 7) ~= "studio-" then
			testCase.run(seed)
			table.insert(invoked, testCase.name)
		end
	end
	return invoked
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
				takeoverOwnerVerified = true,
				ownerAcquiredAt = (profile.sessionLease :: DataService.SessionLease).acquiredAt,
				ownerExpiresAt = (profile.sessionLease :: DataService.SessionLease).expiresAt,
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
		name = "complete-todo11-and-todo16-unit-oracles-are-invoked",
		class = "happy",
		run = function(seed: number): unknown
			local gadgetCases = runExistingSuite(GadgetSuite, seed)
			local rewardCases = runExistingSuite(RewardSuite, seed)
			equal(#gadgetCases, #GadgetSuite.tests - 2, "all non-Studio Todo 11 cases")
			equal(#rewardCases, #RewardSuite.tests, "all Todo 16 cases")
			return { gadgetCases = gadgetCases, rewardCases = rewardCases }
		end,
	},
	{
		name = "todo11-and-todo16-normalized-state-event-adapter-parity",
		class = "happy",
		run = function(_seed: number): unknown
			local virtual = runTransactionOracle(newVirtualStore())
			local localAtomic = runTransactionOracle(newLocalStore())
			equal(localAtomic.state, virtual.state, "normalized whole profile state parity")
			equal(localAtomic.events, virtual.events, "normalized transaction event parity")
			return {
				state = localAtomic.state,
				events = localAtomic.events,
				adapters = { "virtual", "local-atomic" },
			}
		end,
	},
	{
		name = "timeout-failed-release-shutdown-and-concurrent-takeover-injections",
		class = "failure",
		run = function(_seed: number): unknown
			local timeoutBackend =
				LocalAtomicUpdateBackend.new({ environment = "timeout", now = 0 })
			local timeoutService = DataService.new({
				backend = timeoutBackend,
				environment = "timeout",
				ownerToken = TOKEN_A,
			})
			expectOk(timeoutService:load(701), "timeout load")
			timeoutBackend:interruptNext("save", "BACKEND_TIMEOUT", 2)
			local timeoutSave = timeoutService:save(701, { coins = 7 })
			expectOk(timeoutSave, "timeout save retry")
			equal(timeoutSave.retried, 2, "timeout retry count")

			local releaseBackend =
				LocalAtomicUpdateBackend.new({ environment = "failed-release", now = 0 })
			local releaseA = DataService.new({
				backend = releaseBackend,
				environment = "failed-release",
				ownerToken = TOKEN_A,
			})
			expectOk(releaseA:load(702), "release A load")
			expectOk(releaseA:save(702, { coins = 11 }), "release A durable save")
			releaseBackend:interruptNext("release", "BACKEND_OUTAGE")
			local failedRelease = releaseA:release(702)
			equal(failedRelease.reason, "RELEASE_FAILED:BACKEND_OUTAGE", "failed release")
			local releaseB = DataService.new({
				backend = releaseBackend:server(),
				environment = "failed-release",
				ownerToken = TOKEN_B,
			})
			equal(releaseB:load(702).reason, "SESSION_LEASE_HELD", "failed release holds lease")

			local shutdownBackend =
				LocalAtomicUpdateBackend.new({ environment = "shutdown", now = 0 })
			local shutdownA = DataService.new({
				backend = shutdownBackend,
				environment = "shutdown",
				ownerToken = TOKEN_A,
			})
			expectOk(shutdownA:load(703), "shutdown load")
			expectOk(shutdownA:save(703, { coins = 19 }), "shutdown durable save")
			shutdownBackend:interruptNext("save", "BACKEND_OUTAGE")
			local closeResults = shutdownA:flushClose()
			equal(closeResults[1].reason, "SAVE_FAILED:BACKEND_OUTAGE", "shutdown mid-save")
			equal(shutdownA:load(703).reason, "SERVICE_CLOSED", "shutdown remains closed")
			local postCloseWrite = shutdownA:commitEconomy(703, {
				economySeq = 1,
				coinDelta = 5,
			})
			equal(postCloseWrite.reason, "SERVICE_CLOSED", "shutdown rejects new economy writes")
			local postCloseStored =
				shutdownBackend:read(shutdownA:recordKey(703)) :: DataService.Profile
			equal(postCloseStored.coins, 19, "shutdown rejection preserves durable coins")
			local shutdownB = DataService.new({
				backend = shutdownBackend:server(),
				environment = "shutdown",
				ownerToken = TOKEN_B,
			})
			equal(shutdownB:load(703).reason, "SESSION_LEASE_HELD", "shutdown lease safety")
			shutdownBackend:clock():set(180)
			local recovered = shutdownB:load(703)
			expectOk(recovered, "shutdown takeover after deadline")
			equal(
				(recovered.profile :: DataService.Profile).coins,
				19,
				"shutdown grant preservation"
			)

			local takeoverBackend =
				LocalAtomicUpdateBackend.new({ environment = "concurrent", now = 0 })
			local original = DataService.new({
				backend = takeoverBackend,
				environment = "concurrent",
				ownerToken = TOKEN_A,
			})
			expectOk(original:load(704), "original lease")
			takeoverBackend:clock():set(180)
			local contenderB = DataService.new({
				backend = takeoverBackend:server(),
				environment = "concurrent",
				ownerToken = TOKEN_B,
			})
			local contenderC = DataService.new({
				backend = takeoverBackend:server(),
				environment = "concurrent",
				ownerToken = TOKEN_C,
			})
			local interleaved: DataService.Result? = nil
			takeoverBackend:interleaveNext("load", function()
				interleaved = contenderC:load(704)
			end)
			local contested = contenderB:load(704)
			expect(interleaved ~= nil and interleaved.ok, "interleaved contender wins")
			equal(contested.reason, "SESSION_LEASE_HELD", "loser denied after conflict retry")
			local stored = takeoverBackend:read(original:recordKey(704)) :: DataService.Profile
			equal(
				(stored.sessionLease :: DataService.SessionLease).ownerToken,
				TOKEN_C,
				"single owner"
			)
			return {
				timeout = { retries = timeoutSave.retried, clock = timeoutBackend:clock():now() },
				failedRelease = failedRelease.reason,
				shutdown = {
					result = closeResults[1].reason,
					postCloseWrite = postCloseWrite.reason,
					coins = postCloseStored.coins,
					takeoverAt = 180,
				},
				concurrentTakeover = { winnerVerified = true, loser = contested.reason },
			}
		end,
	},
	{
		name = "player-removing-and-bind-to-close-drain-leases-before-rejecting-new-writes",
		class = "failure",
		run = function(_seed: number): unknown
			local backend = LocalAtomicUpdateBackend.new({ environment = "lifecycle", now = 0 })
			local service = DataService.new({
				backend = backend,
				environment = "lifecycle",
				ownerToken = TOKEN_D,
			})
			expectOk(service:load(705), "removing load")
			expectOk(service:load(706), "close load")
			local removingCallback: (({ UserId: number }) -> ())? = nil
			local closeCallback: (() -> ())? = nil
			local disconnected = false
			local signal = {
				Connect = function(_self, callback)
					removingCallback = callback
					return {
						Disconnect = function()
							disconnected = true
						end,
					}
				end,
			}
			DataService.bindLifecycle(service, signal, function(callback)
				closeCallback = callback
			end)
			expect(removingCallback ~= nil, "PlayerRemoving bound")
			local removePlayer = removingCallback :: ({ UserId: number }) -> ()
			removePlayer({ UserId = 705 })
			local removed = backend:read(service:recordKey(705)) :: DataService.Profile
			equal(removed.sessionLease, nil, "PlayerRemoving lease released")
			expect(closeCallback ~= nil, "BindToClose bound")
			local closeServer = closeCallback :: () -> ()
			closeServer()
			local closed = backend:read(service:recordKey(706)) :: DataService.Profile
			equal(closed.sessionLease, nil, "BindToClose lease released")
			equal(
				service:commitEconomy(706, { economySeq = 1, coinDelta = 1 }).reason,
				"SERVICE_CLOSED",
				"close rejects new write"
			)
			equal(disconnected, true, "lifecycle connection disconnected")
			return {
				playerRemovingReleased = removed.sessionLease == nil,
				bindToCloseReleased = closed.sessionLease == nil,
				postClose = "SERVICE_CLOSED",
				disconnected = disconnected,
			}
		end,
	},
}

return table.freeze({ name = "persistence", tests = table.freeze(tests) })
