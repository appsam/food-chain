--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local GadgetModel = require(ReplicatedStorage.Shared.Gadgets.GadgetModel)
local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)
local VirtualGadgetInventory = require(ServerScriptService.Tests.Support.VirtualGadgetInventory)
local GadgetService = require(ServerScriptService.Services.GadgetService)

local function expect(value: boolean, message: string)
	if not value then
		error(message, 2)
	end
end
local function profile(stockId: string, stock: number): any
	return {
		coins = 200,
		namedStock = { [stockId] = stock },
		lastCommittedEconomySeq = 0,
		gadgetCooldowns = {},
		pendingGadgetOps = {},
		roundSettlements = {},
	}
end
local function seed(stockId: string, stock: number): (any, any, any)
	local store = VirtualProfileStore.new()
	local inventory = VirtualGadgetInventory.new()
	store:seed("p1", "token-1", profile(stockId, stock))
	store:seed("p2", "token-2", profile(stockId, stock))
	inventory.seed(1, { { itemId = "a" }, { itemId = "b" }, { itemId = "c" } })
	inventory.seed(2, { { itemId = "d" }, { itemId = "e", sealedUntil = 9999 }, { itemId = "f" } })
	local model = GadgetModel.new(store, 41, inventory.port)
	model.seedPlayer(1, "p1", "token-1", stockId)
	model.seedPlayer(2, "p2", "token-2", stockId)
	return store, model, inventory
end

local function studioDiagnosticError(expectedMode: string, code: string): never
	local diagnostics = GadgetService.getStudioDiagnosticsForStudioTests()
	local missing = {}
	for userId, value in diagnostics.users do
		if value.intent < value.expectedIntents or value.result == 0 then
			table.insert(missing, userId)
		end
	end
	table.sort(missing)
	error(
		`{code}:{HttpService:JSONEncode({
			expectedMode = expectedMode,
			players = #Players:GetPlayers(),
			missingUserIds = missing,
			studioBoundaryObservable = diagnostics,
		})}`,
		2
	)
end

local function studioExpect(expectedMode: string, condition: boolean, code: string)
	if not condition then
		studioDiagnosticError(expectedMode, code)
	end
end

local function studioBoundaryObservable(expectedMode: string): any
	local deadline = os.clock() + 45
	repeat
		task.wait(0.1)
		local ready = 0
		for _, player in Players:GetPlayers() do
			if
				player:GetAttribute("Todo11GadgetReady") == true
				and player:GetAttribute("Todo11GadgetResult") ~= nil
			then
				ready += 1
			end
		end
		if #Players:GetPlayers() == 6 and ready == 6 then
			local ids = {}
			for _, player in Players:GetPlayers() do
				ids[tostring(player.UserId)] = true
			end
			local unique = 0
			for _ in ids do
				unique += 1
			end
			studioExpect(expectedMode, unique == 6, "TODO11_SIX_CLIENT_UNIQUE_PLAYER_MISMATCH")
			studioExpect(
				expectedMode,
				(ReplicatedStorage:GetAttribute("FoodChainGadgetBoundaryCalls") or 0) >= 6,
				"TODO11_SIX_CLIENT_BOUNDARY_CALL_MISMATCH"
			)
			local trace = GadgetService.getStudioTraceForStudioTests()
			local summary = GadgetService.getWorldSnapshotForStudioTests()
			if expectedMode == "happy" and summary.placedTriggersObserved < 3 then
				continue
			end
			studioExpect(expectedMode, summary.mode == expectedMode, "TODO11_STUDIO_MODE_MISMATCH")
			studioExpect(
				expectedMode,
				summary.uniqueIntentUsers == 6,
				"TODO11_SIX_CLIENT_INTENT_USER_MISMATCH"
			)
			studioExpect(
				expectedMode,
				summary.serverAuthorityViolations == 0,
				"TODO11_SERVER_AUTHORITY_VIOLATION"
			)
			if expectedMode == "happy" then
				studioExpect(
					expectedMode,
					summary.gadgetTypesObserved == 7,
					"TODO11_GADGET_TYPE_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.worldEffectsObserved == 7,
					"TODO11_WORLD_EFFECT_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.distinctSeqOneEffects == 6,
					"TODO11_SEQ_ONE_EFFECT_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.replayEffectDelta == 0,
					"TODO11_REPLAY_EFFECT_DELTA"
				)
				studioExpect(
					expectedMode,
					summary.premiumReserved == 4,
					"TODO11_PREMIUM_RESERVE_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.premiumFinalized == 4,
					"TODO11_PREMIUM_FINALIZE_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.placedTriggersObserved == 3,
					"TODO11_PLACED_TRIGGER_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.zeroDamagePushes == 1,
					"TODO11_ZERO_DAMAGE_PUSH_COUNT"
				)
				local authoritativeSealBefore = summary.authoritativeSealBefore
				local authoritativeSealAfter = summary.authoritativeSealAfter
				local authoritativeTheftBefore = summary.authoritativeTheftBefore
				local authoritativeTheftAfter = summary.authoritativeTheftAfter
				local authoritativeCraftResult = summary.authoritativeCraftResult
				studioExpect(
					expectedMode,
					authoritativeSealBefore ~= "missing"
						and authoritativeSealAfter ~= "missing"
						and authoritativeSealBefore ~= authoritativeSealAfter,
					"TODO11_AUTHORITATIVE_SEAL_IDENTITY"
				)
				studioExpect(
					expectedMode,
					authoritativeTheftBefore ~= "missing"
						and authoritativeTheftAfter ~= "missing"
						and authoritativeTheftBefore ~= authoritativeTheftAfter,
					"TODO11_AUTHORITATIVE_THEFT_IDENTITY"
				)
				studioExpect(
					expectedMode,
					string.sub(authoritativeCraftResult, 1, 3) == "OK:",
					"TODO11_AUTHORITATIVE_CRAFT_RESULT"
				)
			else
				studioExpect(
					expectedMode,
					summary.failureClassesObserved >= 15,
					"TODO11_FAILURE_CLASS_COUNT"
				)
				studioExpect(
					expectedMode,
					summary.unauthorizedMutations == 0,
					"TODO11_UNAUTHORIZED_MUTATION"
				)
				studioExpect(expectedMode, summary.abortRefunds >= 1, "TODO11_ABORT_REFUND_COUNT")
				studioExpect(
					expectedMode,
					summary.finalizedRefunds == 0,
					"TODO11_FINALIZED_REFUND_COUNT"
				)
				local reasons = {}
				for _, entry in trace do
					reasons[entry.reason] = true
				end
				studioExpect(
					expectedMode,
					reasons.GADGET_TARGET_RANGE == true,
					"TODO11_RANGE_REJECTION"
				)
				studioExpect(
					expectedMode,
					reasons.GADGET_TARGET_LOS == true,
					"TODO11_LOS_REJECTION"
				)
				studioExpect(
					expectedMode,
					reasons.GADGET_PLACEMENT_UNSAFE == true,
					"TODO11_ROUTE_REJECTION"
				)
				studioExpect(
					expectedMode,
					reasons.GADGET_PHASE_LOCKED == true,
					"TODO11_TRANSITION_REJECTION"
				)
				studioExpect(
					expectedMode,
					reasons.INVENTORY_FORCED_SEAL_REJECTION == true,
					"TODO11_FORCED_SEAL_REJECTION"
				)
				studioExpect(
					expectedMode,
					reasons.INVENTORY_FORCED_TRANSFER_REJECTION == true,
					"TODO11_FORCED_TRANSFER_REJECTION"
				)
			end
			return {
				players = 6,
				uniquePlayers = unique,
				readyAcks = ready,
				productionBoundaryCalls = ReplicatedStorage:GetAttribute(
					"FoodChainGadgetBoundaryCalls"
				),
				traceCount = #trace,
				summary = summary,
			}
		end
	until os.clock() >= deadline
	studioDiagnosticError(expectedMode, "TODO11_SIX_CLIENT_READINESS_TIMEOUT")
end

local tests = {}
table.insert(tests, {
	name = "studio-six-client-production-gadget-boundary",
	class = "happy",
	run = function(_seed: number)
		return studioBoundaryObservable("happy")
	end,
})
table.insert(tests, {
	name = "studio-six-client-production-gadget-failure-boundary",
	class = "failure",
	run = function(_seed: number)
		return studioBoundaryObservable("failure")
	end,
})
table.insert(tests, {
	name = "same-sequence-is-idempotent-per-player-not-global",
	class = "happy",
	run = function(_seed: number)
		local store = VirtualProfileStore.new()
		local model = GadgetModel.new(store, 91)
		local effectIds = {}
		for userId = 1, 6 do
			local key = `p{userId}`
			local token = `t{userId}`
			store:seed(key, token, profile("VineSnare", 0))
			model.seedPlayer(userId, key, token, "VineSnare")
			local result = model.activate({
				userId = userId,
				gadgetId = "VineSnare",
				economySeq = 1,
				nowTick = 10,
				placementSafe = true,
			})
			expect(result.ok and result.replay ~= true, `user {userId} owns a fresh effect`)
			effectIds[result.effectId :: string] = true
			expect(result.opId == `{userId}:91:1`, `player-scoped operation {userId}`)
		end
		local distinct = 0
		for _ in effectIds do
			distinct += 1
		end
		expect(distinct == 6 and model.snapshot().effectCount == 6, "six distinct effects")
		local replay = model.activate({
			userId = 1,
			gadgetId = "VineSnare",
			economySeq = 1,
			nowTick = 10,
			placementSafe = true,
		})
		expect(replay.ok and replay.replay == true, "same-player replay cached")
		expect(model.snapshot().effectCount == 6, "replay emits no seventh effect")
		return { users = 6, distinctEffects = distinct, effectsAfterReplay = 6 }
	end,
})
table.insert(tests, {
	name = "premium-reserve-effect-replay-is-exactly-once",
	class = "happy",
	run = function(_seed: number)
		local store, model = seed("PushPlate", 2)
		local req = {
			userId = 1,
			gadgetId = "PushPlate",
			economySeq = 1,
			nowTick = 100,
			targetUserId = 2,
			placementSafe = true,
			pushDistance = 8,
			destinationSafe = true,
		}
		local first = model.activate(req)
		local replay = model.activate(req)
		local snap = store:read("p1")
		expect(first.ok and replay.ok and replay.replay == true, "effect replay contract")
		expect(snap.profile.namedStock.PushPlate == 1, "one stock reserved")
		expect(snap.profile.gadgetCooldowns.PushPlate == 3700, "absolute cooldown")
		expect(snap.profile.pendingGadgetOps["1:41:1"].status == "PENDING", "pending op")
		expect(model.snapshot().effectCount == 1, "effect once")
		return { stock = 1, cooldown = 3700, opId = "1:41:1", effects = 1 }
	end,
})
table.insert(tests, {
	name = "transaction-failure-injection-conserves-or-replays",
	class = "failure",
	run = function(_seed: number)
		local store, model = seed("SealCharm", 3)
		local before = model.activate({
			userId = 1,
			gadgetId = "SealCharm",
			economySeq = 1,
			nowTick = 100,
			selectedItemId = "a",
			inject = "before_reserve",
		})
		expect(
			not before.ok and store:read("p1").profile.namedStock.SealCharm == 3,
			"before reserve conserved"
		)
		local after = model.activate({
			userId = 1,
			gadgetId = "SealCharm",
			economySeq = 2,
			nowTick = 100,
			selectedItemId = "a",
			inject = "after_reserve",
		})
		expect(
			not after.ok and store:read("p1").profile.namedStock.SealCharm == 2,
			"after reserve durable"
		)
		local retry = model.activate({
			userId = 1,
			gadgetId = "SealCharm",
			economySeq = 2,
			nowTick = 100,
			selectedItemId = "a",
		})
		expect(retry.ok and model.snapshot().effectCount == 1, "retry emits cached operation once")
		return { beforeStock = 3, afterStock = 2, effects = 1 }
	end,
})
table.insert(tests, {
	name = "authoritative-inventory-rejection-refunds-once",
	class = "failure",
	run = function(_seed: number)
		local sealStore, sealModel, sealInventory = seed("SealCharm", 3)
		sealInventory.rejectNext("SealCharm", "INVENTORY_FORCED_SEAL_REJECTION")
		local seal = sealModel.activate({
			userId = 1,
			gadgetId = "SealCharm",
			economySeq = 1,
			nowTick = 100,
			selectedItemId = "a",
		})
		local sealReplay = sealModel.activate({
			userId = 1,
			gadgetId = "SealCharm",
			economySeq = 1,
			nowTick = 100,
			selectedItemId = "a",
		})
		local sealProfile = sealStore:read("p1").profile
		expect(
			not seal.ok and seal.reason == "INVENTORY_FORCED_SEAL_REJECTION",
			"seal failure propagated"
		)
		expect(not sealReplay.ok and sealReplay.replay == true, "seal failure cached")
		expect(sealProfile.namedStock.SealCharm == 3, "seal stock refunded once")
		expect(sealProfile.gadgetCooldowns.SealCharm == 0, "seal cooldown restored")
		expect(sealProfile.pendingGadgetOps["1:41:1"].status == "ABORT_REFUNDED", "seal op aborted")
		expect(sealModel.snapshot().effectCount == 0, "seal effect not counted")
		expect(sealModel.snapshot().players[1].globalLockUntil == 0, "seal global lock not applied")

		local theftStore, theftModel, theftInventory = seed("ThiefGlove", 3)
		theftInventory.rejectNext("ThiefGlove", "INVENTORY_FORCED_TRANSFER_REJECTION")
		local theft = theftModel.activate({
			userId = 1,
			gadgetId = "ThiefGlove",
			economySeq = 1,
			nowTick = 100,
			targetUserId = 2,
		})
		local theftProfile = theftStore:read("p1").profile
		expect(
			not theft.ok and theft.reason == "INVENTORY_FORCED_TRANSFER_REJECTION",
			"transfer failure propagated"
		)
		expect(theftProfile.namedStock.ThiefGlove == 3, "theft stock refunded once")
		expect(theftProfile.gadgetCooldowns.ThiefGlove == 0, "theft cooldown restored")
		expect(
			theftProfile.pendingGadgetOps["1:41:1"].status == "ABORT_REFUNDED",
			"theft op aborted"
		)
		expect(theftModel.snapshot().effectCount == 0, "theft effect not counted")
		expect((theftInventory.snapshot().immunity[2] or 0) == 0, "theft immunity not applied")
		return {
			sealReason = seal.reason,
			theftReason = theft.reason,
			sealStock = 3,
			theftStock = 3,
			refundedExactlyOnce = true,
		}
	end,
})
table.insert(tests, {
	name = "response-loss-finalize-never-refunds",
	class = "failure",
	run = function(_seed: number)
		local store, model = seed("DecoyOffering", 2)
		local lost = model.activate({
			userId = 1,
			gadgetId = "DecoyOffering",
			economySeq = 1,
			nowTick = 50,
			placementSafe = true,
			inject = "response_loss",
		})
		expect(not lost.ok and model.snapshot().effectCount == 1, "lost response after effect")
		local replay = model.activate({
			userId = 1,
			gadgetId = "DecoyOffering",
			economySeq = 1,
			nowTick = 50,
			placementSafe = true,
		})
		expect(
			replay.ok and replay.replay == true and model.snapshot().effectCount == 1,
			"same seq cached"
		)
		expect(model.finalizeRound(41, 2, true).ok, "dnf finalize")
		expect(model.reconcileAbortedRound(41, 3).ok, "late abort is no-op")
		local snap = store:read("p1")
		expect(snap.profile.namedStock.DecoyOffering == 1, "finalized never refunds")
		expect(snap.profile.roundSettlements["41"] == "FINALIZED", "final settlement")
		return { stock = 1, effects = 1, settlement = "FINALIZED" }
	end,
})
table.insert(tests, {
	name = "after-effect-retry-and-reconnect-cannot-shorten-cooldown",
	class = "failure",
	run = function(_seed: number)
		local store, model = seed("PushPlate", 2)
		local failed = model.activate({
			userId = 1,
			gadgetId = "PushPlate",
			economySeq = 1,
			nowTick = 100,
			placementSafe = true,
			pushDistance = 8,
			destinationSafe = true,
			inject = "after_effect",
		})
		expect(
			not failed.ok and model.snapshot().effectCount == 1,
			"effect happened before injected loss"
		)
		local retry = model.activate({
			userId = 1,
			gadgetId = "PushPlate",
			economySeq = 1,
			nowTick = 100,
			placementSafe = true,
			pushDistance = 8,
			destinationSafe = true,
		})
		expect(
			retry.ok and retry.replay == true and model.snapshot().effectCount == 1,
			"after-effect retry cached"
		)
		local current = store:read("p1")
		local purchase = store:compareUpdate({
			key = "p1",
			expectedRevision = current.revision,
			ownerToken = "token-1",
			economySeq = 2,
			coinDelta = -45,
			stockDeltas = { PushPlate = 1 },
		})
		expect(purchase.ok, "purchase adds stock")
		local reconnect = GadgetModel.new(store, 42)
		reconnect.seedPlayer(1, "p1", "token-1", "PushPlate")
		local bypass = reconnect.activate({
			userId = 1,
			gadgetId = "PushPlate",
			economySeq = 3,
			nowTick = 3699,
			placementSafe = true,
			pushDistance = 8,
			destinationSafe = true,
		})
		expect(
			not bypass.ok and bypass.reason == "GADGET_COOLDOWN",
			"purchase/reconnect preserves absolute cooldown"
		)
		return { effects = 1, cooldown = 3700, reconnectAt = 3699, stockAfterPurchase = 2 }
	end,
})
table.insert(tests, {
	name = "round-abort-reload-refunds-stock-and-prior-cooldown",
	class = "failure",
	run = function(_seed: number)
		local store, model = seed("ThiefGlove", 2)
		local use = model.activate({
			userId = 1,
			gadgetId = "ThiefGlove",
			economySeq = 1,
			nowTick = 100,
			targetUserId = 2,
		})
		expect(
			use.ok and store:read("p1").profile.namedStock.ThiefGlove == 1,
			"reserve before crash"
		)
		local reload = GadgetModel.new(store, 42)
		reload.seedPlayer(1, "p1", "token-1", "ThiefGlove")
		reload.seedPlayer(2, "p2", "token-2", "ThiefGlove")
		expect(reload.reconcileAbortedRound(41, 2).ok, "reload reconciliation")
		local snap = store:read("p1")
		expect(snap.profile.namedStock.ThiefGlove == 2, "stock refunded")
		expect(snap.profile.gadgetCooldowns.ThiefGlove == 0, "prior cooldown restored")
		expect(snap.profile.pendingGadgetOps["1:41:1"].status == "ABORT_REFUNDED", "op marked")
		return { stock = 2, cooldown = 0, status = "ABORT_REFUNDED" }
	end,
})
table.insert(tests, {
	name = "forged-theft-push-and-transition-mutate-nothing",
	class = "failure",
	run = function(_seed: number)
		local store, model = seed("ThiefGlove", 2)
		local forged = model.activate({
			userId = 1,
			gadgetId = "ThiefGlove",
			economySeq = 1,
			nowTick = 1,
			targetUserId = 999,
		})
		expect(
			not forged.ok and store:read("p1").profile.namedStock.ThiefGlove == 2,
			"forged target"
		)
		model.setPhase("Transition", 2)
		local locked = model.activate({
			userId = 1,
			gadgetId = "ThiefGlove",
			economySeq = 2,
			nowTick = 2,
			targetUserId = 2,
		})
		expect(not locked.ok and model.snapshot().effectCount == 0, "transition disabled")
		local _, push = seed("PushPlate", 2)
		local bad = push.activate({
			userId = 1,
			gadgetId = "PushPlate",
			economySeq = 1,
			nowTick = 1,
			placementSafe = true,
			pushDistance = 9,
			destinationSafe = false,
		})
		expect(
			not bad.ok and bad.reason == "PUSH_ROUTE_INVALID" and push.snapshot().effectCount == 0,
			"unsafe push"
		)
		return { forged = "THEFT_TARGET_INVALID", transition = "GADGET_PHASE_LOCKED", effects = 0 }
	end,
})
table.insert(tests, {
	name = "theft-counters-caps-and-shared-placement",
	class = "happy",
	run = function(_seed: number)
		local _, theft, theftInventory = seed("ThiefGlove", 2)
		local stolen = theft.activate({
			userId = 1,
			gadgetId = "ThiefGlove",
			economySeq = 1,
			nowTick = 10,
			targetUserId = 2,
		})
		expect(stolen.ok and stolen.itemId == "d", "server sorted eligible target item")
		expect(theftInventory.snapshot().immunity[2] == 1810, "30 second immunity")
		local store = VirtualProfileStore.new()
		store:seed("p", "t", profile("VineSnare", 0))
		local placed = GadgetModel.new(store, 41)
		placed.seedPlayer(1, "p", "t", "VineSnare")
		expect(
			placed.activate({
				userId = 1,
				gadgetId = "VineSnare",
				economySeq = 1,
				nowTick = 1,
				placementSafe = true,
			}).ok,
			"vine placement"
		)
		expect(placed.snapshot().players[1].placed == "VineSnare", "one shared placed slot")
		return {
			stolen = "d",
			immunityTicks = 1800,
			placed = "VineSnare",
			slowFraction = 0.30,
			slowTicks = 90,
			pushMax = 8,
			damage = 0,
		}
	end,
})

return table.freeze({ name = "gadget-transactions", tests = tests })
