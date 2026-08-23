--!strict

export type Decision = { ok: boolean, reason: string? }
export type TokenBucket = {
	allow: (self: TokenBucket, playerKey: string, now: number) -> Decision,
	reset: (self: TokenBucket, playerKey: string) -> (),
}

type BucketState = { tokens: number, updatedAt: number }

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function newTokenBucket(ratePerSecond: number, capacity: number): TokenBucket
	assert(finite(ratePerSecond) and ratePerSecond > 0, "SECURITY_RATE_INVALID")
	assert(finite(capacity) and capacity >= 1, "SECURITY_CAPACITY_INVALID")
	local states: { [string]: BucketState } = {}
	local bucket: TokenBucket
	bucket = {
		allow = function(_self: TokenBucket, playerKey: string, now: number): Decision
			if playerKey == "" or not finite(now) or now < 0 then
				return { ok = false, reason = "SECURITY_BOUNDARY_INVALID" }
			end
			local state = states[playerKey]
			if state == nil then
				state = { tokens = capacity, updatedAt = now }
				states[playerKey] = state
			end
			local elapsed = math.max(0, now - state.updatedAt)
			state.tokens = math.min(capacity, state.tokens + elapsed * ratePerSecond)
			state.updatedAt = math.max(state.updatedAt, now)
			if state.tokens < 1 then
				return { ok = false, reason = "REMOTE_RATE_LIMITED" }
			end
			state.tokens -= 1
			return { ok = true }
		end,
		reset = function(_self: TokenBucket, playerKey: string)
			states[playerKey] = nil
		end,
	}
	return bucket
end

return table.freeze({
	newTokenBucket = newTokenBucket,
	LegitimateRatePerSecond = 24,
	LegitimateBurstCapacity = 48,
})
