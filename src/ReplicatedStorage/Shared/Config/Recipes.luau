--!strict

local function values(entries: { [string]: number }): { [string]: number }
	return table.freeze(entries)
end

local function recipe(
	id: string,
	first: string,
	second: string,
	startupTicks: number,
	recoveryTicks: number,
	cooldownTicks: number,
	lockedValues: { [string]: number }
)
	return table.freeze({
		Id = id,
		Kind = "Active",
		Ingredients = table.freeze({ first, second }),
		StartupTicks = startupTicks,
		RecoveryTicks = recoveryTicks,
		CooldownTicks = cooldownTicks,
		Values = values(lockedValues),
	})
end

local Catalog = table.freeze({
	recipe("Predator", "Claw", "Fang", 14, 20, 540, {
		damage = 18,
		distance = 18,
		durationTicks = 15,
		width = 5,
	}),
	recipe("Serpent", "Fang", "Venom", 15, 18, 600, {
		damage = 12,
		poisonDamage = 2,
		poisonTicks = 4,
		poisonIntervalTicks = 60,
		poisonTotal = 8,
	}),
	recipe("Bulwark", "Shell", "Bone", 6, 18, 840, {
		mitigation = 0.7,
		maximumHoldTicks = 90,
		minimumReleaseTicks = 24,
		releaseDamage = 6,
		push = 6,
		coneDegrees = 100,
		range = 7.5,
	}),
	recipe("Brute", "Meat", "Bone", 30, 27, 720, {
		damage = 16,
		radius = 9,
		verticalTolerance = 4.5,
		push = 8,
	}),
	recipe("Raptor", "Wing", "Claw", 9, 17, 540, {
		damage = 15,
		distance = 22,
		durationTicks = 17,
		width = 5,
	}),
	recipe("Tracker", "Eye", "Tail", 12, 12, 960, {
		range = 70,
		markTicks = 300,
		bonusDamage = 6,
	}),
	recipe("Turtle", "Shell", "Berry", 9, 12, 1080, {
		shield = 24,
		durationTicks = 240,
		expiryHeal = 8,
	}),
	recipe("Scavenger", "Meat", "Berry", 15, 9, 1080, {
		healPerTick = 4,
		ticks = 4,
		intervalTicks = 60,
		healTotal = 16,
	}),
	recipe("Stalker", "Eye", "Venom", 12, 12, 1080, {
		healthThreshold = 0.4,
		range = 80,
		markTicks = 360,
		poisonDamage = 2,
		poisonTicks = 3,
		poisonTotal = 6,
	}),
	recipe("Swift", "Wing", "Tail", 6, 6, 960, {
		speedBonus = 0.15,
		dashBonus = 4,
		durationTicks = 240,
	}),
})

return table.freeze({ Catalog = Catalog, ActiveCount = 10, PassiveCount = 0 })
