--!strict

local StarterGui = game:GetService("StarterGui")

type Topology = {
	GlobalPhases: { string },
	ParticipationStates: { string },
	InteractionStates: { string },
	CombatLifeStates: { string },
	ModalOverlays: { string },
	isLegal: (string, string, string, string) -> boolean,
	validate: (
		{ globalPhase: string, participation: string, interaction: string, combatLife: string }
	) -> { ok: boolean, code: string? },
	allStates: (
	) -> { { globalPhase: string, participation: string, interaction: string, combatLife: string } },
}
type Workflow = {
	new: (
		string,
		number,
		{ load: (number) -> boolean }
	) -> {
		load: () -> { participation: string, profileLoaded: boolean },
		retry: () -> { participation: string, profileLoaded: boolean },
		canMatch: () -> boolean,
		canShop: () -> boolean,
		canPurchase: () -> boolean,
	},
}

local function moduleScript(name: string): ModuleScript
	local app = StarterGui:FindFirstChild("App")
	local module = if app then app:FindFirstChild(name) else nil
	if module == nil or not module:IsA("ModuleScript") then
		error(`TOPOLOGY_MODULE_MISSING:{name}`)
	end
	return module
end

local topology = require(moduleScript("Topology")) :: Topology
local workflow = require(moduleScript("WorkflowController")) :: Workflow

local function expect(condition: boolean, message: string)
	if not condition then
		error(message)
	end
end

local function expectEqual(
	actual: string | number | boolean,
	expected: string | number | boolean,
	message: string
)
	if actual ~= expected then
		error(`{message}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local legalCases = {
	{ "WAITING_FOR_6", "INTERMISSION_CANDIDATE", "FREE", "NOT_IN_COMBAT" },
	{ "INTERMISSION", "PROFILE_LOADING", "FREE", "NOT_IN_COMBAT" },
	{ "P1_MAIN", "ROSTERED_CONNECTED", "CRAFT_CHANNEL", "NOT_IN_COMBAT" },
	{ "PHASE_2", "ROSTERED_CONNECTED", "FREE", "ALIVE" },
	{ "RESULTS", "FINISHER", "FREE", "NOT_IN_COMBAT" },
}

local illegalCases = {
	{ "PROFILE_LOADING", "PROFILE_LOADING", "CRAFT_CHANNEL", "NOT_IN_COMBAT" },
	{ "PHASE_2", "PROFILE_UNAVAILABLE", "FREE", "ALIVE" },
	{ "P1_MAIN", "ROSTERED_CONNECTED", "FREE", "ALIVE" },
	{ "PHASE_2", "ROSTERED_CONNECTED", "CRAFT_CHANNEL", "NOT_IN_COMBAT" },
	{ "INTERMISSION", "ROSTERED_CONNECTED", "FREE", "NOT_IN_COMBAT" },
}

local function runTopologyMatrix(_seed: number): unknown
	expectEqual(#topology.GlobalPhases, 8, "global phase count")
	expectEqual(#topology.ParticipationStates, 7, "participation state count")
	expectEqual(#topology.InteractionStates, 4, "interaction state count")
	expectEqual(#topology.CombatLifeStates, 5, "combat life state count")
	expectEqual(#topology.ModalOverlays, 10, "modal overlay count")
	for _, item in ipairs(legalCases) do
		expect(
			topology.isLegal(item[1], item[2], item[3], item[4]),
			`LEGAL_REJECTED:{table.concat(item, "+")}`
		)
	end
	for _, item in ipairs(illegalCases) do
		expect(
			not topology.isLegal(item[1], item[2], item[3], item[4]),
			`ILLEGAL_ACCEPTED:{table.concat(item, "+")}`
		)
	end
	local matrix = topology.allStates()
	expect(#matrix == 8 * 7 * 4 * 5, "cartesian matrix is exhaustive")
	local invalid = topology.validate({
		globalPhase = "P1_MAIN",
		participation = "ROSTERED_CONNECTED",
		interaction = "FREE",
		combatLife = "ALIVE",
	})
	expectEqual(invalid.ok, false, "invalid state result")
	expectEqual(invalid.code, "STATE_COMBINATION_INVALID", "invalid state code")
	local attempts = 0
	local profile = workflow.new("INTERMISSION", 7, {
		load = function(_userId: number): boolean
			attempts += 1
			return attempts > 1
		end,
	})
	local failed = profile.load()
	expectEqual(failed.participation, "PROFILE_UNAVAILABLE", "profile load failure state")
	expectEqual(profile.canMatch(), false, "match blocked during profile failure")
	expectEqual(profile.canShop(), false, "shop blocked during profile failure")
	expectEqual(profile.canPurchase(), false, "purchase blocked during profile failure")
	local retried = profile.retry()
	expectEqual(retried.participation, "INTERMISSION_CANDIDATE", "profile retry success state")
	expectEqual(profile.canMatch(), true, "match enabled after retry")
	expectEqual(profile.canShop(), true, "shop enabled after retry")
	expectEqual(profile.canPurchase(), true, "purchase enabled after retry")
	return { matrixCount = #matrix, legal = #legalCases, illegal = #illegalCases }
end

return table.freeze({
	name = "topology",
	tests = table.freeze({
		{
			name = "topology_matrix",
			class = "happy",
			run = runTopologyMatrix,
		},
	}),
})
