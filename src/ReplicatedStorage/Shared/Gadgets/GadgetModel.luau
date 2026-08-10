--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Gadgets = require(ReplicatedStorage.Shared.Config.Gadgets)

type ProfileStore = any
type RawItem = { itemId: string, sealedUntil: number?, reserved: boolean? }
type PlayerState = {
	userId: number,
	profileKey: string,
	ownerToken: string,
	equipped: string,
	globalLockUntil: number,
	freeCooldowns: { [string]: number },
	rawItems: { RawItem },
	theftImmuneUntil: number,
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
export type Harness = {
	seedPlayer: (number, string, string, string, { RawItem }?) -> (),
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
local function cloneRaw(items: { RawItem }): { RawItem }
	local out = {} :: { RawItem }
	for _, item in items do
		table.insert(out, table.clone(item))
	end
	return out
end

function Model.new(store: ProfileStore, roundId: number): Harness
	local phase = "Phase1Main"
	local players: { [number]: PlayerState } = {}
	local emitted: { [string]: Result } = {}
	local effectCount = 0
	local function seedPlayer(
		userId: number,
		key: string,
		token: string,
		equipped: string,
		raw: { RawItem }?
	)
		players[userId] = {
			userId = userId,
			profileKey = key,
			ownerToken = token,
			equipped = equipped,
			globalLockUntil = 0,
			freeCooldowns = {},
			rawItems = cloneRaw(raw or {}),
			theftImmuneUntil = 0,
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
	local function targetFor(actorId: number, requested: number?): PlayerState?
		if requested == nil or requested == actorId then
			return nil
		end
		return players[requested]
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
			local found: RawItem? = nil
			for _, item in actor.rawItems do
				if item.itemId == req.selectedItemId then
					found = item
				end
			end
			if found == nil or found.reserved or (found.sealedUntil or 0) > req.nowTick then
				return { ok = false, reason = "SEAL_TARGET_INVALID" }
			end
			found.sealedUntil = req.nowTick + cfg.Values.protectionTicks
			result.itemId = found.itemId
		elseif req.gadgetId == "ThiefGlove" then
			local target = targetFor(actor.userId, req.targetUserId)
			if
				target == nil
				or #target.rawItems < cfg.Values.minimumTargetItems
				or target.theftImmuneUntil > req.nowTick
			then
				return { ok = false, reason = "THEFT_TARGET_INVALID" }
			end
			local candidates = {} :: { RawItem }
			for _, item in target.rawItems do
				if not item.reserved and (item.sealedUntil or 0) <= req.nowTick then
					table.insert(candidates, item)
				end
			end
			table.sort(candidates, function(a, b)
				return a.itemId < b.itemId
			end)
			local stolen = candidates[1]
			if stolen == nil then
				return { ok = false, reason = "THEFT_NO_ELIGIBLE_ITEM" }
			end
			for i, item in target.rawItems do
				if item == stolen then
					table.remove(target.rawItems, i)
					break
				end
			end
			table.insert(actor.rawItems, stolen)
			target.theftImmuneUntil = req.nowTick + cfg.Values.victimImmunityTicks
			result.targetUserId = target.userId
			result.itemId = stolen.itemId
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
			return effect(req, actor, cfg, opId)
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
		if req.gadgetId == "SealCharm" then
			local valid = false
			for _, i in actor.rawItems do
				if
					i.itemId == req.selectedItemId
					and not i.reserved
					and (i.sealedUntil or 0) <= req.nowTick
				then
					valid = true
				end
			end
			if not valid then
				return { ok = false, reason = "SEAL_TARGET_INVALID" }
			end
		end
		if req.gadgetId == "ThiefGlove" then
			local t = targetFor(actor.userId, req.targetUserId)
			if t == nil or #t.rawItems < 3 or t.theftImmuneUntil > req.nowTick then
				return { ok = false, reason = "THEFT_TARGET_INVALID" }
			end
			local eligible = false
			for _, item in t.rawItems do
				if not item.reserved and (item.sealedUntil or 0) <= req.nowTick then
					eligible = true
				end
			end
			if not eligible then
				return { ok = false, reason = "THEFT_NO_ELIGIBLE_ITEM" }
			end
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
		actor.globalLockUntil = req.nowTick + Gadgets.GlobalUseLockTicks
		local result = effect(req, actor, cfg, opId)
		if not result.ok then
			return result
		end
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
				rawItems = cloneRaw(p.rawItems),
				theftImmuneUntil = p.theftImmuneUntil,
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
