--!strict

local Combat = require(script.Parent.Parent.Config.Combat)

export type UtilityId = "RushBoots" | "GuardShell" | "CleanseHerb" | "RecoveryMeat" | "SmokeVeil"
export type PlayerSeed = {
	userId: number,
	maxHealthUnits: number,
	healthUnits: number,
	utilityId: UtilityId,
	loadout: { string },
	cooldowns: { [string]: number },
}
export type Result = { ok: boolean, reason: string? }
type PlayerState = {
	userId: number,
	maxHealthUnits: number,
	healthUnits: number,
	utilityId: UtilityId,
	loadout: { string },
	cooldowns: { [string]: number },
	alive: boolean,
	shieldUnits: number,
	shieldEndTick: number,
	speedBonus: number,
	speedEndTick: number,
	slowStrength: number,
	cleanseEndTick: number,
	smokeEndTick: number,
	poison: boolean,
	tracked: boolean,
	recoveryEndTick: number,
	spawnProtectionEndTick: number,
}

local UtilityModel = {}

local function configFor(utilityId: UtilityId)
	for _, config in Combat.Utilities do
		if config.Id == utilityId then
			return config
		end
	end
	error("UTILITY_CONFIG_MISSING")
end

function UtilityModel.new()
	local players: { [number]: PlayerState } = {}
	local currentTick = 0

	local function seed(playerSeed: PlayerSeed)
		players[playerSeed.userId] = {
			userId = playerSeed.userId,
			maxHealthUnits = playerSeed.maxHealthUnits,
			healthUnits = playerSeed.healthUnits,
			utilityId = playerSeed.utilityId,
			loadout = table.clone(playerSeed.loadout),
			cooldowns = table.clone(playerSeed.cooldowns),
			alive = true,
			shieldUnits = 0,
			shieldEndTick = 0,
			speedBonus = 0,
			speedEndTick = 0,
			slowStrength = 0,
			cleanseEndTick = 0,
			smokeEndTick = 0,
			poison = false,
			tracked = false,
			recoveryEndTick = 0,
			spawnProtectionEndTick = 0,
		}
	end

	local function player(userId: number)
		local state = players[userId]
		assert(state ~= nil, "UTILITY_PLAYER_UNKNOWN")
		return state
	end

	local function acceptedAction(userId: number, accepted: boolean): boolean
		local state = player(userId)
		if not accepted or state.alive ~= true then
			return false
		end
		state.spawnProtectionEndTick = currentTick
		return true
	end

	local function activate(userId: number, tick: number): Result
		currentTick = tick
		local state = player(userId)
		if state.alive ~= true then
			return { ok = false, reason = "UTILITY_PLAYER_UNAVAILABLE" }
		end
		local utilityId = state.utilityId
		local config = configFor(utilityId)
		local cooldowns = state.cooldowns
		if tick < (cooldowns.Utility or 0) then
			return { ok = false, reason = "UTILITY_COOLDOWN" }
		end
		if utilityId == "GuardShell" and state.shieldUnits >= config.Values.shield * 10 then
			return { ok = false, reason = "SHIELD_NOT_GREATER" }
		end
		acceptedAction(userId, true)
		cooldowns.Utility = tick + config.CooldownTicks
		if utilityId == "RushBoots" then
			state.speedBonus = config.Values.speedBonus
			state.speedEndTick = tick + config.Values.durationTicks
		elseif utilityId == "GuardShell" then
			state.shieldUnits = config.Values.shield * 10
			state.shieldEndTick = tick + config.Values.durationTicks
		elseif utilityId == "CleanseHerb" then
			state.poison = false
			state.tracked = false
			state.slowStrength = 0
			state.cleanseEndTick = tick + config.Values.durationTicks
		elseif utilityId == "RecoveryMeat" then
			state.recoveryEndTick = tick + config.Values.channelTicks
		elseif utilityId == "SmokeVeil" then
			state.tracked = false
			state.smokeEndTick = tick + config.Values.durationTicks
		end
		return { ok = true }
	end

	local function applyDamage(userId: number, damageUnits: number, bypassShield: boolean): number
		local state = player(userId)
		if state.alive ~= true or damageUnits <= 0 then
			return 0
		end
		if currentTick < state.spawnProtectionEndTick then
			return 0
		end
		state.recoveryEndTick = 0
		local remaining = damageUnits
		if not bypassShield then
			local absorbed = math.min(remaining, state.shieldUnits)
			state.shieldUnits -= absorbed
			remaining -= absorbed
		end
		local health = state.healthUnits
		local hpLoss = math.min(health, remaining)
		state.healthUnits = health - hpLoss
		if state.healthUnits == 0 then
			state.alive = false
		end
		return hpLoss
	end

	local function applyPressure(userId: number, outside: boolean): number
		if not outside then
			return 0
		end
		return applyDamage(userId, 2, true)
	end

	local function step(tick: number)
		assert(tick >= currentTick, "UTILITY_STEP_REWIND")
		for nextTick = currentTick + 1, tick do
			for _, state in players do
				if state.shieldEndTick == nextTick then
					state.shieldUnits = 0
				end
				if state.speedEndTick == nextTick then
					state.speedBonus = 0
				end
				if state.recoveryEndTick == nextTick then
					local maximum = state.maxHealthUnits
					state.healthUnits = math.min(maximum, state.healthUnits + 150)
					state.recoveryEndTick = 0
				end
			end
		end
		currentTick = tick
	end

	local function death(userId: number, tick: number)
		currentTick = tick
		local state = player(userId)
		state.alive = false
		state.healthUnits = 0
		state.shieldUnits = 0
		state.speedBonus = 0
		state.slowStrength = 0
		state.poison = false
		state.tracked = false
		state.recoveryEndTick = 0
		state.spawnProtectionEndTick = 0
	end

	local function respawn(userId: number, tick: number, protectionTicks: number)
		currentTick = tick
		local state = player(userId)
		state.alive = true
		state.healthUnits = state.maxHealthUnits
		state.spawnProtectionEndTick = tick + protectionTicks
	end

	local function snapshot(userId: number): PlayerState
		local state = player(userId)
		local copy = table.clone(state)
		copy.loadout = table.clone(state.loadout)
		copy.cooldowns = table.clone(state.cooldowns)
		return copy
	end

	return table.freeze({
		seed = seed,
		activate = activate,
		acceptedAction = acceptedAction,
		applyDamage = applyDamage,
		applyPressure = applyPressure,
		step = step,
		death = death,
		respawn = respawn,
		snapshot = snapshot,
	})
end

return table.freeze({ new = UtilityModel.new })
