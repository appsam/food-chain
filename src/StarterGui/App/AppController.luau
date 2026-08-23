--!strict

local AppView = require(script.Parent.AppView)
local Layout = require(script.Parent.Layout)
local Localization = require(script.Parent.Localization)
local OverlayConfig = require(script.Parent.OverlayConfig)
local PreviewState = require(script.Parent.PreviewState)
local Primitives = require(script.Parent.UiPrimitives)
local Tokens = require(script.Parent.DesignTokens)
local Topology = require(script.Parent.Topology)
local Types = require(script.Parent.AppTypes)

type Insets = Types.Insets
type Settings = Types.Settings
type SettingsPatch = Types.SettingsPatch
type LocalizationOverrides = Types.LocalizationOverrides
type Locale = Types.Locale
type OverlayId = Types.OverlayId
type Tone = Types.Tone
type RawSlot = Types.RawSlot
type ActiveSlot = Types.ActiveSlot
type PurchasePromptSafety = Types.PurchasePromptSafety
type PurchaseReceiptStock = Types.PurchaseReceiptStock
type PurchaseState = Types.PurchaseState
type PhaseOnePreview = Types.PhaseOnePreview
type PhaseTwoPreview = Types.PhaseTwoPreview
type Preview = AppView.Preview
type GlobalPhase = Types.GlobalPhase
type ParticipationState = Types.ParticipationState
type InteractionState = Types.InteractionState
type CombatLifeState = Types.CombatLifeState
type LayoutReport = Layout.LayoutReport
type View = AppView.View
export type MountOptions = {
	parent: Instance,
	locale: string,
	viewport: Vector2,
	safeInsets: Insets,
	preview: Preview,
	localizationOverrides: LocalizationOverrides?,
	onPurchasePrompt: ((string) -> ())?,
}
type Toast = { id: string, key: string, tone: Tone, remaining: number, sequence: number }
export type DebugSnapshot = {
	mounted: boolean,
	ownedScreenGuis: number,
	ownedRoots: number,
	activeConnections: number,
	duplicateStableIds: { string },
	toastCount: number,
	activeModal: OverlayId?,
}
export type HandleSnapshot = DebugSnapshot & {
	rawSlotCount: number,
	activeSlotCount: number,
	disabledActiveCount: number,
	externalPurchaseCount: number,
	settings: Settings,
}
export type MountHandle = {
	root: ScreenGui,
	getFingerprint: () -> string,
	getLayoutFingerprint: () -> string,
	getSnapshot: () -> HandleSnapshot,
	getSettings: () -> Settings,
	setSettings: (SettingsPatch) -> (),
	showModal: (OverlayId?) -> OverlayId?,
	notify: (string, string, Tone) -> (),
	advanceTime: (number) -> (),
}
export type ControllerState = {
	signature: string,
	parent: Instance,
	screenGui: ScreenGui,
	report: LayoutReport,
	preview: Preview,
	locale: Locale,
	overrides: LocalizationOverrides?,
	connections: { RBXScriptConnection },
	view: View?,
	activeModal: OverlayId?,
	toasts: { [string]: Toast },
	toastSequence: number,
	handle: MountHandle?,
}
type State = ControllerState
export type UnmountedEvidence = { mounted: false, debug: DebugSnapshot }
export type MountedEvidence = {
	mounted: true,
	locale: Locale,
	layout: LayoutReport,
	settings: Settings,
	debug: DebugSnapshot,
	fingerprint: string,
	textMetrics: { AppView.TextMetric },
	activeModal: OverlayId?,
	toastCount: number,
}
export type CurrentEvidence = UnmountedEvidence | MountedEvidence

local OWNER = "FoodChain.Todo15"
local SCREEN_NAME = "FoodChainApp"
local mounted: State? = nil
local lastParent: Instance? = nil
local sessionSettings: Settings = {
	reducedMotion = false,
	colorAssist = false,
	textScale = Tokens.TextScale.default,
}

local function requireView(state: State): View
	local view = state.view
	assert(view ~= nil, "APP_VIEW_NOT_READY")
	return view
end

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function cloneSettings(): Settings
	return {
		reducedMotion = sessionSettings.reducedMotion,
		colorAssist = sessionSettings.colorAssist,
		textScale = sessionSettings.textScale,
	}
end

local function localeOrFallback(locale: string): Locale
	return if locale == "ko" and Localization.Catalogs.ko ~= nil then "ko" else "en"
end

local function isTone(tone: Tone): boolean
	return tone == "accent"
		or tone == "success"
		or tone == "warning"
		or tone == "danger"
		or tone == "neutral"
		or tone == "disabled"
end

local function isRawSlot(slot: RawSlot): boolean
	if type(slot) ~= "table" then
		return false
	end
	for key in pairs(slot) do
		if key ~= "id" and key ~= "labelKey" and key ~= "tone" and key ~= "count" then
			return false
		end
	end
	return type(slot.id) == "string"
		and type(slot.labelKey) == "string"
		and type(slot.tone) == "string"
		and isTone(slot.tone)
		and type(slot.count) == "number"
		and finite(slot.count)
end

local function isActiveSlot(slot: ActiveSlot?): boolean
	if slot == nil then
		return true
	end
	if type(slot) ~= "table" then
		return false
	end
	for key in pairs(slot) do
		if key ~= "id" and key ~= "labelKey" and key ~= "tone" and key ~= "enabled" then
			return false
		end
	end
	return type(slot.id) == "string"
		and type(slot.labelKey) == "string"
		and type(slot.tone) == "string"
		and isTone(slot.tone)
		and type(slot.enabled) == "boolean"
end

local function isPurchaseState(state: PurchaseState?): boolean
	if state == nil then
		return true
	end
	if state.roundPhase ~= "MID_ROUND" and state.roundPhase ~= "INTERMISSION" then
		return false
	end
	for productId, safety in pairs(state.promptSafetyByProductId) do
		if type(productId) ~= "string" or type(safety) ~= "table" then
			return false
		end
		for key in pairs(safety) do
			if key ~= "allowed" and key ~= "reason" then
				return false
			end
		end
		if
			type(safety.allowed) ~= "boolean"
			or (safety.reason ~= nil and type(safety.reason) ~= "string")
		then
			return false
		end
	end
	for gadgetId, receipt in pairs(state.receiptsByGadgetId) do
		if type(gadgetId) ~= "string" or type(receipt) ~= "table" then
			return false
		end
		for key in pairs(receipt) do
			if key ~= "stock" and key ~= "grantedMidRound" then
				return false
			end
		end
		if
			type(receipt.stock) ~= "number"
			or not finite(receipt.stock)
			or receipt.stock < 0
			or type(receipt.grantedMidRound) ~= "boolean"
		then
			return false
		end
	end
	return true
end

local function clonePurchaseState(state: PurchaseState?): PurchaseState?
	if state == nil then
		return nil
	end
	local promptSafetyByProductId: { [string]: PurchasePromptSafety } = {}
	for productId, safety in pairs(state.promptSafetyByProductId) do
		promptSafetyByProductId[productId] = { allowed = safety.allowed, reason = safety.reason }
	end
	local receiptsByGadgetId: { [string]: PurchaseReceiptStock } = {}
	for gadgetId, receipt in pairs(state.receiptsByGadgetId) do
		receiptsByGadgetId[gadgetId] = {
			stock = receipt.stock,
			grantedMidRound = receipt.grantedMidRound,
		}
	end
	return {
		roundPhase = state.roundPhase,
		promptSafetyByProductId = promptSafetyByProductId,
		receiptsByGadgetId = receiptsByGadgetId,
	}
end

local function contains(values: { [string]: boolean }, value: string): boolean
	return values[value] == true
end

local PhaseOneKeys = {
	["phase.collect"] = true,
	["phase.waiting"] = true,
	["phase.intermission"] = true,
}
local PhaseOneStatusKeys = {
	["status.safe"] = true,
	["status.ready"] = true,
	["status.waiting"] = true,
}
local PhaseTwoKeys = {
	["phase.battle"] = true,
	["phase.results"] = true,
}
local PhaseTwoStatusKeys = {
	["phase.frenzy"] = true,
	["status.ready"] = true,
	["status.contested"] = true,
}

local function validPreview(candidate: Preview): Preview
	if type(candidate) ~= "table" then
		return PreviewState.phaseOne()
	end
	for key in pairs(candidate) do
		if
			key ~= "phase"
			and key ~= "globalPhase"
			and key ~= "participation"
			and key ~= "interaction"
			and key ~= "combatLife"
			and key ~= "phaseKey"
			and key ~= "phaseStatusKey"
			and key ~= "phaseDetailKey"
			and key ~= "objectiveKey"
			and key ~= "gadgetKey"
			and key ~= "gadgetStock"
			and key ~= "gadgetCooldown"
			and key ~= "utilityKey"
			and key ~= "utilityCooldown"
			and key ~= "craftProgress"
			and key ~= "afkSeconds"
			and key ~= "resultKey"
			and key ~= "timer"
			and key ~= "score"
			and key ~= "health"
			and key ~= "maxHealth"
			and key ~= "rawSlots"
			and key ~= "activeSlots"
			and key ~= "contextLabelKey"
			and key ~= "contextTooltipKey"
			and key ~= "modal"
			and key ~= "toastKey"
			and key ~= "purchase"
		then
			return PreviewState.phaseOne()
		end
	end
	if
		type(candidate.phase) ~= "string"
		or (candidate.phase ~= "PHASE_1" and candidate.phase ~= "PHASE_2")
		or type(candidate.phaseKey) ~= "string"
		or type(candidate.phaseStatusKey) ~= "string"
		or (candidate.phaseDetailKey ~= nil and type(candidate.phaseDetailKey) ~= "string")
		or (candidate.objectiveKey ~= nil and type(candidate.objectiveKey) ~= "string")
		or (candidate.gadgetKey ~= nil and type(candidate.gadgetKey) ~= "string")
		or (candidate.gadgetStock ~= nil and (type(candidate.gadgetStock) ~= "number" or not finite(
			candidate.gadgetStock
		)))
		or (candidate.gadgetCooldown ~= nil and type(candidate.gadgetCooldown) ~= "string")
		or (candidate.utilityKey ~= nil and type(candidate.utilityKey) ~= "string")
		or (candidate.utilityCooldown ~= nil and type(candidate.utilityCooldown) ~= "string")
		or (candidate.craftProgress ~= nil and (type(candidate.craftProgress) ~= "number" or not finite(
			candidate.craftProgress
		)))
		or (candidate.afkSeconds ~= nil and (type(candidate.afkSeconds) ~= "number" or not finite(
			candidate.afkSeconds
		)))
		or (candidate.resultKey ~= nil and type(candidate.resultKey) ~= "string")
		or type(candidate.timer) ~= "string"
		or type(candidate.score) ~= "number"
		or not finite(candidate.score)
		or type(candidate.health) ~= "number"
		or not finite(candidate.health)
		or type(candidate.maxHealth) ~= "number"
		or not finite(candidate.maxHealth)
		or type(candidate.rawSlots) ~= "table"
		or type(candidate.activeSlots) ~= "table"
		or type(candidate.contextLabelKey) ~= "string"
		or type(candidate.contextTooltipKey) ~= "string"
		or (candidate.modal ~= nil and type(candidate.modal) ~= "string")
		or (candidate.toastKey ~= nil and type(candidate.toastKey) ~= "string")
		or not isPurchaseState(candidate.purchase)
	then
		return PreviewState.phaseOne()
	end
	local globalPhase: GlobalPhase = candidate.globalPhase
		or (if candidate.phase == "PHASE_1" then "P1_MAIN" else "PHASE_2")
	local participation: ParticipationState = candidate.participation or "ROSTERED_CONNECTED"
	local interaction: InteractionState = candidate.interaction or "FREE"
	local combatLife: CombatLifeState = candidate.combatLife
		or (if candidate.phase == "PHASE_1" then "NOT_IN_COMBAT" else "ALIVE")
	local topologyValidation = Topology.validate({
		globalPhase = globalPhase,
		participation = participation,
		interaction = interaction,
		combatLife = combatLife,
	})
	if not topologyValidation.ok then
		return PreviewState.phaseOne()
	end
	if candidate.modal ~= nil and OverlayConfig.Priority[candidate.modal] == nil then
		return PreviewState.phaseOne()
	end
	for key in pairs(candidate.rawSlots) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > 6 then
			return PreviewState.phaseOne()
		end
	end
	for key in pairs(candidate.activeSlots) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > 2 then
			return PreviewState.phaseOne()
		end
	end
	local rawSlots: { RawSlot } = {}
	for index = 1, 6 do
		local slot = candidate.rawSlots[index]
		if slot == nil or not isRawSlot(slot) then
			return PreviewState.phaseOne()
		end
		rawSlots[index] = {
			id = slot.id,
			labelKey = slot.labelKey,
			tone = slot.tone,
			count = slot.count,
		}
	end
	local activeSlots: { ActiveSlot? } = {}
	for index = 1, 2 do
		local slot = candidate.activeSlots[index]
		if not isActiveSlot(slot) then
			return PreviewState.phaseOne()
		end
		if slot ~= nil then
			activeSlots[index] = {
				id = slot.id,
				labelKey = slot.labelKey,
				tone = slot.tone,
				enabled = slot.enabled,
			}
		end
	end
	if candidate.phase == "PHASE_1" then
		if
			not contains(PhaseOneKeys, candidate.phaseKey)
			or not contains(PhaseOneStatusKeys, candidate.phaseStatusKey)
			or candidate.contextLabelKey ~= "control.gadget"
			or candidate.contextTooltipKey ~= "tooltip.gadget"
		then
			return PreviewState.phaseOne()
		end
		local preview: PhaseOnePreview = {
			phase = "PHASE_1",
			globalPhase = globalPhase,
			participation = participation,
			interaction = interaction,
			combatLife = combatLife,
			phaseKey = candidate.phaseKey,
			phaseStatusKey = candidate.phaseStatusKey,
			timer = candidate.timer,
			score = candidate.score,
			health = candidate.health,
			maxHealth = candidate.maxHealth,
			phaseDetailKey = candidate.phaseDetailKey,
			objectiveKey = candidate.objectiveKey,
			gadgetKey = candidate.gadgetKey,
			gadgetStock = candidate.gadgetStock,
			gadgetCooldown = candidate.gadgetCooldown,
			utilityKey = candidate.utilityKey,
			utilityCooldown = candidate.utilityCooldown,
			craftProgress = candidate.craftProgress,
			afkSeconds = candidate.afkSeconds,
			resultKey = candidate.resultKey,
			rawSlots = rawSlots,
			activeSlots = activeSlots,
			contextLabelKey = "control.gadget",
			contextTooltipKey = "tooltip.gadget",
			modal = candidate.modal,
			toastKey = candidate.toastKey,
			purchase = clonePurchaseState(candidate.purchase),
		}
		return preview
	end
	if
		not contains(PhaseTwoKeys, candidate.phaseKey)
		or not contains(PhaseTwoStatusKeys, candidate.phaseStatusKey)
		or candidate.contextLabelKey ~= "control.utility"
		or candidate.contextTooltipKey ~= "tooltip.utility"
	then
		return PreviewState.phaseOne()
	end
	local preview: PhaseTwoPreview = {
		phase = "PHASE_2",
		globalPhase = globalPhase,
		participation = participation,
		interaction = interaction,
		combatLife = combatLife,
		phaseKey = candidate.phaseKey,
		phaseStatusKey = candidate.phaseStatusKey,
		timer = candidate.timer,
		score = candidate.score,
		health = candidate.health,
		maxHealth = candidate.maxHealth,
		phaseDetailKey = candidate.phaseDetailKey,
		objectiveKey = candidate.objectiveKey,
		gadgetKey = candidate.gadgetKey,
		gadgetStock = candidate.gadgetStock,
		gadgetCooldown = candidate.gadgetCooldown,
		utilityKey = candidate.utilityKey,
		utilityCooldown = candidate.utilityCooldown,
		craftProgress = candidate.craftProgress,
		afkSeconds = candidate.afkSeconds,
		resultKey = candidate.resultKey,
		rawSlots = rawSlots,
		activeSlots = activeSlots,
		contextLabelKey = "control.utility",
		contextTooltipKey = "tooltip.utility",
		modal = candidate.modal,
		toastKey = candidate.toastKey,
		purchase = clonePurchaseState(candidate.purchase),
	}
	return preview
end

local function sortedOverrideSignature(overrides: { [string]: string }?): string
	if overrides == nil then
		return "none"
	end
	local records: { string } = {}
	for key, value in pairs(overrides) do
		table.insert(records, `{key}={value}`)
	end
	table.sort(records)
	return table.concat(records, ";")
end

local function previewSignature(preview: Preview): string
	local activeRecords: { string } = {}
	for index = 1, 2 do
		local slot = preview.activeSlots[index]
		if type(slot) == "table" then
			table.insert(activeRecords, `{index}:{tostring(slot.id)}:{tostring(slot.enabled)}`)
		else
			table.insert(activeRecords, `{index}:empty`)
		end
	end
	return table.concat({
		tostring(preview.phase),
		tostring(preview.globalPhase),
		tostring(preview.participation),
		tostring(preview.interaction),
		tostring(preview.combatLife),
		tostring(preview.timer),
		tostring(preview.score),
		tostring(preview.health),
		table.concat(activeRecords, ","),
		tostring(preview.modal),
		tostring(preview.toastKey),
	}, "|")
end

local function mountSignature(options: MountOptions, locale: string, preview: Preview): string
	local insets = options.safeInsets
	return table.concat({
		locale,
		`{options.viewport.X}x{options.viewport.Y}`,
		`{insets.left},{insets.top},{insets.right},{insets.bottom}`,
		previewSignature(preview),
		sortedOverrideSignature(options.localizationOverrides),
	}, "|")
end

local function isOwned(instance: Instance): boolean
	return instance:IsA("ScreenGui")
		and instance.Name == SCREEN_NAME
		and instance:GetAttribute("OwnedBy") == OWNER
end

local function ownedScreens(parent: Instance?): { ScreenGui }
	local result: { ScreenGui } = {}
	if parent == nil then
		return result
	end
	for _, child in parent:GetChildren() do
		if isOwned(child) then
			table.insert(result, child :: ScreenGui)
		end
	end
	return result
end

local function removeOwnedScreens(parent: Instance?)
	for _, screenGui in ownedScreens(parent) do
		screenGui:Destroy()
	end
end

local function duplicateStableIds(parent: Instance?): { string }
	local seen: { [string]: boolean } = {}
	local duplicates: { string } = {}
	if parent == nil then
		return duplicates
	end
	for _, screenGui in ownedScreens(parent) do
		local instances = { screenGui :: Instance }
		for _, descendant in screenGui:GetDescendants() do
			table.insert(instances, descendant)
		end
		for _, instance in instances do
			local id = instance:GetAttribute("StableId")
			if type(id) == "string" then
				if seen[id] then
					table.insert(duplicates, id)
				else
					seen[id] = true
				end
			end
		end
	end
	table.sort(duplicates)
	return duplicates
end

local function activeConnectionCount(state: State?): number
	if state == nil then
		return 0
	end
	local count = 0
	for _, connection in state.connections do
		if connection.Connected then
			count += 1
		end
	end
	return count
end

local function toastCount(state: State?): number
	if state == nil then
		return 0
	end
	local count = 0
	for _ in pairs(state.toasts) do
		count += 1
	end
	return count
end

local function debugSnapshot(): DebugSnapshot
	local screens = ownedScreens(lastParent)
	local rootCount = 0
	for _, screenGui in screens do
		for _, child in screenGui:GetChildren() do
			if child:GetAttribute("OwnedRoot") == true then
				rootCount += 1
			end
		end
	end
	return {
		mounted = mounted ~= nil,
		ownedScreenGuis = #screens,
		ownedRoots = rootCount,
		activeConnections = activeConnectionCount(mounted),
		duplicateStableIds = duplicateStableIds(lastParent),
		toastCount = toastCount(mounted),
		activeModal = if mounted ~= nil then mounted.activeModal else nil,
	}
end

local function normalizedTree(screenGui: ScreenGui): string
	local records: { string } = {}
	local instances = { screenGui :: Instance }
	for _, descendant in screenGui:GetDescendants() do
		table.insert(instances, descendant)
	end
	for _, instance in instances do
		local id = instance:GetAttribute("StableId")
		if type(id) == "string" then
			local record = `{id}:{instance.ClassName}`
			if instance:IsA("GuiObject") then
				record ..= `:{tostring(instance.Position)}:{tostring(instance.Size)}:{tostring(
					instance.Visible
				)}`
			end
			if instance:IsA("TextLabel") then
				record ..= `:{instance.Text}`
			end
			table.insert(records, record)
		end
	end
	table.sort(records)
	return table.concat(records, "|")
end

local function currentToast(state: State): Toast?
	local selected: Toast? = nil
	for _, toast in pairs(state.toasts) do
		if selected == nil or toast.sequence > selected.sequence then
			selected = toast
		end
	end
	return selected
end

local function refreshToast(state: State)
	local toast = currentToast(state)
	local view = requireView(state)
	if toast == nil then
		view.renderToast(nil, nil, sessionSettings)
	else
		view.renderToast(toast.key, toast.tone, sessionSettings)
	end
end

local function requiredModal(preview: Preview): OverlayId?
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

local function applySettings(patch: SettingsPatch)
	if type(patch.reducedMotion) == "boolean" then
		sessionSettings.reducedMotion = patch.reducedMotion
	end
	if type(patch.colorAssist) == "boolean" then
		sessionSettings.colorAssist = patch.colorAssist
	end
	local textScale = patch.textScale
	if type(textScale) == "number" and finite(textScale) then
		sessionSettings.textScale =
			math.clamp(textScale, Tokens.TextScale.min, Tokens.TextScale.max)
	end
	if mounted ~= nil then
		local view = requireView(mounted)
		view.applySettings(sessionSettings)
		if mounted.activeModal ~= nil then
			view.renderModal(mounted.activeModal, sessionSettings)
		end
		refreshToast(mounted)
	end
end

local function showModal(requested: OverlayId?): OverlayId?
	local state = mounted
	if state == nil then
		return nil
	end
	if requested == nil then
		local required = requiredModal(state.preview)
		if
			required == "PROFILE_STATUS"
			or required == "RESULTS"
			or required == "NEXT_ROUND_WAIT"
		then
			state.activeModal = required
			requireView(state).renderModal(required, sessionSettings)
			return required
		end
		state.activeModal = nil
		requireView(state).renderModal(nil, sessionSettings)
		return nil
	end
	if OverlayConfig.Priority[requested] == nil then
		return state.activeModal
	end
	local overlays: { OverlayId } = { requested }
	if state.activeModal ~= nil then
		table.insert(overlays, state.activeModal)
	end
	local resolved = OverlayConfig.resolve(overlays)
	state.activeModal = resolved
	requireView(state).renderModal(resolved, sessionSettings)
	return resolved
end

local function notify(id: string, key: string, tone: Tone)
	local state = mounted
	if state == nil or id == "" then
		return
	end
	state.toastSequence += 1
	state.toasts[id] = {
		id = id,
		key = key,
		tone = tone,
		remaining = OverlayConfig.ToastSeconds,
		sequence = state.toastSequence,
	}
	refreshToast(state)
end

local function advanceTime(seconds: number)
	local state = mounted
	if state == nil or not finite(seconds) or seconds <= 0 then
		return
	end
	local expired: { string } = {}
	for id, toast in pairs(state.toasts) do
		toast.remaining -= seconds
		if toast.remaining <= 0 then
			table.insert(expired, id)
		end
	end
	for _, id in expired do
		state.toasts[id] = nil
	end
	refreshToast(state)
end

local function unmount()
	local state = mounted
	if state ~= nil then
		for _, connection in state.connections do
			connection:Disconnect()
		end
		table.clear(state.connections)
		if state.screenGui.Parent ~= nil then
			state.screenGui:Destroy()
		end
		mounted = nil
	else
		removeOwnedScreens(lastParent)
	end
end

local function mount(options: MountOptions): MountHandle
	local locale = localeOrFallback(options.locale)
	local preview = validPreview(options.preview)
	local signature = mountSignature(options, locale, preview)
	local existing = mounted
	if
		existing ~= nil
		and existing.signature == signature
		and existing.parent == options.parent
		and existing.screenGui.Parent == options.parent
	then
		local existingHandle = existing.handle
		if existingHandle ~= nil then
			return existingHandle
		end
	end

	unmount()
	lastParent = options.parent
	removeOwnedScreens(options.parent)
	local report = Layout.validate(options.viewport, options.safeInsets, sessionSettings.textScale)
	if not report.supported then
		local fallback = Layout.Viewports[1]
		report = Layout.validate(fallback.size, fallback.safeInsets, sessionSettings.textScale)
	end

	local screenGui = Instance.new("ScreenGui")
	Primitives.stable(screenGui, "app.screen")
	screenGui.Name = SCREEN_NAME
	screenGui:SetAttribute("OwnedBy", OWNER)
	screenGui:SetAttribute("Locale", locale)
	screenGui:SetAttribute("Viewport", `{options.viewport.X}x{options.viewport.Y}`)
	screenGui.ResetOnSpawn = false
	screenGui.AutoLocalize = false
	screenGui.DisplayOrder = 50
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Global
	screenGui.ClipToDeviceSafeArea = true
	screenGui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
	local manualInsets = report.safeRect.x > 0 or report.safeRect.y > 0
	screenGui.ScreenInsets = if manualInsets
		then Enum.ScreenInsets.None
		else Enum.ScreenInsets.CoreUISafeInsets
	screenGui.IgnoreGuiInset = manualInsets
	screenGui.Parent = options.parent

	local state: State = {
		signature = signature,
		parent = options.parent,
		screenGui = screenGui,
		report = report,
		preview = preview,
		locale = locale,
		overrides = options.localizationOverrides,
		connections = {},
		view = nil,
		activeModal = requiredModal(preview),
		toasts = {},
		toastSequence = 0,
		handle = nil,
	}
	mounted = state
	local function track(connection: RBXScriptConnection)
		table.insert(state.connections, connection)
	end
	local view = AppView.build(
		screenGui,
		report,
		preview,
		locale,
		options.localizationOverrides,
		sessionSettings,
		track,
		{
			onModal = function(requested: OverlayId?)
				showModal(requested)
			end,
			onNotify = notify,
			onSettings = applySettings,
			onProfileRetry = function()
				notify("profile-retry", "toast.error.generic", "warning")
			end,
			onPurchasePrompt = options.onPurchasePrompt,
		}
	)
	state.view = view

	local handle: MountHandle = {
		root = screenGui,
		getFingerprint = function(): string
			return normalizedTree(screenGui)
		end,
		getLayoutFingerprint = function(): string
			return report.fingerprint
		end,
		getSnapshot = function()
			local snapshot = debugSnapshot()
			return {
				mounted = snapshot.mounted,
				ownedScreenGuis = snapshot.ownedScreenGuis,
				ownedRoots = snapshot.ownedRoots,
				activeConnections = snapshot.activeConnections,
				duplicateStableIds = snapshot.duplicateStableIds,
				toastCount = snapshot.toastCount,
				activeModal = snapshot.activeModal,
				rawSlotCount = view.hudSnapshot.rawSlotCount,
				activeSlotCount = view.hudSnapshot.activeSlotCount,
				disabledActiveCount = view.hudSnapshot.disabledActiveCount,
				externalPurchaseCount = view.hudSnapshot.externalPurchaseCount,
				settings = cloneSettings(),
			}
		end,
		getSettings = cloneSettings,
		setSettings = applySettings,
		showModal = showModal,
		notify = notify,
		advanceTime = advanceTime,
	}
	state.handle = handle
	if preview.toastKey ~= nil then
		notify("preview", preview.toastKey, "warning")
	end
	return handle
end

local function currentEvidence(): CurrentEvidence
	local state = mounted
	if state == nil then
		return { mounted = false, debug = debugSnapshot() }
	end
	return {
		mounted = true,
		locale = state.locale,
		layout = state.report,
		settings = cloneSettings(),
		debug = debugSnapshot(),
		fingerprint = normalizedTree(state.screenGui),
		textMetrics = requireView(state).textMetrics(),
		activeModal = state.activeModal,
		toastCount = toastCount(state),
	}
end

return table.freeze({
	mount = mount,
	unmount = unmount,
	debugSnapshot = debugSnapshot,
	currentEvidence = currentEvidence,
})
