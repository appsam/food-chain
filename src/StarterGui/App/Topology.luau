--!strict

export type GlobalPhase =
	"WAITING_FOR_6"
	| "INTERMISSION"
	| "P1_OPENING"
	| "P1_MAIN"
	| "P1_FRENZY"
	| "TRANSITION"
	| "PHASE_2"
	| "RESULTS"
export type ParticipationState =
	"PROFILE_LOADING"
	| "PROFILE_UNAVAILABLE"
	| "INTERMISSION_CANDIDATE"
	| "NEXT_ROUND_WAIT"
	| "ROSTERED_CONNECTED"
	| "DISQUALIFIED_DISCONNECT"
	| "FINISHER"
export type InteractionState = "FREE" | "CRAFT_CHANNEL" | "PENDING_CHOICE" | "TRANSITION_LOCK"
export type CombatLifeState =
	"NOT_IN_COMBAT"
	| "SPAWN_PROTECTED"
	| "ALIVE"
	| "RESPAWNING"
	| "AFK_SUSPENDED"
export type ModalOverlay =
	"PROFILE_STATUS"
	| "RESULTS"
	| "NEXT_ROUND_WAIT"
	| "RESPAWN"
	| "ACTIVE_REPLACE"
	| "AFK_WARNING"
	| "FULL_BAG_OFFER"
	| "CRAFT_PROGRESS"
	| "INVENTORY_RECIPE"
	| "SHOP"
export type PlayerSubstate = {
	participation: ParticipationState,
	interaction: InteractionState,
	combatLife: CombatLifeState,
}
export type State = {
	globalPhase: GlobalPhase,
	participation: ParticipationState,
	interaction: InteractionState,
	combatLife: CombatLifeState,
}
export type Validation = {
	ok: boolean,
	code: string?,
	axis: string?,
}

local GlobalPhases: { GlobalPhase } = table.freeze({
	"WAITING_FOR_6",
	"INTERMISSION",
	"P1_OPENING",
	"P1_MAIN",
	"P1_FRENZY",
	"TRANSITION",
	"PHASE_2",
	"RESULTS",
})
local ParticipationStates: { ParticipationState } = table.freeze({
	"PROFILE_LOADING",
	"PROFILE_UNAVAILABLE",
	"INTERMISSION_CANDIDATE",
	"NEXT_ROUND_WAIT",
	"ROSTERED_CONNECTED",
	"DISQUALIFIED_DISCONNECT",
	"FINISHER",
})
local InteractionStates: { InteractionState } = table.freeze({
	"FREE",
	"CRAFT_CHANNEL",
	"PENDING_CHOICE",
	"TRANSITION_LOCK",
})
local CombatLifeStates: { CombatLifeState } = table.freeze({
	"NOT_IN_COMBAT",
	"SPAWN_PROTECTED",
	"ALIVE",
	"RESPAWNING",
	"AFK_SUSPENDED",
})
local ModalOverlays: { ModalOverlay } = table.freeze({
	"PROFILE_STATUS",
	"RESULTS",
	"NEXT_ROUND_WAIT",
	"RESPAWN",
	"ACTIVE_REPLACE",
	"AFK_WARNING",
	"FULL_BAG_OFFER",
	"CRAFT_PROGRESS",
	"INVENTORY_RECIPE",
	"SHOP",
})

local function setOf(values: { string }): { [string]: boolean }
	local result: { [string]: boolean } = {}
	for _, value in values do
		result[value] = true
	end
	return result
end

local GlobalPhaseSet = setOf(GlobalPhases)
local ParticipationSet = setOf(ParticipationStates)
local InteractionSet = setOf(InteractionStates)
local CombatLifeSet = setOf(CombatLifeStates)

local function isGlobalPhase(value: string): boolean
	return GlobalPhaseSet[value] == true
end

local function isParticipationState(value: string): boolean
	return ParticipationSet[value] == true
end

local function isInteractionState(value: string): boolean
	return InteractionSet[value] == true
end

local function isCombatLifeState(value: string): boolean
	return CombatLifeSet[value] == true
end

local function isRostered(participation: string): boolean
	return participation == "ROSTERED_CONNECTED"
end

local function isNonParticipant(participation: string): boolean
	return participation == "PROFILE_LOADING"
		or participation == "PROFILE_UNAVAILABLE"
		or participation == "NEXT_ROUND_WAIT"
		or participation == "DISQUALIFIED_DISCONNECT"
end

local function participationAllowed(phase: string, participation: string): boolean
	if phase == "WAITING_FOR_6" or phase == "INTERMISSION" then
		return participation == "PROFILE_LOADING"
			or participation == "PROFILE_UNAVAILABLE"
			or participation == "INTERMISSION_CANDIDATE"
	end
	if
		phase == "P1_OPENING"
		or phase == "P1_MAIN"
		or phase == "P1_FRENZY"
		or phase == "TRANSITION"
	then
		return isRostered(participation)
			or isNonParticipant(participation)
			or participation == "DISQUALIFIED_DISCONNECT"
	end
	if phase == "PHASE_2" then
		return isRostered(participation)
			or isNonParticipant(participation)
			or participation == "DISQUALIFIED_DISCONNECT"
	end
	return participation == "FINISHER"
		or isNonParticipant(participation)
		or participation == "DISQUALIFIED_DISCONNECT"
end

local function interactionAllowed(
	phase: string,
	participation: string,
	interaction: string
): boolean
	if phase == "P1_MAIN" or phase == "P1_FRENZY" then
		if isRostered(participation) then
			return interaction == "FREE"
				or interaction == "CRAFT_CHANNEL"
				or interaction == "PENDING_CHOICE"
		end
		return interaction == "FREE"
	end
	if phase == "TRANSITION" then
		if isRostered(participation) then
			return interaction == "TRANSITION_LOCK"
		end
		return interaction == "FREE"
	end
	return interaction == "FREE"
end

local function combatLifeAllowed(phase: string, participation: string, combatLife: string): boolean
	if phase ~= "PHASE_2" then
		return combatLife == "NOT_IN_COMBAT"
	end
	if isRostered(participation) then
		return combatLife == "SPAWN_PROTECTED"
			or combatLife == "ALIVE"
			or combatLife == "RESPAWNING"
			or combatLife == "AFK_SUSPENDED"
	end
	return combatLife == "NOT_IN_COMBAT"
end

local function isLegal(
	phase: string,
	participation: string,
	interaction: string,
	combatLife: string
): boolean
	if
		not isGlobalPhase(phase)
		or not isParticipationState(participation)
		or not isInteractionState(interaction)
		or not isCombatLifeState(combatLife)
	then
		return false
	end
	return participationAllowed(phase, participation)
		and interactionAllowed(phase, participation, interaction)
		and combatLifeAllowed(phase, participation, combatLife)
end

local function validate(state: State): Validation
	if type(state) ~= "table" then
		return { ok = false, code = "STATE_COMBINATION_INVALID", axis = "state" }
	end
	if not isGlobalPhase(state.globalPhase) then
		return { ok = false, code = "STATE_COMBINATION_INVALID", axis = "GlobalPhase" }
	end
	if not isParticipationState(state.participation) then
		return { ok = false, code = "STATE_COMBINATION_INVALID", axis = "Participation" }
	end
	if not isInteractionState(state.interaction) then
		return { ok = false, code = "STATE_COMBINATION_INVALID", axis = "Interaction" }
	end
	if not isCombatLifeState(state.combatLife) then
		return { ok = false, code = "STATE_COMBINATION_INVALID", axis = "CombatLife" }
	end
	if not isLegal(state.globalPhase, state.participation, state.interaction, state.combatLife) then
		return { ok = false, code = "STATE_COMBINATION_INVALID", axis = "combination" }
	end
	return { ok = true, code = nil, axis = nil }
end

local function allStates(): { State }
	local result: { State } = {}
	for _, phase in GlobalPhases do
		for _, participation in ParticipationStates do
			for _, interaction in InteractionStates do
				for _, combatLife in CombatLifeStates do
					table.insert(result, {
						globalPhase = phase,
						participation = participation,
						interaction = interaction,
						combatLife = combatLife,
					})
				end
			end
		end
	end
	return result
end

local function profileStateForPhase(phase: GlobalPhase): ParticipationState
	if phase == "WAITING_FOR_6" or phase == "INTERMISSION" then
		return "INTERMISSION_CANDIDATE"
	end
	return "NEXT_ROUND_WAIT"
end

local function profileLoadResult(phase: GlobalPhase, loaded: boolean): ParticipationState
	if not loaded then
		return "PROFILE_UNAVAILABLE"
	end
	return profileStateForPhase(phase)
end

return table.freeze({
	GlobalPhases = GlobalPhases,
	ParticipationStates = ParticipationStates,
	InteractionStates = InteractionStates,
	CombatLifeStates = CombatLifeStates,
	ModalOverlays = ModalOverlays,
	isGlobalPhase = isGlobalPhase,
	isParticipationState = isParticipationState,
	isInteractionState = isInteractionState,
	isCombatLifeState = isCombatLifeState,
	isLegal = isLegal,
	validate = validate,
	allStates = allStates,
	profileStateForPhase = profileStateForPhase,
	profileLoadResult = profileLoadResult,
})
