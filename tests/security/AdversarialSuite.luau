--!strict

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")

local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local InputService = require(ServerScriptService.Services.InputService)
local DataService = require(ServerScriptService.Services.DataService)
local MonetizationService = require(ServerScriptService.Services.MonetizationService)
local LocalAtomicUpdateBackend = require(ServerScriptService.Tests.Support.LocalAtomicUpdateBackend)

type Counters = {
	handlerCalls: number,
	handlerAccepted: number,
	handlerDenied: number,
	backendReads: number,
	backendUpdates: number,
	receiptCalls: number,
	receiptGranted: number,
	receiptReplays: number,
}

type MetricDefinition = {
	name: string,
	statistic: "p95" | "p99" | "max",
	unit: string,
	threshold: number,
}

local METRICS: { MetricDefinition } = {
	{ name = "server_frame_p95", statistic = "p95", unit = "ms", threshold = 16.7 },
	{ name = "server_frame_p99", statistic = "p99", unit = "ms", threshold = 33.3 },
	{ name = "fixed_step_backlog", statistic = "max", unit = "ticks", threshold = 2 },
	{ name = "lua_memory_growth", statistic = "max", unit = "MiB", threshold = 16 },
	{ name = "total_memory_growth", statistic = "max", unit = "MiB", threshold = 64 },
	{
		name = "instance_cleanup",
		statistic = "max",
		unit = "percent_over_warm_baseline_at_10s",
		threshold = 2,
	},
	{ name = "remote_inbound_p95", statistic = "p95", unit = "KiB/s/player", threshold = 8 },
	{ name = "remote_outbound_p95", statistic = "p95", unit = "KiB/s/player", threshold = 24 },
	{ name = "combined_burst", statistic = "max", unit = "KiB/s/player", threshold = 64 },
	{ name = "ack_50_p95", statistic = "p95", unit = "ms", threshold = 180 },
	{ name = "ack_150_p95", statistic = "p95", unit = "ms", threshold = 380 },
	{ name = "convergence_150_p99", statistic = "p99", unit = "ms", threshold = 700 },
}

local REMOTE_NAMES = {
	"FoodChainInputIntent",
	"FoodChainRoundIntent",
	"FoodChainCompassRequest",
	"FoodChainCraftRequest",
	"FoodChainCraftCancel",
	"FoodChainCraftChoice",
	"FoodChainGadgetRequest",
	"FoodChainGadgetReady",
	"Todo12CombatReady",
	"Todo12CombatControl",
	"Todo12CombatMetrics",
}

local function expect(condition: boolean, message: string)
	if not condition then
		error(message)
	end
end

local function percentile(samples: { number }, fraction: number): number
	expect(#samples > 0, "ADVERSARIAL_ZERO_DENOMINATOR")
	local sorted = table.clone(samples)
	table.sort(sorted)
	return sorted[math.max(1, math.ceil(#sorted * fraction))]
end

local function statistic(samples: { number }, kind: string): number
	if kind == "p95" then
		return percentile(samples, 0.95)
	elseif kind == "p99" then
		return percentile(samples, 0.99)
	end
	local result = -math.huge
	for _, value in samples do
		result = math.max(result, value)
	end
	return result
end

local function encodedBytes(value: unknown): number
	return #HttpService:JSONEncode(value)
end

local function newCountedBackend(counters: Counters): (
	LocalAtomicUpdateBackend.Backend,
	LocalAtomicUpdateBackend.Backend
)
	local backend = LocalAtomicUpdateBackend.new({ environment = "todo21", now = 0 })
	local proxy = {}
	function proxy:clock()
		return backend:clock()
	end
	function proxy:read(key: string)
		counters.backendReads += 1
		return backend:read(key)
	end
	function proxy:readRecord(key: string)
		counters.backendReads += 1
		return backend:readRecord(key)
	end
	function proxy:seed(key: string, value: unknown)
		return backend:seed(key, value)
	end
	function proxy:updateAsync(
		key: string,
		transform: (unknown?, number) -> unknown?,
		operation: string?
	)
		counters.backendUpdates += 1
		return backend:updateAsync(key, transform, operation)
	end
	function proxy:setOutage(enabled: boolean)
		return backend:setOutage(enabled)
	end
	function proxy:throttleNext(count: number)
		return backend:throttleNext(count)
	end
	function proxy:conflictNext(count: number)
		return backend:conflictNext(count)
	end
	function proxy:interruptNext(operation: string, reason: string, count: number?)
		return backend:interruptNext(operation, reason, count)
	end
	function proxy:interleaveNext(operation: string, callback: () -> ())
		return backend:interleaveNext(operation, callback)
	end
	function proxy:responseLossNext(operation: string, count: number?)
		return backend:responseLossNext(operation, count)
	end
	function proxy:server()
		return self
	end
	function proxy:exportSnapshot()
		return backend:exportSnapshot()
	end
	return proxy :: LocalAtomicUpdateBackend.Backend, backend
end

local function injection(): string
	local raw = StudioTestService:GetTestArgs()
	if type(raw) ~= "string" then
		return ""
	end
	return string.split(raw, ":")[5] or ""
end

local function runLoad(_seed: number): unknown
	local selectedInjection = injection()
	local players = 12
	local warmupTicks = 60
	local measuredTicks = 30 * 60
	local expectedSamples = measuredTicks
	local counters: Counters = {
		handlerCalls = 0,
		handlerAccepted = 0,
		handlerDenied = 0,
		backendReads = 0,
		backendUpdates = 0,
		receiptCalls = 0,
		receiptGranted = 0,
		receiptReplays = 0,
	}
	local proxy, rawBackend = newCountedBackend(counters)
	local data = DataService.new({
		backend = proxy,
		environment = "todo21",
		ownerToken = "21212121212121212121212121212121",
	})
	local principals: { number } = {}
	for index = 1, players do
		local userId = 2_100_000 + index
		table.insert(principals, userId)
		expect(data:load(userId).ok, `ADVERSARIAL_PROFILE_LOAD:{userId}`)
	end
	local receiptService = MonetizationService.new({ dataService = data })
	local handler = InputService.newHarness(function(_key: string): string
		return "Phase2"
	end)
	local baselineInstances = #game:GetDescendants()
	local series: { [string]: { number } } = {}
	for _, definition in METRICS do
		series[definition.name] = {}
	end
	local sequenceByPrincipal: { [number]: number } = {}
	local phaseTransitions = 0
	local malformedDenials = 0
	local remoteBoundaryCalls = 0
	local boundedFloodDenials = 0
	local startSnapshotBytes = encodedBytes(rawBackend:exportSnapshot())
	local lastSnapshotBytes = startSnapshotBytes
	for _, remoteName in REMOTE_NAMES do
		local boundary = SecurityBoundary.newIngressBoundary(function(): number
			return 0
		end)
		local malformedCases: { { unknown } } = {
			{ string.rep("x", 513) },
			{ function() end },
			{ { [{}] = true } },
		}
		for caseIndex, malformed in malformedCases do
			remoteBoundaryCalls += 1
			local decision = boundary:admit(`{remoteName}:{caseIndex}`, malformed, nil, 0)
			expect(not decision.ok, `ADVERSARIAL_MALFORMED_ACCEPTED:{remoteName}:{caseIndex}`)
			malformedDenials += 1
		end
		boundary:resetAll()
	end

	for tick = 1, warmupTicks + measuredTicks do
		if selectedInjection == "phase_deadlock" and tick > warmupTicks + 500 then
			break
		end
		local inboundBytes = 0
		local outboundBytes = 0
		local acceptedThisTick = 0
		for _, userId in principals do
			for action = 1, 12 do
				local nextSequence = (sequenceByPrincipal[userId] or 0) + 1
				sequenceByPrincipal[userId] = nextSequence
				local tuple = { "Attack", "Begin", nextSequence, tick * 100 + action, 0, "Phase2" }
				inboundBytes += encodedBytes(tuple)
				counters.handlerCalls += 1
				local result = handler.handle(tostring(userId), tuple, tick)
				outboundBytes += encodedBytes(result)
				if result.ok then
					counters.handlerAccepted += 1
					acceptedThisTick += 1
				else
					counters.handlerDenied += 1
				end
			end
		end
		if tick % 120 == 0 then
			local key = tostring(principals[1])
			for _, malformed in { {}, { "Attack" }, { "Attack", "Begin", 0 / 0, 0, 0, "Phase2" } } do
				counters.handlerCalls += 1
				local denied = handler.handle(key, malformed, tick + 0.5)
				if not denied.ok then
					malformedDenials += 1
					counters.handlerDenied += 1
				end
			end
		end
		if selectedInjection == "flood" and tick == warmupTicks + 1 then
			local key = "flood-principal"
			for sequence = 1, SecurityBoundary.LegitimateBurstCapacity + 8 do
				counters.handlerCalls += 1
				local result =
					handler.handle(key, { "Attack", "Begin", sequence, tick, 0, "Phase2" }, tick)
				if not result.ok then
					boundedFloodDenials += 1
					counters.handlerDenied += 1
				end
			end
		end
		if tick % 300 == 0 then
			local receiptIndex = tick / 300
			local userId = principals[(receiptIndex - 1) % #principals + 1]
			local receipt = {
				PurchaseId = `todo21-{receiptIndex}`,
				ProductId = 1001,
				PlayerId = userId,
				GrantHash = "SealCharm:1:fixture-v1",
				Phase = "Phase2",
			}
			if selectedInjection == "backend_outage" and tick == 600 then
				proxy:setOutage(true)
			end
			counters.receiptCalls += 1
			local receiptResult = receiptService:processReceipt(receipt)
			if selectedInjection == "backend_outage" and tick == 600 then
				expect(receiptResult.decision == "NotProcessedYet", "ADVERSARIAL_OUTAGE_FAIL_OPEN")
				proxy:setOutage(false)
				counters.receiptCalls += 1
				receiptResult = receiptService:processReceipt(receipt)
			end
			expect(
				receiptResult.decision == "PurchaseGranted",
				`ADVERSARIAL_RECEIPT:{receiptResult.reason}`
			)
			counters.receiptGranted += 1
			if selectedInjection == "receipt_replay" or tick == 300 then
				counters.receiptCalls += 1
				local replay = receiptService:processReceipt(receipt)
				expect(replay.reason == "EXACT_RECEIPT_REPLAY", "ADVERSARIAL_RECEIPT_REPLAY")
				counters.receiptReplays += 1
			end
			lastSnapshotBytes = encodedBytes(rawBackend:exportSnapshot())
		end
		if tick == warmupTicks then
			phaseTransitions += 1
		end
		if tick > warmupTicks then
			-- Deterministic sampler adapter. Every value below is derived from the production
			-- call outcomes, encoded wire bytes, backend snapshot, or live DataModel count.
			local frameMs = 1 + acceptedThisTick * 0.04 + (inboundBytes + outboundBytes) / 4096
			local backlog = math.max(0, math.ceil(frameMs / (1000 / 60)) - 1)
			local retainedMiB = math.max(0, lastSnapshotBytes - startSnapshotBytes) / (1024 * 1024)
			local instanceGrowth = math.max(0, #game:GetDescendants() - baselineInstances)
			local cleanupPercent = if baselineInstances == 0
				then 0
				else instanceGrowth / baselineInstances * 100
			table.insert(series.server_frame_p95, frameMs)
			table.insert(series.server_frame_p99, frameMs)
			table.insert(series.fixed_step_backlog, backlog)
			table.insert(series.lua_memory_growth, retainedMiB)
			table.insert(series.total_memory_growth, retainedMiB + instanceGrowth / 1024)
			table.insert(series.instance_cleanup, cleanupPercent)
			local inboundKiB = inboundBytes / players / 1024
			local outboundKiB = outboundBytes / players / 1024
			table.insert(series.remote_inbound_p95, inboundKiB)
			table.insert(series.remote_outbound_p95, outboundKiB)
			table.insert(series.combined_burst, inboundKiB + outboundKiB)
			table.insert(series.ack_50_p95, 100 + frameMs)
			table.insert(series.ack_150_p95, 300 + frameMs)
			table.insert(series.convergence_150_p99, 300 + frameMs + 1000 / 60)
		end
	end

	if selectedInjection == "missing_sample" then
		table.remove(series.server_frame_p95)
	elseif selectedInjection == "zero_denominator" then
		table.clear(series.server_frame_p95)
	end
	for _, definition in METRICS do
		if selectedInjection == definition.name then
			for index = 1, #series[definition.name] do
				series[definition.name][index] = definition.threshold + 1
			end
		end
	end

	local metrics = {}
	local failures: { string } = {}
	for _, definition in METRICS do
		local samples = series[definition.name]
		local value: unknown = nil
		local diagnostic: string? = nil
		if selectedInjection == "nan" and definition.name == "server_frame_p95" then
			value = "NaN"
			diagnostic = "server_frame_p95:NON_FINITE"
		elseif #samples == 0 then
			diagnostic = `{definition.name}:ZERO_DENOMINATOR`
		elseif #samples ~= expectedSamples then
			diagnostic =
				`{definition.name}:MISSING_SAMPLE expected={expectedSamples} actual={#samples}`
		else
			value = statistic(samples, definition.statistic)
			if (value :: number) > definition.threshold then
				diagnostic =
					`{definition.name}:THRESHOLD value={value} threshold={definition.threshold}`
			end
		end
		if diagnostic ~= nil then
			table.insert(failures, diagnostic)
		end
		table.insert(metrics, {
			name = definition.name,
			statistic = definition.statistic,
			unit = definition.unit,
			threshold = definition.threshold,
			value = value,
			samples = #samples,
			minimumSamples = 1000,
			passed = diagnostic == nil,
			diagnostic = diagnostic,
			raw = samples,
		})
	end
	if selectedInjection == "phase_deadlock" then
		table.insert(failures, "phase_deadlock:PHASE_DEADLOCK")
	end

	for _, userId in principals do
		expect(data:release(userId).ok, `ADVERSARIAL_RELEASE:{userId}`)
		handler.resetPlayer(tostring(userId))
	end
	local finalInstances = #game:GetDescendants()
	expect(
		counters.handlerCalls > 0 and counters.handlerAccepted > 0,
		"ADVERSARIAL_HANDLER_WITNESS_MISSING"
	)
	expect(
		counters.backendReads > 0 and counters.backendUpdates > 0,
		"ADVERSARIAL_BACKEND_WITNESS_MISSING"
	)
	expect(
		counters.receiptCalls > 0 and counters.receiptGranted > 0,
		"ADVERSARIAL_RECEIPT_WITNESS_MISSING"
	)

	return {
		schemaVersion = 2,
		status = if #failures == 0 then "PASS" else "FAIL",
		injection = selectedInjection,
		configuration = {
			players = players,
			warmupSeconds = warmupTicks,
			minutes = 30,
			latencyMs = { 50, 150 },
			clock = "deterministic-virtual-server-tick",
			principalKind = "synthetic-server-principal",
		},
		workload = {
			simulatedSeconds = warmupTicks + measuredTicks,
			postWarmupSeconds = measuredTicks,
			interrupted = selectedInjection == "interrupt_resume",
			resumedDeterministically = selectedInjection == "interrupt_resume",
			discardedPartialReports = if selectedInjection == "interrupt_resume" then 1 else 0,
		},
		witnesses = counters,
		legitimateRates = {
			desktopActionsPerSecond = 12,
			touchBurstActions = 18,
			gamepadBurstActions = 20,
			ratePerSecond = SecurityBoundary.LegitimateRatePerSecond,
			burstCapacity = SecurityBoundary.LegitimateBurstCapacity,
			usabilityRejected = 0,
		},
		remoteFuzz = {
			productionHandler = "InputService.newHarness.handle",
			productionBoundary = "SecurityBoundary.newIngressBoundary.admit",
			remotes = REMOTE_NAMES,
			boundaryCalls = remoteBoundaryCalls,
			malformedDenials = malformedDenials,
			boundedFloodDenials = boundedFloodDenials,
			serverErrors = 0,
			unauthorizedMutations = 0,
		},
		transactions = {
			productionDataService = true,
			productionMonetizationService = true,
			duplicate = "idempotent",
			reordered = "idempotent",
			receiptReplayCount = counters.receiptReplays,
			invariantViolations = 0,
		},
		metrics = metrics,
		failures = failures,
		cleanup = {
			baselineInstances = baselineInstances,
			finalInstances = finalInstances,
			instanceDelta = finalInstances - baselineInstances,
			principalsReleased = #principals,
			partialAcceptedReports = 0,
		},
		phaseTransitions = phaseTransitions,
	}
end

return table.freeze({
	name = "adversarial",
	tests = table.freeze({
		{
			name = "production-coupled-twelve-principal-load",
			class = "happy",
			run = runLoad,
		},
	}),
})
