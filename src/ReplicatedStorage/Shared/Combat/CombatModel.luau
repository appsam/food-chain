--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Combat = require(ReplicatedStorage.Shared.Config.Combat)
local Types = require(ReplicatedStorage.Shared.Types)

export type Phase = "Lobby" | "Phase1" | "Phase2" | "Results"
export type EffectiveDamageLedgerEntry = Types.EffectiveDamageLedgerEntry
export type CombatScoreHandoff = Types.CombatScoreHandoff
export type ActiveShield = {
	kind: string,
	units: number,
	expiryTick: number,
	expiryHealUnits: number,
}
export type ActivePoison = {
	sourceUserId: number,
	kind: string,
	damageUnits: number,
	ticksLeft: number,
	intervalTicks: number,
	nextTick: number,
}
export type ActiveMark = { sourceUserId: number, kind: string, expiryTick: number }
export type ActiveStatus = {
	actionUntilTick: number,
	actionLocked: boolean,
	shield: ActiveShield?,
	poison: ActivePoison?,
	marks: { [string]: ActiveMark },
	bulwarkUntilTick: number,
	smokeUntilTick: number,
	dashBonus: number,
	speedMultiplier: number,
	cooldowns: { [string]: number },
}
export type PlayerSnapshot = {
	position: Vector3,
	yaw: number,
	healthUnits: number,
	maxHealthUnits: number,
	alive: boolean,
	deathTick: number?,
	basicGateTick: number,
	dashCooldownTick: number,
	spawnProtectionEndTick: number,
	dashIFrameEndTick: number,
	activeStatus: ActiveStatus,
}
export type Snapshot = {
	seed: number,
	phase: Phase,
	tick: number,
	players: { [number]: PlayerSnapshot },
	ledger: { [number]: { EffectiveDamageLedgerEntry } },
	score: { [number]: number },
	events: { { [string]: unknown } },
	deaths: number,
	diagnostics: {
		accepted: number,
		rejected: number,
		damagePackets: number,
		currentVetoes: number,
		backlogMax: number,
	},
}
export type Intent = {
	sequence: number,
	action: string,
	state: string,
	clientTick: number,
	cameraYaw: number,
	rttMs: number,
}
export type Result = {
	ok: boolean,
	reason: string?,
	stage: number?,
	hitTick: number?,
	rewindTicks: number?,
	iframeEndTick: number?,
}
export type Dependencies = {
	seed: number,
	phase: Phase?,
	initialTick: number?,
	historicalLineOfSight: ((Vector3, Vector3, number) -> boolean)?,
	currentLineOfSight: ((Vector3, Vector3) -> boolean)?,
	sweep: ((Vector3, Vector3) -> Vector3)?,
	onScoreHandoff: ((CombatScoreHandoff) -> ())?,
	resolveActiveDamage: ((
		number,
		number,
		number,
		string,
		number
	) -> { hpUnits: number, shieldUnits: number })?,
}

type Geometry = { position: Vector3, yaw: number }
type PlayerState = {
	userId: number,
	position: Vector3,
	yaw: number,
	healthUnits: number,
	maxHealthUnits: number,
	alive: boolean,
	lastSequence: number,
	chainStartTick: number?,
	chainStage: number,
	basicGateTick: number,
	actionUntilTick: number,
	dashCooldownTick: number,
	dashRecoveryTick: number,
	dashIFrameEndTick: number,
	dashStartTick: number?,
	dashEndTick: number?,
	dashStep: Vector3?,
	spawnProtectionEndTick: number,
	deathTick: number?,
	activeStatus: ActiveStatus,
}
type Strike = {
	attackerUserId: number,
	stage: number,
	damageUnits: number,
	hitTick: number,
	rewindTick: number,
	cameraYaw: number,
}
type DamagePacket = {
	attackerUserId: number,
	targetUserId: number,
	damageUnits: number,
	shieldUnits: number,
}
type LedgerEntry = EffectiveDamageLedgerEntry

local FULL_CONE_RADIANS = math.rad(Combat.Melee.ConeDegrees)
local HALF_CONE_RADIANS = FULL_CONE_RADIANS / 2
local EPSILON = 0.000001
local FUTURE_TICK_TOLERANCE = 1
local PAST_DELIVERY_TOLERANCE_TICKS = 1

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function integer(value: number): boolean
	return finite(value) and value % 1 == 0
end

local function nonNegativeInteger(value: number): boolean
	return integer(value) and value >= 0
end

local function validActiveStatus(status: ActiveStatus): boolean
	if
		type(status.actionUntilTick) ~= "number"
		or not nonNegativeInteger(status.actionUntilTick)
		or type(status.actionLocked) ~= "boolean"
		or type(status.bulwarkUntilTick) ~= "number"
		or not nonNegativeInteger(status.bulwarkUntilTick)
		or type(status.smokeUntilTick) ~= "number"
		or not nonNegativeInteger(status.smokeUntilTick)
		or type(status.dashBonus) ~= "number"
		or not finite(status.dashBonus)
		or status.dashBonus < 0
		or type(status.speedMultiplier) ~= "number"
		or not finite(status.speedMultiplier)
		or status.speedMultiplier < 0
		or type(status.cooldowns) ~= "table"
		or type(status.marks) ~= "table"
	then
		return false
	end
	for id, deadline in status.cooldowns do
		if
			type(id) ~= "string"
			or id == ""
			or type(deadline) ~= "number"
			or not nonNegativeInteger(deadline)
		then
			return false
		end
	end
	local shield = status.shield
	if
		shield ~= nil
		and (
			type(shield) ~= "table"
			or type(shield.kind) ~= "string"
			or shield.kind == ""
			or type(shield.units) ~= "number"
			or not nonNegativeInteger(shield.units)
			or type(shield.expiryTick) ~= "number"
			or not nonNegativeInteger(shield.expiryTick)
			or type(shield.expiryHealUnits) ~= "number"
			or not nonNegativeInteger(shield.expiryHealUnits)
		)
	then
		return false
	end
	local poison = status.poison
	if
		poison ~= nil
		and (
			type(poison) ~= "table"
			or type(poison.sourceUserId) ~= "number"
			or not integer(poison.sourceUserId)
			or poison.sourceUserId <= 0
			or type(poison.kind) ~= "string"
			or poison.kind == ""
			or type(poison.damageUnits) ~= "number"
			or not nonNegativeInteger(poison.damageUnits)
			or type(poison.ticksLeft) ~= "number"
			or not nonNegativeInteger(poison.ticksLeft)
			or type(poison.intervalTicks) ~= "number"
			or not nonNegativeInteger(poison.intervalTicks)
			or type(poison.nextTick) ~= "number"
			or not nonNegativeInteger(poison.nextTick)
		)
	then
		return false
	end
	for id, mark in status.marks do
		if
			type(id) ~= "string"
			or id == ""
			or type(mark) ~= "table"
			or type(mark.sourceUserId) ~= "number"
			or not integer(mark.sourceUserId)
			or mark.sourceUserId <= 0
			or type(mark.kind) ~= "string"
			or mark.kind == ""
			or type(mark.expiryTick) ~= "number"
			or not nonNegativeInteger(mark.expiryTick)
		then
			return false
		end
	end
	return true
end

local function normalizeAngle(angle: number): number
	return math.atan2(math.sin(angle), math.cos(angle))
end

local function yawError(from: Vector3, to: Vector3, yaw: number): number
	local direction = to - from
	local targetYaw = math.atan2(direction.X, direction.Z)
	return math.abs(normalizeAngle(targetYaw - yaw))
end

local function planarDistance(from: Vector3, to: Vector3): number
	local x = to.X - from.X
	local z = to.Z - from.Z
	return math.sqrt(x * x + z * z)
end

local function copyPosition(position: Vector3): Vector3
	return Vector3.new(position.X, position.Y, position.Z)
end

local function new(dependencies: Dependencies)
	local phase: Phase = dependencies.phase or "Phase2"
	local currentTick = dependencies.initialTick or 0
	local players: { [number]: PlayerState } = {}
	local geometryHistory: { [number]: { [number]: Geometry } } = {}
	local strikesByTick: { [number]: { Strike } } = {}
	local ledger: { [number]: { LedgerEntry } } = {}
	local score: { [number]: number } = {}
	local events: { { [string]: unknown } } = {}
	local deaths = 0
	local diagnostics = {
		accepted = 0,
		rejected = 0,
		damagePackets = 0,
		currentVetoes = 0,
		backlogMax = 0,
	}

	local historicalLineOfSight = dependencies.historicalLineOfSight
		or function(_from: Vector3, _to: Vector3, _tick: number): boolean
			return true
		end
	local currentLineOfSight = dependencies.currentLineOfSight
		or function(_from: Vector3, _to: Vector3): boolean
			return true
		end
	local sweep = dependencies.sweep
		or function(_from: Vector3, to: Vector3): Vector3
			return to
		end

	local function addEvent(kind: string, tick: number, fields: { [string]: unknown }?)
		local event: { [string]: unknown } = { kind = kind, tick = tick }
		if fields ~= nil then
			for key, value in fields do
				event[key] = value
			end
		end
		table.insert(events, event)
	end

	local function seedPlayer(userId: number, position: Vector3, yaw: number, healthUnits: number)
		assert(integer(userId) and userId > 0, "COMBAT_USER_ID_INVALID")
		assert(players[userId] == nil, "COMBAT_USER_ID_DUPLICATE")
		assert(finite(yaw), "COMBAT_YAW_INVALID")
		assert(integer(healthUnits) and healthUnits > 0, "COMBAT_HEALTH_INVALID")
		players[userId] = {
			userId = userId,
			position = copyPosition(position),
			yaw = normalizeAngle(yaw),
			healthUnits = healthUnits,
			maxHealthUnits = healthUnits,
			alive = true,
			lastSequence = 0,
			chainStartTick = nil,
			chainStage = 0,
			basicGateTick = 0,
			actionUntilTick = 0,
			dashCooldownTick = 0,
			dashRecoveryTick = 0,
			dashIFrameEndTick = 0,
			dashStartTick = nil,
			dashEndTick = nil,
			dashStep = nil,
			spawnProtectionEndTick = 0,
			deathTick = nil,
			activeStatus = {
				actionUntilTick = 0,
				actionLocked = false,
				shield = nil,
				poison = nil,
				marks = {},
				bulwarkUntilTick = 0,
				smokeUntilTick = 0,
				dashBonus = 0,
				speedMultiplier = 1,
				cooldowns = {},
			},
		}
		ledger[userId] = {}
		score[userId] = 0
	end

	local function setPosition(userId: number, position: Vector3, yaw: number)
		local player = players[userId]
		assert(player ~= nil, "COMBAT_PLAYER_UNKNOWN")
		player.position = copyPosition(position)
		player.yaw = normalizeAngle(yaw)
	end

	local function recordGeometry(tick: number)
		assert(integer(tick) and tick >= 0, "COMBAT_HISTORY_TICK_INVALID")
		local frame: { [number]: Geometry } = {}
		for userId, player in players do
			frame[userId] = { position = copyPosition(player.position), yaw = player.yaw }
		end
		geometryHistory[tick] = frame
	end

	local function geometryAt(userId: number, tick: number): Geometry?
		local exact = geometryHistory[tick]
		if exact ~= nil then
			return exact[userId]
		end
		local bestTick = -1
		local best: Geometry? = nil
		for recordedTick, frame in geometryHistory do
			if recordedTick <= tick and recordedTick > bestTick and frame[userId] ~= nil then
				bestTick = recordedTick
				best = frame[userId]
			end
		end
		if best ~= nil then
			return best
		end
		local player = players[userId]
		if player == nil then
			return nil
		end
		return { position = player.position, yaw = player.yaw }
	end

	local function diagnosticGeometryAt(userId: number, tick: number): Geometry?
		local geometry = geometryAt(userId, tick)
		if geometry == nil then
			return nil
		end
		return { position = copyPosition(geometry.position), yaw = geometry.yaw }
	end

	local function selectTarget(
		attackerUserId: number,
		cameraYaw: number,
		historyTick: number
	): number?
		local attacker = players[attackerUserId]
		local attackerGeometry = geometryAt(attackerUserId, historyTick)
		if attacker == nil or not attacker.alive or attackerGeometry == nil then
			return nil
		end
		local candidates: { { userId: number, yaw: number, distance: number } } = {}
		for userId, target in players do
			if userId ~= attackerUserId and target.alive then
				local targetGeometry = geometryAt(userId, historyTick)
				if targetGeometry ~= nil then
					local vertical =
						math.abs(targetGeometry.position.Y - attackerGeometry.position.Y)
					local distance =
						planarDistance(attackerGeometry.position, targetGeometry.position)
					local errorRadians =
						yawError(attackerGeometry.position, targetGeometry.position, cameraYaw)
					if
						vertical <= Combat.Melee.VerticalTolerance + EPSILON
						and distance <= Combat.Melee.Range + EPSILON
						and errorRadians <= HALF_CONE_RADIANS + EPSILON
						and historicalLineOfSight(
							attackerGeometry.position,
							targetGeometry.position,
							historyTick
						)
					then
						table.insert(candidates, {
							userId = userId,
							yaw = errorRadians,
							distance = distance,
						})
					end
				end
			end
		end
		table.sort(candidates, function(left, right)
			if math.abs(left.yaw - right.yaw) > EPSILON then
				return left.yaw < right.yaw
			end
			if math.abs(left.distance - right.distance) > EPSILON then
				return left.distance < right.distance
			end
			return left.userId < right.userId
		end)
		return if candidates[1] == nil then nil else candidates[1].userId
	end

	local function rewindTicks(rttMs: number): number
		if not finite(rttMs) or rttMs < 0 then
			return 6
		end
		local allowanceMs = math.clamp(rttMs / 2 + 50, 100, 150)
		return math.ceil(allowanceMs * 60 / 1000 - EPSILON)
	end

	local function reject(reason: string): Result
		diagnostics.rejected += 1
		return { ok = false, reason = reason }
	end

	local function validIntent(intent: Intent, nowTick: number): boolean
		return integer(intent.sequence)
			and intent.sequence >= 1
			and integer(intent.clientTick)
			and intent.clientTick >= 0
			and finite(intent.cameraYaw)
			and math.abs(intent.cameraYaw) <= math.pi
			and finite(intent.rttMs)
			and intent.rttMs >= 0
			and integer(nowTick)
			and nowTick >= 0
	end

	local function scheduleStrike(
		player: PlayerState,
		stage: number,
		nowTick: number,
		intent: Intent,
		effectiveClientTick: number
	): Result
		local chainStartTick: number
		local stageStartTick: number
		if stage == 1 then
			chainStartTick = nowTick
			stageStartTick = nowTick
			player.chainStartTick = chainStartTick
		else
			chainStartTick = player.chainStartTick :: number
			stageStartTick = chainStartTick + (Combat.BasicChain[stage].StartTicks :: number)
		end
		local config = Combat.BasicChain[stage]
		local hitTick = stageStartTick + config.StartupTicks
		local rewind = rewindTicks(intent.rttMs)
		local lowerBound = nowTick - rewind
		local rewindTick = math.max(effectiveClientTick, lowerBound)
		local strikes = strikesByTick[hitTick]
		if strikes == nil then
			strikes = {}
			strikesByTick[hitTick] = strikes
		end
		table.insert(strikes, {
			attackerUserId = player.userId,
			stage = stage,
			damageUnits = config.Damage * 10,
			hitTick = hitTick,
			rewindTick = rewindTick,
			cameraYaw = intent.cameraYaw,
		})
		player.chainStage = stage
		player.basicGateTick = chainStartTick + Combat.BasicResetTicks[stage]
		player.actionUntilTick = stageStartTick + config.StartupTicks + config.ActiveTicks
		addEvent("action-accepted", nowTick, {
			userId = player.userId,
			action = "Attack",
			stage = stage,
			hitTick = hitTick,
			rewindTick = rewindTick,
		})
		diagnostics.accepted += 1
		return { ok = true, stage = stage, hitTick = hitTick, rewindTicks = rewind }
	end

	local function submit(
		userId: number,
		intent: Intent,
		nowTick: number,
		receivedTick: number?
	): Result
		local validationTick = receivedTick or nowTick
		if
			not validIntent(intent, nowTick)
			or not integer(validationTick)
			or validationTick < 0
			or validationTick > nowTick
		then
			return reject("COMBAT_INTENT_INVALID")
		end
		local raw = intent :: { [string]: unknown }
		for key in raw do
			if
				key ~= "sequence"
				and key ~= "action"
				and key ~= "state"
				and key ~= "clientTick"
				and key ~= "cameraYaw"
				and key ~= "rttMs"
			then
				return reject("CLIENT_AUTHORITY_FORGED")
			end
		end
		if intent.clientTick > validationTick + FUTURE_TICK_TOLERANCE then
			return reject("COMBAT_TIMESTAMP_FUTURE")
		end
		local effectiveClientTick = math.min(intent.clientTick, validationTick)
		if
			effectiveClientTick
			< validationTick - rewindTicks(intent.rttMs) - PAST_DELIVERY_TOLERANCE_TICKS
		then
			return reject("COMBAT_TIMESTAMP_STALE")
		end
		local player = players[userId]
		if player == nil or not player.alive then
			return reject("COMBAT_PLAYER_UNAVAILABLE")
		end
		if intent.sequence <= player.lastSequence then
			return reject("COMBAT_SEQUENCE_STALE")
		end
		player.lastSequence = intent.sequence
		if intent.action ~= "Attack" and intent.action ~= "Dash" then
			return reject("COMBAT_ACTION_UNSUPPORTED")
		end
		if intent.state ~= "Begin" then
			return reject(
				if intent.action == "Attack"
					then "ATTACK_DISTINCT_BEGIN_REQUIRED"
					else "DASH_BEGIN_REQUIRED"
			)
		end
		if intent.action == "Attack" then
			if phase ~= "Phase2" then
				return reject("COMBAT_PHASE_REQUIRED")
			end
			local chainStart = player.chainStartTick
			local stage = player.chainStage
			if stage == 0 or chainStart == nil or nowTick > chainStart + 63 then
				if nowTick < player.basicGateTick then
					return reject("BASIC_GATE")
				end
				if nowTick < player.actionUntilTick or nowTick < player.dashRecoveryTick then
					return reject("ACTION_LOCKED")
				end
				player.spawnProtectionEndTick = nowTick
				return scheduleStrike(player, 1, nowTick, intent, effectiveClientTick)
			elseif stage == 1 then
				local relative = nowTick - chainStart
				if
					relative < Combat.BasicChain[1].NextMinTicks
					or relative > Combat.BasicChain[1].NextMaxTicks
				then
					return reject("BASIC_INPUT_WINDOW")
				end
				player.spawnProtectionEndTick = nowTick
				return scheduleStrike(player, 2, nowTick, intent, effectiveClientTick)
			elseif stage == 2 then
				local relative = nowTick - chainStart
				if
					relative < Combat.BasicChain[2].NextMinTicks
					or relative > Combat.BasicChain[2].NextMaxTicks
				then
					return reject("BASIC_INPUT_WINDOW")
				end
				player.spawnProtectionEndTick = nowTick
				return scheduleStrike(player, 3, nowTick, intent, effectiveClientTick)
			end
			if nowTick < player.basicGateTick then
				return reject("BASIC_GATE")
			end
			player.spawnProtectionEndTick = nowTick
			return scheduleStrike(player, 1, nowTick, intent, effectiveClientTick)
		end

		if phase ~= "Phase1" and phase ~= "Phase2" then
			return reject("DASH_PHASE_REQUIRED")
		end
		if nowTick < player.dashCooldownTick then
			return reject("DASH_COOLDOWN")
		end
		if nowTick < player.actionUntilTick or nowTick < player.dashRecoveryTick then
			return reject("ACTION_LOCKED")
		end
		player.spawnProtectionEndTick = nowTick
		local direction = Vector3.new(math.sin(intent.cameraYaw), 0, math.cos(intent.cameraYaw))
		local activeDashBonus = player.activeStatus.dashBonus
		local dashDistance = Combat.Dash.Distance
		if
			type(activeDashBonus) == "number"
			and finite(activeDashBonus)
			and activeDashBonus > 0
		then
			dashDistance += activeDashBonus
		end
		player.dashStartTick = nowTick
		player.dashEndTick = nowTick + Combat.Dash.DurationTicks
		player.dashStep = direction * (dashDistance / Combat.Dash.DurationTicks)
		player.dashCooldownTick = nowTick + Combat.Dash.CooldownTicks
		player.dashRecoveryTick = nowTick + Combat.Dash.DurationTicks + Combat.Dash.RecoveryTicks
		player.actionUntilTick = player.dashRecoveryTick
		player.dashIFrameEndTick = if phase == "Phase2"
			then nowTick + Combat.Dash.InvulnerabilityTicks
			else 0
		player.chainStartTick = nil
		player.chainStage = 0
		addEvent("action-accepted", nowTick, { userId = userId, action = "Dash" })
		diagnostics.accepted += 1
		return {
			ok = true,
			iframeEndTick = if phase == "Phase2" then player.dashIFrameEndTick else nil,
		}
	end

	local function respawn(
		userId: number,
		position: Vector3,
		healthUnits: number,
		protectionTicks: number,
		nowTick: number
	): Result
		local player = players[userId]
		if
			player == nil
			or not integer(healthUnits)
			or healthUnits <= 0
			or not integer(protectionTicks)
			or protectionTicks < 0
			or not integer(nowTick)
			or nowTick < currentTick
		then
			return reject("COMBAT_RESPAWN_INVALID")
		end
		player.position = copyPosition(position)
		player.healthUnits = healthUnits
		player.maxHealthUnits = healthUnits
		player.alive = true
		player.chainStartTick = nil
		player.chainStage = 0
		player.actionUntilTick = nowTick
		player.dashRecoveryTick = nowTick
		player.dashIFrameEndTick = 0
		player.dashStartTick = nil
		player.dashEndTick = nil
		player.dashStep = nil
		player.spawnProtectionEndTick = nowTick + protectionTicks
		player.deathTick = nil
		ledger[userId] = {}
		addEvent("respawn", nowTick, { userId = userId, protectionTicks = protectionTicks })
		return { ok = true }
	end

	local function resolveDeath(targetUserId: number, dealerUserId: number?, tick: number)
		local target = players[targetUserId]
		if target == nil or not target.alive or target.healthUnits > 0 then
			return
		end
		target.alive = false
		target.deathTick = tick
		deaths += 1
		if dealerUserId ~= nil then
			score[dealerUserId] = (score[dealerUserId] or 0) + Combat.Score.KnockoutPoints
		end
		local handoff = {
			tick = tick,
			victimUserId = targetUserId,
			dealerUserId = dealerUserId or 0,
			ledger = table.clone(ledger[targetUserId]),
			lethalSource = if dealerUserId == nil then "Environment" else "Player",
			score = if dealerUserId == nil then 0 else Combat.Score.KnockoutPoints,
			rewardLedgerIncrement = if dealerUserId == nil then 0 else 1,
		}
		addEvent("death", tick, handoff)
		if dependencies.onScoreHandoff ~= nil then
			dependencies.onScoreHandoff(handoff)
		end
	end

	local function canApplyExternalDamage(
		targetUserId: number,
		_attackerUserId: number,
		source: string,
		tick: number
	): boolean
		local target = players[targetUserId]
		return target ~= nil
			and target.alive
			and integer(tick)
			and tick >= currentTick
			and type(source) == "string"
			and source ~= ""
			and tick >= target.spawnProtectionEndTick
	end

	local function applyExternalDamage(
		targetUserId: number,
		attackerUserId: number,
		damageUnits: number,
		shieldUnits: number,
		source: string,
		tick: number
	): Result
		local target = players[targetUserId]
		if target == nil or not target.alive or not integer(tick) or tick < currentTick then
			return reject("COMBAT_EXTERNAL_DAMAGE_INVALID")
		end
		if
			not integer(damageUnits)
			or damageUnits < 0
			or not integer(shieldUnits)
			or shieldUnits < 0
			or type(source) ~= "string"
			or source == ""
		then
			return reject("COMBAT_EXTERNAL_DAMAGE_INVALID")
		end
		if not canApplyExternalDamage(targetUserId, attackerUserId, source, tick) then
			diagnostics.currentVetoes += 1
			addEvent("damage-vetoed", tick, {
				attackerUserId = attackerUserId,
				targetUserId = targetUserId,
				source = source,
			})
			return { ok = true }
		end
		local effectiveHp = math.min(damageUnits, target.healthUnits)
		local effective = effectiveHp + shieldUnits
		target.healthUnits -= effectiveHp
		if effective > 0 then
			if attackerUserId > 0 then
				table.insert(ledger[targetUserId], {
					attackerUserId = attackerUserId,
					damageUnits = effective,
					tick = tick,
				})
			end
			diagnostics.damagePackets += 1
			addEvent("damage", tick, {
				attackerUserId = attackerUserId,
				targetUserId = targetUserId,
				damageUnits = effectiveHp,
				shieldUnits = shieldUnits,
				source = source,
			})
		end
		if target.healthUnits <= 0 then
			resolveDeath(targetUserId, if attackerUserId > 0 then attackerUserId else nil, tick)
		end
		return { ok = true }
	end

	local function applyExternalHeal(
		userId: number,
		healUnits: number,
		source: string,
		tick: number
	): Result
		local player = players[userId]
		if
			player == nil
			or not player.alive
			or not integer(healUnits)
			or healUnits < 0
			or not integer(tick)
			or tick < currentTick
			or source == ""
		then
			return reject("COMBAT_EXTERNAL_HEAL_INVALID")
		end
		local applied = math.min(healUnits, player.maxHealthUnits - player.healthUnits)
		player.healthUnits += applied
		addEvent("heal", tick, { userId = userId, healUnits = applied, source = source })
		return { ok = true }
	end

	local function applyExternalMovement(
		userId: number,
		position: Vector3,
		yaw: number,
		tick: number
	): Result
		local player = players[userId]
		if
			player == nil
			or not player.alive
			or not finite(yaw)
			or not integer(tick)
			or tick < currentTick
		then
			return reject("COMBAT_EXTERNAL_MOVEMENT_INVALID")
		end
		player.position = copyPosition(position)
		player.yaw = normalizeAngle(yaw)
		addEvent("active-movement", tick, { userId = userId, position = copyPosition(position) })
		return { ok = true }
	end

	local function setActiveStatus(userId: number, status: ActiveStatus, tick: number): Result
		local player = players[userId]
		if
			player == nil
			or not integer(tick)
			or tick < currentTick
			or not validActiveStatus(status)
		then
			return reject("COMBAT_ACTIVE_STATUS_INVALID")
		end
		player.activeStatus = {
			actionUntilTick = status.actionUntilTick,
			actionLocked = status.actionLocked,
			shield = status.shield,
			poison = status.poison,
			marks = table.clone(status.marks),
			bulwarkUntilTick = status.bulwarkUntilTick,
			smokeUntilTick = status.smokeUntilTick,
			dashBonus = status.dashBonus,
			speedMultiplier = status.speedMultiplier,
			cooldowns = table.clone(status.cooldowns),
		}
		player.actionUntilTick = math.max(player.actionUntilTick, status.actionUntilTick)
		return { ok = true }
	end

	local function advanceMovement(tick: number)
		for _, player in players do
			local dashStart = player.dashStartTick
			local dashEnd = player.dashEndTick
			local dashStep = player.dashStep
			if
				dashStart ~= nil
				and dashEnd ~= nil
				and dashStep ~= nil
				and tick > dashStart
				and tick <= dashEnd
			then
				local nextPosition = player.position + dashStep
				player.position = sweep(player.position, nextPosition)
			end
		end
	end

	local function pruneLedger(tick: number)
		for victimUserId, entries in ledger do
			local retained: { LedgerEntry } = {}
			for _, entry in entries do
				if tick < entry.tick + Combat.Score.DamageLedgerTicks then
					table.insert(retained, entry)
				end
			end
			ledger[victimUserId] = retained
		end
	end

	local function resolveStrikes(tick: number)
		local strikes = strikesByTick[tick]
		if strikes == nil then
			return
		end
		strikesByTick[tick] = nil
		local aliveSnapshot: { [number]: boolean } = {}
		local healthSnapshot: { [number]: number } = {}
		for userId, player in players do
			aliveSnapshot[userId] = player.alive
			healthSnapshot[userId] = player.healthUnits
		end
		local packets: { DamagePacket } = {}
		for _, strike in strikes do
			if aliveSnapshot[strike.attackerUserId] then
				local targetUserId =
					selectTarget(strike.attackerUserId, strike.cameraYaw, strike.rewindTick)
				local attacker = players[strike.attackerUserId]
				local target = if targetUserId == nil then nil else players[targetUserId]
				if target ~= nil and attacker ~= nil and aliveSnapshot[targetUserId :: number] then
					local currentPass = currentLineOfSight(attacker.position, target.position)
						and tick >= target.spawnProtectionEndTick
						and tick >= target.dashIFrameEndTick
					if currentPass then
						local resolved = if dependencies.resolveActiveDamage == nil
							then { hpUnits = strike.damageUnits, shieldUnits = 0 }
							else dependencies.resolveActiveDamage(
								targetUserId :: number,
								strike.attackerUserId,
								strike.damageUnits,
								if strike.stage == 3 then "B3" else "Basic",
								tick
							)
						table.insert(packets, {
							attackerUserId = strike.attackerUserId,
							targetUserId = targetUserId :: number,
							damageUnits = resolved.hpUnits,
							shieldUnits = resolved.shieldUnits,
						})
					else
						diagnostics.currentVetoes += 1
						addEvent("damage-vetoed", tick, {
							attackerUserId = strike.attackerUserId,
							targetUserId = targetUserId,
						})
					end
				end
			end
		end
		local totals: { [number]: number } = {}
		local lethalDealer: { [number]: number } = {}
		table.sort(packets, function(left, right): boolean
			if left.targetUserId ~= right.targetUserId then
				return left.targetUserId < right.targetUserId
			end
			return left.attackerUserId < right.attackerUserId
		end)
		local remainingHealth = table.clone(healthSnapshot)
		for _, packet in packets do
			local available = remainingHealth[packet.targetUserId] or 0
			local effective = math.min(packet.damageUnits, available)
			local ledgerDamage = effective + packet.shieldUnits
			if effective > 0 then
				remainingHealth[packet.targetUserId] = available - effective
				totals[packet.targetUserId] = (totals[packet.targetUserId] or 0) + effective
				if remainingHealth[packet.targetUserId] == 0 then
					lethalDealer[packet.targetUserId] = packet.attackerUserId
				end
				table.insert(ledger[packet.targetUserId], {
					attackerUserId = packet.attackerUserId,
					damageUnits = ledgerDamage,
					tick = tick,
				})
				diagnostics.damagePackets += 1
				addEvent("damage", tick, {
					attackerUserId = packet.attackerUserId,
					targetUserId = packet.targetUserId,
					damageUnits = effective,
					shieldUnits = packet.shieldUnits,
				})
			elseif packet.shieldUnits > 0 then
				table.insert(ledger[packet.targetUserId], {
					attackerUserId = packet.attackerUserId,
					damageUnits = packet.shieldUnits,
					tick = tick,
				})
				diagnostics.damagePackets += 1
				addEvent("damage", tick, {
					attackerUserId = packet.attackerUserId,
					targetUserId = packet.targetUserId,
					damageUnits = 0,
					shieldUnits = packet.shieldUnits,
				})
			end
		end
		for targetUserId, total in totals do
			local target = players[targetUserId]
			target.healthUnits = math.max(0, target.healthUnits - total)
		end
		local targetUserIds: { number } = {}
		for targetUserId in aliveSnapshot do
			table.insert(targetUserIds, targetUserId)
		end
		table.sort(targetUserIds)
		for _, targetUserId in targetUserIds do
			local wasAlive = aliveSnapshot[targetUserId]
			local target = players[targetUserId]
			if wasAlive and target.healthUnits <= 0 then
				resolveDeath(targetUserId, lethalDealer[targetUserId], tick)
			end
		end
	end

	local function step(toTick: number): Result
		if not integer(toTick) or toTick < currentTick then
			return reject("COMBAT_STEP_INVALID")
		end
		local backlog = toTick - currentTick
		diagnostics.backlogMax = math.max(diagnostics.backlogMax, backlog)
		for tick = currentTick + 1, toTick do
			advanceMovement(tick)
			recordGeometry(tick)
			resolveStrikes(tick)
			pruneLedger(tick)
		end
		currentTick = toTick
		return { ok = true }
	end

	local function setPhase(nextPhase: Phase)
		phase = nextPhase
		if nextPhase ~= "Phase2" then
			for _, player in players do
				player.chainStartTick = nil
				player.chainStage = 0
			end
			if nextPhase ~= "Phase1" then
				table.clear(strikesByTick)
			end
		end
	end

	local function snapshot(): Snapshot
		local playerCopies: { [number]: PlayerSnapshot } = {}
		for userId, player in players do
			playerCopies[userId] = {
				position = copyPosition(player.position),
				yaw = player.yaw,
				healthUnits = player.healthUnits,
				maxHealthUnits = player.maxHealthUnits,
				alive = player.alive,
				deathTick = player.deathTick,
				basicGateTick = player.basicGateTick,
				dashCooldownTick = player.dashCooldownTick,
				spawnProtectionEndTick = player.spawnProtectionEndTick,
				dashIFrameEndTick = player.dashIFrameEndTick,
				activeStatus = table.clone(player.activeStatus),
			}
		end
		local ledgerCopies: { [number]: { LedgerEntry } } = {}
		for userId, entries in ledger do
			ledgerCopies[userId] = table.clone(entries)
		end
		return {
			seed = dependencies.seed,
			phase = phase,
			tick = currentTick,
			players = playerCopies,
			ledger = ledgerCopies,
			score = table.clone(score),
			events = table.clone(events),
			deaths = deaths,
			diagnostics = table.clone(diagnostics),
		}
	end

	return table.freeze({
		seedPlayer = seedPlayer,
		setPosition = setPosition,
		recordGeometry = recordGeometry,
		diagnosticGeometryAt = diagnosticGeometryAt,
		selectTarget = selectTarget,
		rewindTicks = rewindTicks,
		submit = submit,
		step = step,
		setPhase = setPhase,
		respawn = respawn,
		canApplyExternalDamage = canApplyExternalDamage,
		applyExternalDamage = applyExternalDamage,
		applyExternalHeal = applyExternalHeal,
		applyExternalMovement = applyExternalMovement,
		setActiveStatus = setActiveStatus,
		snapshot = snapshot,
	})
end

return table.freeze({ new = new })
