--!strict

local Movement = table.freeze({
	WalkSpeedStudsPerSecond = 16,
})

local Collection = table.freeze({
	PickupClaimTicks = 0,
})

local Altar = table.freeze({
	ChannelTicks = 150,
	StartLockBeforeTransitionTicks = 180,
})

return table.freeze({
	Movement = Movement,
	Collection = Collection,
	Altar = Altar,
})
