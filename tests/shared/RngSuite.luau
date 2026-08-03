--!strict

type Rng = {
	nextUnit: (self: Rng) -> number,
	nextInteger: (self: Rng, minimum: number, maximum: number) -> number,
}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:FindFirstChild("Shared")
local RandomFolder = if Shared then Shared:FindFirstChild("Random") else nil
local moduleScript = if RandomFolder then RandomFolder:FindFirstChild("DeterministicRng") else nil
if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
	error("CONTRACT_MODULE_MISSING: DeterministicRng")
end
local DeterministicRng = require(moduleScript) :: { new: (number) -> Rng }

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local tests = {
	{
		name = "known-seed-is-repeatable",
		class = "happy",
		run = function(seed: number): unknown
			expectEqual(seed, 7302026, "reported seed")
			local rng = DeterministicRng.new(seed)
			local expected = { 134474, 154490, 359196, 727098, 702630, 645810, 857443, 598759 }
			local actual: { number } = {}
			for _, value in ipairs(expected) do
				local nextValue = rng:nextInteger(1, 1000000)
				table.insert(actual, nextValue)
				expectEqual(nextValue, value, "known sequence")
			end
			local first = DeterministicRng.new(seed)
			local second = DeterministicRng.new(seed)
			local different = DeterministicRng.new(seed + 1)
			local diverged = false
			for _ = 1, 32 do
				local left = first:nextInteger(-1000, 1000)
				expectEqual(left, second:nextInteger(-1000, 1000), "repeat sequence")
				if different:nextInteger(-1000, 1000) ~= left then
					diverged = true
				end
			end
			if not diverged then
				error("RNG_DISTINCT_SEED_DID_NOT_DIVERGE")
			end
			return { seed = seed, sequence = actual, repeatedDraws = 32, diverged = true }
		end,
	},
	{
		name = "integer-bounds-are-inclusive",
		class = "happy",
		run = function(seed: number): unknown
			local rng = DeterministicRng.new(seed)
			local minimumSeen = 5
			local maximumSeen = 1
			for _ = 1, 1000 do
				local value = rng:nextInteger(1, 5)
				if value < 1 or value > 5 or value % 1 ~= 0 then
					error(`RNG_VALUE_OUT_OF_BOUNDS: {value}`)
				end
				minimumSeen = math.min(minimumSeen, value)
				maximumSeen = math.max(maximumSeen, value)
			end
			expectEqual(minimumSeen, 1, "minimum reached")
			expectEqual(maximumSeen, 5, "maximum reached")
			return { seed = seed, draws = 1000, minimum = minimumSeen, maximum = maximumSeen }
		end,
	},
	{
		name = "invalid-seeds-and-ranges-are-rejected",
		class = "failure",
		run = function(seed: number): unknown
			local rejected = 0
			for _, invalid in ipairs({ 0 / 0, math.huge, -math.huge, 1.5 }) do
				local ok, message = pcall(DeterministicRng.new, invalid)
				if ok or not string.find(tostring(message), "RNG_SEED_INVALID", 1, true) then
					error("RNG_INVALID_SEED_ACCEPTED")
				end
				rejected += 1
			end
			local rng = DeterministicRng.new(seed)
			local ok, message = pcall(function()
				rng:nextInteger(5, 4)
			end)
			if ok or not string.find(tostring(message), "RNG_RANGE_INVALID", 1, true) then
				error("RNG_INVALID_RANGE_ACCEPTED")
			end
			return { seed = seed, rejectedSeeds = rejected, rejectedRanges = 1 }
		end,
	},
}

return table.freeze({ name = "rng", tests = table.freeze(tests) })
