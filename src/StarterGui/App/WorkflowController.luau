--!strict

local Topology = require(script.Parent.Topology)

type GlobalPhase = Topology.GlobalPhase
type ParticipationState = Topology.ParticipationState
type InteractionState = Topology.InteractionState
type CombatLifeState = Topology.CombatLifeState
type State = Topology.State
export type ProfileStore = {
	load: (number) -> boolean,
}
export type Snapshot = State & {
	profileLoaded: boolean,
	profileError: string?,
}
export type Controller = {
	load: () -> Snapshot,
	retry: () -> Snapshot,
	setPhase: (GlobalPhase) -> Snapshot,
	setInteraction: (InteractionState) -> Snapshot,
	setCombatLife: (CombatLifeState) -> Snapshot,
	canMatch: () -> boolean,
	canShop: () -> boolean,
	canPurchase: () -> boolean,
	validate: () -> Topology.Validation,
	snapshot: () -> Snapshot,
}

local function copy(state: Snapshot): Snapshot
	return {
		globalPhase = state.globalPhase,
		participation = state.participation,
		interaction = state.interaction,
		combatLife = state.combatLife,
		profileLoaded = state.profileLoaded,
		profileError = state.profileError,
	}
end

local function new(phase: GlobalPhase, userId: number, profileStore: ProfileStore): Controller
	local state: Snapshot = {
		globalPhase = phase,
		participation = "PROFILE_LOADING",
		interaction = "FREE",
		combatLife = "NOT_IN_COMBAT",
		profileLoaded = false,
		profileError = nil,
	}

	local function load(): Snapshot
		local ok = profileStore.load(userId)
		state.profileLoaded = ok
		state.profileError = if ok then nil else "PROFILE_LOAD_FAILED"
		state.participation = Topology.profileLoadResult(state.globalPhase, ok)
		state.interaction = "FREE"
		state.combatLife = "NOT_IN_COMBAT"
		return copy(state)
	end

	local function retry(): Snapshot
		if state.participation ~= "PROFILE_UNAVAILABLE" then
			return copy(state)
		end
		return load()
	end

	local function setPhase(nextPhase: GlobalPhase): Snapshot
		state.globalPhase = nextPhase
		if state.profileLoaded then
			if nextPhase == "WAITING_FOR_6" or nextPhase == "INTERMISSION" then
				state.participation = "INTERMISSION_CANDIDATE"
			elseif state.participation == "INTERMISSION_CANDIDATE" then
				state.participation = "NEXT_ROUND_WAIT"
			end
		end
		if nextPhase ~= "PHASE_2" then
			state.combatLife = "NOT_IN_COMBAT"
		end
		if nextPhase == "TRANSITION" and state.participation == "ROSTERED_CONNECTED" then
			state.interaction = "TRANSITION_LOCK"
		else
			state.interaction = "FREE"
		end
		return copy(state)
	end

	local function setInteraction(nextInteraction: InteractionState): Snapshot
		state.interaction = nextInteraction
		return copy(state)
	end

	local function setCombatLife(nextCombatLife: CombatLifeState): Snapshot
		state.combatLife = nextCombatLife
		return copy(state)
	end

	local function profileAvailable(): boolean
		return state.profileLoaded
	end

	local function canMatch(): boolean
		return profileAvailable()
			and (state.globalPhase == "WAITING_FOR_6" or state.globalPhase == "INTERMISSION")
			and state.participation == "INTERMISSION_CANDIDATE"
	end

	local function canShop(): boolean
		return profileAvailable()
			and state.globalPhase == "INTERMISSION"
			and state.participation == "INTERMISSION_CANDIDATE"
	end

	local function canPurchase(): boolean
		return profileAvailable() and state.participation ~= "PROFILE_UNAVAILABLE"
	end

	local function validate(): Topology.Validation
		return Topology.validate({
			globalPhase = state.globalPhase,
			participation = state.participation,
			interaction = state.interaction,
			combatLife = state.combatLife,
		})
	end

	return {
		load = load,
		retry = retry,
		setPhase = setPhase,
		setInteraction = setInteraction,
		setCombatLife = setCombatLife,
		canMatch = canMatch,
		canShop = canShop,
		canPurchase = canPurchase,
		validate = validate,
		snapshot = function(): Snapshot
			return copy(state)
		end,
	}
end

return table.freeze({ new = new })
