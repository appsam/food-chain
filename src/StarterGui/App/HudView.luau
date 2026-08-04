--!strict

local Primitives = require(script.Parent.UiPrimitives)
local Tokens = require(script.Parent.DesignTokens)
local Types = require(script.Parent.AppTypes)

type Rect = Types.Rect
type Preview = Types.Preview
type Report = { controls: { [string]: Rect }, regions: { [string]: Rect }, mode: string }
type Track = Types.TrackConnection
type Tooltip = Types.ShowTooltip
type Translate = Types.Translate
type Callbacks = Types.HudCallbacks

local function panel(parent: Instance, id: string, item: Rect): Frame
	local value = Primitives.frame(
		parent,
		id,
		item,
		Tokens.Colors.surface,
		Tokens.Transparency.surface,
		Tokens.Z.hud,
		Tokens.Radii.medium
	)
	Primitives.stroke(value, Tokens.Colors.border, Tokens.Controls.borderStroke, 0.25)
	return value
end

local function buildTopStatus(parent: Instance, report: Report, preview: Preview, t: Translate)
	local healthRect = report.regions.health
	local health = panel(parent, "hud.health", healthRect)
	Primitives.label(
		health,
		"hud.health.label",
		t("hud.health"),
		{ x = 12, y = 6, width = healthRect.width - 24, height = 16 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.hud + 1,
		nil,
		false
	)
	local healthValue =
		`{math.max(0, math.floor(preview.health))} / {math.max(1, math.floor(preview.maxHealth))}`
	local valueLabel = Primitives.label(
		health,
		"hud.health.value",
		healthValue,
		{ x = 12, y = 20, width = healthRect.width - 24, height = 22 },
		Tokens.Typography.body,
		Tokens.Colors.text,
		Tokens.Z.hud + 1,
		nil,
		false
	)
	valueLabel.Font = Enum.Font.GothamBold
	local barWidth = math.max(1, healthRect.width - 24)
	local ratio = math.clamp(preview.health / math.max(1, preview.maxHealth), 0, 1)
	Primitives.frame(
		health,
		"hud.health.track",
		{ x = 12, y = healthRect.height - 10, width = barWidth, height = 4 },
		Tokens.Colors.border,
		0.35,
		Tokens.Z.hud + 1,
		2
	)
	local healthTone = if ratio > 0.5
		then Tokens.Colors.success
		elseif ratio > 0.25 then Tokens.Colors.warning
		else Tokens.Colors.danger
	Primitives.frame(
		health,
		"hud.health.fill",
		{ x = 12, y = healthRect.height - 10, width = math.max(2, barWidth * ratio), height = 4 },
		healthTone,
		0,
		Tokens.Z.hud + 2,
		2
	)

	local phaseRect = report.regions.phase
	local phase = panel(parent, "hud.phase", phaseRect)
	local phaseLabel = Primitives.label(
		phase,
		"hud.phase.label",
		t(preview.phaseKey),
		{ x = 12, y = 5, width = phaseRect.width * 0.5 - 12, height = 18 },
		Tokens.Typography.caption,
		Tokens.Colors.accent,
		Tokens.Z.hud + 1,
		nil,
		false
	)
	phaseLabel.Font = Enum.Font.GothamBold
	Primitives.label(
		phase,
		"hud.phase.status",
		t(preview.phaseStatusKey),
		{ x = phaseRect.width * 0.5, y = 5, width = phaseRect.width * 0.5 - 12, height = 18 },
		Tokens.Typography.caption,
		Tokens.Colors.warning,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)
	local timer = Primitives.label(
		phase,
		"hud.phase.timer",
		preview.timer,
		{ x = 12, y = 21, width = phaseRect.width - 24, height = phaseRect.height - 24 },
		if report.mode == "compact-landscape" then 24 else Tokens.Typography.display,
		Tokens.Colors.text,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Center,
		false
	)
	timer.Font = Enum.Font.GothamBold

	local scoreRect = report.regions.score
	local score = panel(parent, "hud.score", scoreRect)
	Primitives.label(
		score,
		"hud.score.label",
		t("hud.score"),
		{ x = 10, y = 6, width = scoreRect.width - 20, height = 16 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)
	local scoreValue = Primitives.label(
		score,
		"hud.score.value",
		tostring(math.max(0, math.floor(preview.score))),
		{ x = 10, y = 20, width = scoreRect.width - 20, height = scoreRect.height - 24 },
		Tokens.Typography.title,
		Tokens.Colors.text,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)
	scoreValue.Font = Enum.Font.GothamBold
end

local function build(
	parent: Instance,
	report: Report,
	preview: Preview,
	t: Translate,
	track: Track,
	showTooltip: Tooltip,
	callbacks: Callbacks
)
	buildTopStatus(parent, report, preview, t)

	local ingredientLabelY = report.controls.raw1.y - 20
	local ingredientLabel = Primitives.label(
		parent,
		"hud.ingredients.label",
		t("hud.ingredients"),
		{ x = report.controls.raw1.x, y = ingredientLabelY, width = 300, height = 18 },
		Tokens.Typography.caption,
		Tokens.Colors.text,
		Tokens.Z.hud,
		nil,
		false
	)
	ingredientLabel.Font = Enum.Font.GothamBold
	for index = 1, 6 do
		local slot = preview.rawSlots[index]
		local item = report.controls[`raw{index}`]
		if slot ~= nil then
			Primitives.slot(
				parent,
				`hud.raw.{index}`,
				item,
				t(slot.labelKey),
				slot.count,
				slot.tone,
				Tokens.Z.hud,
				track,
				showTooltip
			)
		else
			Primitives.slot(
				parent,
				`hud.raw.{index}`,
				item,
				t("status.disabled"),
				0,
				"disabled",
				Tokens.Z.hud,
				track,
				showTooltip
			)
		end
	end

	Primitives.button(
		parent,
		"hud.control.inventory",
		report.controls.inventory,
		t("control.inventory"),
		t("tooltip.inventory"),
		"inventory",
		"neutral",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onModal("INVENTORY_RECIPE")
		end
	)
	Primitives.button(
		parent,
		"hud.control.compass",
		report.controls.compass,
		t("control.compass"),
		t("tooltip.compass"),
		"compass",
		"neutral",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onNotify("compass-preview", "toast.error.generic", "accent")
		end
	)
	Primitives.button(
		parent,
		"hud.control.settings",
		report.controls.settings,
		t("control.settings"),
		t("tooltip.settings"),
		"settings",
		"neutral",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onModal("SETTINGS")
		end
	)

	local activeDefinitions = {
		{
			control = "activeOne",
			index = 1,
			labelKey = "control.activeOne",
			tooltipKey = "tooltip.activeOne",
		},
		{
			control = "activeTwo",
			index = 2,
			labelKey = "control.activeTwo",
			tooltipKey = "tooltip.activeTwo",
		},
	}
	local disabledActiveCount = 0
	for _, definition in ipairs(activeDefinitions) do
		local activeSlot = preview.activeSlots[definition.index]
		local enabled = activeSlot ~= nil and activeSlot.enabled
		if not enabled then
			disabledActiveCount += 1
		end
		Primitives.button(
			parent,
			`hud.control.{definition.control}`,
			report.controls[definition.control],
			t(definition.labelKey),
			if enabled then t(activeSlot.labelKey) else t("recipe.slotEmpty"),
			"active",
			if enabled then activeSlot.tone else "neutral",
			enabled,
			Tokens.Z.hud,
			track,
			showTooltip,
			function()
				callbacks.onNotify(`active-{definition.index}`, "toast.error.generic", "danger")
			end
		)
	end

	Primitives.button(
		parent,
		"hud.control.interact",
		report.controls.interact,
		t("control.interact"),
		t("tooltip.interact"),
		"interact",
		"warning",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onNotify("interact-preview", "toast.error.generic", "warning")
		end
	)
	Primitives.button(
		parent,
		"hud.control.context",
		report.controls.context,
		t(preview.contextLabelKey),
		t(preview.contextTooltipKey),
		"context",
		if preview.phase == "PHASE_1" then "warning" else "accent",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onNotify("context-preview", "toast.error.generic", "warning")
		end
	)
	Primitives.button(
		parent,
		"hud.control.dash",
		report.controls.dash,
		t("control.dash"),
		t("tooltip.dash"),
		"dash",
		"accent",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onNotify("dash-preview", "toast.error.generic", "accent")
		end
	)
	Primitives.button(
		parent,
		"hud.control.attack",
		report.controls.attack,
		t("control.attack"),
		t("tooltip.attack"),
		"attack",
		"danger",
		true,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onNotify("attack-preview", "toast.error.generic", "danger")
		end
	)

	return {
		rawSlotCount = 6,
		activeSlotCount = 2,
		disabledActiveCount = disabledActiveCount,
		externalPurchaseCount = 0,
	}
end

return table.freeze({ build = build })
