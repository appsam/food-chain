--!strict

export type IngredientId =
	"Claw"
	| "Fang"
	| "Venom"
	| "Shell"
	| "Bone"
	| "Meat"
	| "Wing"
	| "Eye"
	| "Tail"
	| "Berry"
export type RecipeId =
	"Predator"
	| "Serpent"
	| "Bulwark"
	| "Brute"
	| "Raptor"
	| "Tracker"
	| "Turtle"
	| "Scavenger"
	| "Stalker"
	| "Swift"
export type ActionId = "Basic" | "Dash" | "Active1" | "Active2" | "Utility"
export type CombatActionIntent = {
	sequence: number,
	action: "Attack" | "Dash",
	state: "Begin" | "End" | "Cancel",
	clientTick: number,
	cameraYaw: number,
	rttMs: number,
}
export type EffectiveDamageLedgerEntry = {
	attackerUserId: number,
	damageUnits: number,
	tick: number,
}
export type CombatScoreHandoff = {
	tick: number,
	victimUserId: number,
	dealerUserId: number,
	ledger: { EffectiveDamageLedgerEntry },
	lethalSource: "Player" | "Environment",
	score: number,
	rewardLedgerIncrement: number,
}
export type StockSku =
	"SealCharmStock1"
	| "ThiefGloveStock1"
	| "DecoyOfferingStock1"
	| "PushPlateStock1"
export type GlobalPhase =
	"WAITING_FOR_6"
	| "Intermission"
	| "Phase1Opening"
	| "Phase1Main"
	| "Phase1Frenzy"
	| "Transition"
	| "Phase2"
	| "Results"
export type PlayerRoundState =
	"Absent"
	| "Lobby"
	| "ActiveRoster"
	| "DisconnectedRoster"
	| "Waiting"

export type RawItemState =
	"Pending"
	| "World"
	| "Bag"
	| "ReservedForCraft"
	| "Consumed"
	| "Relocating"
export type ActiveSlotId = number
export type RawSlotId = number
export type PendingChoice = "Active1" | "Active2" | "New"

export type RoundSnapshot = {
	phase: GlobalPhase,
	roundId: number,
	revision: number,
	phaseStartedAt: number?,
	deadline: number?,
	seed: number?,
	rosterUserIds: { number },
	activeRosterUserIds: { number },
	lobbyUserIds: { number },
	tieOrder: { number },
	abortReason: string?,
}

export type RoundTransition = {
	index: number,
	roundId: number,
	from: GlobalPhase,
	to: GlobalPhase,
	at: number,
	deadline: number?,
	reason: string,
}

export type IngredientGrantRequest = {
	receiptId: string,
	roundId: number,
	userId: number,
	pickupId: string,
	pickupGeneration: number,
	ingredientId: IngredientId,
	claimedAt: number,
}

export type IngredientClaimReceipt = {
	sequence: number,
	grant: IngredientGrantRequest,
}

export type IngredientCompassPing = {
	roundId: number,
	pickupId: string,
	pickupGeneration: number,
	ingredientId: IngredientId,
	position: Vector3,
	distance: number,
	emittedAt: number,
}

export type ProfileData = {
	coins: number,
	namedStock: { [string]: number },
	lastCommittedEconomySeq: number,
}

export type ProfileSnapshot = {
	revision: number,
	ownerToken: string,
	profile: ProfileData,
}

local Types = table.freeze({
	Ingredient = table.freeze({
		Claw = "Claw",
		Fang = "Fang",
		Venom = "Venom",
		Shell = "Shell",
		Bone = "Bone",
		Meat = "Meat",
		Wing = "Wing",
		Eye = "Eye",
		Tail = "Tail",
		Berry = "Berry",
	}),
	Recipe = table.freeze({
		Predator = "Predator",
		Serpent = "Serpent",
		Bulwark = "Bulwark",
		Brute = "Brute",
		Raptor = "Raptor",
		Tracker = "Tracker",
		Turtle = "Turtle",
		Scavenger = "Scavenger",
		Stalker = "Stalker",
		Swift = "Swift",
	}),
	Action = table.freeze({
		Basic = "Basic",
		Dash = "Dash",
		Active1 = "Active1",
		Active2 = "Active2",
		Utility = "Utility",
	}),
	StockSku = table.freeze({
		SealCharmStock1 = "SealCharmStock1",
		ThiefGloveStock1 = "ThiefGloveStock1",
		DecoyOfferingStock1 = "DecoyOfferingStock1",
		PushPlateStock1 = "PushPlateStock1",
	}),
	RoundPhase = table.freeze({
		WaitingForSix = "WAITING_FOR_6",
		Intermission = "Intermission",
		Phase1Opening = "Phase1Opening",
		Phase1Main = "Phase1Main",
		Phase1Frenzy = "Phase1Frenzy",
		Transition = "Transition",
		Phase2 = "Phase2",
		Results = "Results",
	}),
})

return Types
