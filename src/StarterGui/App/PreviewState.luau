--!strict

local Localization = require(script.Parent.Localization)
local Types = require(script.Parent.AppTypes)

type RawSlot = Types.RawSlot
type PhaseOnePreview = Types.PhaseOnePreview
type PhaseTwoPreview = Types.PhaseTwoPreview
type Preview = Types.Preview

local RawSlots: { RawSlot } = table.freeze({
	table.freeze({ id = "tide-kelp", labelKey = "ingredient.tideKelp", tone = "accent", count = 3 }),
	table.freeze({
		id = "sun-pepper",
		labelKey = "ingredient.sunPepper",
		tone = "warning",
		count = 2,
	}),
	table.freeze({ id = "moss-cap", labelKey = "ingredient.mossCap", tone = "success", count = 4 }),
	table.freeze({
		id = "ember-salt",
		labelKey = "ingredient.emberSalt",
		tone = "danger",
		count = 1,
	}),
	table.freeze({
		id = "crisp-root",
		labelKey = "ingredient.crispRoot",
		tone = "warning",
		count = 2,
	}),
	table.freeze({
		id = "cloud-berry",
		labelKey = "ingredient.cloudBerry",
		tone = "accent",
		count = 1,
	}),
})

local function phaseOne(): PhaseOnePreview
	return {
		phase = "PHASE_1",
		globalPhase = "P1_MAIN",
		participation = "ROSTERED_CONNECTED",
		interaction = "FREE",
		combatLife = "NOT_IN_COMBAT",
		phaseKey = "phase.collect",
		phaseStatusKey = "status.safe",
		phaseDetailKey = "phase.main",
		objectiveKey = "objective.collect",
		gadgetKey = "gadget.seal",
		gadgetStock = 1,
		gadgetCooldown = "status.cooldownReady",
		utilityKey = "utility.free",
		utilityCooldown = "status.phaseLocked",
		timer = "02:18",
		score = 1240,
		health = 100,
		maxHealth = 100,
		rawSlots = RawSlots,
		activeSlots = {
			{ id = "tidal-rush", labelKey = "recipe.tidalRush", tone = "accent", enabled = true },
			{ id = "moss-step", labelKey = "recipe.mossStep", tone = "success", enabled = true },
		},
		contextLabelKey = "control.gadget",
		contextTooltipKey = "tooltip.gadget",
		modal = nil,
		toastKey = nil,
	}
end

local function phaseTwo(emptySecondActive: boolean?): PhaseTwoPreview
	return {
		phase = "PHASE_2",
		globalPhase = "PHASE_2",
		participation = "ROSTERED_CONNECTED",
		interaction = "FREE",
		combatLife = "ALIVE",
		phaseKey = "phase.battle",
		phaseStatusKey = "phase.frenzy",
		phaseDetailKey = "phase.arena",
		objectiveKey = "objective.survive",
		gadgetKey = "gadget.seal",
		gadgetStock = 0,
		gadgetCooldown = "status.phaseLocked",
		utilityKey = "utility.cleanse",
		utilityCooldown = "status.cooldownReady",
		timer = "00:42",
		score = 2860,
		health = 78,
		maxHealth = 100,
		rawSlots = RawSlots,
		activeSlots = {
			{ id = "ember-guard", labelKey = "recipe.emberGuard", tone = "danger", enabled = true },
			if emptySecondActive == true
				then nil
				else {
					id = "moss-step",
					labelKey = "recipe.mossStep",
					tone = "success",
					enabled = true,
				},
		},
		contextLabelKey = "control.utility",
		contextTooltipKey = "tooltip.utility",
		modal = nil,
		toastKey = nil,
	}
end

local function replacement(): PhaseTwoPreview
	local preview = phaseTwo(false)
	preview.globalPhase = "P1_MAIN"
	preview.interaction = "PENDING_CHOICE"
	preview.combatLife = "NOT_IN_COMBAT"
	preview.modal = "ACTIVE_REPLACE"
	return preview
end

local function waiting(): Preview
	local preview = phaseOne()
	preview.phase = "PHASE_1"
	preview.globalPhase = "WAITING_FOR_6"
	preview.participation = "INTERMISSION_CANDIDATE"
	preview.objectiveKey = "objective.waiting"
	preview.phaseKey = "phase.waiting"
	preview.phaseStatusKey = "status.waiting"
	preview.phaseDetailKey = "phase.waiting"
	preview.timer = "--:--"
	preview.modal = "NEXT_ROUND_WAIT"
	return preview
end

local function profileLoading(): Preview
	local preview = waiting()
	preview.participation = "PROFILE_LOADING"
	preview.modal = "PROFILE_STATUS"
	preview.resultKey = "profile.loading"
	return preview
end

local function profileUnavailable(): Preview
	local preview = waiting()
	preview.participation = "PROFILE_UNAVAILABLE"
	preview.modal = "PROFILE_STATUS"
	preview.resultKey = "profile.retry"
	return preview
end

local function intermissionCandidate(): Preview
	local preview = phaseOne()
	preview.globalPhase = "INTERMISSION"
	preview.participation = "INTERMISSION_CANDIDATE"
	preview.objectiveKey = "objective.choose"
	preview.phaseKey = "phase.intermission"
	preview.phaseStatusKey = "status.ready"
	preview.phaseDetailKey = "phase.intermission"
	preview.timer = "00:20"
	preview.modal = "SHOP"
	return preview
end

local function nonCombat(): Preview
	local preview = phaseTwo(true)
	preview.participation = "NEXT_ROUND_WAIT"
	preview.combatLife = "NOT_IN_COMBAT"
	preview.objectiveKey = "objective.waiting"
	preview.modal = "NEXT_ROUND_WAIT"
	return preview
end

local function visibleKeys(): { string }
	local copy: { string } = {}
	for _, key in ipairs(Localization.VisibleKeys) do
		table.insert(copy, key)
	end
	return copy
end

return table.freeze({
	phaseOne = phaseOne,
	phaseTwo = phaseTwo,
	replacement = replacement,
	waiting = waiting,
	profileLoading = profileLoading,
	profileUnavailable = profileUnavailable,
	intermissionCandidate = intermissionCandidate,
	nonCombat = nonCombat,
	visibleKeys = visibleKeys,
})
