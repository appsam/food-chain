--!strict

local Reward = table.freeze({
	Participation = 15,
	PickupMaximum = 10,
	FirstCraftCountMaximum = 2,
	FirstCraftReward = 5,
	KnockoutCountMaximum = 3,
	KnockoutReward = 8,
	PlacementMaximum = 30,
	RawMaximum = 6,
	TheoreticalMaximum = 95,
	EligibleFloor = 30,
})

local PlacementBonuses = table.freeze({
	[1] = 30,
	[2] = 20,
	[3] = 12,
})

local ShopPrices = table.freeze({
	SealCharm = 45,
	ThiefGlove = 60,
	DecoyOffering = 45,
	PushPlate = 45,
})

local AFK = table.freeze({
	WarningSeconds = 45,
	SuspensionSeconds = 60,
	RespawnSeconds = 3.5,
})

local function calculateBaseReward(
	pickups: number,
	firstCrafts: number,
	knockouts: number,
	placement: number,
	raw: number
): number
	return Reward.Participation
		+ math.min(math.max(pickups, 0), Reward.PickupMaximum)
		+ Reward.FirstCraftReward * math.min(
			math.max(firstCrafts, 0),
			Reward.FirstCraftCountMaximum
		)
		+ Reward.KnockoutReward * math.min(math.max(knockouts, 0), Reward.KnockoutCountMaximum)
		+ math.min(math.max(placement, 0), Reward.PlacementMaximum)
		+ math.min(math.max(raw, 0), Reward.RawMaximum)
end

return table.freeze({
	Reward = Reward,
	PlacementBonuses = PlacementBonuses,
	ShopPrices = ShopPrices,
	AFK = AFK,
	PaidImpact = table.freeze({
		TwoActiveCompletionPercentagePoints = 8,
		DamagePerActiveMinuteFraction = 0.05,
		MeanScoreFraction = 0.05,
		WinOddsRatio = 1.15,
		MatchedSeedCount = 10000,
	}),
	ProfileLease = table.freeze({ OwnerHeartbeatTicks = 3600, ExpiryTicks = 10800 }),
	calculateBaseReward = calculateBaseReward,
})
