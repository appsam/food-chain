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
	renderOffset: Vector2?,
}
type Track = Types.TrackConnection
type Tooltip = Types.ShowTooltip
type Translate = Types.Translate
type Callbacks = Types.HudCallbacks

local function shiftedRect(item: Rect, offset: Vector2): Rect
	return {
		x = item.x + offset.X,
		y = item.y + offset.Y,
		width = item.width,
		height = item.height,
	}
end

local function renderOffset(parent: Instance, mode: string): Vector2
	if mode ~= "compact-landscape" or not parent:IsA("GuiObject") then
		return Vector2.zero
	end
	local absolute = parent.AbsolutePosition
	local x = math.max(0, -absolute.X)
	local y = math.max(0, -absolute.Y)
	if x == 0 and y == 0 then
		x = math.max(0, -parent.Position.X.Offset)
		y = math.max(0, -parent.Position.Y.Offset)
	end
	return Vector2.new(x, y)
end

local function renderReport(report: Report, offset: Vector2): Report
	if offset == Vector2.zero then
		return report
	end
	local controls: { [string]: Rect } = {}
	for id, item in pairs(report.controls) do
		controls[id] = shiftedRect(item, offset)
	end
	local regions: { [string]: Rect } = {}
	for id, item in pairs(report.regions) do
		regions[id] = shiftedRect(item, offset)
	end
	return {
		safeRect = shiftedRect(report.safeRect, offset),
		controls = controls,
		regions = regions,
		mode = report.mode,
		renderOffset = offset,
	}
end

local function rootTooltip(showTooltip: Tooltip, offset: Vector2): Tooltip
	if offset == Vector2.zero then
		return showTooltip
	end
	local rootOffset = Vector2.new(-offset.X, -offset.Y)
	return function(visible: boolean, copy: string, anchor: Rect)
		showTooltip(visible, copy, shiftedRect(anchor, rootOffset))
	end
end

local function panel(parent: Instance, id: string, item: Rect, tone: string?): Frame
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
	if tone ~= nil then
		Primitives.frame(
			value,
			`{id}.tone`,
			{ x = 8, y = 0, width = math.max(1, item.width - 16), height = 3 },
			Primitives.toneColor(tone),
			0.06,
			Tokens.Z.hud + 1,
			1
		)
	end
	return value
end

local function buildTopStatus(parent: Instance, report: Report, preview: Preview, t: Translate)
	local healthRect = report.regions.health
	local ratio = math.clamp(preview.health / math.max(1, preview.maxHealth), 0, 1)
	local healthToneName = if ratio > 0.5
		then "success"
		elseif ratio > 0.25 then "warning"
		else "danger"
	local healthTone = Primitives.toneColor(healthToneName)
	local health = panel(parent, "hud.health", healthRect, healthToneName)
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
		if ratio <= 0.25 then healthTone else Tokens.Colors.text,
		Tokens.Z.hud + 1,
		nil,
		false
	)
	valueLabel.Font = Enum.Font.GothamBold
	local barWidth = math.max(1, healthRect.width - 24)
	Primitives.frame(
		health,
		"hud.health.track",
		{ x = 12, y = healthRect.height - 13, width = barWidth, height = 7 },
		Tokens.Colors.border,
		0.3,
		Tokens.Z.hud + 1,
		3
	)
	Primitives.frame(
		health,
		"hud.health.fill",
		{ x = 12, y = healthRect.height - 13, width = math.max(3, barWidth * ratio), height = 7 },
		healthTone,
		0,
		Tokens.Z.hud + 2,
		3
	)

	local phaseRect = table.clone(report.regions.phase)
	phaseRect.width =
		math.max(1, math.min(phaseRect.width, report.regions.score.x - phaseRect.x - 12))
	local phaseToneName = if preview.globalPhase == "PHASE_2"
		then "danger"
		elseif
			preview.globalPhase == "INTERMISSION" or preview.globalPhase == "WAITING_FOR_6"
		then "warning"
		else "accent"
	local phaseTone = Primitives.toneColor(phaseToneName)
	local phase = panel(parent, "hud.phase", phaseRect, phaseToneName)
	local phaseLabel = Primitives.label(
		phase,
		"hud.phase.label",
		t(preview.phaseKey),
		{ x = 12, y = 5, width = phaseRect.width * 0.5 - 12, height = 18 },
		Tokens.Typography.caption,
		phaseTone,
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
	local objective = Primitives.label(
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
		phaseTone,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)
	objective.Font = Enum.Font.GothamBold

	local scoreRect = report.regions.score
	local phaseTwo = preview.globalPhase == "PHASE_2"
	local score = panel(parent, "hud.score", scoreRect, if phaseTwo then "danger" else nil)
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
		if phaseTwo then Tokens.Colors.warning else Tokens.Colors.text,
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
		if preview.combatLife == "ALIVE"
			then Tokens.Colors.success
			elseif preview.combatLife == "RESPAWNING" then Tokens.Colors.warning
			else Tokens.Colors.textMuted,
		Tokens.Z.hud + 1,
		Enum.TextXAlignment.Right,
		false
	)
end

local function workflowCopy(
	parent: Instance,
	id: string,
	copy: string,
	item: Rect,
	tone: string,
	emphasized: boolean
)
	local toneColor = Primitives.toneColor(tone)
	local backing = Primitives.frame(
		parent,
		`{id}.backing`,
		item,
		Tokens.Colors.surfaceQuiet,
		Tokens.Transparency.surface,
		Tokens.Z.hud,
		Tokens.Radii.small
	)
	Primitives.stroke(
		backing,
		if emphasized then toneColor else Tokens.Colors.border,
		Tokens.Controls.borderStroke,
		if emphasized then 0.12 else 0.5
	)
	Primitives.frame(
		backing,
		`{id}.tone`,
		{ x = 0, y = 5, width = 3, height = math.max(1, item.height - 10) },
		toneColor,
		if emphasized then 0.08 else 0.55,
		Tokens.Z.hud + 1,
		1
	)
	local label = Primitives.label(
		parent,
		id,
		copy,
		item,
		Tokens.Typography.caption,
		if emphasized then Tokens.Colors.text else Tokens.Colors.textMuted,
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
	local offset = report.renderOffset or Vector2.zero
	if offset ~= Vector2.zero then
		card.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
	end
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
	local offset = renderOffset(parent, report.mode)
	report = renderReport(report, offset)
	showTooltip = rootTooltip(showTooltip, offset)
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
		gadgetCopyRect,
		"warning",
		not phaseTwo
	)
	local utilityCopyRect = report.regions.utilityCopy
	workflowCopy(
		parent,
		"hud.workflow.utility",
		`{t("hud.utility")}: {t(preview.utilityKey or "utility.free")} · {t(utilityCooldown)}`,
		utilityCopyRect,
		"accent",
		phaseTwo
	)

	local ingredientLabel = Primitives.label(
		parent,
		"hud.ingredients.label",
		t("hud.ingredients"),
		report.regions.ingredientLabel,
		Tokens.Typography.caption,
		if phaseTwo then Tokens.Colors.textMuted else Tokens.Colors.accent,
		Tokens.Z.hud,
		nil,
		false
	)
	ingredientLabel.Font = Enum.Font.GothamBold
	local collectedSlots = 0
	for index = 1, 6 do
		local slot = preview.rawSlots[index]
		if slot ~= nil and slot.count > 0 then
			collectedSlots += 1
		end
	end
	Primitives.label(
		parent,
		"hud.ingredients.progress.value",
		`{collectedSlots} / 6`,
		report.regions.ingredientLabel,
		Tokens.Typography.caption,
		if phaseTwo then Tokens.Colors.textMuted else Tokens.Colors.accent,
		Tokens.Z.hud,
		Enum.TextXAlignment.Right,
		false
	).Font =
		Enum.Font.GothamBold
	local ingredientTrack = report.regions.ingredientRail
	Primitives.frame(parent, "hud.ingredients.progress.track", {
		x = ingredientTrack.x,
		y = ingredientTrack.y - 5,
		width = ingredientTrack.width,
		height = 3,
	}, Tokens.Colors.border, 0.46, Tokens.Z.hud, 1)
	Primitives.frame(
		parent,
		"hud.ingredients.progress.fill",
		{
			x = ingredientTrack.x,
			y = ingredientTrack.y - 5,
			width = math.max(3, ingredientTrack.width * collectedSlots / 6),
			height = 3,
		},
		if phaseTwo then Tokens.Colors.disabled else Tokens.Colors.accent,
		if phaseTwo then 0.55 else 0.05,
		Tokens.Z.hud + 1,
		1
	)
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
				showTooltip,
				if phaseTwo then "muted" else "collection"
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
				showTooltip,
				if phaseTwo then "muted" else "collection"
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
			end,
			if enabled then "ability" else nil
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
		end,
		if not phaseTwo then "objective" else nil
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
		end,
		if preview.phase == "PHASE_1" then "objective" else nil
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
		end,
		if phaseTwo and canMove then "ability" else nil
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
		end,
		if phaseTwo and inCombat and not profileBlocked then "combat" else nil
	)

	return {
		rawSlotCount = 6,
		activeSlotCount = 2,
		disabledActiveCount = disabledActiveCount,
		externalPurchaseCount = 0,
	}
end

return table.freeze({ build = build })
