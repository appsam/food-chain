--!strict

export type Insets = { left: number, top: number, right: number, bottom: number }
export type Rect = { x: number, y: number, width: number, height: number }
export type Locale = "en" | "ko"
export type PhaseId = "PHASE_1" | "PHASE_2"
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

type PreviewCommon = {
	timer: string,
	score: number,
	health: number,
	maxHealth: number,
	rawSlots: { RawSlot },
	activeSlots: { ActiveSlot? },
	modal: OverlayId?,
	toastKey: string?,
}
export type PhaseOnePreview = PreviewCommon & {
	phase: "PHASE_1",
	phaseKey: "phase.collect",
	phaseStatusKey: "status.safe",
	contextLabelKey: "control.gadget",
	contextTooltipKey: "tooltip.gadget",
}
export type PhaseTwoPreview = PreviewCommon & {
	phase: "PHASE_2",
	phaseKey: "phase.battle",
	phaseStatusKey: "phase.frenzy",
	contextLabelKey: "control.utility",
	contextTooltipKey: "tooltip.utility",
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
}
export type ModalCallbacks = {
	close: () -> (),
	settings: (SettingsPatch) -> (),
}

return table.freeze({})
