--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)

export type Phase = "Lobby" | "Phase1" | "Phase2" | "Results"
export type Result = { ok: boolean, reason: string?, cooldownTick: number? }
export type Dependencies = {
	phase: Phase?,
	lineOfSight: ((Vector3, Vector3) -> boolean)?,
	sweep: ((Vector3, Vector3) -> Vector3)?,
	admitDamage: ((number, number, string, number) -> boolean)?,
	applyDamage: ((number, number, number, number, string, number) -> ())?,
	applyHeal: ((number, number, string, number) -> ())?,
	applyMovement: ((number, Vector3, number, number) -> ())?,
}
type Poison = {
	sourceUserId: number,
	kind: string,
	damageUnits: number,
	ticksLeft: number,
	intervalTicks: number,
	nextTick: number,
}
type Shield = { kind: string, units: number, expiryTick: number, expiryHealUnits: number }
type Mark = { sourceUserId: number, kind: string, expiryTick: number }
type Pending = { kind: string, executeTick: number, recoveryEndTick: number }
type Channel = {
	kind: string,
	sourceUserId: number,
	amountUnits: number,
	ticksLeft: number,
	intervalTicks: number,
	nextTick: number,
}
type Motion = {
	kind: string,
	step: Vector3,
	ticksLeft: number,
	width: number,
	damageUnits: number,
	hit: boolean,
}
type PlayerState = {
	userId: number,
	position: Vector3,
	yaw: number,
	healthUnits: number,
	maxHealthUnits: number,
	alive: boolean,
	loadout: { string },
	cooldowns: { [string]: number },
	utilityCooldowns: { [string]: number },
	actionUntilTick: number,
	actionLocked: boolean,
	pending: Pending?,
	shield: Shield?,
	poison: Poison?,
	marks: { [string]: Mark },
	channel: Channel?,
	motion: Motion?,
	bulwarkUntilTick: number,
	bulwarkStartTick: number,
	positiveSpeeds: { [string]: { bonus: number, expiryTick: number } },
	slows: { [string]: { amount: number, expiryTick: number } },
	smokeUntilTick: number,
	cleanseSlowHalfUntilTick: number,
	dashBonusUntilTick: number,
	dashBonus: number,
	dashIFrameEndTick: number,
	protectionEndTick: number,
}

local catalog: {
	[string]: {
		Id: string,
		StartupTicks: number,
		RecoveryTicks: number,
		CooldownTicks: number,
		Values: { [string]: number },
	},
} =
	{}
for _, recipe in Recipes.Catalog do
	catalog[recipe.Id] = recipe
end
local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end
local function planar(a: Vector3, b: Vector3): number
	local d = b - a
	return math.sqrt(d.X * d.X + d.Z * d.Z)
end
local function copyPosition(value: Vector3): Vector3
	return Vector3.new(value.X, value.Y, value.Z)
end
local function normalizeAngle(value: number): number
	return math.atan2(math.sin(value), math.cos(value))
end

local function new(dependencies: Dependencies)
	local phase: Phase = dependencies.phase or "Phase2"
	local tick = 0
	local players: { [number]: PlayerState } = {}
	local events: { { [string]: unknown } } = {}
	local lineOfSight = dependencies.lineOfSight
		or function(_a: Vector3, _b: Vector3): boolean
			return true
		end
	local sweep = dependencies.sweep or function(_a: Vector3, b: Vector3): Vector3
		return b
	end
	local function event(kind: string, fields: { [string]: unknown })
		fields.kind = kind
		fields.tick = tick
		table.insert(events, fields)
	end
	local function seedPlayer(
		userId: number,
		position: Vector3,
		yaw: number,
		healthUnits: number,
		loadout: { string }
	)
		assert(
			userId > 0 and finite(yaw) and healthUnits > 0 and #loadout <= 2,
			"ACTIVE_SEED_INVALID"
		)
		local equipped: { string } = {}
		for _, id in loadout do
			assert(catalog[id] ~= nil, "ACTIVE_LOADOUT_INVALID")
			table.insert(equipped, id)
		end
		players[userId] = {
			userId = userId,
			position = copyPosition(position),
			yaw = yaw,
			healthUnits = healthUnits,
			maxHealthUnits = healthUnits,
			alive = true,
			loadout = equipped,
			cooldowns = {},
			utilityCooldowns = {},
			actionUntilTick = 0,
			actionLocked = false,
			pending = nil,
			shield = nil,
			poison = nil,
			marks = {},
			channel = nil,
			motion = nil,
			bulwarkUntilTick = 0,
			bulwarkStartTick = 0,
			positiveSpeeds = {},
			slows = {},
			smokeUntilTick = 0,
			cleanseSlowHalfUntilTick = 0,
			dashBonusUntilTick = 0,
			dashBonus = 0,
			dashIFrameEndTick = 0,
			protectionEndTick = 0,
		}
	end
	local function setPosition(userId: number, position: Vector3, yaw: number)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		p.position = copyPosition(position)
		p.yaw = yaw
	end
	local function setHealth(userId: number, healthUnits: number)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		p.healthUnits = math.clamp(healthUnits, 0, p.maxHealthUnits)
		p.alive = p.healthUnits > 0
	end
	local function eligible(source: PlayerState, target: PlayerState, range: number): boolean
		return target.userId ~= source.userId
			and target.alive
			and planar(source.position, target.position) <= range
			and math.abs(target.position.Y - source.position.Y) <= 4.5
			and lineOfSight(source.position, target.position)
	end
	local function nearest(source: PlayerState, range: number, threshold: number?): PlayerState?
		local found: PlayerState? = nil
		local distance = math.huge
		for _, candidate in players do
			if
				eligible(source, candidate, range)
				and (
					threshold == nil
					or candidate.healthUnits / candidate.maxHealthUnits < threshold
				)
			then
				local d = planar(source.position, candidate.position)
				if
					d < distance
					or (d == distance and found ~= nil and candidate.userId < found.userId)
				then
					found = candidate
					distance = d
				end
			end
		end
		return found
	end
	local function nearestInCone(
		source: PlayerState,
		range: number,
		fullConeDegrees: number,
		threshold: number?
	): PlayerState?
		local found: PlayerState? = nil
		local distance = math.huge
		for _, candidate in players do
			local offset = candidate.position - source.position
			local targetYaw = math.atan2(offset.X, offset.Z)
			if
				eligible(source, candidate, range)
				and math.abs(normalizeAngle(targetYaw - source.yaw)) <= math.rad(
					fullConeDegrees / 2
				)
				and (
					threshold == nil
					or candidate.healthUnits / candidate.maxHealthUnits < threshold
				)
			then
				local d = planar(source.position, candidate.position)
				if
					d < distance
					or (d == distance and found ~= nil and candidate.userId < found.userId)
				then
					found = candidate
					distance = d
				end
			end
		end
		return found
	end
	local function firstSweepTarget(
		source: PlayerState,
		distance: number,
		width: number
	): PlayerState?
		local direction = Vector3.new(math.sin(source.yaw), 0, math.cos(source.yaw))
		local found: PlayerState? = nil
		local foundProjection = math.huge
		for _, candidate in players do
			local offset = candidate.position - source.position
			local planarOffset = Vector3.new(offset.X, 0, offset.Z)
			local projection = planarOffset:Dot(direction)
			local perpendicular = (planarOffset - direction * projection).Magnitude
			if
				candidate.userId ~= source.userId
				and candidate.alive
				and math.abs(candidate.position.Y - source.position.Y) <= 4.5
				and lineOfSight(source.position, candidate.position)
				and projection >= 0
				and projection <= distance
				and perpendicular <= width / 2
				and (
					projection < foundProjection
					or (
						projection == foundProjection
						and found ~= nil
						and candidate.userId < found.userId
					)
				)
			then
				found = candidate
				foundProjection = projection
			end
		end
		return found
	end
	local function addMark(
		targetUserId: number,
		sourceUserId: number,
		kind: string,
		durationTicks: number,
		nowTick: number
	): boolean
		local target = assert(players[targetUserId], "ACTIVE_PLAYER_UNKNOWN")
		if nowTick < target.smokeUntilTick then
			return false
		end
		target.marks[kind] =
			{ sourceUserId = sourceUserId, kind = kind, expiryTick = nowTick + durationTicks }
		event("mark-applied", {
			targetUserId = targetUserId,
			sourceUserId = sourceUserId,
			mark = kind,
			expiryTick = nowTick + durationTicks,
		})
		return true
	end
	local function applyPoison(
		targetUserId: number,
		sourceUserId: number,
		kind: string,
		damageUnits: number,
		count: number,
		interval: number,
		nowTick: number
	): boolean
		local target = assert(players[targetUserId], "ACTIVE_PLAYER_UNKNOWN")
		local proposed = damageUnits * count
		local current = target.poison
		if current ~= nil and proposed <= current.damageUnits * current.ticksLeft then
			return false
		end
		target.poison = {
			sourceUserId = sourceUserId,
			kind = kind,
			damageUnits = damageUnits,
			ticksLeft = count,
			intervalTicks = interval,
			nextTick = nowTick + interval,
		}
		event("poison-applied", {
			targetUserId = targetUserId,
			sourceUserId = sourceUserId,
			poison = kind,
			untickedUnits = proposed,
		})
		return true
	end
	local function setShield(
		userId: number,
		kind: string,
		units: number,
		expiryTick: number
	): boolean
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		if p.shield ~= nil and units <= p.shield.units then
			return false
		end
		p.shield = {
			kind = kind,
			units = units,
			expiryTick = expiryTick,
			expiryHealUnits = if kind == "Turtle" then 80 else 0,
		}
		event(
			"shield-applied",
			{ userId = userId, shield = kind, units = units, expiryTick = expiryTick }
		)
		return true
	end
	local function setSlow(
		userId: number,
		kind: string,
		amount: number,
		expiryTick: number,
		nowTick: number
	): boolean
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		if not finite(amount) or amount <= 0 or amount > 1 or expiryTick <= nowTick then
			return false
		end
		local effective = if nowTick < p.cleanseSlowHalfUntilTick then amount * 0.5 else amount
		p.slows[kind] = { amount = effective, expiryTick = expiryTick }
		return true
	end
	local function clearTemporary(p: PlayerState)
		p.pending = nil
		p.channel = nil
		p.motion = nil
		p.shield = nil
		p.poison = nil
		table.clear(p.marks)
		table.clear(p.positiveSpeeds)
		table.clear(p.slows)
		p.bulwarkUntilTick = 0
		p.bulwarkStartTick = 0
		p.smokeUntilTick = 0
		p.cleanseSlowHalfUntilTick = 0
		p.dashBonusUntilTick = 0
		p.dashBonus = 0
		p.dashIFrameEndTick = 0
		p.actionUntilTick = tick
		p.actionLocked = false
	end
	local function syncFromCombat(
		userId: number,
		position: Vector3,
		yaw: number,
		healthUnits: number,
		maxHealthUnits: number,
		alive: boolean,
		dashIFrameEndTick: number,
		protectionEndTick: number
	)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		p.position = copyPosition(position)
		p.yaw = yaw
		p.healthUnits = healthUnits
		p.maxHealthUnits = maxHealthUnits
		p.alive = alive
		p.dashIFrameEndTick = dashIFrameEndTick
		p.protectionEndTick = protectionEndTick
		if not alive then
			clearTemporary(p)
		end
	end
	local function damage(
		userId: number,
		rawUnits: number,
		sourceUserId: number,
		kind: string,
		nowTick: number,
		commitAuthority: boolean?
	)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		if not finite(rawUnits) or rawUnits < 0 or not p.alive then
			return { hpUnits = 0, shieldUnits = 0 }
		end
		if
			dependencies.admitDamage ~= nil
			and not dependencies.admitDamage(userId, sourceUserId, kind, nowTick)
		then
			return { hpUnits = 0, shieldUnits = 0 }
		end
		tick = math.max(tick, nowTick)
		if kind == "Pressure" and nowTick < p.protectionEndTick then
			return { hpUnits = 0, shieldUnits = 0 }
		end
		if kind ~= "Pressure" and nowTick < p.dashIFrameEndTick then
			return { hpUnits = 0, shieldUnits = 0 }
		end
		local amount = math.floor(rawUnits + 0.5)
		local source = players[sourceUserId]
		local bulwarkFrontal = false
		if source ~= nil then
			local offset = source.position - p.position
			if offset.Magnitude > 0.001 then
				local sourceYaw = math.atan2(offset.X, offset.Z)
				bulwarkFrontal = math.abs(normalizeAngle(sourceYaw - p.yaw)) <= math.rad(60)
			end
		end
		if kind ~= "Pressure" and nowTick < p.bulwarkUntilTick and bulwarkFrontal then
			amount = math.floor(amount * 0.30 + 0.5)
		end
		local shieldLoss = 0
		if kind ~= "Pressure" and p.shield ~= nil then
			shieldLoss = math.min(amount, p.shield.units)
			p.shield.units -= shieldLoss
			amount -= shieldLoss
			if p.shield.units == 0 then
				p.shield = nil
			end
		end
		local hpLoss = math.min(amount, p.healthUnits)
		p.healthUnits -= hpLoss
		if shieldLoss + hpLoss > 0 then
			p.channel = nil
			if kind == "B3" then
				p.pending = nil
				p.actionLocked = true
			end
		end
		if hpLoss > 0 and sourceUserId > 0 and kind ~= "Pressure" and kind ~= "Poison" then
			local tracker = p.marks.Tracker
			if
				tracker ~= nil
				and tracker.sourceUserId == sourceUserId
				and nowTick < tracker.expiryTick
			then
				local bonus = math.min(60, p.healthUnits)
				p.healthUnits -= bonus
				p.marks.Tracker = nil
				hpLoss += bonus
			end
			local stalker = p.marks.Stalker
			if
				kind == "Basic"
				and stalker ~= nil
				and stalker.sourceUserId == sourceUserId
				and nowTick < stalker.expiryTick
			then
				applyPoison(userId, sourceUserId, "Stalker", 20, 3, 60, nowTick)
				table.clear(p.marks)
			end
		end
		if p.healthUnits <= 0 then
			p.alive = false
			clearTemporary(p)
		end
		event("damage", {
			targetUserId = userId,
			sourceUserId = sourceUserId,
			source = kind,
			rawUnits = rawUnits,
			shieldUnits = shieldLoss,
			hpUnits = hpLoss,
		})
		if commitAuthority ~= false and dependencies.applyDamage ~= nil then
			dependencies.applyDamage(userId, sourceUserId, hpLoss, shieldLoss, kind, nowTick)
		end
		return { hpUnits = hpLoss, shieldUnits = shieldLoss }
	end
	local function releaseBulwark(userId: number)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		if p.bulwarkUntilTick <= 0 then
			return
		end
		local values = catalog.Bulwark.Values
		p.bulwarkUntilTick = tick
		for _, target in players do
			local offset = target.position - p.position
			local targetYaw = math.atan2(offset.X, offset.Z)
			if
				eligible(p, target, values.range)
				and math.abs(normalizeAngle(targetYaw - p.yaw))
					<= math.rad(values.coneDegrees / 2)
			then
				damage(target.userId, values.releaseDamage * 10, userId, "Bulwark", tick)
				local planarOffset = Vector3.new(offset.X, 0, offset.Z)
				if planarOffset.Magnitude > 0.001 then
					target.position =
						sweep(target.position, target.position + planarOffset.Unit * values.push)
					if dependencies.applyMovement ~= nil then
						dependencies.applyMovement(target.userId, target.position, target.yaw, tick)
					end
				end
			end
		end
		event("bulwark-released", { userId = userId })
	end
	local function execute(userId: number, pending: Pending)
		local p = players[userId]
		if p == nil or not p.alive or p.pending ~= pending then
			return
		end
		p.pending = nil
		local recipe = catalog[pending.kind]
		local values = recipe.Values
		if pending.kind == "Predator" or pending.kind == "Raptor" then
			local direction = Vector3.new(math.sin(p.yaw), 0, math.cos(p.yaw))
			p.motion = {
				kind = pending.kind,
				step = direction * (values.distance / values.durationTicks),
				ticksLeft = values.durationTicks,
				width = values.width,
				damageUnits = values.damage * 10,
				hit = false,
			}
		elseif pending.kind == "Serpent" then
			local target = nearestInCone(p, 7.5, 70)
			if target ~= nil then
				damage(target.userId, values.damage * 10, userId, "Serpent", tick)
				applyPoison(target.userId, userId, "Serpent", 20, 4, 60, tick)
			end
		elseif pending.kind == "Bulwark" then
			p.bulwarkStartTick = tick
			p.bulwarkUntilTick = tick + values.maximumHoldTicks
		elseif pending.kind == "Brute" then
			for _, target in players do
				if eligible(p, target, values.radius) then
					damage(target.userId, values.damage * 10, userId, "Brute", tick)
					local offset = target.position - p.position
					local planarOffset = Vector3.new(offset.X, 0, offset.Z)
					if planarOffset.Magnitude > 0.001 then
						target.position = sweep(
							target.position,
							target.position + planarOffset.Unit * values.push
						)
						if dependencies.applyMovement ~= nil then
							dependencies.applyMovement(
								target.userId,
								target.position,
								target.yaw,
								tick
							)
						end
					end
				end
			end
		elseif pending.kind == "Tracker" then
			local target = nearest(p, values.range)
			if target ~= nil then
				addMark(target.userId, userId, "Tracker", values.markTicks, tick)
			end
		elseif pending.kind == "Turtle" then
			setShield(userId, "Turtle", values.shield * 10, tick + values.durationTicks)
		elseif pending.kind == "Scavenger" then
			p.channel = {
				kind = "Scavenger",
				sourceUserId = userId,
				amountUnits = 40,
				ticksLeft = 4,
				intervalTicks = 60,
				nextTick = pending.executeTick - recipe.StartupTicks + 60,
			}
		elseif pending.kind == "Stalker" then
			for _, target in players do
				if
					eligible(p, target, values.range)
					and target.healthUnits / target.maxHealthUnits < values.healthThreshold
				then
					addMark(target.userId, userId, "Stalker", values.markTicks, tick)
				end
			end
		elseif pending.kind == "Swift" then
			p.positiveSpeeds.Swift =
				{ bonus = values.speedBonus, expiryTick = tick + values.durationTicks }
			p.dashBonus = values.dashBonus
			p.dashBonusUntilTick = tick + values.durationTicks
		end
		event("active-effect", { userId = userId, ability = pending.kind })
	end
	local function activate(
		userId: number,
		slot: number,
		nowTick: number,
		inputState: string?
	): Result
		local p = players[userId]
		if p == nil or not p.alive or not finite(nowTick) then
			return { ok = false, reason = "ACTIVE_PLAYER_UNAVAILABLE" }
		end
		if phase ~= "Phase2" then
			return { ok = false, reason = "ACTIVE_PHASE_REQUIRED" }
		end
		local state = inputState or "Begin"
		if state == "End" then
			if
				p.bulwarkUntilTick > nowTick
				and nowTick >= p.bulwarkStartTick + catalog.Bulwark.Values.minimumReleaseTicks
			then
				tick = math.max(tick, nowTick)
				releaseBulwark(userId)
				return { ok = true, cooldownTick = p.cooldowns.Bulwark }
			end
			return { ok = false, reason = "BULWARK_RELEASE_INVALID" }
		end
		if state ~= "Begin" then
			return { ok = false, reason = "ACTIVE_BEGIN_REQUIRED" }
		end
		if slot % 1 ~= 0 or slot < 1 or slot > 2 or p.loadout[slot] == nil then
			return { ok = false, reason = "ACTIVE_SLOT_INVALID" }
		end
		local id = p.loadout[slot]
		local recipe = catalog[id]
		if nowTick < (p.cooldowns[id] or 0) then
			return { ok = false, reason = "ACTIVE_COOLDOWN" }
		end
		if nowTick < p.actionUntilTick or p.pending ~= nil then
			return { ok = false, reason = "ACTION_LOCKED" }
		end
		if id == "Tracker" and nearest(p, recipe.Values.range) == nil then
			return { ok = false, reason = "NO_ELIGIBLE_TARGET" }
		end
		if
			id == "Stalker"
			and nearest(p, recipe.Values.range, recipe.Values.healthThreshold) == nil
		then
			return { ok = false, reason = "NO_ELIGIBLE_TARGET" }
		end
		if id == "Turtle" and p.shield ~= nil and recipe.Values.shield * 10 <= p.shield.units then
			return { ok = false, reason = "SHIELD_NOT_GREATER" }
		end
		p.cooldowns[id] = nowTick + recipe.CooldownTicks
		p.actionUntilTick = nowTick + recipe.StartupTicks + recipe.RecoveryTicks
		p.pending = {
			kind = id,
			executeTick = nowTick + recipe.StartupTicks,
			recoveryEndTick = p.actionUntilTick,
		}
		p.protectionEndTick = nowTick
		event("active-accepted", {
			userId = userId,
			ability = id,
			cooldownTick = p.cooldowns[id],
			executeTick = nowTick + recipe.StartupTicks,
		})
		return { ok = true, cooldownTick = p.cooldowns[id] }
	end
	local utilityCooldowns = {
		RushBoots = 2100,
		GuardShell = 2400,
		CleanseHerb = 2700,
		RecoveryMeat = 2700,
		SmokeVeil = 2400,
	}
	local function useUtility(userId: number, id: string, nowTick: number): Result
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		local cd = utilityCooldowns[id]
		if cd == nil then
			return { ok = false, reason = "UTILITY_INVALID" }
		end
		if nowTick < (p.utilityCooldowns[id] or 0) then
			return { ok = false, reason = "UTILITY_COOLDOWN" }
		end
		if id == "GuardShell" and p.shield ~= nil and 150 <= p.shield.units then
			return { ok = false, reason = "SHIELD_NOT_GREATER" }
		end
		p.utilityCooldowns[id] = nowTick + cd
		if id == "GuardShell" then
			setShield(userId, "GuardShell", 150, nowTick + 240)
		elseif id == "CleanseHerb" then
			p.poison = nil
			table.clear(p.slows)
			table.clear(p.marks)
			p.cleanseSlowHalfUntilTick = nowTick + 120
		elseif id == "SmokeVeil" then
			table.clear(p.marks)
			p.smokeUntilTick = nowTick + 180
		elseif id == "RushBoots" then
			p.positiveSpeeds.RushBoots = { bonus = 0.12, expiryTick = nowTick + 240 }
		elseif id == "RecoveryMeat" then
			p.channel = {
				kind = id,
				sourceUserId = userId,
				amountUnits = 150,
				ticksLeft = 1,
				intervalTicks = 90,
				nextTick = nowTick + 90,
			}
		end
		event("utility-accepted", { userId = userId, utility = id, cooldownTick = nowTick + cd })
		return { ok = true, cooldownTick = nowTick + cd }
	end
	local function step(toTick: number): Result
		if not finite(toTick) or toTick % 1 ~= 0 or toTick < tick then
			return { ok = false, reason = "ACTIVE_STEP_INVALID" }
		end
		for nextTick = tick + 1, toTick do
			tick = nextTick
			for userId, p in players do
				if p.bulwarkUntilTick == tick then
					releaseBulwark(userId)
				end
				local pending = p.pending
				if pending ~= nil and pending.executeTick == tick then
					execute(userId, pending)
				end
				local motion = p.motion
				if motion ~= nil and motion.ticksLeft > 0 then
					local target = if motion.hit
						then nil
						else firstSweepTarget(p, motion.step.Magnitude, motion.width)
					p.position = sweep(p.position, p.position + motion.step)
					if dependencies.applyMovement ~= nil then
						dependencies.applyMovement(userId, p.position, p.yaw, tick)
					end
					if target ~= nil then
						damage(target.userId, motion.damageUnits, userId, motion.kind, tick)
						motion.hit = true
					end
					motion.ticksLeft -= 1
					if motion.ticksLeft == 0 then
						p.motion = nil
					end
				end
				local poison = p.poison
				if poison ~= nil and poison.nextTick == tick then
					damage(userId, poison.damageUnits, poison.sourceUserId, "Poison", tick)
					poison.ticksLeft -= 1
					poison.nextTick += poison.intervalTicks
					if poison.ticksLeft == 0 then
						p.poison = nil
					end
				end
				local channel = p.channel
				if channel ~= nil and channel.nextTick == tick then
					local applied = math.min(channel.amountUnits, p.maxHealthUnits - p.healthUnits)
					p.healthUnits += applied
					if dependencies.applyHeal ~= nil then
						dependencies.applyHeal(userId, applied, channel.kind, tick)
					end
					channel.ticksLeft -= 1
					channel.nextTick += channel.intervalTicks
					event(
						"heal",
						{ userId = userId, source = channel.kind, units = channel.amountUnits }
					)
					if channel.ticksLeft == 0 then
						p.channel = nil
					end
				end
				local shield = p.shield
				if shield ~= nil and shield.expiryTick == tick then
					if shield.expiryHealUnits > 0 and shield.units > 0 then
						local applied =
							math.min(shield.expiryHealUnits, p.maxHealthUnits - p.healthUnits)
						p.healthUnits += applied
						if dependencies.applyHeal ~= nil then
							dependencies.applyHeal(userId, applied, "TurtleExpiry", tick)
						end
						event("heal", {
							userId = userId,
							source = "TurtleExpiry",
							units = shield.expiryHealUnits,
						})
					end
					p.shield = nil
				end
				for id, mark in p.marks do
					if mark.expiryTick <= tick then
						p.marks[id] = nil
					end
				end
				for id, speed in p.positiveSpeeds do
					if speed.expiryTick <= tick then
						p.positiveSpeeds[id] = nil
					end
				end
				for id, slow in p.slows do
					if slow.expiryTick <= tick then
						p.slows[id] = nil
					end
				end
				if p.dashBonusUntilTick <= tick then
					p.dashBonus = 0
				end
			end
		end
		return { ok = true }
	end
	local function die(userId: number, nowTick: number)
		tick = math.max(tick, nowTick)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		p.healthUnits = 0
		p.alive = false
		clearTemporary(p)
		event("death", { userId = userId })
	end
	local function respawn(userId: number, position: Vector3, healthUnits: number, nowTick: number)
		tick = math.max(tick, nowTick)
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		clearTemporary(p)
		p.position = copyPosition(position)
		p.healthUnits = healthUnits
		p.maxHealthUnits = healthUnits
		p.alive = true
	end
	local function setPhase(nextPhase: Phase)
		phase = nextPhase
		if nextPhase ~= "Phase2" then
			for _, p in players do
				clearTemporary(p)
			end
		end
	end
	local function resetRound(nextPhase: Phase, nowTick: number)
		tick = nowTick
		phase = nextPhase
		for _, p in players do
			clearTemporary(p)
			table.clear(p.cooldowns)
			table.clear(p.utilityCooldowns)
		end
	end
	local function speedMultiplier(userId: number): number
		local p = assert(players[userId], "ACTIVE_PLAYER_UNKNOWN")
		local bonus, slow = 0, 0
		for _, v in p.positiveSpeeds do
			bonus = math.max(bonus, v.bonus)
		end
		for _, v in p.slows do
			slow = math.max(slow, v.amount)
		end
		local value = (1 + bonus) * (1 - slow)
		return if tick < p.bulwarkUntilTick then math.min(value, 0.6) else value
	end
	local function snapshot()
		local copies: { [number]: { [string]: unknown } } = {}
		for userId, p in players do
			copies[userId] = {
				position = copyPosition(p.position),
				healthUnits = p.healthUnits,
				maxHealthUnits = p.maxHealthUnits,
				alive = p.alive,
				loadout = table.clone(p.loadout),
				cooldowns = table.clone(p.cooldowns),
				utilityCooldowns = table.clone(p.utilityCooldowns),
				actionUntilTick = p.actionUntilTick,
				actionLocked = p.actionLocked,
				pending = p.pending,
				shield = p.shield,
				poison = p.poison,
				marks = table.clone(p.marks),
				channel = p.channel,
				motion = p.motion,
				bulwarkUntilTick = p.bulwarkUntilTick,
				bulwarkStartTick = p.bulwarkStartTick,
				smokeUntilTick = p.smokeUntilTick,
				cleanseSlowHalfUntilTick = p.cleanseSlowHalfUntilTick,
				dashBonus = p.dashBonus,
				speedMultiplier = speedMultiplier(userId),
			}
		end
		return { phase = phase, tick = tick, players = copies, events = table.clone(events) }
	end
	return table.freeze({
		seedPlayer = seedPlayer,
		setPosition = setPosition,
		setHealth = setHealth,
		syncFromCombat = syncFromCombat,
		activate = activate,
		step = step,
		damage = damage,
		resolveCombatDamage = function(
			userId: number,
			rawUnits: number,
			sourceUserId: number,
			kind: string,
			nowTick: number
		)
			return damage(userId, rawUnits, sourceUserId, kind, nowTick, false)
		end,
		applyPoison = applyPoison,
		addMark = addMark,
		setShield = setShield,
		setSlow = setSlow,
		useUtility = useUtility,
		die = die,
		respawn = respawn,
		setPhase = setPhase,
		resetRound = resetRound,
		speedMultiplier = speedMultiplier,
		setDashIFrame = function(userId: number, endTick: number)
			assert(players[userId], "ACTIVE_PLAYER_UNKNOWN").dashIFrameEndTick = endTick
		end,
		setProtection = function(userId: number, endTick: number)
			assert(players[userId], "ACTIVE_PLAYER_UNKNOWN").protectionEndTick = endTick
		end,
		snapshot = snapshot,
	})
end

return table.freeze({ new = new })
