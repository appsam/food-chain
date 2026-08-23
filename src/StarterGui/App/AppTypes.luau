--!strict

export type Insets = { left: number, top: number, right: number, bottom: number }
export type Rect = { x: number, y: number, width: number, height: number }
export type Locale = "en" | "ko"
export type PhaseId = "PHASE_1" | "PHASE_2"
export type GlobalPhase =
	"WAITING_FOR_6"
	| "INTERMISSION"
	| "P1_OPENING"
	| "P1_MAIN"
	| "P1_FRENZY"
	| "TRANSITION"
	| "PHASE_2"
	| "RESULTS"
export type ParticipationState =
	"PROFILE_LOADING"
	| "PROFILE_UNAVAILABLE"
	| "INTERMISSION_CANDIDATE"
	| "NEXT_ROUND_WAIT"
	| "ROSTERED_CONNECTED"
	| "DISQUALIFIED_DISCONNECT"
	| "FINISHER"
export type InteractionState = "FREE" | "CRAFT_CHANNEL" | "PENDING_CHOICE" | "TRANSITION_LOCK"
export type CombatLifeState =
	"NOT_IN_COMBAT"
	| "SPAWN_PROTECTED"
	| "ALIVE"
	| "RESPAWNING"
	| "AFK_SUSPENDED"
export type Tone = "accent" | "success" | "warning" | "danger" | "neutral" | "disabled"
export type OverlayId =
	"PROFILE_STATUS"
	| "RESULTS"
	| "NEXT_ROUND_WAIT"
	| "RESPAWN"
	| "ACTIVE_REPLACE"
	| "AFK_WARNING"
	| "FULL_BAG_OFFER"
	| "CRAFT_PROGRESS"
	| "SETTINGS"
	| "INVENTORY_RECIPE"
	| "SHOP"

export type Settings = {
	reducedMotion: boolean,
	colorAssist: boolean,
	textScale: number,
}
export type SettingsPatch = {
	reducedMotion: boolean?,
	colorAssist: boolean?,
	textScale: number?,
}
export type LocalizationOverrides = { [string]: string }

export type RawSlot = {
	id: string,
	labelKey: string,
	tone: Tone,
	count: number,
}
export type ActiveSlot = {
	id: string,
	labelKey: string,
	tone: Tone,
	enabled: boolean,
}
export type PurchaseAvailability = "NOW" | "NEXT_INTERMISSION"
export type PurchasePromptSafety = { allowed: boolean, reason: string? }
export type PurchaseReceiptStock = { stock: number, grantedMidRound: boolean }
export type PurchaseState = {
	roundPhase: "MID_ROUND" | "INTERMISSION",
	promptSafetyByProductId: { [string]: PurchasePromptSafety },
	receiptsByGadgetId: { [string]: PurchaseReceiptStock },
}

type PreviewCommon = {
	timer: string,
	score: number,
	health: number,
	maxHealth: number,
	globalPhase: GlobalPhase?,
	participation: ParticipationState?,
	interaction: InteractionState?,
	combatLife: CombatLifeState?,
	objectiveKey: string?,
	phaseDetailKey: string?,
	gadgetKey: string?,
	gadgetStock: number?,
	gadgetCooldown: string?,
	utilityKey: string?,
	utilityCooldown: string?,
	craftProgress: number?,
	afkSeconds: number?,
	resultKey: string?,
	rawSlots: { RawSlot },
	activeSlots: { ActiveSlot? },
	modal: OverlayId?,
	toastKey: string?,
	purchase: PurchaseState?,
}
export type PhaseOnePreview = PreviewCommon & {
	phase: "PHASE_1",
	phaseKey: string,
	phaseStatusKey: string,
	contextLabelKey: string,
	contextTooltipKey: string,
}
export type PhaseTwoPreview = PreviewCommon & {
	phase: "PHASE_2",
	phaseKey: string,
	phaseStatusKey: string,
	contextLabelKey: string,
	contextTooltipKey: string,
}
export type Preview = PhaseOnePreview | PhaseTwoPreview

export type TrackConnection = (RBXScriptConnection) -> ()
export type ShowTooltip = (boolean, string, Rect) -> ()
export type Translate = (string) -> string
export type HudCallbacks = {
	onModal: (OverlayId) -> (),
	onNotify: (string, string, Tone) -> (),
}
export type AppCallbacks = {
	onModal: (OverlayId?) -> (),
	onNotify: (string, string, Tone) -> (),
	onSettings: (SettingsPatch) -> (),
	onProfileRetry: (() -> ())?,
	onPurchasePrompt: ((string) -> ())?,
}
export type ModalCallbacks = {
	close: () -> (),
	settings: (SettingsPatch) -> (),
	retry: (() -> ())?,
	purchasePrompt: ((string) -> ())?,
}

return table.freeze({})
