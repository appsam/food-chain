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
export type StockSku =
	"SealCharmStock1"
	| "ThiefGloveStock1"
	| "DecoyOfferingStock1"
	| "PushPlateStock1"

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
})

return Types
