--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Primitives = require(script.Parent.UiPrimitives)
local Tokens = require(script.Parent.DesignTokens)
local Types = require(script.Parent.AppTypes)
local Presentation = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)

type Rect = Types.Rect
type Preview = Types.Preview
type Report = {
	safeRect: Rect,
	controls: { [string]: Rect },
	regions: { [string]: Rect },
	mode: string,
}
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

	local phaseRect = table.clone(report.regions.phase)
	phaseRect.width =
		math.max(1, math.min(phaseRect.width, report.regions.score.x - phaseRect.x - 12))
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
		{
			x = 12,
			y = 20,
			width = phaseRect.width - 24,
			height = if report.mode == "compact-landscape" then 20 else phaseRect.height - 40,
		},
		if report.mode == "compact-landscape" then 24 else Tokens.Typography.display,
		Tokens.Colors.text,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Center,
		false
	)
	timer.Font = Enum.Font.GothamBold
	Primitives.label(
		phase,
		"hud.phase.detail",
		t(preview.phaseDetailKey or "phase.main"),
		{ x = 12, y = phaseRect.height - 16, width = phaseRect.width * 0.38, height = 12 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.hud + 1,
		nil,
		false
	)
	Primitives.label(
		phase,
		"hud.phase.objective",
		t(preview.objectiveKey or "objective.collect"),
		{
			x = phaseRect.width * 0.38,
			y = phaseRect.height - 16,
			width = phaseRect.width * 0.62 - 12,
			height = 12,
		},
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)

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
	local lifeStatus = if preview.combatLife == "ALIVE"
		then "status.ready"
		elseif preview.combatLife == "SPAWN_PROTECTED" then "status.safe"
		elseif preview.combatLife == "RESPAWNING" then "status.respawn"
		elseif preview.combatLife == "AFK_SUSPENDED" then "status.afk"
		else "status.phaseLocked"
	Primitives.label(
		score,
		"hud.score.life",
		t(lifeStatus),
		{ x = 10, y = scoreRect.height - 16, width = scoreRect.width - 20, height = 12 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)
end

local function workflowCopy(parent: Instance, id: string, copy: string, item: Rect)
	local backing = Primitives.frame(
		parent,
		`{id}.backing`,
		item,
		Tokens.Colors.surfaceQuiet,
		Tokens.Transparency.surface,
		Tokens.Z.hud,
		Tokens.Radii.small
	)
	Primitives.stroke(backing, Tokens.Colors.borderStrong, Tokens.Controls.borderStroke, 0.12)
	local label = Primitives.label(
		parent,
		id,
		copy,
		item,
		Tokens.Typography.caption,
		Tokens.Colors.text,
		Tokens.Z.hud + 1,
		nil,
		true
	)
	label.Font = Enum.Font.GothamBold
end

local function buildLaunchCard(parent: Instance, report: Report)
	local compact = report.mode == "compact-landscape"
	local width = math.min(if compact then 560 else 720, report.safeRect.width - 48)
	local height = if compact then 220 else 260
	local cardRect = {
		x = report.safeRect.x + (report.safeRect.width - width) / 2,
		y = report.safeRect.y + (report.safeRect.height - height) / 2,
		width = width,
		height = height,
	}
	local card = Primitives.frame(
		parent,
		"launch.live-card",
		cardRect,
		Tokens.Colors.surfaceQuiet,
		0.02,
		Tokens.Z.hud + 4,
		Tokens.Radii.large
	)
	-- Keep the launch promise centered when Studio's device simulator swaps cameras
	-- before the layout remount observes its new viewport.
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	Primitives.stroke(card, Tokens.Colors.borderStrong, 2, 0.04)

	local barWidth = width / #Presentation.Sectors
	for index, sector in ipairs(Presentation.Sectors) do
		Primitives.frame(
			card,
			`launch.sector-bar.{index}`,
			{ x = (index - 1) * barWidth, y = 0, width = barWidth, height = 12 },
			sector.Color,
			0,
			Tokens.Z.hud + 5,
			0
		)
	end

	local title = Primitives.label(
		card,
		"launch.title",
		Presentation.Launch.title,
		{ x = 32, y = 32, width = width - 64, height = if compact then 68 else 84 },
		if compact then 44 else 56,
		Tokens.Colors.text,
		Tokens.Z.hud + 5,
		Enum.TextXAlignment.Center,
		false
	)
	title.Font = Enum.Font.GothamBold
	local tagline = Primitives.label(
		card,
		"launch.tagline",
		Presentation.Launch.tagline,
		{ x = 32, y = if compact then 108 else 128, width = width - 64, height = 48 },
		if compact then Tokens.Typography.title else 24,
		Tokens.Colors.accent,
		Tokens.Z.hud + 5,
		Enum.TextXAlignment.Center,
		false
	)
	tagline.Font = Enum.Font.GothamBold
	Primitives.label(
		card,
		"launch.route",
		"TIDE  •  SUN  •  MOSS  •  EMBER",
		{ x = 32, y = if compact then 170 else 196, width = width - 64, height = 32 },
		Tokens.Typography.label,
		Tokens.Colors.text,
		Tokens.Z.hud + 5,
		Enum.TextXAlignment.Center,
		false
	)
	card:SetAttribute("ManifestKey", Presentation.Launch.manifestKey)
	card:SetAttribute("RenderMode", Presentation.Launch.renderMode)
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
	if preview.globalPhase == "WAITING_FOR_6" then
		buildLaunchCard(parent, report)
	end
	local profileBlocked = preview.participation == "PROFILE_LOADING"
		or preview.participation == "PROFILE_UNAVAILABLE"
	local inCombat = preview.combatLife == "ALIVE" or preview.combatLife == "SPAWN_PROTECTED"
	local transitionLocked = preview.interaction == "TRANSITION_LOCK"
	local phaseTwo = preview.globalPhase == "PHASE_2"
	local canMove = not profileBlocked
		and not transitionLocked
		and preview.combatLife ~= "RESPAWNING"
	local canOpenInventory = not profileBlocked and preview.participation ~= "NEXT_ROUND_WAIT"
	local gadgetStock = preview.gadgetStock or 0
	local utilityCooldown = preview.utilityCooldown or "status.phaseLocked"
	local gadgetCopyRect = report.regions.gadgetCopy
	workflowCopy(
		parent,
		"hud.workflow.gadget",
		`{t("hud.gadget")}: {t(preview.gadgetKey or "gadget.seal")} · {gadgetStock} · {t(
			preview.gadgetCooldown or "status.cooldownReady"
		)}`,
		gadgetCopyRect
	)
	local utilityCopyRect = report.regions.utilityCopy
	workflowCopy(
		parent,
		"hud.workflow.utility",
		`{t("hud.utility")}: {t(preview.utilityKey or "utility.free")} · {t(utilityCooldown)}`,
		utilityCopyRect
	)

	local ingredientLabel = Primitives.label(
		parent,
		"hud.ingredients.label",
		t("hud.ingredients"),
		report.regions.ingredientLabel,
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
		canOpenInventory,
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
		canOpenInventory,
		Tokens.Z.hud,
		track,
		showTooltip,
		function()
			callbacks.onModal("INVENTORY_RECIPE")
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
		not profileBlocked,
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
		local enabled = activeSlot ~= nil
			and activeSlot.enabled
			and phaseTwo
			and inCombat
			and not profileBlocked
			and not transitionLocked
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
		canMove,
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
		canMove,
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
		canMove,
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
		phaseTwo and inCombat and not profileBlocked,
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
