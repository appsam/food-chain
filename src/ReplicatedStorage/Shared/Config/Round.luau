--!strict

local TICKS_PER_SECOND = 60

local function secondsToTicksCeil(seconds: number): number
	if seconds ~= seconds or seconds == math.huge or seconds == -math.huge or seconds < 0 then
		error("ROUND_DURATION_INVALID")
	end
	return math.ceil(seconds * TICKS_PER_SECOND)
end

local Seconds = table.freeze({
	Lobby = 20,
	Round = 210,
	RoundOpening = 30,
	RoundNormal = 150,
	RoundFrenzy = 30,
	Results = 10,
	Intermission = 180,
	Reset = 20,
	Total = 440,
})

local Ticks: { [string]: number } = {}
for name, seconds in pairs(Seconds) do
	Ticks[name] = secondsToTicksCeil(seconds)
end

return table.freeze({
	TicksPerSecond = TICKS_PER_SECOND,
	Seconds = Seconds,
	Ticks = table.freeze(Ticks),
	secondsToTicksCeil = secondsToTicksCeil,
})
