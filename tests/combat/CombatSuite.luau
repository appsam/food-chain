--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")

local Combat = require(ReplicatedStorage.Shared.Config.Combat)
local Performance = require(ReplicatedStorage.Shared.Config.Performance)
local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
local PerformanceSampler = require(ReplicatedStorage.Shared.Combat.PerformanceSampler)
local CombatService = require(ServerScriptService.Services.CombatService)

type TestCase = { name: string, class: "happy" | "failure", run: (number) -> unknown }

local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function truthy(value: unknown, label: string)
	if not value then
		error(label)
	end
end

local function fixture(phase: string?)
	local world = {
		historicalLos = true,
		currentLos = true,
		wallX = nil :: number?,
	}
	local model = CombatModel.new({
		seed = 41001,
		phase = phase or "Phase2",
		historicalLineOfSight = function(_from: Vector3, _to: Vector3, _tick: number): boolean
			return world.historicalLos
		end,
		currentLineOfSight = function(_from: Vector3, _to: Vector3): boolean
			return world.currentLos
		end,
		sweep = function(from: Vector3, to: Vector3): Vector3
			local wallX = world.wallX
			if wallX ~= nil and from.X < wallX and to.X >= wallX then
				return Vector3.new(wallX - 0.25, to.Y, to.Z)
			end
			return to
		end,
	})
	return model, world
end

local function seedDuel(model: any, health: number?)
	model.seedPlayer(101, Vector3.new(0, 0, 0), 0, health or 1000)
	model.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, health or 1000)
	model.recordGeometry(594)
end

local tests: { TestCase } = {}

local function simulatePerformanceSchedule(renderHz: number)
	local sampler = PerformanceSampler.new({
		sampleCount = 1000,
		frameWarmupSamples = 60,
		observationWarmupSamples = 100,
		observationHz = 100,
		intentHz = 60,
		intentCount = 1050,
	})
	local deltaSeconds = 1 / renderHz
	while not PerformanceSampler.isComplete(sampler) do
		PerformanceSampler.step(sampler, deltaSeconds, 48, 64)
	end
	return sampler
end

local function rawChunk(length: number)
	local values = {}
	for _, name in PerformanceSampler.RawVectorNames do
		values[name] = {}
		for index = 1, length do
			table.insert(values[name], index)
		end
	end
	return values
end

table.insert(tests, {
	name = "performance-sampler-is-render-rate-independent",
	class = "happy",
	run = function(_seed: number)
		local schedules = {}
		for _, renderHz in { 15, 60, 240 } do
			local sampler = simulatePerformanceSchedule(renderHz)
			equal(#sampler.frameDurationsSeconds, 1000, `frame count {renderHz}`)
			equal(#sampler.observations, 1000, `observation count {renderHz}`)
			equal(#sampler.intentScheduledSeconds, 1050, `intent count {renderHz}`)
			equal(sampler.observationMeasuredSeconds, 10, `observation duration {renderHz}`)
			local frameSeconds = 0
			for _, duration in sampler.frameDurationsSeconds do
				frameSeconds += duration
			end
			truthy(
				math.abs(frameSeconds - 1000 / renderHz) < 1e-6,
				`consecutive frame duration {renderHz}`
			)
			equal(
				sampler.intentScheduledSeconds[1050],
				17.5,
				`fixed 60Hz intent deadline {renderHz}`
			)
			table.insert(schedules, sampler.intentScheduledSeconds)
		end
		for index = 1, 1050 do
			equal(schedules[1][index], schedules[2][index], `15/60 intent {index}`)
			equal(schedules[2][index], schedules[3][index], `60/240 intent {index}`)
		end
		local ordered = {}
		for index = 1, 1000 do
			table.insert(ordered, index)
		end
		equal(PerformanceSampler.percentile(ordered, 0.95), 950, "1..1000 p95")
		equal(PerformanceSampler.percentile(ordered, 0.99), 990, "1..1000 p99")
		equal(PerformanceSampler.maximum(ordered), 1000, "1..1000 max")
		return { renderRates = { 15, 60, 240 }, samples = 1000, intents = 1050 }
	end,
})

table.insert(tests, {
	name = "raw-performance-chunks-validate-atomically",
	class = "failure",
	run = function(_seed: number)
		local destination = PerformanceSampler.newRawSeries()
		local valid = rawChunk(25)
		local accepted, reason = PerformanceSampler.appendValidatedChunk(destination, 1, valid, 100)
		truthy(accepted, `valid chunk rejected: {tostring(reason)}`)
		equal(#destination.ackSamplesMs, 25, "valid chunk append")
		truthy(
			not PerformanceSampler.hasExactRawLengths(destination, 1000),
			"short final lengths rejected"
		)

		local before = #destination.ackSamplesMs
		local short = rawChunk(25)
		table.remove(short.remoteCombinedKiBps)
		local shortAccepted, shortReason =
			PerformanceSampler.appendValidatedChunk(destination, 26, short, 100)
		truthy(not shortAccepted, "short auxiliary vector rejected")
		equal(shortReason, "RAW_SAMPLE_ROW_LENGTH_INVALID", "short vector reason")
		for _, name in PerformanceSampler.RawVectorNames do
			equal(#destination[name], before, `atomic destination {name}`)
		end

		local invalid = rawChunk(25)
		invalid.luaHeapMiB[4] = 0 / 0
		local invalidAccepted, invalidReason =
			PerformanceSampler.appendValidatedChunk(destination, 26, invalid, 100)
		truthy(not invalidAccepted, "NaN rejected")
		equal(invalidReason, "RAW_SAMPLE_INVALID", "NaN reason")
		invalid.luaHeapMiB[4] = math.huge
		truthy(
			not PerformanceSampler.appendValidatedChunk(destination, 26, invalid, 100),
			"infinity rejected"
		)
		invalid.luaHeapMiB[4] = -1
		truthy(
			not PerformanceSampler.appendValidatedChunk(destination, 26, invalid, 100),
			"negative rejected"
		)
		truthy(
			not PerformanceSampler.appendValidatedChunk(destination, 1, valid, 100),
			"duplicate order rejected"
		)
		truthy(
			not PerformanceSampler.appendValidatedChunk(destination, 51, valid, 100),
			"future order rejected"
		)

		local sampler = PerformanceSampler.new({
			sampleCount = 1000,
			frameWarmupSamples = 0,
			observationWarmupSamples = 0,
			observationHz = 100,
			intentHz = 60,
			intentCount = 0,
		})
		for _ = 1, 1000 do
			PerformanceSampler.step(sampler, 0.01, 48, 64)
		end
		local inbound = 0
		local outbound = 0
		for _, observation in sampler.observations do
			inbound += observation.inboundKiBps * observation.intervalSeconds * 1024
			outbound += observation.outboundKiBps * observation.intervalSeconds * 1024
		end
		truthy(math.abs(inbound - 48 * 1000) < 1e-6, "inbound byte conservation")
		truthy(math.abs(outbound - 64 * 1000) < 1e-6, "outbound byte conservation")
		return { atomic = true, byteConservation = true }
	end,
})

table.insert(tests, {
	name = "studio-surrogates-preserve-production-user-id-authority",
	class = "failure",
	run = function(_seed: number)
		local resolveAuthoritativeUserId = CombatService.resolveAuthoritativeUserId
		local studioZero = resolveAuthoritativeUserId(0, true, 1)
		local studioNegativeOne = resolveAuthoritativeUserId(-1, true, 2)
		local studioNegativeTwo = resolveAuthoritativeUserId(-2, true, 3)
		truthy(
			studioZero ~= nil and studioZero > 0,
			"Studio UserId 0 receives a positive surrogate"
		)
		truthy(
			studioNegativeOne ~= nil and studioNegativeOne > 0,
			"Studio UserId -1 receives a positive surrogate"
		)
		truthy(
			studioNegativeTwo ~= nil and studioNegativeTwo > 0,
			"Studio UserId -2 receives a positive surrogate"
		)
		truthy(
			studioZero ~= studioNegativeOne and studioNegativeOne ~= studioNegativeTwo,
			"Studio surrogates are distinct"
		)
		equal(resolveAuthoritativeUserId(0, true, 1), studioZero, "Studio surrogate stable")
		equal(resolveAuthoritativeUserId(101, false, 1), 101, "production identity unchanged")
		equal(resolveAuthoritativeUserId(0, false, 1), nil, "production rejects zero")
		equal(resolveAuthoritativeUserId(-1, false, 1), nil, "production rejects negative")
		equal(resolveAuthoritativeUserId(1.5, true, 1), nil, "noninteger rejected")

		local model = fixture()
		model.seedPlayer(101, Vector3.zero, 0, 1000)
		local duplicateOk, duplicateError = pcall(function()
			model.seedPlayer(101, Vector3.zero, 0, 1000)
		end)
		truthy(not duplicateOk, "duplicate authoritative identity rejected")
		truthy(
			type(duplicateError) == "string"
				and string.find(duplicateError, "COMBAT_USER_ID_DUPLICATE", 1, true) ~= nil,
			"duplicate rejection reason"
		)
		return {
			studioRawUserIds = { 0, -1, -2 },
			productionPositive = 101,
			duplicateRejected = true,
		}
	end,
})

local function todo12Mode(expected: string): boolean
	local args = StudioTestService:GetTestArgs()
	if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo12:" then
		return false
	end
	return string.split(args, ":")[3] == expected
end

local function todo12NetworkProfile(): string?
	local args = StudioTestService:GetTestArgs()
	if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo12:" then
		return nil
	end
	local profile = string.split(args, ":")[11]
	if profile == "0" or profile == "50" or profile == "150" then
		return profile
	end
	return nil
end

local function waitUntil(predicate: () -> boolean, timeoutSeconds: number, reason: string)
	local startedAt = os.clock()
	while not predicate() do
		if os.clock() - startedAt >= timeoutSeconds then
			error(reason)
		end
		task.wait(0.05)
	end
end

local function countMap(values: { [number]: unknown }): number
	local count = 0
	for _ in values do
		count += 1
	end
	return count
end

local function requireSeries(values: { number }, label: string): { number }
	equal(#values, Performance.Samples.Minimum, `{label} raw sample denominator`)
	for index, value in values do
		truthy(
			type(value) == "number"
				and value == value
				and value ~= math.huge
				and value ~= -math.huge
				and value >= 0,
			`{label} finite sample {index}`
		)
	end
	return values
end

local function percentile(values: { number }, fraction: number): number
	local ordered = table.clone(values)
	table.sort(ordered)
	return ordered[math.clamp(math.ceil(#ordered * fraction), 1, #ordered)]
end

local function maximum(values: { number }): number
	local result = -math.huge
	for _, value in values do
		result = math.max(result, value)
	end
	return result
end

local function verifyPerformanceSeries(
	raw,
	frameP95Limit: number,
	frameP99Limit: number,
	label: string
)
	local frames =
		requireSeries(raw.frameDurationsMs or raw.serverFrameDurationsMs, `{label} frame`)
	local luaHeap = requireSeries(raw.luaHeapMiB, `{label} Lua heap`)
	local totalMemory = requireSeries(raw.totalMemoryMiB, `{label} total memory`)
	local instances = requireSeries(raw.instanceCounts, `{label} instances`)
	local inbound = requireSeries(raw.remoteInboundKiBps, `{label} Remote inbound`)
	local outbound = requireSeries(raw.remoteOutboundKiBps, `{label} Remote outbound`)
	local combined = requireSeries(raw.remoteCombinedKiBps, `{label} Remote combined`)
	truthy(instances[1] > 0, `{label} instance baseline denominator`)
	local summary = {
		frameP95Ms = percentile(frames, 0.95),
		frameP99Ms = percentile(frames, 0.99),
		luaHeapGrowthMiB = maximum(luaHeap) - luaHeap[1],
		totalMemoryGrowthMiB = maximum(totalMemory) - totalMemory[1],
		instanceGrowthFraction = (maximum(instances) - instances[1]) / instances[1],
		remoteInboundP95KiBps = percentile(inbound, 0.95),
		remoteOutboundP95KiBps = percentile(outbound, 0.95),
		remoteCombinedMaxKiBps = maximum(combined),
	}
	truthy(
		summary.frameP95Ms <= frameP95Limit,
		`{label} frame p95 budget actual={summary.frameP95Ms} limit={frameP95Limit}`
	)
	truthy(
		summary.frameP99Ms <= frameP99Limit,
		`{label} frame p99 budget actual={summary.frameP99Ms} limit={frameP99Limit}`
	)
	truthy(
		summary.luaHeapGrowthMiB <= Performance.Memory.LuaHeapGrowthMiB,
		`{label} Lua heap budget`
	)
	truthy(
		summary.totalMemoryGrowthMiB <= Performance.Memory.TotalGrowthMiB,
		`{label} total memory budget`
	)
	truthy(
		summary.instanceGrowthFraction <= Performance.Memory.InstanceGrowthFraction,
		`{label} instance budget`
	)
	truthy(
		summary.remoteInboundP95KiBps <= Performance.Remote.InboundP95KiBps,
		`{label} inbound budget`
	)
	truthy(
		summary.remoteOutboundP95KiBps <= Performance.Remote.OutboundP95KiBps,
		`{label} outbound budget`
	)
	truthy(
		summary.remoteCombinedMaxKiBps <= Performance.Remote.CombinedBurstKiBps,
		`{label} burst budget`
	)
	return summary
end

table.insert(tests, {
	name = "integer-tick-chain-contract",
	class = "happy",
	run = function(_seed: number)
		equal(Combat.BasicChain[1].StartupTicks, 11, "B1 startup")
		equal(Combat.BasicChain[1].ActiveTicks, 6, "B1 active")
		equal(Combat.BasicChain[2].StartTicks, 30, "B2 start")
		equal(Combat.BasicChain[2].StartupTicks, 12, "B2 startup")
		equal(Combat.BasicChain[3].StartTicks, 63, "B3 start")
		equal(Combat.BasicChain[3].StartupTicks, 15, "B3 startup")
		equal(Combat.BasicResetTicks[1], 54, "B1 reset")
		equal(Combat.BasicResetTicks[2], 108, "B2 reset")
		equal(Combat.BasicResetTicks[3], 162, "B3 reset")
		for acceptedTick = 17, 30 do
			local model = fixture()
			seedDuel(model)
			truthy(
				model.submit(101, {
					sequence = 1,
					action = "Attack",
					state = "Begin",
					clientTick = 0,
					cameraYaw = 0,
					rttMs = 100,
				}, 0).ok,
				"B1"
			)
			local result = model.submit(101, {
				sequence = 2,
				action = "Attack",
				state = "Begin",
				clientTick = acceptedTick,
				cameraYaw = 0,
				rttMs = 100,
			}, acceptedTick)
			truthy(
				result.ok and result.stage == 2 and result.hitTick == 42,
				`B2 tick {acceptedTick}`
			)
		end
		for acceptedTick = 48, 63 do
			local model = fixture()
			seedDuel(model)
			truthy(
				model.submit(101, {
					sequence = 1,
					action = "Attack",
					state = "Begin",
					clientTick = 0,
					cameraYaw = 0,
					rttMs = 100,
				}, 0).ok,
				"B1"
			)
			truthy(
				model.submit(101, {
					sequence = 2,
					action = "Attack",
					state = "Begin",
					clientTick = 17,
					cameraYaw = 0,
					rttMs = 100,
				}, 17).ok,
				"B2"
			)
			local result = model.submit(101, {
				sequence = 3,
				action = "Attack",
				state = "Begin",
				clientTick = acceptedTick,
				cameraYaw = 0,
				rttMs = 100,
			}, acceptedTick)
			truthy(
				result.ok and result.stage == 3 and result.hitTick == 78,
				`B3 tick {acceptedTick}`
			)
		end
		return { b2Ticks = 14, b3Ticks = 16, resetTicks = Combat.BasicResetTicks }
	end,
})

table.insert(tests, {
	name = "studio-two-client-production-combat-happy",
	class = "happy",
	run = function(_seed: number)
		if not todo12Mode("happy") then
			return { skipped = "non-todo12-happy" }
		end
		waitUntil(function(): boolean
			local diagnostics = CombatService.getStudioDiagnostics()
			return #Players:GetPlayers() == 2 and diagnostics ~= nil and diagnostics.ready == 2
		end, 60, "COMBAT_STUDIO_READY_TIMEOUT")
		local evidence: { [string]: unknown } = {}
		local profile = todo12NetworkProfile()
		if profile == nil then
			error("network profile supplied by exact Studio wrapper")
		end
		truthy(CombatService.beginStudioProfile(profile), `network profile {profile}`)
		waitUntil(function(): boolean
			local diagnostics = CombatService.getStudioDiagnostics()
			local state = if diagnostics == nil then nil else diagnostics.profiles[profile]
			if state == nil then
				return false
			end
			for userId, client in state.clientEvidence do
				if client.invalidReason ~= nil then
					error(`COMBAT_RAW_EVIDENCE_INVALID:{profile}:{userId}:{client.invalidReason}`)
				end
				if not client.complete then
					return false
				end
			end
			return state.validated == 2100
				and countMap(state.clientEvidence) == 2
				and #state.serverEvidence.serverFrameDurationsMs == Performance.Samples.Minimum
				and #state.serverEvidence.luaHeapMiB == Performance.Samples.Minimum
		end, 90, `COMBAT_PROFILE_TIMEOUT:{profile}`)
		local diagnostics = CombatService.getStudioDiagnostics()
		local state = diagnostics.profiles[profile]
		equal(state.validated, 2100, `validated intents {profile}`)
		truthy(state.modelAccepted > 0, `production model boundary {profile}`)
		equal(state.networkProfileSource, "StudioNetworkSettings", `network source {profile}`)
		local recomputed = { clients = {}, server = nil }
		for userId, client in state.clientEvidence do
			equal(client.samples, Performance.Samples.Minimum, `samples {profile}:{userId}`)
			equal(
				client.networkSamples,
				Performance.Samples.Minimum,
				`network samples {profile}:{userId}`
			)
			equal(
				client.frameSamples,
				Performance.Samples.Minimum,
				`frame samples {profile}:{userId}`
			)
			equal(
				client.observationSamples,
				Performance.Samples.Minimum,
				`observation samples {profile}:{userId}`
			)
			truthy(client.networkWarmupSamples > 0, `network warmup {profile}:{userId}`)
			truthy(client.frameWarmupSamples > 0, `frame warmup {profile}:{userId}`)
			truthy(client.observationWarmupSamples > 0, `observation warmup {profile}:{userId}`)
			equal(
				client.networkMeasuredFirstSample,
				client.networkWarmupSamples + 1,
				`network first measured sample {profile}:{userId}`
			)
			equal(
				client.networkMeasuredLastSample,
				client.networkWarmupSamples + client.samples,
				`network last measured sample {profile}:{userId}`
			)
			equal(
				client.observationMeasuredFirstSample,
				client.observationWarmupSamples + 1,
				`observation first measured sample {profile}:{userId}`
			)
			equal(
				client.observationMeasuredLastSample,
				client.observationWarmupSamples + client.observationSamples,
				`observation last measured sample {profile}:{userId}`
			)
			truthy(
				client.observationIntervalSeconds >= 0.01,
				`client observation frequency <=100Hz {profile}:{userId}`
			)
			truthy(
				client.observationSeconds >= Performance.Memory.ObservationSeconds,
				`client observation duration {profile}:{userId}`
			)
			equal(client.invalidReason, nil, `raw validation {profile}:{userId}`)
			equal(
				client.networkProfileSource,
				"StudioNetworkSettings",
				`client network source {profile}:{userId}`
			)
			local ackSamples = requireSeries(client.raw.ackSamplesMs, `ack {profile}:{userId}`)
			local convergenceSamples =
				requireSeries(client.raw.convergenceSamplesMs, `convergence {profile}:{userId}`)
			local ackLimit = if profile == "150" then 380 else 180
			local clientSummary = verifyPerformanceSeries(
				client.raw,
				Performance.Client.DesktopGamepadP95Ms,
				Performance.Client.AllP99Ms,
				`client {profile}:{userId}`
			)
			clientSummary.ackP95Ms = percentile(ackSamples, 0.95)
			clientSummary.ackP99Ms = percentile(ackSamples, 0.99)
			clientSummary.convergenceP95Ms = percentile(convergenceSamples, 0.95)
			clientSummary.convergenceP99Ms = percentile(convergenceSamples, 0.99)
			truthy(clientSummary.ackP95Ms <= ackLimit, `ack p95 {profile}:{userId}`)
			truthy(
				clientSummary.convergenceP99Ms <= Performance.Network.ConvergenceP99At150Ms,
				`convergence p99 {profile}:{userId}`
			)
			recomputed.clients[userId] = clientSummary
		end
		truthy(state.serverEvidence.frameWarmupSamples > 0, `server warmup {profile}`)
		truthy(
			state.serverEvidence.observationIntervalSeconds >= 0.01
				and state.serverEvidence.observationSeconds
					>= Performance.Memory.ObservationSeconds,
			`server observation duration {profile}`
		)
		equal(
			state.serverEvidence.frameSamples,
			Performance.Samples.Minimum,
			`server frame sample count {profile}`
		)
		equal(
			state.serverEvidence.observationSamples,
			Performance.Samples.Minimum,
			`server observation sample count {profile}`
		)
		recomputed.server = verifyPerformanceSeries(
			state.serverEvidence,
			Performance.Server.FrameP95Ms,
			Performance.Server.FrameP99Ms,
			`server {profile}`
		)
		local ownedCounts = requireSeries(
			state.serverEvidence.ownedInstanceCounts,
			`server owned instances {profile}`
		)
		truthy(ownedCounts[1] > 0, `server owned instance baseline {profile}`)
		equal(ownedCounts[#ownedCounts], ownedCounts[1], `server owned instance return {profile}`)
		truthy(
			diagnostics.model.diagnostics.backlogMax <= Performance.Server.FixedStepBacklogTicks,
			`fixed-step backlog budget {profile}`
		)
		evidence[profile] = state
		evidence.recomputed = recomputed
		return evidence
	end,
})

table.insert(tests, {
	name = "studio-two-client-production-combat-failure",
	class = "failure",
	run = function(_seed: number)
		if not todo12Mode("failure") then
			return { skipped = "non-todo12-failure" }
		end
		waitUntil(function(): boolean
			local diagnostics = CombatService.getStudioDiagnostics()
			return #Players:GetPlayers() == 2 and diagnostics ~= nil and diagnostics.ready == 2
		end, 60, "COMBAT_STUDIO_FAILURE_READY_TIMEOUT")
		equal(todo12NetworkProfile(), "0", "failure profile supplied by exact Studio wrapper")
		local before = CombatService.getStudioDiagnostics().model
		truthy(CombatService.beginStudioProfile("0"), "failure profile")
		waitUntil(function(): boolean
			local diagnostics = CombatService.getStudioDiagnostics()
			local state = if diagnostics == nil then nil else diagnostics.profiles["0"]
			if state == nil then
				return false
			end
			for userId, client in state.clientEvidence do
				if client.invalidReason ~= nil then
					error(`COMBAT_RAW_EVIDENCE_INVALID:0:{userId}:{client.invalidReason}`)
				end
				if not client.complete then
					return false
				end
			end
			return state.validated == 2100
				and countMap(state.clientEvidence) == 2
				and #state.serverEvidence.serverFrameDurationsMs == Performance.Samples.Minimum
				and #state.serverEvidence.luaHeapMiB == Performance.Samples.Minimum
		end, 90, "COMBAT_FAILURE_PROFILE_TIMEOUT")
		local after = CombatService.getStudioDiagnostics()
		local state = after.profiles["0"]
		truthy(state.modelRejected > 0, "attack-rate/replay boundary rejected")
		truthy(
			after.model.diagnostics.damagePackets >= before.diagnostics.damagePackets,
			"damage ledger monotonic"
		)
		return {
			validated = state.validated,
			rawClientEvidence = state.clientEvidence,
			rawServerEvidence = state.serverEvidence,
			modelAccepted = state.modelAccepted,
			modelRejected = state.modelRejected,
			diagnostics = after.model.diagnostics,
		}
	end,
})

table.insert(tests, {
	name = "chain-boundaries-distinct-taps-and-gates",
	class = "failure",
	run = function(_seed: number)
		local model = fixture()
		seedDuel(model)
		truthy(
			model.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 0,
				cameraYaw = 0,
				rttMs = 100,
			}, 0).ok,
			"B1 accepted"
		)
		equal(
			model.submit(101, {
				sequence = 2,
				action = "Attack",
				state = "End",
				clientTick = 17,
				cameraYaw = 0,
				rttMs = 100,
			}, 17).reason,
			"ATTACK_DISTINCT_BEGIN_REQUIRED",
			"held/end"
		)
		equal(
			model.submit(101, {
				sequence = 3,
				action = "Attack",
				state = "Begin",
				clientTick = 16,
				cameraYaw = 0,
				rttMs = 100,
			}, 16).reason,
			"BASIC_INPUT_WINDOW",
			"B2 early"
		)
		truthy(
			model.submit(101, {
				sequence = 4,
				action = "Attack",
				state = "Begin",
				clientTick = 30,
				cameraYaw = 0,
				rttMs = 100,
			}, 30).ok,
			"B2 last tick"
		)
		equal(
			model.submit(101, {
				sequence = 5,
				action = "Attack",
				state = "Begin",
				clientTick = 47,
				cameraYaw = 0,
				rttMs = 100,
			}, 47).reason,
			"BASIC_INPUT_WINDOW",
			"B3 early"
		)
		truthy(
			model.submit(101, {
				sequence = 6,
				action = "Attack",
				state = "Begin",
				clientTick = 63,
				cameraYaw = 0,
				rttMs = 100,
			}, 63).ok,
			"B3 last tick"
		)
		equal(
			model.submit(101, {
				sequence = 7,
				action = "Attack",
				state = "Begin",
				clientTick = 161,
				cameraYaw = 0,
				rttMs = 100,
			}, 161).reason,
			"BASIC_GATE",
			"restart before B3 gate"
		)
		truthy(
			model.submit(101, {
				sequence = 8,
				action = "Attack",
				state = "Begin",
				clientTick = 162,
				cameraYaw = 0,
				rttMs = 100,
			}, 162).ok,
			"restart at gate"
		)
		return model.snapshot()
	end,
})

table.insert(tests, {
	name = "active-windows-single-hit-on-every-integer-tick",
	class = "happy",
	run = function(_seed: number)
		for stage = 1, 3 do
			local model = fixture()
			seedDuel(model, 2000)
			model.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 0,
				cameraYaw = 0,
				rttMs = 100,
			}, 0)
			if stage >= 2 then
				model.submit(101, {
					sequence = 2,
					action = "Attack",
					state = "Begin",
					clientTick = 17,
					cameraYaw = 0,
					rttMs = 100,
				}, 17)
			end
			if stage >= 3 then
				model.submit(101, {
					sequence = 3,
					action = "Attack",
					state = "Begin",
					clientTick = 48,
					cameraYaw = 0,
					rttMs = 100,
				}, 48)
			end
			local startTick = if stage == 1 then 11 elseif stage == 2 then 42 else 78
			local activeTicks = Combat.BasicChain[stage].ActiveTicks
			model.step(startTick - 1)
			local before = model.snapshot().players[202].healthUnits
			for tick = startTick, startTick + activeTicks - 1 do
				model.step(tick)
				local expected = before - Combat.BasicChain[stage].Damage * 10
				equal(
					model.snapshot().players[202].healthUnits,
					expected,
					`stage {stage} tick {tick}`
				)
			end
		end
		return { b1 = 6, b2 = 6, b3 = 8 }
	end,
})

table.insert(tests, {
	name = "selector-yaw-distance-userid-and-geometry-vetoes",
	class = "failure",
	run = function(_seed: number)
		local model, world = fixture()
		model.seedPlayer(101, Vector3.new(0, 0, 0), 0, 1000)
		model.seedPlayer(202, Vector3.new(0.5, 0, 6), math.pi, 1000)
		model.seedPlayer(303, Vector3.new(-0.5, 0, 6), math.pi, 1000)
		model.recordGeometry(0)
		local selected = model.selectTarget(101, 0, 0)
		equal(selected, 202, "yaw/distance/UserId tie")
		model.setPosition(202, Vector3.new(0, 5, 6), math.pi)
		model.setPosition(303, Vector3.new(0, 0, 8), math.pi)
		model.recordGeometry(1)
		equal(model.selectTarget(101, 0, 1), nil, "range and vertical")
		model.setPosition(303, Vector3.new(6, 0, 0), math.pi)
		model.recordGeometry(2)
		equal(model.selectTarget(101, 0, 2), nil, "70 degree full cone")
		model.setPosition(303, Vector3.new(0, 0, 6), math.pi)
		model.recordGeometry(3)
		world.historicalLos = false
		equal(model.selectTarget(101, 0, 3), nil, "historical LOS")
		return { selectorOrder = { "yaw", "distance", "UserId" } }
	end,
})

table.insert(tests, {
	name = "dash-sweep-iframe-cooldown-and-phase1",
	class = "failure",
	run = function(_seed: number)
		local model, world = fixture()
		seedDuel(model)
		world.wallX = 5
		local dash = model.submit(101, {
			sequence = 1,
			action = "Dash",
			state = "Begin",
			clientTick = 0,
			cameraYaw = math.pi / 2,
			rttMs = 100,
		}, 0)
		truthy(dash.ok, "dash accepted")
		equal(dash.iframeEndTick, 8, "iframe end")
		model.step(15)
		truthy(model.snapshot().players[101].position.X < 5, "swept collision stops before wall")
		equal(
			model.submit(101, {
				sequence = 2,
				action = "Dash",
				state = "Begin",
				clientTick = 359,
				cameraYaw = 0,
				rttMs = 100,
			}, 359).reason,
			"DASH_COOLDOWN",
			"cooldown 359"
		)
		truthy(
			model.submit(101, {
				sequence = 3,
				action = "Dash",
				state = "Begin",
				clientTick = 360,
				cameraYaw = 0,
				rttMs = 100,
			}, 360).ok,
			"cooldown 360"
		)
		local phase1 = fixture("Phase1")
		seedDuel(phase1)
		local phaseDash = phase1.submit(101, {
			sequence = 1,
			action = "Dash",
			state = "Begin",
			clientTick = 0,
			cameraYaw = 0,
			rttMs = 100,
		}, 0)
		truthy(phaseDash.ok, "Phase1 movement dash")
		equal(phaseDash.iframeEndTick, nil, "Phase1 no iframe")
		equal(
			phase1.submit(101, {
				sequence = 2,
				action = "Attack",
				state = "Begin",
				clientTick = 20,
				cameraYaw = 0,
				rttMs = 100,
			}, 20).reason,
			"COMBAT_PHASE_REQUIRED",
			"Phase1 attack"
		)
		equal(phase1.snapshot().players[202].healthUnits, 1000, "Phase1 zero health change")
		return { distance = Combat.Dash.Distance, duration = Combat.Dash.DurationTicks }
	end,
})

table.insert(tests, {
	name = "combat-trade-rewind-current-veto-and-ledger-expiry",
	class = "happy",
	run = function(_seed: number)
		local model = fixture()
		seedDuel(model, 90)
		local a = model.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 594,
			cameraYaw = 0,
			rttMs = 100,
		}, 600)
		local b = model.submit(202, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 594,
			cameraYaw = math.pi,
			rttMs = 100,
		}, 600)
		truthy(a.ok and b.ok, "trade accepted")
		equal(a.rewindTicks, 6, "rewind ticks")
		model.step(611)
		local snapshot = model.snapshot()
		equal(snapshot.players[101].healthUnits, 0, "A lethal")
		equal(snapshot.players[202].healthUnits, 0, "B lethal")
		equal(snapshot.deaths, 2, "two deaths")
		equal(snapshot.score[101], 2, "A score")
		equal(snapshot.score[202], 2, "B score")
		equal(#snapshot.ledger[101], 1, "A victim ledger")
		model.step(1091)
		equal(#model.snapshot().ledger[101], 0, "ledger expires after 480 ticks")

		local blocked, blockedWorld = fixture()
		seedDuel(blocked, 90)
		blocked.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 594,
			cameraYaw = 0,
			rttMs = 100,
		}, 600)
		blockedWorld.currentLos = false
		blocked.step(611)
		equal(blocked.snapshot().players[202].healthUnits, 90, "current LOS veto")

		local iframe = fixture()
		seedDuel(iframe, 90)
		iframe.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 594,
			cameraYaw = 0,
			rttMs = 100,
		}, 600)
		iframe.submit(202, {
			sequence = 1,
			action = "Dash",
			state = "Begin",
			clientTick = 598,
			cameraYaw = math.pi,
			rttMs = 100,
		}, 604)
		iframe.step(611)
		equal(iframe.snapshot().players[202].healthUnits, 90, "dash iframe veto")
		return snapshot.events
	end,
})

table.insert(tests, {
	name = "same-tick-focus-fire-is-capped-and-order-independent",
	class = "failure",
	run = function(_seed: number)
		local expectedDealer = 101
		local permutations = {
			{ 101, 202, 303 },
			{ 101, 303, 202 },
			{ 202, 101, 303 },
			{ 202, 303, 101 },
			{ 303, 101, 202 },
			{ 303, 202, 101 },
		}
		for _, seedOrder in permutations do
			for _, submitOrder in { { 101, 303 }, { 303, 101 } } do
				local model = fixture()
				for _, userId in seedOrder do
					if userId == 101 then
						model.seedPlayer(userId, Vector3.new(-0.5, 0, 0), 0, 1000)
					elseif userId == 202 then
						model.seedPlayer(userId, Vector3.new(0, 0, 6), math.pi, 90)
					else
						model.seedPlayer(userId, Vector3.new(0.5, 0, 0), 0, 1000)
					end
				end
				model.recordGeometry(0)
				for _, attackerUserId in submitOrder do
					truthy(
						model.submit(attackerUserId, {
							sequence = 1,
							action = "Attack",
							state = "Begin",
							clientTick = 0,
							cameraYaw = 0,
							rttMs = 100,
						}, 0).ok,
						`focus-fire submit {attackerUserId}`
					)
				end
				model.step(11)
				local snapshot = model.snapshot()
				local ledgerTotal = 0
				for _, entry in snapshot.ledger[202] do
					ledgerTotal += entry.damageUnits
				end
				equal(snapshot.players[202].healthUnits, 0, "focus-fire victim health")
				equal(ledgerTotal, 90, "ledger equals actual HP loss")
				equal(
					snapshot.score[expectedDealer],
					Combat.Score.KnockoutPoints,
					"stable lethal owner"
				)
				equal(snapshot.score[303] or 0, 0, "nonlethal attacker score")
			end
		end
		return { seedPermutations = #permutations, submitPermutations = 2, dealer = expectedDealer }
	end,
})

table.insert(tests, {
	name = "dash-volume-sweep-stops-on-shoulder-obstacle-with-clear-centerline",
	class = "failure",
	run = function(_seed: number)
		local obstacle = Instance.new("Part")
		obstacle.Name = "Todo12ShoulderSweepObstacle"
		obstacle.Anchored = true
		obstacle.CanCollide = true
		obstacle.Size = Vector3.new(1, 6, 1)
		obstacle.Position = Vector3.new(5, 1000, 2.5)
		obstacle.Parent = workspace
		local from = Vector3.new(0, 1000, 0)
		local to = Vector3.new(12, 1000, 0)
		local parameters = RaycastParams.new()
		parameters.FilterType = Enum.RaycastFilterType.Include
		parameters.FilterDescendantsInstances = { obstacle }
		local centerHit = workspace:Raycast(from, to - from, parameters)
		local ok, swept = pcall(CombatService.sweepCharacterVolume, from, to, parameters)
		obstacle:Destroy()
		equal(centerHit, nil, "fixture centerline remains clear")
		truthy(ok, `production volume sweep callable: {tostring(swept)}`)
		truthy((swept :: Vector3).X < to.X, "shoulder obstacle blocks dash volume")
		return { centerlineClear = true, sweptX = (swept :: Vector3).X }
	end,
})

table.insert(tests, {
	name = "rewind-clamp-authority-and-malformed-intents",
	class = "failure",
	run = function(_seed: number)
		local model = fixture()
		seedDuel(model)
		equal(model.rewindTicks(0), 6, "minimum rewind")
		equal(model.rewindTicks(100), 6, "100ms rewind")
		equal(model.rewindTicks(200), 9, "150ms cap")
		equal(model.rewindTicks(1000), 9, "large RTT cap")
		equal(
			model.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 0,
				cameraYaw = 0 / 0,
				rttMs = 100,
			}, 0).reason,
			"COMBAT_INTENT_INVALID",
			"NaN yaw"
		)
		equal(
			model.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 0,
				cameraYaw = 0,
				rttMs = 100,
				targetUserId = 202,
			}, 0).reason,
			"CLIENT_AUTHORITY_FORGED",
			"forged target"
		)
		truthy(
			model.submit(101, {
				sequence = 2,
				action = "Attack",
				state = "Begin",
				clientTick = 0,
				cameraYaw = 0,
				rttMs = 100,
			}, 0).ok,
			"valid after forged reject"
		)
		equal(
			model.submit(101, {
				sequence = 2,
				action = "Attack",
				state = "Begin",
				clientTick = 0,
				cameraYaw = 0,
				rttMs = 100,
			}, 0).reason,
			"COMBAT_SEQUENCE_STALE",
			"replay"
		)
		return model.snapshot().diagnostics
	end,
})

table.insert(tests, {
	name = "perfect-basic-ttk-and-active-window-ledger",
	class = "happy",
	run = function(_seed: number)
		local model = fixture()
		seedDuel(model, 1000)
		local sequence = 0
		for chainStart = 0, 486, 162 do
			sequence += 1
			truthy(
				model.submit(101, {
					sequence = sequence,
					action = "Attack",
					state = "Begin",
					clientTick = chainStart,
					cameraYaw = 0,
					rttMs = 100,
				}, chainStart).ok,
				"chain B1"
			)
			if chainStart < 486 then
				sequence += 1
				truthy(
					model.submit(101, {
						sequence = sequence,
						action = "Attack",
						state = "Begin",
						clientTick = chainStart + 17,
						cameraYaw = 0,
						rttMs = 100,
					}, chainStart + 17).ok,
					"chain B2"
				)
				sequence += 1
				truthy(
					model.submit(101, {
						sequence = sequence,
						action = "Attack",
						state = "Begin",
						clientTick = chainStart + 48,
						cameraYaw = 0,
						rttMs = 100,
					}, chainStart + 48).ok,
					"chain B3"
				)
			end
		end
		model.step(497)
		equal(model.snapshot().players[202].healthUnits, 0, "100 HP defeated")
		equal(model.snapshot().players[202].deathTick, 497, "TTK hit tick")
		truthy(497 / 60 > 8.2 and 497 / 60 < 8.4, "TTK about 8.3 seconds")
		return { ttkTicks = 497, ttkSeconds = 497 / 60 }
	end,
})

return table.freeze({ name = "combat", tests = tests })
