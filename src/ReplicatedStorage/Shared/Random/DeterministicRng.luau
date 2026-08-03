--!strict

local MODULUS = 2147483647
local MULTIPLIER = 48271

export type Rng = {
	nextUnit: (self: Rng) -> number,
	nextInteger: (self: Rng, minimum: number, maximum: number) -> number,
}

local DeterministicRng = {}
local Rng = {}
Rng.__index = Rng

local function isFiniteInteger(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

function DeterministicRng.new(seed: number): Rng
	if not isFiniteInteger(seed) then
		error("RNG_SEED_INVALID")
	end
	local state = seed % MODULUS
	if state <= 0 then
		state += MODULUS - 1
	end
	return setmetatable({ _state = state }, Rng) :: Rng
end

function Rng.nextUnit(self: { _state: number }): number
	self._state = (self._state * MULTIPLIER) % MODULUS
	return self._state / MODULUS
end

function Rng.nextInteger(self: { _state: number }, minimum: number, maximum: number): number
	if not isFiniteInteger(minimum) or not isFiniteInteger(maximum) or minimum > maximum then
		error("RNG_RANGE_INVALID")
	end
	return minimum + math.floor(Rng.nextUnit(self) * (maximum - minimum + 1))
end

return table.freeze(DeterministicRng)
