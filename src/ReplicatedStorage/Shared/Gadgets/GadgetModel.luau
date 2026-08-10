--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Gadgets = require(ReplicatedStorage.Shared.Config.Gadgets)
local ProfileStorePort = require(ReplicatedStorage.Shared.Ports.ProfileStore)

type ProfileStore = ProfileStorePort.ProfileStore
type PlayerState = {
	userId: number,
	profileKey: string,
	ownerToken: string,
	equipped: string,
	globalLockUntil: number,
	freeCooldowns: { [string]: number },
	placed: string?,
	effects: { [string]: number },
}
export type ActivateRequest = {
	userId: number,
	gadgetId: string,
	economySeq: number,
	nowTick: number,
	targetUserId: number?,
	selectedItemId: string?,
	placementSafe: boolean?,
	pushDistance: number?,
	destinationSafe: boolean?,
	inject: string?,
}
export type Result = {
	ok: boolean,
	reason: string?,
	opId: string?,
	effectId: string?,
	targetUserId: number?,
	itemId: string?,
	replay: boolean?,
}
export type InventoryPort = {
	prepare: (ActivateRequest) -> Result,
	commit: (ActivateRequest) -> Result,
}
export type Harness = {
	seedPlayer: (number, string, string, string) -> (),
	setPhase: (string, number) -> (),
	activate: (ActivateRequest) -> Result,
	finalizeRound: (number, number, boolean) -> Result,
	reconcileAbortedRound: (number, number) -> Result,
	snapshot: () -> any,
}

local Model = {}
local PREMIUM: { [string]: boolean } =
	{ SealCharm = true, ThiefGlove = true, DecoyOffering = true, PushPlate = true }
local PLACED: { [string]: boolean } = { VineSnare = true, DecoyOffering = true, PushPlate = true }

local function config(id: string): any?
	for _, value in Gadgets.Catalog do
		if value.Id == id then
			return value
		end
	end
	return nil
end
local function finiteWhole(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge and n % 1 == 0
end
function Model.new(store: ProfileStore, roundId: number, inventoryPort: InventoryPort?): Harness
	local phase = "Phase1Main"
	local players: { [number]: PlayerState } = {}
	local emitted: { [string]: Result } = {}
	local effectCount = 0
	local function seedPlayer(userId: number, key: string, token: string, equipped: string)
		players[userId] = {
			userId = userId,
			profileKey = key,
			ownerToken = token,
			equipped = equipped,
			globalLockUntil = 0,
			freeCooldowns = {},
			placed = nil,
			effects = {},
		}
	end
	local function setPhase(nextPhase: string, _nowTick: number)
		phase = nextPhase
		if nextPhase ~= "Phase1Main" and nextPhase ~= "Phase1Frenzy" then
			for _, p in players do
				p.placed = nil
				table.clear(p.effects)
			end
		end
	end
	local function effect(req: ActivateRequest, actor: PlayerState, cfg: any, opId: string): Result
		if emitted[opId] then
			local replay = table.clone(emitted[opId])
			replay.replay = true
			return replay
		end
		local result: Result = { ok = true, opId = opId }
		if PLACED[req.gadgetId] then
			if req.placementSafe ~= true then
				return { ok = false, reason = "GADGET_PLACEMENT_UNSAFE" }
			end
			actor.placed = req.gadgetId
		elseif req.gadgetId == "TrapDetector" then
			actor.effects.TrapRevealUntil = req.nowTick + cfg.Values.revealTicks
		elseif req.gadgetId == "SmokePouch" then
			actor.effects.ConcealedUntil = req.nowTick + cfg.Values.concealTicks
		elseif req.gadgetId == "SealCharm" then
			if inventoryPort == nil then
				return { ok = false, reason = "GADGET_INVENTORY_ADAPTER_REQUIRED" }
			end
			local committed = inventoryPort.commit(req)
			if not committed.ok then
				return committed
			end
			result.itemId = committed.itemId
		elseif req.gadgetId == "ThiefGlove" then
			if inventoryPort == nil then
				return { ok = false, reason = "GADGET_INVENTORY_ADAPTER_REQUIRED" }
			end
			local committed = inventoryPort.commit(req)
			if not committed.ok then
				return committed
			end
			result.targetUserId = committed.targetUserId
			result.itemId = committed.itemId
		elseif req.gadgetId == "PushPlate" then
			if
				not finiteWhole(req.pushDistance or -1)
				or (req.pushDistance :: number) > cfg.Values.pushDistance
				or req.destinationSafe ~= true
			then
				return { ok = false, reason = "PUSH_ROUTE_INVALID" }
			end
		end
		effectCount += 1
		result.effectId = `effect:{roundId}:{effectCount}`
		emitted[opId] = table.clone(result)
		return result
	end
	local function abortReserved(actor: PlayerState, economySeq: number, opId: string): Result
		local reserved = store:read(actor.profileKey)
		if reserved == nil then
			return { ok = false, reason = "GADGET_ABORT_PROFILE_MISSING", opId = opId }
		end
		local aborted = store:compareUpdate({
			key = actor.profileKey,
			expectedRevision = reserved.revision,
			ownerToken = actor.ownerToken,
			economySeq = economySeq,
			coinDelta = 0,
			stockDeltas = {},
			gadgetMutation = { kind = "abortOperation", opId = opId },
		})
		if not aborted.ok then
			return { ok = false, reason = aborted.reason or "GADGET_ABORT_FAILED", opId = opId }
		end
		return { ok = true }
	end
	local function prepareInventory(req: ActivateRequest): Result
		if req.gadgetId ~= "SealCharm" and req.gadgetId ~= "ThiefGlove" then
			return { ok = true }
		end
		if inventoryPort == nil then
			return { ok = false, reason = "GADGET_INVENTORY_ADAPTER_REQUIRED" }
		end
		local prepared = inventoryPort.prepare(req)
		if prepared.ok then
			req.selectedItemId = prepared.itemId
			req.targetUserId = prepared.targetUserId or req.targetUserId
		end
		return prepared
	end
	local function activate(req: ActivateRequest): Result
		local actor = players[req.userId]
		local cfg = config(req.gadgetId)
		if
			actor == nil
			or cfg == nil
			or not finiteWhole(req.economySeq)
			or not finiteWhole(req.nowTick)
		then
			return { ok = false, reason = "GADGET_REQUEST_INVALID" }
		end
		if phase ~= "Phase1Main" and phase ~= "Phase1Frenzy" then
			return { ok = false, reason = "GADGET_PHASE_LOCKED" }
		end
		if actor.equipped ~= req.gadgetId then
			return { ok = false, reason = "GADGET_NOT_EQUIPPED" }
		end
		-- Economy sequences are monotonic per profile, not globally.  Including the
		-- owner prevents two players using the same sequence from sharing an effect.
		local opId = `{actor.userId}:{roundId}:{req.economySeq}`
		if emitted[opId] then
			local replay = table.clone(emitted[opId])
			replay.replay = true
			return replay
		end
		if actor.globalLockUntil > req.nowTick then
			return { ok = false, reason = "GADGET_GLOBAL_LOCKED" }
		end
		local profile = store:read(actor.profileKey)
		if profile == nil or profile.ownerToken ~= actor.ownerToken then
			return { ok = false, reason = "GADGET_PROFILE_UNAVAILABLE" }
		end
		local pending = profile.profile.pendingGadgetOps or {}
		local old = pending[opId]
		if old ~= nil then
			if old.status ~= "PENDING" or old.roundId ~= roundId then
				return { ok = false, reason = "GADGET_OP_SETTLED" }
			end
			local prepared = prepareInventory(req)
			if not prepared.ok then
				local aborted = abortReserved(actor, req.economySeq, opId)
				if not aborted.ok then
					return aborted
				end
				emitted[opId] = table.clone(prepared)
				return prepared
			end
			local retried = effect(req, actor, cfg, opId)
			if not retried.ok then
				local aborted = abortReserved(actor, req.economySeq, opId)
				if not aborted.ok then
					return aborted
				end
				emitted[opId] = table.clone(retried)
			end
			return retried
		end
		local cooldowns = profile.profile.gadgetCooldowns or {}
		local deadline = if PREMIUM[req.gadgetId]
			then (cooldowns[req.gadgetId] or 0)
			else (actor.freeCooldowns[req.gadgetId] or 0)
		if deadline > req.nowTick then
			return { ok = false, reason = "GADGET_COOLDOWN" }
		end
		-- Validate effects before durable reservation so forged targets never consume stock.
		if PLACED[req.gadgetId] and req.placementSafe ~= true then
			return { ok = false, reason = "GADGET_PLACEMENT_UNSAFE" }
		end
		if
			req.gadgetId == "PushPlate"
			and (req.destinationSafe ~= true or (req.pushDistance or 9) > 8)
		then
			return { ok = false, reason = "PUSH_ROUTE_INVALID" }
		end
		local prepared = prepareInventory(req)
		if not prepared.ok then
			return prepared
		end
		if req.inject == "before_reserve" then
			return { ok = false, reason = "INJECT_BEFORE_RESERVE" }
		end
		if PREMIUM[req.gadgetId] then
			local stock = profile.profile.namedStock[req.gadgetId] or 0
			if stock < 1 then
				return { ok = false, reason = "GADGET_STOCK_EMPTY" }
			end
			local after = req.nowTick + cfg.CooldownTicks
			local update = store:compareUpdate({
				key = actor.profileKey,
				expectedRevision = profile.revision,
				ownerToken = actor.ownerToken,
				economySeq = req.economySeq,
				coinDelta = 0,
				stockDeltas = { [req.gadgetId] = -1 },
				gadgetMutation = {
					kind = "reserve",
					operation = {
						opId = opId,
						roundId = roundId,
						economySeq = req.economySeq,
						gadgetId = req.gadgetId,
						stockBefore = stock,
						cooldownBefore = deadline,
						cooldownAfter = after,
						status = "PENDING",
					},
				},
			})
			if not update.ok then
				return { ok = false, reason = update.reason or "GADGET_RESERVE_FAILED" }
			end
			if req.inject == "after_reserve" then
				return { ok = false, reason = "INJECT_AFTER_RESERVE", opId = opId }
			end
		else
			actor.freeCooldowns[req.gadgetId] = req.nowTick + cfg.CooldownTicks
		end
		local result = effect(req, actor, cfg, opId)
		if not result.ok then
			if PREMIUM[req.gadgetId] then
				local aborted = abortReserved(actor, req.economySeq, opId)
				if not aborted.ok then
					return aborted
				end
			end
			emitted[opId] = table.clone(result)
			return result
		end
		actor.globalLockUntil = req.nowTick + Gadgets.GlobalUseLockTicks
		if req.inject == "after_effect" or req.inject == "response_loss" then
			return { ok = false, reason = string.upper(req.inject :: string), opId = opId }
		end
		return result
	end
	local function mutateRound(targetRound: number, seq: number, kind: string): Result
		for _, p in players do
			local snap = store:read(p.profileKey)
			if snap then
				local r = store:compareUpdate({
					key = p.profileKey,
					expectedRevision = snap.revision,
					ownerToken = p.ownerToken,
					economySeq = seq,
					coinDelta = 0,
					stockDeltas = {},
					gadgetMutation = { kind = kind, roundId = targetRound },
				})
				if not r.ok and r.reason ~= "ECONOMY_SEQ_DUPLICATE" then
					return { ok = false, reason = r.reason }
				end
			end
		end
		return { ok = true }
	end
	local function snapshot()
		local out = { phase = phase, roundId = roundId, effectCount = effectCount, players = {} }
		for id, p in players do
			out.players[id] = {
				equipped = p.equipped,
				globalLockUntil = p.globalLockUntil,
				freeCooldowns = table.clone(p.freeCooldowns),
				placed = p.placed,
				effects = table.clone(p.effects),
			}
		end
		return out
	end
	return table.freeze({
		seedPlayer = seedPlayer,
		setPhase = setPhase,
		activate = activate,
		finalizeRound = function(r, s, _dnf)
			return mutateRound(r, s, "finalizeRound")
		end,
		reconcileAbortedRound = function(r, s)
			return mutateRound(r, s, "reconcileAbort")
		end,
		snapshot = snapshot,
	})
end

return table.freeze(Model)
