--!strict

local Localization = require(script.Parent.Localization)
local Types = require(script.Parent.AppTypes)

type RawSlot = Types.RawSlot
type PhaseOnePreview = Types.PhaseOnePreview
type PhaseTwoPreview = Types.PhaseTwoPreview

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
		phaseKey = "phase.collect",
		phaseStatusKey = "status.safe",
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
		phaseKey = "phase.battle",
		phaseStatusKey = "phase.frenzy",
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
	preview.modal = "ACTIVE_REPLACE"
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
	visibleKeys = visibleKeys,
})
