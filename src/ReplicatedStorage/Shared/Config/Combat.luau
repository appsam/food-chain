--!strict

local function utility(id: string, cooldownTicks: number, lockedValues: { [string]: number })
	return table.freeze({
		Id = id,
		CooldownTicks = cooldownTicks,
		Values = table.freeze(lockedValues),
	})
end

local Utilities = table.freeze({
	utility("RushBoots", 2100, { speedBonus = 0.12, durationTicks = 240 }),
	utility("GuardShell", 2400, { shield = 15, durationTicks = 240 }),
	utility("CleanseHerb", 2700, { slowMultiplier = 0.5, durationTicks = 120 }),
	utility("RecoveryMeat", 2700, {
		heal = 15,
		channelTicks = 90,
		speedMultiplier = 0.5,
	}),
	utility("SmokeVeil", 2400, { durationTicks = 180 }),
})

return table.freeze({
	BasicChain = table.freeze({
		table.freeze({
			Damage = 9,
			StartupTicks = 11,
			ActiveTicks = 6,
			NextMinTicks = 17,
			NextMaxTicks = 30,
		}),
		table.freeze({
			Damage = 9,
			StartTicks = 30,
			StartupTicks = 12,
			ActiveTicks = 6,
			NextMinTicks = 48,
			NextMaxTicks = 63,
		}),
		table.freeze({ Damage = 14, StartTicks = 63, StartupTicks = 15, ActiveTicks = 8 }),
	}),
	BasicResetTicks = table.freeze({ 54, 108, 162 }),
	Melee = table.freeze({ Range = 7.5, ConeDegrees = 70, VerticalTolerance = 4.5 }),
	Dash = table.freeze({
		Distance = 12,
		DurationTicks = 15,
		InvulnerabilityTicks = 8,
		RecoveryTicks = 23,
		CooldownTicks = 360,
	}),
	Utilities = Utilities,
	Arena = table.freeze({
		Radius = 120,
		Diameter = 240,
		SpawnAnchorRadius = 90,
		FinalSafeRadius = 66,
		ProjectileRadius = 58,
	}),
	Spawn = table.freeze({
		CharacterClearance = 6,
		EnemyDistance = 32,
		LineOfSightDistance = 55,
		ProtectionTicks = 180,
		FallbackProtectionTicks = 300,
		RespawnTicks = 210,
	}),
	Score = table.freeze({
		KnockoutPoints = 2,
		AssistPoints = 1,
		DamageLedgerTicks = 480,
		MinimumDamage = 20,
		KnockoutDamageFraction = 0.25,
		AssistDamageFraction = 0.20,
		MaximumPointsPerKnockout = 3,
		RepeatPairWindowTicks = 2700,
		ShortLifeTicks = 720,
		ThirdPlayerDamage = 20,
	}),
})
