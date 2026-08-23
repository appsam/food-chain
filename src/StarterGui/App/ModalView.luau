--!strict

local Primitives = require(script.Parent.UiPrimitives)
local PurchasePresentation = require(script.Parent.PurchasePresentation)
local Tokens = require(script.Parent.DesignTokens)
local Types = require(script.Parent.AppTypes)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ExternalIds = require(ReplicatedStorage.Shared.Config.ExternalIds)

type Rect = Types.Rect
type Report = { regions: { [string]: Rect }, mode: string }
type Settings = Types.Settings
type SettingsPatch = Types.SettingsPatch
type Preview = Types.Preview
type OverlayId = Types.OverlayId
type Track = Types.TrackConnection
type Tooltip = Types.ShowTooltip
type Translate = Types.Translate
type Callbacks = Types.ModalCallbacks

local function clear(parent: Instance)
	for _, child in parent:GetChildren() do
		child:Destroy()
	end
end

local function titleKey(modal: OverlayId): string
	local keys = {
		SETTINGS = "modal.settings.title",
		INVENTORY_RECIPE = "modal.recipe.title",
		ACTIVE_REPLACE = "modal.replace.title",
		PROFILE_STATUS = "overlay.profile.title",
		RESULTS = "overlay.results.title",
		NEXT_ROUND_WAIT = "overlay.nextRound.title",
		RESPAWN = "overlay.respawn.title",
		AFK_WARNING = "overlay.afk.title",
		FULL_BAG_OFFER = "overlay.bag.title",
		CRAFT_PROGRESS = "overlay.craft.title",
		SHOP = "overlay.shop.title",
	}
	return keys[modal] or "copy.unavailable"
end

local function modalGeometry(report: Report, modal: OverlayId): Rect
	local available = report.regions.modal
	local compact = report.mode == "compact-landscape"
	local width = math.min(720, available.width)
	local preferredHeight = if modal == "INVENTORY_RECIPE"
		then if compact then 340 else 520
		elseif modal == "SETTINGS" then if compact then 340 else 420
		elseif modal == "SHOP" then if compact then 360 else 400
		elseif modal == "FULL_BAG_OFFER" or modal == "CRAFT_PROGRESS" then if compact
			then 280
			else 320
		else if compact then 280 else 300
	local height = math.min(preferredHeight, available.height)
	return {
		x = available.x + (available.width - width) / 2,
		y = available.y + (available.height - height) / 2,
		width = width,
		height = height,
	}
end

local function divider(parent: Instance, id: string, y: number, width: number)
	Primitives.frame(
		parent,
		id,
		{ x = 20, y = y, width = width - 40, height = 1 },
		Tokens.Colors.border,
		0.35,
		Tokens.Z.modal + 2,
		0
	)
end

local function renderInventory(
	surface: Frame,
	geometry: Rect,
	preview: Preview,
	t: Translate,
	compact: boolean
)
	Primitives.label(
		surface,
		"modal.recipe.subtitle",
		t("modal.recipe.subtitle"),
		{ x = 20, y = 58, width = geometry.width - 40, height = if compact then 36 else 42 },
		Tokens.Typography.body,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	local rawTop = if compact then 102 else 112
	Primitives.label(
		surface,
		"modal.recipe.raw.heading",
		t("modal.recipe.rawTab"),
		{ x = 20, y = rawTop, width = 180, height = 20 },
		Tokens.Typography.caption,
		Tokens.Colors.accent,
		Tokens.Z.modal + 2,
		nil,
		false
	)
	local cellGap = 8
	local cellWidth = math.floor((geometry.width - 40 - 5 * cellGap) / 6)
	for index = 1, 6 do
		local ingredient = preview.rawSlots[index]
		local x = 20 + (index - 1) * (cellWidth + cellGap)
		local cellHeight = if compact then 48 else 58
		local cell = Primitives.frame(
			surface,
			`modal.recipe.raw.{index}`,
			{ x = x, y = rawTop + 24, width = cellWidth, height = cellHeight },
			Tokens.Colors.surfaceQuiet,
			0.08,
			Tokens.Z.modal + 2,
			Tokens.Radii.small
		)
		local tone = if ingredient ~= nil
			then Primitives.toneColor(ingredient.tone)
			else Tokens.Colors.disabled
		Primitives.frame(
			cell,
			`modal.recipe.raw.{index}.tone`,
			{ x = 0, y = 0, width = 4, height = cellHeight },
			tone,
			0,
			Tokens.Z.modal + 3,
			Tokens.Radii.small
		)
		if ingredient ~= nil then
			Primitives.label(
				cell,
				`modal.recipe.raw.{index}.name`,
				t(ingredient.labelKey),
				{ x = 9, y = 4, width = cellWidth - 13, height = 30 },
				Tokens.Typography.caption,
				Tokens.Colors.text,
				Tokens.Z.modal + 3,
				nil,
				true
			)
			Primitives.label(
				cell,
				`modal.recipe.raw.{index}.count`,
				tostring(ingredient.count),
				{ x = 9, y = if compact then 28 else 36, width = cellWidth - 13, height = 16 },
				Tokens.Typography.caption,
				tone,
				Tokens.Z.modal + 3,
				Enum.TextXAlignment.Right,
				false
			)
		end
	end

	local recipeTop = rawTop + if compact then 82 else 100
	divider(surface, "modal.recipe.divider", recipeTop, geometry.width)
	Primitives.label(
		surface,
		"modal.recipe.known",
		t("modal.recipe.known"),
		{ x = 20, y = recipeTop + 10, width = 240, height = 20 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		false
	)
	local recipes = {
		{ key = "recipe.tidalRush", tone = "accent" },
		{ key = "recipe.emberGuard", tone = "danger" },
		{ key = "recipe.mossStep", tone = "success" },
	}
	local rowHeight = if compact then 37 else 58
	for index, recipe in ipairs(recipes) do
		local y = recipeTop + 34 + (index - 1) * rowHeight
		if y + rowHeight <= geometry.height - 18 then
			Primitives.frame(
				surface,
				`modal.recipe.row.{index}.tone`,
				{ x = 20, y = y + 8, width = 4, height = rowHeight - 16 },
				Primitives.toneColor(recipe.tone),
				0,
				Tokens.Z.modal + 2,
				2
			)
			local name = Primitives.label(
				surface,
				`modal.recipe.row.{index}.name`,
				t(recipe.key),
				{ x = 34, y = y, width = geometry.width * 0.42, height = rowHeight },
				Tokens.Typography.label,
				Tokens.Colors.text,
				Tokens.Z.modal + 2,
				nil,
				false
			)
			name.Font = Enum.Font.GothamBold
			Primitives.label(
				surface,
				`modal.recipe.row.{index}.requirement`,
				t("modal.recipe.requirement"),
				{
					x = geometry.width * 0.48,
					y = y,
					width = geometry.width * 0.2,
					height = rowHeight,
				},
				Tokens.Typography.caption,
				Tokens.Colors.textMuted,
				Tokens.Z.modal + 2,
				nil,
				false
			)
			Primitives.label(
				surface,
				`modal.recipe.row.{index}.ready`,
				t("modal.recipe.ready"),
				{
					x = geometry.width * 0.68,
					y = y,
					width = geometry.width * 0.28 - 20,
					height = rowHeight,
				},
				Tokens.Typography.caption,
				Tokens.Colors.success,
				Tokens.Z.modal + 2,
				Enum.TextXAlignment.Right,
				true
			)
		end
	end
end

local function renderReplacement(
	surface: Frame,
	geometry: Rect,
	preview: Preview,
	t: Translate,
	track: Track,
	showTooltip: Tooltip,
	close: () -> ()
)
	Primitives.label(
		surface,
		"modal.replace.body",
		t("modal.replace.body"),
		{ x = 20, y = 62, width = geometry.width - 40, height = 62 },
		Tokens.Typography.body,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	Primitives.label(
		surface,
		"modal.replace.new",
		t("modal.replace.new"),
		{ x = 20, y = 126, width = 180, height = 22 },
		Tokens.Typography.caption,
		Tokens.Colors.warning,
		Tokens.Z.modal + 2,
		nil,
		false
	)
	local buttonY = 156
	local gap = 12
	local buttonWidth = math.floor((geometry.width - 40 - 2 * gap) / 3)
	for index = 1, 2 do
		local activeSlot = preview.activeSlots[index]
		local labelKey = if activeSlot ~= nil then activeSlot.labelKey else "recipe.slotEmpty"
		local tone = if activeSlot ~= nil then activeSlot.tone else "neutral"
		Primitives.button(
			surface,
			`modal.replace.active.{index}`,
			{
				x = 20 + (index - 1) * (buttonWidth + gap),
				y = buttonY,
				width = buttonWidth,
				height = 64,
			},
			t(labelKey),
			t(if index == 1 then "tooltip.activeOne" else "tooltip.activeTwo"),
			"active",
			tone,
			true,
			Tokens.Z.modal + 2,
			track,
			showTooltip,
			close
		)
	end
	Primitives.button(
		surface,
		"modal.replace.discard",
		{ x = 20 + 2 * (buttonWidth + gap), y = buttonY, width = buttonWidth, height = 64 },
		t("modal.replace.discard"),
		t("modal.replace.discard"),
		"close",
		"danger",
		true,
		Tokens.Z.modal + 2,
		track,
		showTooltip,
		close
	)
end

local function settingRow(
	surface: Frame,
	id: string,
	y: number,
	width: number,
	title: string,
	body: string,
	stateCopy: string,
	enabled: boolean,
	track: Track,
	showTooltip: Tooltip,
	onActivated: () -> ()
)
	Primitives.label(
		surface,
		`{id}.title`,
		title,
		{ x = 20, y = y, width = width - 170, height = 24 },
		Tokens.Typography.label,
		Tokens.Colors.text,
		Tokens.Z.modal + 2,
		nil,
		false
	).Font =
		Enum.Font.GothamBold
	Primitives.label(
		surface,
		`{id}.body`,
		body,
		{ x = 20, y = y + 24, width = width - 170, height = 38 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	Primitives.button(
		surface,
		`{id}.toggle`,
		{ x = width - 130, y = y + 8, width = 110, height = 48 },
		stateCopy,
		stateCopy,
		"context",
		if enabled then "success" else "neutral",
		true,
		Tokens.Z.modal + 2,
		track,
		showTooltip,
		onActivated
	)
	divider(surface, `{id}.divider`, y + 68, width)
end

local function renderSettings(
	surface: Frame,
	geometry: Rect,
	settings: Settings,
	t: Translate,
	track: Track,
	showTooltip: Tooltip,
	onSettings: (SettingsPatch) -> ()
)
	Primitives.label(
		surface,
		"modal.settings.subtitle",
		t("modal.settings.subtitle"),
		{ x = 20, y = 58, width = geometry.width - 40, height = 34 },
		Tokens.Typography.body,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	settingRow(
		surface,
		"modal.settings.motion",
		100,
		geometry.width,
		t("settings.reducedMotion"),
		t("settings.reducedMotion.body"),
		t(if settings.reducedMotion then "settings.on" else "settings.off"),
		settings.reducedMotion,
		track,
		showTooltip,
		function()
			onSettings({ reducedMotion = not settings.reducedMotion })
		end
	)
	settingRow(
		surface,
		"modal.settings.color",
		174,
		geometry.width,
		t("settings.colorAssist"),
		t("settings.colorAssist.body"),
		t(if settings.colorAssist then "settings.on" else "settings.off"),
		settings.colorAssist,
		track,
		showTooltip,
		function()
			onSettings({ colorAssist = not settings.colorAssist })
		end
	)
	local scaleY = 252
	Primitives.label(
		surface,
		"modal.settings.scale.title",
		t("settings.textScale"),
		{ x = 20, y = scaleY, width = geometry.width - 40, height = 24 },
		Tokens.Typography.label,
		Tokens.Colors.text,
		Tokens.Z.modal + 2,
		nil,
		false
	).Font =
		Enum.Font.GothamBold
	Primitives.label(
		surface,
		"modal.settings.scale.body",
		t("settings.textScale.body"),
		{ x = 20, y = scaleY + 24, width = geometry.width - 40, height = 34 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	local choices = {
		{ key = "settings.textSmall", value = Tokens.TextScale.min },
		{ key = "settings.textDefault", value = Tokens.TextScale.default },
		{ key = "settings.textLarge", value = Tokens.TextScale.max },
	}
	local gap = 8
	local buttonWidth = math.floor((geometry.width - 40 - 2 * gap) / 3)
	for index, choice in ipairs(choices) do
		local selected = math.abs(settings.textScale - choice.value) < 0.01
		Primitives.button(
			surface,
			`modal.settings.scale.{index}`,
			{
				x = 20 + (index - 1) * (buttonWidth + gap),
				y = scaleY + 62,
				width = buttonWidth,
				height = 48,
			},
			t(choice.key),
			t("settings.textScale"),
			"context",
			if selected then "accent" else "neutral",
			true,
			Tokens.Z.modal + 2,
			track,
			showTooltip,
			function()
				onSettings({ textScale = choice.value })
			end
		)
	end
end

local function renderWorkflow(
	surface: Frame,
	geometry: Rect,
	modal: OverlayId,
	preview: Preview,
	t: Translate,
	track: Track,
	showTooltip: Tooltip,
	callbacks: Callbacks,
	compact: boolean
)
	local bodyKey = if modal == "PROFILE_STATUS"
		then if preview.participation == "PROFILE_UNAVAILABLE"
			then "overlay.profile.retry"
			else "overlay.profile.loading"
		elseif modal == "RESULTS" then "overlay.results.body"
		elseif modal == "NEXT_ROUND_WAIT" then "overlay.nextRound.body"
		elseif modal == "RESPAWN" then "overlay.respawn.body"
		elseif modal == "AFK_WARNING" then "overlay.afk.body"
		elseif modal == "FULL_BAG_OFFER" then "overlay.bag.body"
		elseif modal == "CRAFT_PROGRESS" then "overlay.craft.body"
		else "overlay.shop.body"
	Primitives.label(
		surface,
		`modal.{string.lower(modal)}.body`,
		t(bodyKey),
		{ x = 20, y = 62, width = geometry.width - 40, height = if compact then 52 else 68 },
		Tokens.Typography.body,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)

	local statusKey = if modal == "PROFILE_STATUS"
		then if preview.participation == "PROFILE_UNAVAILABLE"
			then "status.retry"
			else "status.loading"
		elseif modal == "RESULTS" then "result.confirmed"
		elseif modal == "RESPAWN" then "status.respawn"
		elseif modal == "AFK_WARNING" then "status.afk"
		elseif modal == "CRAFT_PROGRESS" then "status.contested"
		elseif modal == "SHOP" then "status.available"
		else "status.waiting"
	Primitives.label(
		surface,
		`modal.{string.lower(modal)}.status`,
		t(statusKey),
		{ x = 20, y = if compact then 122 else 138, width = geometry.width - 40, height = 24 },
		Tokens.Typography.label,
		if modal == "PROFILE_STATUS" or modal == "RESPAWN"
			then Tokens.Colors.warning
			else Tokens.Colors.accent,
		Tokens.Z.modal + 2,
		nil,
		false
	)

	if modal == "PROFILE_STATUS" and preview.participation == "PROFILE_UNAVAILABLE" then
		local retry = callbacks.retry
		if retry ~= nil then
			Primitives.button(
				surface,
				"modal.profile.retry",
				{ x = 20, y = if compact then 162 else 178, width = 140, height = 48 },
				t("control.retry"),
				t("tooltip.retry"),
				"context",
				"warning",
				true,
				Tokens.Z.modal + 2,
				track,
				showTooltip,
				retry
			)
		end
	elseif modal == "RESULTS" then
		Primitives.label(
			surface,
			"modal.results.score",
			`{t("hud.score")}: {math.max(0, math.floor(preview.score))}`,
			{ x = 20, y = if compact then 162 else 178, width = geometry.width - 40, height = 28 },
			Tokens.Typography.title,
			Tokens.Colors.text,
			Tokens.Z.modal + 2,
			nil,
			false
		)
	elseif modal == "CRAFT_PROGRESS" then
		local progress = math.clamp(preview.craftProgress or 0.5, 0, 1)
		Primitives.frame(
			surface,
			"modal.craft.track",
			{ x = 20, y = if compact then 162 else 178, width = geometry.width - 40, height = 8 },
			Tokens.Colors.border,
			0.2,
			Tokens.Z.modal + 2,
			2
		)
		Primitives.frame(surface, "modal.craft.progress", {
			x = 20,
			y = if compact then 162 else 178,
			width = (geometry.width - 40) * progress,
			height = 8,
		}, Tokens.Colors.accent, 0, Tokens.Z.modal + 3, 2)
		Primitives.button(
			surface,
			"modal.craft.cancel",
			{ x = 20, y = if compact then 190 else 210, width = 120, height = 48 },
			t("control.cancel"),
			t("tooltip.cancel"),
			"close",
			"warning",
			true,
			Tokens.Z.modal + 2,
			track,
			showTooltip,
			callbacks.close
		)
	elseif modal == "FULL_BAG_OFFER" then
		Primitives.label(
			surface,
			"modal.bag.expiry",
			t("overlay.bag.expiry"),
			{ x = 20, y = if compact then 162 else 178, width = geometry.width - 40, height = 24 },
			Tokens.Typography.caption,
			Tokens.Colors.warning,
			Tokens.Z.modal + 2,
			nil,
			false
		)
	end
end

local function renderPurchaseRows(
	surface: Frame,
	geometry: Rect,
	rows: { PurchasePresentation.Row },
	t: Translate,
	compact: boolean,
	track: Track,
	showTooltip: Tooltip,
	callbacks: Callbacks
)
	local function reasonCopy(reason: string): string
		local keys = {
			COMMERCE_SAFETY_UNAVAILABLE = "purchase.reason.safetyUnavailable",
			COMMERCE_HEADROOM_LOW = "purchase.reason.headroomLow",
			GADGET_COOLDOWN_ACTIVE = "purchase.reason.cooldownActive",
			STOCK_AVAILABLE_NEXT_INTERMISSION = "purchase.nextIntermission",
			PROMPT_TRANSPORT_UNAVAILABLE = "purchase.reason.promptUnavailable",
		}
		return t(keys[reason] or "purchase.reason.promptUnavailable")
	end
	Primitives.label(
		surface,
		"modal.shop.body",
		t("overlay.shop.body"),
		{ x = 20, y = 60, width = geometry.width - 40, height = 34 },
		Tokens.Typography.caption,
		Tokens.Colors.textMuted,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	local rowHeight = if compact then 62 else 68
	for index, row in ipairs(rows) do
		local y = 100 + (index - 1) * rowHeight
		local card = Primitives.frame(
			surface,
			row.id,
			{ x = 20, y = y, width = geometry.width - 40, height = rowHeight - 6 },
			Tokens.Colors.surfaceQuiet,
			Tokens.Transparency.quiet,
			Tokens.Z.modal + 2,
			Tokens.Radii.small
		)
		card:SetAttribute("ProductId", row.productId)
		card:SetAttribute("Availability", row.availability)
		card:SetAttribute("Usable", row.usable)
		card:SetAttribute("ActionEnabled", row.action.enabled)
		card:SetAttribute("ActionReason", row.action.reason)
		Primitives.label(
			card,
			`{row.id}.name`,
			t(row.labelKey),
			{ x = 10, y = 4, width = geometry.width * 0.42, height = 22 },
			Tokens.Typography.label,
			Tokens.Colors.text,
			Tokens.Z.modal + 3,
			nil,
			false
		)
		Primitives.label(
			card,
			`{row.id}.stock`,
			`{t("purchase.stock")}: {row.stock}`,
			{ x = 10, y = 28, width = geometry.width * 0.42, height = 18 },
			Tokens.Typography.caption,
			if row.usable then Tokens.Colors.success else Tokens.Colors.warning,
			Tokens.Z.modal + 3,
			nil,
			false
		)
		Primitives.label(
			card,
			`{row.id}.availability`,
			if row.availability == "NOW" then t("purchase.now") else t("purchase.nextIntermission"),
			{ x = geometry.width * 0.44, y = 4, width = geometry.width * 0.29, height = 22 },
			Tokens.Typography.caption,
			if row.usable then Tokens.Colors.success else Tokens.Colors.warning,
			Tokens.Z.modal + 3,
			Enum.TextXAlignment.Right,
			true
		)
		local prompt = callbacks.purchasePrompt
		local enabled = row.action.enabled and prompt ~= nil
		local reason = if enabled
			then row.action.reason
			else if row.action.enabled
				then "PROMPT_TRANSPORT_UNAVAILABLE"
				else row.action.reason
		local action = Primitives.button(
			card,
			row.actionId,
			{ x = geometry.width - 170, y = 4, width = 120, height = 48 },
			if enabled then `{t("purchase.buy")} {row.price} R$` else reasonCopy(reason),
			reasonCopy(reason),
			"context",
			if enabled then "accent" else "disabled",
			enabled,
			Tokens.Z.modal + 3,
			track,
			showTooltip,
			function()
				if prompt ~= nil then
					prompt(row.productId)
				end
			end
		)
		action:SetAttribute("ActionReason", reason)
	end
end

local function renderShop(
	surface: Frame,
	geometry: Rect,
	preview: Preview,
	t: Translate,
	compact: boolean,
	track: Track,
	showTooltip: Tooltip,
	callbacks: Callbacks
)
	local rows = PurchasePresentation.resolve(ExternalIds.Products, preview.purchase)
	if #rows == 0 then
		Primitives.label(
			surface,
			"modal.shop.disabled",
			t("status.phaseLocked"),
			{ x = 20, y = if compact then 94 else 108, width = geometry.width - 40, height = 24 },
			Tokens.Typography.caption,
			Tokens.Colors.textMuted,
			Tokens.Z.modal + 2,
			nil,
			false
		)
		return
	end
	renderPurchaseRows(surface, geometry, rows, t, compact, track, showTooltip, callbacks)
end

local function render(
	parent: Frame,
	report: Report,
	modal: OverlayId?,
	preview: Preview,
	settings: Settings,
	t: Translate,
	track: Track,
	showTooltip: Tooltip,
	callbacks: Callbacks
)
	clear(parent)
	parent.Visible = modal ~= nil
	if modal == nil then
		return
	end

	local scrim = Instance.new("Frame")
	Primitives.stable(scrim, "modal.scrim")
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.BackgroundColor3 = Tokens.Colors.scrim
	scrim.BackgroundTransparency = Tokens.Transparency.scrim
	scrim.BorderSizePixel = 0
	scrim.ZIndex = Tokens.Z.modalScrim
	scrim.Parent = parent

	local geometry = modalGeometry(report, modal)
	local surface = Primitives.frame(
		parent,
		"modal.surface",
		geometry,
		Tokens.Colors.surface,
		0,
		Tokens.Z.modal,
		Tokens.Radii.large
	)
	Primitives.stroke(surface, Tokens.Colors.borderStrong, Tokens.Controls.borderStroke, 0.05)
	Primitives.frame(
		surface,
		"modal.accent",
		{ x = 0, y = 0, width = 5, height = geometry.height },
		if modal == "ACTIVE_REPLACE" then Tokens.Colors.warning else Tokens.Colors.accent,
		0,
		Tokens.Z.modal + 1,
		Tokens.Radii.large
	)
	local heading = Primitives.label(
		surface,
		"modal.title",
		t(titleKey(modal)),
		{ x = 20, y = 12, width = geometry.width - 92, height = 38 },
		Tokens.Typography.title,
		Tokens.Colors.text,
		Tokens.Z.modal + 2,
		nil,
		true
	)
	heading.Font = Enum.Font.GothamBold
	Primitives.button(
		surface,
		"modal.close",
		{ x = geometry.width - 60, y = 10, width = 48, height = 48 },
		t("modal.close"),
		t("modal.close"),
		"close",
		"neutral",
		true,
		Tokens.Z.modal + 2,
		track,
		showTooltip,
		callbacks.close
	)

	local compact = report.mode == "compact-landscape"
	if modal == "INVENTORY_RECIPE" then
		renderInventory(surface, geometry, preview, t, compact)
	elseif modal == "ACTIVE_REPLACE" then
		renderReplacement(surface, geometry, preview, t, track, showTooltip, callbacks.close)
	elseif modal == "SETTINGS" then
		renderSettings(surface, geometry, settings, t, track, showTooltip, callbacks.settings)
	elseif modal == "SHOP" then
		renderShop(surface, geometry, preview, t, compact, track, showTooltip, callbacks)
	else
		renderWorkflow(surface, geometry, modal, preview, t, track, showTooltip, callbacks, compact)
	end
end

return table.freeze({
	render = render,
	renderPurchaseRows = renderPurchaseRows,
})
