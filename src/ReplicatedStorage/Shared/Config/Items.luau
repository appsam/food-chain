--!strict

local IngredientIds = table.freeze({
	"Claw",
	"Fang",
	"Venom",
	"Shell",
	"Bone",
	"Meat",
	"Wing",
	"Eye",
	"Tail",
	"Berry",
})

local function getSpawnTarget(playerCount: number): number
	if playerCount ~= playerCount or playerCount == math.huge or playerCount == -math.huge then
		error("PLAYER_COUNT_INVALID")
	end
	return math.clamp(math.floor(playerCount) * 3 + 8, 26, 44)
end

return table.freeze({
	IngredientIds = IngredientIds,
	BagSlots = 6,
	Spawn = table.freeze({
		Minimum = 26,
		Maximum = 44,
		PerPlayer = 3,
		Base = 8,
		NormalRespawnMinTicks = 600,
		NormalRespawnMaxTicks = 960,
		FrenzyRespawnMinTicks = 420,
		FrenzyRespawnMaxTicks = 600,
		RelocationTicks = 2100,
		AltarClearance = 25,
		PlayerClearance = 12,
	}),
	Offer = table.freeze({ DurationTicks = 480, OwnerTicks = 180, LifetimeTicks = 1200 }),
	getSpawnTarget = getSpawnTarget,
})
