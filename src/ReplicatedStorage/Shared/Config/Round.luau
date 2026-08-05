--!strict

export type GlobalPhase =
	"WAITING_FOR_6"
	| "Intermission"
	| "Phase1Opening"
	| "Phase1Main"
	| "Phase1Frenzy"
	| "Transition"
	| "Phase2"
	| "Results"

export type PhaseDurations = {
	Intermission: number,
	Phase1Opening: number,
	Phase1Main: number,
	Phase1Frenzy: number,
	Transition: number,
	Phase2: number,
	Results: number,
}

local TICKS_PER_SECOND = 60
local PRODUCTION_MINIMUM_PLAYERS = 6
local STUDIO_DEBUG_MINIMUM_PLAYERS = 1
local MAXIMUM_PLAYERS = 12

local PhaseOrder: { GlobalPhase } = table.freeze({
	"WAITING_FOR_6",
	"Intermission",
	"Phase1Opening",
	"Phase1Main",
	"Phase1Frenzy",
	"Transition",
	"Phase2",
	"Results",
})

local DurationSeconds: PhaseDurations = table.freeze({
	Intermission = 20,
	Phase1Opening = 30,
	Phase1Main = 150,
	Phase1Frenzy = 30,
	Transition = 10,
	Phase2 = 180,
	Results = 20,
})

local NORMAL_TOTAL_SECONDS = DurationSeconds.Intermission
	+ DurationSeconds.Phase1Opening
	+ DurationSeconds.Phase1Main
	+ DurationSeconds.Phase1Frenzy
	+ DurationSeconds.Transition
	+ DurationSeconds.Phase2
	+ DurationSeconds.Results

local function secondsToTicksCeil(seconds: number): number
	if seconds ~= seconds or seconds == math.huge or seconds == -math.huge or seconds < 0 then
		error("ROUND_DURATION_INVALID")
	end
	return math.ceil(seconds * TICKS_PER_SECOND)
end

local function durationForPhase(phase: GlobalPhase): number?
	if phase == "Intermission" then
		return DurationSeconds.Intermission
	elseif phase == "Phase1Opening" then
		return DurationSeconds.Phase1Opening
	elseif phase == "Phase1Main" then
		return DurationSeconds.Phase1Main
	elseif phase == "Phase1Frenzy" then
		return DurationSeconds.Phase1Frenzy
	elseif phase == "Transition" then
		return DurationSeconds.Transition
	elseif phase == "Phase2" then
		return DurationSeconds.Phase2
	elseif phase == "Results" then
		return DurationSeconds.Results
	end
	return nil
end

local function normalNextPhase(phase: GlobalPhase): GlobalPhase?
	if phase == "WAITING_FOR_6" then
		return "Intermission"
	elseif phase == "Intermission" then
		return "Phase1Opening"
	elseif phase == "Phase1Opening" then
		return "Phase1Main"
	elseif phase == "Phase1Main" then
		return "Phase1Frenzy"
	elseif phase == "Phase1Frenzy" then
		return "Transition"
	elseif phase == "Transition" then
		return "Phase2"
	elseif phase == "Phase2" then
		return "Results"
	elseif phase == "Results" then
		return "WAITING_FOR_6"
	end
	return nil
end

local function canTransition(from: GlobalPhase, to: GlobalPhase): boolean
	if normalNextPhase(from) == to then
		return true
	end
	return from ~= "WAITING_FOR_6" and to == "WAITING_FOR_6"
end

local Seconds = table.freeze({
	Intermission = DurationSeconds.Intermission,
	Phase1Opening = DurationSeconds.Phase1Opening,
	Phase1Main = DurationSeconds.Phase1Main,
	Phase1Frenzy = DurationSeconds.Phase1Frenzy,
	Transition = DurationSeconds.Transition,
	Phase2 = DurationSeconds.Phase2,
	Results = DurationSeconds.Results,
	Total = NORMAL_TOTAL_SECONDS,
})

local Ticks: { [string]: number } = {}
for name, seconds in pairs(Seconds) do
	Ticks[name] = secondsToTicksCeil(seconds)
end

return table.freeze({
	TicksPerSecond = TICKS_PER_SECOND,
	ProductionMinimumPlayers = PRODUCTION_MINIMUM_PLAYERS,
	StudioDebugMinimumPlayers = STUDIO_DEBUG_MINIMUM_PLAYERS,
	MaximumPlayers = MAXIMUM_PLAYERS,
	NormalTotalSeconds = NORMAL_TOTAL_SECONDS,
	PhaseOrder = PhaseOrder,
	DurationSeconds = DurationSeconds,
	Seconds = Seconds,
	Ticks = table.freeze(Ticks),
	secondsToTicksCeil = secondsToTicksCeil,
	durationForPhase = durationForPhase,
	normalNextPhase = normalNextPhase,
	canTransition = canTransition,
})
