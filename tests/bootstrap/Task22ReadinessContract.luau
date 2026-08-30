--!strict

export type Reason =
	"duplicate-ready"
	| "extra-ready"
	| "malformed-ready"
	| "extra-player"
	| "inner-timeout"
	| "player-isolation"
	| "readiness-count"
	| "scenario-timeout"

export type ReadyEvent = {
	playerUserId: number,
	reportedUserId: unknown,
}

export type Observer = {
	observeEvent: (event: ReadyEvent) -> Reason?,
	readyCount: () -> number,
	violation: () -> Reason?,
	checkReadiness: (elapsedSeconds: number, serverPlayers: number) -> Reason?,
	checkLifecycle: (
		elapsedSeconds: number,
		livePlayers: number,
		completedLifecycle: boolean
	) -> Reason?,
}

local INNER_TIMEOUT_SECONDS = 60
local TASK22_SCENARIO_TIMEOUT_SECONDS = 525

local function new(expectedPlayers: number): Observer
	assert(expectedPlayers > 0, "TASK22_READY_EXPECTED_PLAYERS")
	local readyUserIds: { [number]: boolean } = {}
	local readyCount = 0
	local firstViolation: Reason? = nil

	local function observeEvent(event: ReadyEvent): Reason?
		if firstViolation ~= nil then
			return firstViolation
		end
		if type(event.reportedUserId) ~= "number" or event.reportedUserId ~= event.playerUserId then
			firstViolation = "malformed-ready"
		elseif readyUserIds[event.playerUserId] then
			firstViolation = "duplicate-ready"
		elseif readyCount >= expectedPlayers then
			firstViolation = "extra-ready"
		else
			readyUserIds[event.playerUserId] = true
			readyCount += 1
		end
		return firstViolation
	end

	local function checkReadiness(elapsedSeconds: number, serverPlayers: number): Reason?
		if serverPlayers > expectedPlayers then
			return "extra-player"
		end
		if firstViolation ~= nil then
			return firstViolation
		end
		if elapsedSeconds >= INNER_TIMEOUT_SECONDS then
			return "inner-timeout"
		end
		return nil
	end

	local function checkLifecycle(
		elapsedSeconds: number,
		livePlayers: number,
		completedLifecycle: boolean
	): Reason?
		if livePlayers ~= expectedPlayers then
			return "player-isolation"
		end
		if firstViolation ~= nil then
			return firstViolation
		end
		if readyCount ~= expectedPlayers then
			return "readiness-count"
		end
		if not completedLifecycle and elapsedSeconds >= TASK22_SCENARIO_TIMEOUT_SECONDS then
			return "scenario-timeout"
		end
		return nil
	end

	return table.freeze({
		observeEvent = observeEvent,
		readyCount = function(): number
			return readyCount
		end,
		violation = function(): Reason?
			return firstViolation
		end,
		checkReadiness = checkReadiness,
		checkLifecycle = checkLifecycle,
	})
end

return table.freeze({
	new = new,
})
