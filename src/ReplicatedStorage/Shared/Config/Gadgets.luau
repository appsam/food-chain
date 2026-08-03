--!strict

local function entry(
	id: string,
	coinPrice: number,
	cooldownTicks: number,
	lockedValues: { [string]: number }
)
	return table.freeze({
		Id = id,
		CoinPrice = coinPrice,
		CooldownTicks = cooldownTicks,
		Values = table.freeze(lockedValues),
	})
end

local Catalog = table.freeze({
	entry("VineSnare", 0, 2700, { armTicks = 60, slowFraction = 0.30, slowTicks = 90 }),
	entry("TrapDetector", 0, 2100, { revealRadius = 30, revealTicks = 720 }),
	entry("SmokePouch", 0, 3000, { concealTicks = 150 }),
	entry("SealCharm", 45, 3600, { protectionTicks = 2700 }),
	entry("ThiefGlove", 60, 4500, {
		channelTicks = 48,
		minimumTargetItems = 3,
		stealCount = 1,
		victimImmunityTicks = 1800,
	}),
	entry("DecoyOffering", 45, 3000, {
		lifetimeTicks = 1200,
		revealTicks = 480,
		slowFraction = 0.30,
		slowTicks = 90,
	}),
	entry("PushPlate", 45, 3600, { armTicks = 60, pushDistance = 8, damage = 0 }),
})

return table.freeze({
	Catalog = Catalog,
	GlobalUseLockTicks = 480,
	PlacedObjectLimit = 1,
	PlacedObjectIds = table.freeze({ "VineSnare", "DecoyOffering", "PushPlate" }),
})
