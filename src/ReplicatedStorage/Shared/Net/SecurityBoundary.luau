--!strict

export type Decision = { ok: boolean, reason: string? }
export type Diagnostics = {
	accepted: number,
	rateDenied: number,
	shapeDenied: number,
	sequenceDenied: number,
	trackedPlayers: number,
}
export type IngressBoundary = {
	admit: (
		self: IngressBoundary,
		playerKey: string,
		payload: { unknown },
		sequence: unknown?,
		observedNow: number?
	) -> Decision,
	resetPlayer: (self: IngressBoundary, playerKey: string) -> (),
	resetAll: (self: IngressBoundary) -> (),
	diagnostics: (self: IngressBoundary) -> Diagnostics,
}

type PlayerState = { tokens: number, updatedAt: number, lastSequence: number? }
type Clock = () -> number

local RATE_PER_SECOND = 24
local BURST_CAPACITY = 48
local MAX_SHAPE_DEPTH = 4
local MAX_SHAPE_NODES = 256
local MAX_STRING_BYTES = 512

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function validSequence(value: unknown): boolean
	return type(value) == "number"
		and finite(value)
		and value % 1 == 0
		and value >= 1
		and value <= 2147483647
end

local function shapeIsBounded(payload: { unknown }): boolean
	local seen: { [table]: boolean } = {}
	local nodes = 0

	local function visit(value: unknown, depth: number): boolean
		nodes += 1
		if nodes > MAX_SHAPE_NODES or depth > MAX_SHAPE_DEPTH then
			return false
		end
		local kind = type(value)
		if kind == "nil" or kind == "boolean" then
			return true
		end
		if kind == "number" then
			-- Numeric domains remain Remote-specific (yaw, ticks, versions, and so on).
			-- This layer bounds structure; the authoritative decoder preserves its reason.
			return true
		end
		if kind == "string" then
			return #(value :: string) <= MAX_STRING_BYTES
		end
		if kind ~= "table" then
			return false
		end
		local object = value :: table
		if getmetatable(object) ~= nil or seen[object] then
			return false
		end
		seen[object] = true
		for key, nested in object do
			local keyKind = type(key)
			if
				(keyKind ~= "string" and keyKind ~= "number")
				or (keyKind == "string" and #key > MAX_STRING_BYTES)
				or (keyKind == "number" and not finite(key))
				or not visit(nested, depth + 1)
			then
				return false
			end
		end
		return true
	end

	return visit(payload, 0)
end

local function newIngressBoundary(clock: Clock?): IngressBoundary
	local readClock = clock or os.clock
	local states: { [string]: PlayerState } = {}
	local accepted = 0
	local rateDenied = 0
	local shapeDenied = 0
	local sequenceDenied = 0
	local trackedPlayers = 0
	local boundary: IngressBoundary
	boundary = {
		admit = function(
			_self: IngressBoundary,
			playerKey: string,
			payload: { unknown },
			sequence: unknown?,
			observedNow: number?
		): Decision
			local now = if observedNow == nil then readClock() else observedNow
			if playerKey == "" or not finite(now) or now < 0 then
				shapeDenied += 1
				return { ok = false, reason = "SECURITY_BOUNDARY_INVALID" }
			end
			local state = states[playerKey]
			if state == nil then
				state = { tokens = BURST_CAPACITY, updatedAt = now, lastSequence = nil }
				states[playerKey] = state
				trackedPlayers += 1
			end
			local elapsed = math.max(0, now - state.updatedAt)
			state.tokens = math.min(BURST_CAPACITY, state.tokens + elapsed * RATE_PER_SECOND)
			state.updatedAt = math.max(state.updatedAt, now)
			if state.tokens < 1 then
				rateDenied += 1
				return { ok = false, reason = "REMOTE_RATE_LIMITED" }
			end
			state.tokens -= 1
			if not shapeIsBounded(payload) then
				shapeDenied += 1
				return { ok = false, reason = "REMOTE_SHAPE_REJECTED" }
			end
			if sequence ~= nil then
				if not validSequence(sequence) then
					sequenceDenied += 1
					return { ok = false, reason = "REMOTE_SEQUENCE_INVALID" }
				end
				local numericSequence = sequence :: number
				if state.lastSequence ~= nil and numericSequence <= state.lastSequence then
					sequenceDenied += 1
					return { ok = false, reason = "REMOTE_SEQUENCE_STALE" }
				end
				state.lastSequence = numericSequence
			end
			accepted += 1
			return { ok = true }
		end,
		resetPlayer = function(_self: IngressBoundary, playerKey: string)
			if states[playerKey] ~= nil then
				states[playerKey] = nil
				trackedPlayers -= 1
			end
		end,
		resetAll = function(_self: IngressBoundary)
			table.clear(states)
			trackedPlayers = 0
		end,
		diagnostics = function(_self: IngressBoundary): Diagnostics
			return {
				accepted = accepted,
				rateDenied = rateDenied,
				shapeDenied = shapeDenied,
				sequenceDenied = sequenceDenied,
				trackedPlayers = trackedPlayers,
			}
		end,
	}
	return boundary
end

return table.freeze({
	newIngressBoundary = newIngressBoundary,
	LegitimateRatePerSecond = RATE_PER_SECOND,
	LegitimateBurstCapacity = BURST_CAPACITY,
})
