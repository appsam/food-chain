--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)

type ProfileStore = ProfileStorePort.ProfileStore
type ProfileSnapshot = ProfileStorePort.Snapshot

export type ProfileBinding = { key: string, ownerToken: string }
export type Options = {
	profileStore: ProfileStore?,
	profileBinding: ((number) -> ProfileBinding)?,
}
export type ActiveObservation = {
	phase: string,
	serverSecond: number,
	source: string,
}
export type FinalizeInput = {
	roundId: number,
	rosterSize: number,
	participation: string,
	placement: number,
	rawAtTransition: number,
	economySeq: number?,
	damageOverride: number?,
	craftOverride: boolean?,
}
export type MutationResult = {
	accepted: boolean,
	reason: string?,
	count: number?,
}
export type AfkResult = {
	kind: string,
	status: string,
	warningSeconds: number?,
	respawnDueAt: number?,
}
export type FinalizeResult = {
	roundId: number,
	eligible: boolean,
	baseReward: number,
	payout: number,
	qualifyingCollections: number,
	firstSlotEquips: number,
	knockouts: number,
	effectiveDamage: number,
	serverObservedActiveSeconds: number,
	placementBonus: number,
	rawAtTransition: number,
	idempotent: boolean,
	serverAuthored: boolean,
	settled: boolean,
	persistenceReason: string?,
}
export type PurchaseResult = {
	ok: boolean,
	reason: string?,
	itemId: string?,
	price: number?,
	coins: number?,
	stock: number?,
	serverAuthored: boolean,
}
export type Summary = {
	qualifyingCollections: number,
	firstSlotEquips: number,
	knockouts: number,
	effectiveDamage: number,
	serverObservedActiveSeconds: number,
	afkStatus: string,
	cosmeticSinks: number,
}
export type Harness = {
	registerPlayer: (self: Harness, userId: number) -> (),
	recordCollection: (
		self: Harness,
		userId: number,
		lineageId: string,
		acquisitionKind: string
	) -> MutationResult,
	recordFirstSlotEquip: (self: Harness, userId: number, slotIndex: number) -> MutationResult,
	recordActiveSecond: (
		self: Harness,
		userId: number,
		observation: ActiveObservation
	) -> MutationResult,
	recordEffectiveDamage: (
		self: Harness,
		userId: number,
		effectiveDamage: number
	) -> MutationResult,
	recordKnockout: (self: Harness, userId: number) -> MutationResult,
	recordCosmeticSink: (self: Harness, userId: number, sinkId: string) -> MutationResult,
	beginPhase2: (self: Harness, userId: number, now: number) -> (),
	observeAfk: (
		self: Harness,
		userId: number,
		now: number,
		meaningfulAction: boolean,
		phase: string
	) -> AfkResult,
	finalizeRound: (self: Harness, userId: number, input: FinalizeInput) -> FinalizeResult,
	purchaseStock: (
		self: Harness,
		userId: number,
		itemId: string,
		economySeq: number
	) -> PurchaseResult,
	getSummary: (self: Harness, userId: number) -> Summary,
}

type AfkState = {
	phase2: boolean,
	status: "ACTIVE" | "WARNING" | "AFK_SUSPENDED" | "RESPAWNING",
	lastMeaningfulAt: number,
	respawnDueAt: number?,
}
type PlayerState = {
	collections: { [string]: boolean },
	disqualifiedCollections: { [string]: boolean },
	qualifyingCollections: number,
	firstSlotEquips: { [number]: boolean },
	firstSlotEquipCount: number,
	knockouts: number,
	effectiveDamage: number,
	activeSeconds: { [number]: boolean },
	serverObservedActiveSeconds: number,
	afk: AfkState,
	finalizations: { [number]: FinalizeResult },
	cosmeticSinks: { [string]: number },
}
type Runtime = {
	started: boolean,
}

local ACCEPTED_ACTIVE_SOURCES: { [string]: boolean } = {
	SELF_MOVE = true,
	ACCEPTED_ACTION = true,
}
local ACTIVE_PHASES: { [string]: boolean } = {
	Phase1 = true,
	Phase2 = true,
}
local BOUNDARY_EPSILON = 1e-9

local activeRuntime: Runtime? = nil

local function cloneFinalize(result: FinalizeResult): FinalizeResult
	return table.clone(result)
end

local function finiteInteger(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

local function clampNonNegative(value: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return 0
	end
	return math.max(value, 0)
end

local function newAfk(): AfkState
	return {
		phase2 = false,
		status = "ACTIVE",
		lastMeaningfulAt = 0,
		respawnDueAt = nil,
	}
end

local function newPlayer(): PlayerState
	return {
		collections = {},
		disqualifiedCollections = {},
		qualifyingCollections = 0,
		firstSlotEquips = {},
		firstSlotEquipCount = 0,
		knockouts = 0,
		effectiveDamage = 0,
		activeSeconds = {},
		serverObservedActiveSeconds = 0,
		afk = newAfk(),
		finalizations = {},
		cosmeticSinks = {},
	}
end

local function new(options: Options?): Harness
	local profileStore = if options then options.profileStore else nil
	local profileBinding = if options then options.profileBinding else nil
	local players: { [number]: PlayerState } = {}

	local function requirePlayer(userId: number): PlayerState
		local player = players[userId]
		if player == nil then
			error("REWARD_PLAYER_NOT_REGISTERED")
		end
		return player
	end

	local function registerPlayer(_self: Harness, userId: number)
		if not finiteInteger(userId) or userId == 0 then
			error("REWARD_USER_ID_INVALID")
		end
		if players[userId] == nil then
			players[userId] = newPlayer()
		end
	end

	local function recordCollection(
		_self: Harness,
		userId: number,
		lineageId: string,
		acquisitionKind: string
	): MutationResult
		local player = requirePlayer(userId)
		if acquisitionKind ~= "NATURAL" then
			player.disqualifiedCollections[lineageId] = true
			return { accepted = false, reason = "NON_QUALIFYING_ACQUISITION" }
		end
		if lineageId == "" then
			return { accepted = false, reason = "LINEAGE_ID_INVALID" }
		end
		if player.collections[lineageId] then
			return { accepted = false, reason = "LINEAGE_ALREADY_COUNTED" }
		end
		if player.disqualifiedCollections[lineageId] then
			return { accepted = false, reason = "LINEAGE_ALREADY_DISQUALIFIED" }
		end
		player.collections[lineageId] = true
		if player.qualifyingCollections >= Economy.Reward.PickupMaximum then
			return {
				accepted = false,
				reason = "PICKUP_CAP_REACHED",
				count = player.qualifyingCollections,
			}
		end
		player.qualifyingCollections += 1
		return { accepted = true, count = player.qualifyingCollections }
	end

	local function recordFirstSlotEquip(
		_self: Harness,
		userId: number,
		slotIndex: number
	): MutationResult
		local player = requirePlayer(userId)
		if slotIndex < 1 or slotIndex > Economy.Reward.FirstCraftCountMaximum then
			return { accepted = false, reason = "ACTIVE_SLOT_NOT_FIRST" }
		end
		if slotIndex ~= player.firstSlotEquipCount + 1 then
			return { accepted = false, reason = "ACTIVE_SLOT_NOT_NEXT" }
		end
		if player.firstSlotEquips[slotIndex] then
			return { accepted = false, reason = "ACTIVE_SLOT_ALREADY_COUNTED" }
		end
		player.firstSlotEquips[slotIndex] = true
		player.firstSlotEquipCount += 1
		return { accepted = true, count = player.firstSlotEquipCount }
	end

	local function recordActiveSecond(
		_self: Harness,
		userId: number,
		observation: ActiveObservation
	): MutationResult
		local player = requirePlayer(userId)
		if player.afk.status == "AFK_SUSPENDED" or player.afk.status == "RESPAWNING" then
			return { accepted = false, reason = "AFK_SUSPENDED" }
		end
		if
			not ACTIVE_PHASES[observation.phase] or not ACCEPTED_ACTIVE_SOURCES[observation.source]
		then
			return { accepted = false, reason = "ACTIVE_SECOND_NOT_QUALIFYING" }
		end
		if not finiteInteger(observation.serverSecond) or observation.serverSecond < 0 then
			return { accepted = false, reason = "ACTIVE_SECOND_INVALID" }
		end
		if player.activeSeconds[observation.serverSecond] then
			return { accepted = false, reason = "ACTIVE_SECOND_ALREADY_COUNTED" }
		end
		player.activeSeconds[observation.serverSecond] = true
		player.serverObservedActiveSeconds += 1
		return { accepted = true, count = player.serverObservedActiveSeconds }
	end

	local function recordEffectiveDamage(
		_self: Harness,
		userId: number,
		effectiveDamage: number
	): MutationResult
		local player = requirePlayer(userId)
		if player.afk.status == "AFK_SUSPENDED" or player.afk.status == "RESPAWNING" then
			return { accepted = false, reason = "AFK_SUSPENDED" }
		end
		local amount = clampNonNegative(effectiveDamage)
		if amount <= 0 then
			return { accepted = false, reason = "DAMAGE_NOT_EFFECTIVE" }
		end
		player.effectiveDamage += amount
		return { accepted = true, count = player.effectiveDamage }
	end

	local function recordKnockout(_self: Harness, userId: number): MutationResult
		local player = requirePlayer(userId)
		if player.afk.status == "AFK_SUSPENDED" or player.afk.status == "RESPAWNING" then
			return { accepted = false, reason = "AFK_SUSPENDED" }
		end
		player.knockouts += 1
		return { accepted = true, count = player.knockouts }
	end

	local function recordCosmeticSink(
		_self: Harness,
		userId: number,
		sinkId: string
	): MutationResult
		local player = requirePlayer(userId)
		if sinkId == "" then
			return { accepted = false, reason = "COSMETIC_SINK_INVALID" }
		end
		player.cosmeticSinks[sinkId] = (player.cosmeticSinks[sinkId] or 0) + 1
		return { accepted = true, count = player.cosmeticSinks[sinkId] }
	end

	local function beginPhase2(_self: Harness, userId: number, now: number)
		local player = requirePlayer(userId)
		player.afk.phase2 = true
		player.afk.status = "ACTIVE"
		player.afk.lastMeaningfulAt = now
		player.afk.respawnDueAt = nil
	end

	local function observeAfk(
		_self: Harness,
		userId: number,
		now: number,
		meaningfulAction: boolean,
		phase: string
	): AfkResult
		local player = requirePlayer(userId)
		local afk = player.afk
		if phase ~= "Phase2" or not afk.phase2 then
			return { kind = "NOOP", status = afk.status }
		end
		if afk.status == "RESPAWNING" then
			if meaningfulAction then
				return {
					kind = "RESPAWNING",
					status = afk.status,
					respawnDueAt = afk.respawnDueAt,
				}
			end
			if afk.respawnDueAt ~= nil and now + BOUNDARY_EPSILON >= afk.respawnDueAt then
				afk.status = "ACTIVE"
				afk.lastMeaningfulAt = now
				afk.respawnDueAt = nil
				return { kind = "RESPAWNED", status = afk.status }
			end
			return { kind = "RESPAWNING", status = afk.status, respawnDueAt = afk.respawnDueAt }
		end
		if afk.status == "AFK_SUSPENDED" then
			if meaningfulAction then
				afk.status = "RESPAWNING"
				afk.respawnDueAt = now + Economy.AFK.RespawnSeconds
				return {
					kind = "RESPAWNING",
					status = afk.status,
					respawnDueAt = afk.respawnDueAt,
				}
			end
			return { kind = "SUSPENDED", status = afk.status }
		end
		if meaningfulAction then
			afk.status = "ACTIVE"
			afk.lastMeaningfulAt = now
			afk.respawnDueAt = nil
			return { kind = "ACTION_RESET", status = afk.status }
		end
		local idleSeconds = now - afk.lastMeaningfulAt
		if idleSeconds + BOUNDARY_EPSILON >= Economy.AFK.SuspensionSeconds then
			afk.status = "AFK_SUSPENDED"
			afk.respawnDueAt = nil
			return { kind = "SUSPENDED", status = afk.status }
		end
		if idleSeconds + BOUNDARY_EPSILON >= Economy.AFK.WarningSeconds then
			afk.status = "WARNING"
			return {
				kind = "WARNING",
				status = afk.status,
				warningSeconds = Economy.AFK.SuspensionSeconds - Economy.AFK.WarningSeconds,
			}
		end
		return { kind = "NOOP", status = afk.status }
	end

	local function finalizeRound(
		_self: Harness,
		userId: number,
		input: FinalizeInput
	): FinalizeResult
		local player = requirePlayer(userId)
		local previous = player.finalizations[input.roundId]
		if previous ~= nil then
			local replay = cloneFinalize(previous)
			replay.idempotent = true
			return replay
		end
		local placementBonus = Economy.PlacementBonuses[input.placement] or 0
		local baseReward = Economy.calculateBaseReward(
			player.qualifyingCollections,
			player.firstSlotEquipCount,
			player.knockouts,
			placementBonus,
			input.rawAtTransition
		)
		local validRoster = input.rosterSize >= 6 and input.rosterSize <= 12
		local contribution = (player.firstSlotEquipCount >= 1 and player.effectiveDamage >= 25)
			or player.effectiveDamage >= 100
		local eligible = validRoster
			and input.participation == "FINISHER"
			and player.serverObservedActiveSeconds >= 90
			and contribution
		local payout = if eligible then math.max(Economy.Reward.EligibleFloor, baseReward) else 0
		local settled = true
		local persistenceReason: string? = nil
		if profileStore ~= nil and profileBinding ~= nil and input.economySeq ~= nil then
			local binding = profileBinding(userId)
			local snapshot = profileStore:read(binding.key)
			if snapshot == nil then
				settled = false
				persistenceReason = "PROFILE_UNAVAILABLE"
			else
				local result = profileStore:compareUpdate({
					key = binding.key,
					expectedRevision = snapshot.revision,
					ownerToken = binding.ownerToken,
					economySeq = input.economySeq,
					coinDelta = payout,
					winDelta = if input.participation == "FINISHER"
							and input.placement == 1
						then 1
						else 0,
					matchDelta = if input.participation == "FINISHER" then 1 else 0,
					placementDelta = if input.participation == "FINISHER"
							and input.placement >= 1
							and input.placement <= 3
						then 1
						else 0,
					stockDeltas = {},
					gadgetMutation = nil,
					onCommitted = nil,
				})
				if not result.ok then
					settled = false
					persistenceReason = result.reason or "REWARD_PERSISTENCE_REJECTED"
				end
			end
		end
		if not settled then
			return {
				roundId = input.roundId,
				eligible = false,
				baseReward = baseReward,
				payout = 0,
				qualifyingCollections = player.qualifyingCollections,
				firstSlotEquips = player.firstSlotEquipCount,
				knockouts = math.min(player.knockouts, Economy.Reward.KnockoutCountMaximum),
				effectiveDamage = player.effectiveDamage,
				serverObservedActiveSeconds = player.serverObservedActiveSeconds,
				placementBonus = placementBonus,
				rawAtTransition = math.min(
					clampNonNegative(input.rawAtTransition),
					Economy.Reward.RawMaximum
				),
				idempotent = false,
				serverAuthored = true,
				settled = false,
				persistenceReason = persistenceReason,
			}
		end
		local result: FinalizeResult = {
			roundId = input.roundId,
			eligible = eligible,
			baseReward = baseReward,
			payout = payout,
			qualifyingCollections = player.qualifyingCollections,
			firstSlotEquips = player.firstSlotEquipCount,
			knockouts = math.min(player.knockouts, Economy.Reward.KnockoutCountMaximum),
			effectiveDamage = player.effectiveDamage,
			serverObservedActiveSeconds = player.serverObservedActiveSeconds,
			placementBonus = placementBonus,
			rawAtTransition = math.min(
				clampNonNegative(input.rawAtTransition),
				Economy.Reward.RawMaximum
			),
			idempotent = false,
			serverAuthored = true,
			settled = settled,
			persistenceReason = persistenceReason,
		}
		player.finalizations[input.roundId] = result
		return cloneFinalize(result)
	end

	local function purchaseStock(
		_self: Harness,
		userId: number,
		itemId: string,
		economySeq: number
	): PurchaseResult
		if profileStore == nil or profileBinding == nil then
			return { ok = false, reason = "PROFILE_STORE_UNAVAILABLE", serverAuthored = true }
		end
		local price = Economy.ShopPrices[itemId]
		if price == nil then
			return { ok = false, reason = "STOCK_ITEM_INVALID", serverAuthored = true }
		end
		local binding = profileBinding(userId)
		local snapshot = profileStore:read(binding.key)
		if snapshot == nil then
			return { ok = false, reason = "PROFILE_UNAVAILABLE", serverAuthored = true }
		end
		if economySeq == snapshot.profile.lastCommittedEconomySeq then
			return {
				ok = false,
				reason = "ECONOMY_SEQ_DUPLICATE",
				price = price,
				serverAuthored = true,
			}
		elseif economySeq < snapshot.profile.lastCommittedEconomySeq then
			return {
				ok = false,
				reason = "ECONOMY_SEQ_NON_MONOTONIC",
				price = price,
				serverAuthored = true,
			}
		end
		if snapshot.profile.coins < price then
			return {
				ok = false,
				reason = "INSUFFICIENT_COINS",
				price = price,
				serverAuthored = true,
			}
		end
		local result = profileStore:compareUpdate({
			key = binding.key,
			expectedRevision = snapshot.revision,
			ownerToken = binding.ownerToken,
			economySeq = economySeq,
			coinDelta = -price,
			stockDeltas = { [itemId] = 1 },
			gadgetMutation = nil,
			onCommitted = nil,
		})
		if not result.ok or result.snapshot == nil then
			return {
				ok = false,
				reason = result.reason or "PURCHASE_REJECTED",
				price = price,
				serverAuthored = true,
			}
		end
		local committed: ProfileSnapshot = result.snapshot
		return {
			ok = true,
			itemId = itemId,
			price = price,
			coins = committed.profile.coins,
			stock = committed.profile.namedStock[itemId] or 0,
			serverAuthored = true,
		}
	end

	local function getSummary(_self: Harness, userId: number): Summary
		local player = requirePlayer(userId)
		return {
			qualifyingCollections = player.qualifyingCollections,
			firstSlotEquips = player.firstSlotEquipCount,
			knockouts = player.knockouts,
			effectiveDamage = player.effectiveDamage,
			serverObservedActiveSeconds = player.serverObservedActiveSeconds,
			afkStatus = player.afk.status,
			cosmeticSinks = (function()
				local total = 0
				for _, count in player.cosmeticSinks do
					total += count
				end
				return total
			end)(),
		}
	end

	return {
		registerPlayer = registerPlayer,
		recordCollection = recordCollection,
		recordFirstSlotEquip = recordFirstSlotEquip,
		recordActiveSecond = recordActiveSecond,
		recordEffectiveDamage = recordEffectiveDamage,
		recordKnockout = recordKnockout,
		recordCosmeticSink = recordCosmeticSink,
		beginPhase2 = beginPhase2,
		observeAfk = observeAfk,
		finalizeRound = finalizeRound,
		purchaseStock = purchaseStock,
		getSummary = getSummary,
	}
end

local function start()
	if activeRuntime == nil then
		activeRuntime = { started = true }
	end
end

local function stop()
	activeRuntime = nil
end

local function getDiagnostics(): { started: boolean }
	return { started = activeRuntime ~= nil and activeRuntime.started or false }
end

return table.freeze({
	new = new,
	start = start,
	stop = stop,
	getDiagnostics = getDiagnostics,
})
