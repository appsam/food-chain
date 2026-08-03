--!strict

return table.freeze({
	Server = table.freeze({ FrameP95Ms = 16.7, FrameP99Ms = 33.3, FixedStepBacklogTicks = 2 }),
	Client = table.freeze({ DesktopGamepadP95Ms = 25, PhoneTabletP95Ms = 33.3, AllP99Ms = 50 }),
	Memory = table.freeze({
		LuaHeapGrowthMiB = 16,
		TotalGrowthMiB = 64,
		InstanceGrowthFraction = 0.02,
		ObservationSeconds = 10,
	}),
	Remote = table.freeze({ InboundP95KiBps = 8, OutboundP95KiBps = 24, CombinedBurstKiBps = 64 }),
	Network = table.freeze({ AckP95At50Ms = 180, AckP95At150Ms = 380, ConvergenceP99At150Ms = 700 }),
	Samples = table.freeze({ Minimum = 1000 }),
	Timing = table.freeze({
		ReadinessSeconds = 60,
		WatchdogSeconds = 75,
		BootstrapWallSeconds = 90,
		PostReadySeconds = 525,
		CleanupSeconds = 15,
		FullProcessWallSeconds = 615,
	}),
})
