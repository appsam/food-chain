--!strict

local HudView = require(script.Parent.HudView)
local Localization = require(script.Parent.Localization)
local ModalView = require(script.Parent.ModalView)
local Primitives = require(script.Parent.UiPrimitives)
local Tokens = require(script.Parent.DesignTokens)
local Types = require(script.Parent.AppTypes)

type Rect = Types.Rect
type Report = {
	safeRect: Rect,
	controls: { [string]: Rect },
	regions: { [string]: Rect },
	mode: string,
	fingerprint: string,
}
type Settings = Types.Settings
type Track = Types.TrackConnection
type Callbacks = Types.AppCallbacks
type OverlayId = Types.OverlayId
type Tone = Types.Tone
export type Preview = Types.Preview
export type HudSnapshot = {
	rawSlotCount: number,
	activeSlotCount: number,
	disabledActiveCount: number,
	externalPurchaseCount: number,
}
export type TextMetric = {
	id: string,
	text: string,
	x: number,
	y: number,
	width: number,
	height: number,
	textWidth: number,
	textHeight: number,
	fits: boolean,
}
export type View = {
	root: Frame,
	hudSnapshot: HudSnapshot,
	applySettings: (Settings) -> (),
	renderModal: (OverlayId?, Settings) -> (),
	renderToast: (string?, Tone?, Settings) -> (),
	textMetrics: () -> { TextMetric },
	getCurrentModal: () -> OverlayId?,
}

local function fullFrame(parent: Instance, id: string, zIndex: number): Frame
	local value = Instance.new("Frame")
	Primitives.stable(value, id)
	value.Size = UDim2.fromScale(1, 1)
	value.BackgroundTransparency = 1
	value.BorderSizePixel = 0
	value.ZIndex = zIndex
	value.Parent = parent
	return value
end

local function clear(parent: Instance)
	for _, child in parent:GetChildren() do
		child:Destroy()
	end
end

local function initialModal(preview: Preview): OverlayId?
	if preview.modal ~= nil then
		return preview.modal
	end
	if
		preview.participation == "PROFILE_LOADING"
		or preview.participation == "PROFILE_UNAVAILABLE"
	then
		return "PROFILE_STATUS"
	end
	if preview.globalPhase == "RESULTS" then
		return "RESULTS"
	end
	if preview.participation == "NEXT_ROUND_WAIT" then
		return "NEXT_ROUND_WAIT"
	end
	if preview.combatLife == "RESPAWNING" or preview.combatLife == "AFK_SUSPENDED" then
		return "RESPAWN"
	end
	if preview.interaction == "PENDING_CHOICE" then
		return "ACTIVE_REPLACE"
	end
	if preview.interaction == "CRAFT_CHANNEL" then
		return "CRAFT_PROGRESS"
	end
	return nil
end

local function build(
	screenGui: ScreenGui,
	report: Report,
	preview: Preview,
	locale: string,
	overrides: { [string]: string }?,
	settings: Settings,
	track: Track,
	callbacks: Callbacks
): View
	local function t(key: string): string
		return Localization.translate(locale, key, overrides)
	end

	local root = fullFrame(screenGui, "app.root", Tokens.Z.background)
	root:SetAttribute("OwnedRoot", true)
	root:SetAttribute("LayoutMode", report.mode)
	root:SetAttribute("LayoutFingerprint", report.fingerprint)
	local hudHost = fullFrame(root, "app.hud-host", Tokens.Z.hud)
	local modalHost = fullFrame(root, "app.modal-host", Tokens.Z.modalScrim)
	modalHost.Visible = false

	local notification = report.regions.notification
	local toastHost = Primitives.frame(
		root,
		"app.toast-host",
		notification,
		Tokens.Colors.surface,
		1,
		Tokens.Z.toast,
		Tokens.Radii.medium
	)
	toastHost.Visible = false

	local tooltipWidth = math.min(360, report.safeRect.width - 24)
	local tooltipHost = Primitives.frame(root, "app.tooltip-host", {
		x = report.safeRect.x + (report.safeRect.width - tooltipWidth) / 2,
		y = report.safeRect.y + report.safeRect.height - 124,
		width = tooltipWidth,
		height = 40,
	}, Tokens.Colors.surfaceRaised, 0, Tokens.Z.tooltip, Tokens.Radii.small)
	Primitives.stroke(tooltipHost, Tokens.Colors.borderStrong, 1, 0.1)
	tooltipHost.Visible = false
	local tooltipText = Primitives.label(
		tooltipHost,
		"app.tooltip.text",
		"",
		{ x = 12, y = 0, width = tooltipWidth - 24, height = 40 },
		Tokens.Typography.label,
		Tokens.Colors.text,
		Tokens.Z.tooltip + 1,
		Enum.TextXAlignment.Center,
		true
	)

	local function showTooltip(visible: boolean, copy: string, anchor: Rect)
		tooltipHost.Visible = visible
		tooltipText.Text = copy
		if visible then
			local safeRight = report.safeRect.x + report.safeRect.width
			local x = math.clamp(
				anchor.x + anchor.width / 2 - tooltipWidth / 2,
				report.safeRect.x,
				safeRight - tooltipWidth
			)
			local y = anchor.y - 46
			if y < report.safeRect.y then
				y = anchor.y + anchor.height + 6
			end
			tooltipHost.Position = UDim2.fromOffset(x, y)
		end
	end

	local hudSnapshot = HudView.build(hudHost, report, preview, t, track, showTooltip, {
		onModal = function(modal: OverlayId)
			callbacks.onModal(modal)
		end,
		onNotify = callbacks.onNotify,
	})

	local function applySettings(nextSettings: Settings)
		root:SetAttribute("ReducedMotion", nextSettings.reducedMotion)
		root:SetAttribute("ColorAssist", nextSettings.colorAssist)
		root:SetAttribute("TextScale", nextSettings.textScale)
		for _, descendant in root:GetDescendants() do
			if descendant:IsA("TextLabel") or descendant:IsA("TextButton") then
				local base = descendant:GetAttribute("BaseTextSize")
				if type(base) == "number" then
					descendant.TextSize =
						math.max(10, math.floor(base * nextSettings.textScale + 0.5))
				end
			end
		end
	end

	local currentModal: OverlayId? = nil
	local function renderModal(modal: OverlayId?, nextSettings: Settings)
		currentModal = modal
		ModalView.render(modalHost, report, modal, preview, nextSettings, t, track, showTooltip, {
			close = function()
				callbacks.onModal(nil)
			end,
			settings = callbacks.onSettings,
			retry = callbacks.onProfileRetry,
			purchasePrompt = callbacks.onPurchasePrompt,
		})
		applySettings(nextSettings)
	end

	local function renderToast(key: string?, tone: Tone?, nextSettings: Settings)
		clear(toastHost)
		toastHost.Visible = key ~= nil
		if key == nil then
			return
		end
		local width = notification.width
		local height = notification.height
		local surface = Primitives.frame(
			toastHost,
			"toast.surface",
			{ x = 0, y = 0, width = width, height = height },
			Tokens.Colors.surfaceRaised,
			0,
			Tokens.Z.toast,
			Tokens.Radii.medium
		)
		Primitives.stroke(surface, Tokens.Colors.borderStrong, 1, 0.08)
		Primitives.frame(
			surface,
			"toast.tone",
			{ x = 0, y = 0, width = 5, height = height },
			Primitives.toneColor(tone or "danger"),
			0,
			Tokens.Z.toast + 1,
			Tokens.Radii.medium
		)
		local toastText = Primitives.label(
			surface,
			"toast.text",
			t(key),
			{ x = 18, y = 4, width = width - 32, height = height - 8 },
			Tokens.Typography.label,
			Tokens.Colors.text,
			Tokens.Z.toast + 2,
			nil,
			true
		)
		toastText.TextYAlignment = Enum.TextYAlignment.Center
		applySettings(nextSettings)
	end

	local function textMetrics(): { TextMetric }
		local metrics: { TextMetric } = {}
		for _, descendant in root:GetDescendants() do
			if descendant:IsA("TextLabel") and descendant.Visible then
				local stableId = descendant:GetAttribute("StableId")
				if type(stableId) == "string" then
					table.insert(metrics, {
						id = stableId,
						text = descendant.Text,
						x = descendant.AbsolutePosition.X,
						y = descendant.AbsolutePosition.Y,
						width = descendant.AbsoluteSize.X,
						height = descendant.AbsoluteSize.Y,
						textWidth = descendant.TextBounds.X,
						textHeight = descendant.TextBounds.Y,
						fits = descendant.TextFits,
					})
				end
			end
		end
		table.sort(metrics, function(first, second)
			return tostring(first.id) < tostring(second.id)
		end)
		return metrics
	end

	applySettings(settings)
	renderModal(initialModal(preview), settings)
	if preview.toastKey ~= nil then
		renderToast(preview.toastKey, "warning", settings)
	end

	return {
		root = root,
		hudSnapshot = hudSnapshot,
		applySettings = applySettings,
		renderModal = renderModal,
		renderToast = renderToast,
		textMetrics = textMetrics,
		getCurrentModal = function(): OverlayId?
			return currentModal
		end,
	}
end

return table.freeze({ build = build })
