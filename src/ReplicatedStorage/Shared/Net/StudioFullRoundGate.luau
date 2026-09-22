--!strict

export type Spec = {
	caseName: string,
	expectedPlayers: number,
}

export type Gate = {
	step: (
		livePlayers: number,
		readyPlayers: number,
		readinessViolation: string?
	) -> (boolean, string?, number),
}

export type PendingStart = {
	cancel: () -> (),
	isPending: () -> boolean,
	accepts: (unknown) -> boolean,
}

local WARMUP_SECONDS = 60
local RELEASE_ATTRIBUTE = "FoodChainStudioFullRoundRelease"

local SPECS: { [string]: Spec } = {
	["task22-round-6"] = { caseName = "task22-round-6", expectedPlayers = 6 },
	["task22-stress-8"] = { caseName = "task22-stress-8", expectedPlayers = 8 },
	["task23-round-6"] = { caseName = "task23-round-6", expectedPlayers = 6 },
	["task23-stress-8"] = { caseName = "task23-stress-8", expectedPlayers = 8 },
}

local function parse(rawArgs: unknown): Spec?
	if type(rawArgs) ~= "string" then
		return nil
	end
	return SPECS[rawArgs]
end

local function new(rawArgs: unknown, clock: () -> number): Gate?
	local spec = parse(rawArgs)
	if spec == nil then
		return nil
	end
	local readyAt: number? = nil

	return table.freeze({
		step = function(
			livePlayers: number,
			readyPlayers: number,
			readinessViolation: string?
		): (boolean, string?, number)
			if readinessViolation ~= nil then
				return false, readinessViolation, 0
			end
			if livePlayers > spec.expectedPlayers then
				return false, "extra-player", 0
			end
			if readyAt == nil then
				if livePlayers == spec.expectedPlayers and readyPlayers == spec.expectedPlayers then
					readyAt = clock()
				end
				return false, nil, 0
			end
			if livePlayers ~= spec.expectedPlayers then
				return false, "player-isolation", 0
			end
			if readyPlayers ~= spec.expectedPlayers then
				return false, "readiness-count", 0
			end
			local warmupSeconds = clock() - readyAt
			return warmupSeconds >= WARMUP_SECONDS, nil, warmupSeconds
		end,
	})
end

local function newPendingStart(rawArgs: unknown): PendingStart?
	local spec = parse(rawArgs)
	if spec == nil then
		return nil
	end
	local pending = true
	return table.freeze({
		cancel = function()
			pending = false
		end,
		isPending = function(): boolean
			return pending
		end,
		accepts = function(releaseCase: unknown): boolean
			return pending and releaseCase == spec.caseName
		end,
	})
end

return table.freeze({
	WarmupSeconds = WARMUP_SECONDS,
	ReleaseAttribute = RELEASE_ATTRIBUTE,
	parse = parse,
	new = new,
	newPendingStart = newPendingStart,
})
