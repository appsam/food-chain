--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local StudioTestService = game:GetService("StudioTestService")
local PerformanceSampler = require(ReplicatedStorage.Shared.Combat.PerformanceSampler)

local args = StudioTestService:GetTestArgs()
if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo12:" then
	return
end

local ready = ReplicatedStorage:WaitForChild("FoodChainCombatClientReady") :: RemoteEvent
local start = ReplicatedStorage:WaitForChild("FoodChainCombatStart") :: RemoteEvent
local result = ReplicatedStorage:WaitForChild("FoodChainCombatResult") :: RemoteEvent
local metrics = ReplicatedStorage:WaitForChild("FoodChainCombatMetrics") :: RemoteEvent
local input = ReplicatedStorage:WaitForChild("FoodChainInputIntent") :: RemoteEvent
local player = Players.LocalPlayer
local SAMPLE_COUNT = 1000
local NETWORK_WARMUP_COUNT = 50
local FRAME_WARMUP_COUNT = 60
local OBSERVATION_WARMUP_COUNT = 100
local OBSERVATION_HZ = 100
local INTENT_HZ = 60
local CHUNK_SIZE = 25
local INTENT_PAYLOAD_BYTES = 48
local RESULT_PAYLOAD_BYTES = 64

local started = false
local sequence = 0
local activeProfile = ""
local remoteInboundBytes = 0
local remoteOutboundBytes = 0
local sampler: PerformanceSampler.State? = nil
local sentAt: { [number]: { at: number, measured: boolean } } = {}
local ackSamplesMs: { number } = {}
local convergenceSamplesMs: { number } = {}
local frameDurationsMs: { number } = {}
local luaHeapMiB: { number } = {}
local totalMemoryMiB: { number } = {}
local instanceCounts: { number } = {}
local remoteInboundKiBps: { number } = {}
local remoteOutboundKiBps: { number } = {}
local remoteCombinedKiBps: { number } = {}
local evidenceSent = false
local instanceCount = #game:GetDescendants()

game.DescendantAdded:Connect(function()
	instanceCount += 1
end)
game.DescendantRemoving:Connect(function()
	instanceCount -= 1
end)

local function appendSlice(destination: { number }, source: { number }, first: number, last: number)
	for index = first, last do
		table.insert(destination, source[index])
	end
end

local function sendEvidenceIfComplete()
	if
		evidenceSent
		or #ackSamplesMs ~= SAMPLE_COUNT
		or #convergenceSamplesMs ~= SAMPLE_COUNT
		or #frameDurationsMs ~= SAMPLE_COUNT
		or #luaHeapMiB ~= SAMPLE_COUNT
		or #totalMemoryMiB ~= SAMPLE_COUNT
		or #instanceCounts ~= SAMPLE_COUNT
		or #remoteInboundKiBps ~= SAMPLE_COUNT
		or #remoteOutboundKiBps ~= SAMPLE_COUNT
		or #remoteCombinedKiBps ~= SAMPLE_COUNT
	then
		return
	end
	evidenceSent = true
	for first = 1, SAMPLE_COUNT, CHUNK_SIZE do
		local last = math.min(first + CHUNK_SIZE - 1, SAMPLE_COUNT)
		local chunk = {
			ackSamplesMs = {},
			convergenceSamplesMs = {},
			frameDurationsMs = {},
			luaHeapMiB = {},
			totalMemoryMiB = {},
			instanceCounts = {},
			remoteInboundKiBps = {},
			remoteOutboundKiBps = {},
			remoteCombinedKiBps = {},
		}
		appendSlice(chunk.ackSamplesMs, ackSamplesMs, first, last)
		appendSlice(chunk.convergenceSamplesMs, convergenceSamplesMs, first, last)
		appendSlice(chunk.frameDurationsMs, frameDurationsMs, first, last)
		appendSlice(chunk.luaHeapMiB, luaHeapMiB, first, last)
		appendSlice(chunk.totalMemoryMiB, totalMemoryMiB, first, last)
		appendSlice(chunk.instanceCounts, instanceCounts, first, last)
		appendSlice(chunk.remoteInboundKiBps, remoteInboundKiBps, first, last)
		appendSlice(chunk.remoteOutboundKiBps, remoteOutboundKiBps, first, last)
		appendSlice(chunk.remoteCombinedKiBps, remoteCombinedKiBps, first, last)
		metrics:FireServer(activeProfile, {
			kind = "samples",
			startIndex = first,
			values = chunk,
		})
		task.wait(0.05)
	end
	metrics:FireServer(activeProfile, {
		kind = "complete",
		samples = SAMPLE_COUNT,
		networkSamples = #ackSamplesMs,
		frameSamples = #frameDurationsMs,
		observationSamples = #luaHeapMiB,
		networkWarmupSamples = NETWORK_WARMUP_COUNT,
		frameWarmupSamples = FRAME_WARMUP_COUNT,
		observationWarmupSamples = OBSERVATION_WARMUP_COUNT,
		networkMeasuredFirstSample = NETWORK_WARMUP_COUNT + 1,
		networkMeasuredLastSample = NETWORK_WARMUP_COUNT + SAMPLE_COUNT,
		frameMeasuredFirstSample = FRAME_WARMUP_COUNT + 1,
		frameMeasuredLastSample = FRAME_WARMUP_COUNT + SAMPLE_COUNT,
		observationMeasuredFirstSample = OBSERVATION_WARMUP_COUNT + 1,
		observationMeasuredLastSample = OBSERVATION_WARMUP_COUNT + SAMPLE_COUNT,
		observationIntervalSeconds = 1 / OBSERVATION_HZ,
		observationSeconds = (sampler :: PerformanceSampler.State).observationMeasuredSeconds,
		units = {
			latency = "ms",
			frame = "ms",
			memory = "MiB",
			instances = "count",
			remoteRate = "KiB/s",
		},
		remoteMeasurement = "logical combat RemoteEvent payload bytes per fixed observation interval",
		networkProfileSource = "StudioNetworkSettings",
	})
end

result.OnClientEvent:Connect(function(payload)
	if type(payload) == "table" and payload.profile == activeProfile then
		remoteInboundBytes += RESULT_PAYLOAD_BYTES
		local pending = sentAt[payload.sequence]
		if pending ~= nil then
			local elapsedMs = (os.clock() - pending.at) * 1000
			if pending.measured then
				table.insert(ackSamplesMs, elapsedMs)
				table.insert(convergenceSamplesMs, elapsedMs)
			end
			sentAt[payload.sequence] = nil
		end
		player:SetAttribute("Todo12CombatResult", payload.ok == true and "OK" or "FAIL")
		sendEvidenceIfComplete()
	end
end)

RunService.RenderStepped:Connect(function(deltaSeconds: number)
	if activeProfile == "" or evidenceSent then
		return
	end
	local activeSampler = sampler
	if activeSampler == nil then
		return
	end
	local framesBefore = #activeSampler.frameDurationsSeconds
	PerformanceSampler.recordFrame(activeSampler, deltaSeconds)
	if #activeSampler.frameDurationsSeconds > framesBefore then
		table.insert(
			frameDurationsMs,
			activeSampler.frameDurationsSeconds[#activeSampler.frameDurationsSeconds] * 1000
		)
	end
	sendEvidenceIfComplete()
end)

RunService.Heartbeat:Connect(function(deltaSeconds: number)
	if activeProfile == "" or evidenceSent then
		return
	end
	local activeSampler = sampler
	if activeSampler == nil then
		return
	end
	local observationsBefore = #activeSampler.observations
	local intentsBefore = activeSampler.intentCount
	PerformanceSampler.advanceTime(
		activeSampler,
		deltaSeconds,
		remoteInboundBytes,
		remoteOutboundBytes
	)
	remoteInboundBytes = 0
	remoteOutboundBytes = 0
	local observationCount = #activeSampler.observations - observationsBefore
	local luaHeap = if observationCount > 0
		then Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.LuaHeap)
		else 0
	local totalMemory = if observationCount > 0 then Stats:GetTotalMemoryUsageMb() else 0
	for observationIndex = observationsBefore + 1, #activeSampler.observations do
		local observation = activeSampler.observations[observationIndex]
		table.insert(luaHeapMiB, luaHeap)
		table.insert(totalMemoryMiB, totalMemory)
		table.insert(instanceCounts, instanceCount)
		table.insert(remoteInboundKiBps, observation.inboundKiBps)
		table.insert(remoteOutboundKiBps, observation.outboundKiBps)
		table.insert(remoteCombinedKiBps, observation.combinedKiBps)
	end
	for sample = intentsBefore + 1, activeSampler.intentCount do
		sequence += 1
		local yaw = if player.UserId % 2 == 0 then math.pi else 0
		local phase = ReplicatedStorage:GetAttribute("FoodChainPhase")
		local phaseName = if phase == "Phase1" or phase == "Phase2" then phase else "Lobby"
		sentAt[sequence] = { at = os.clock(), measured = sample > NETWORK_WARMUP_COUNT }
		remoteOutboundBytes += INTENT_PAYLOAD_BYTES
		input:FireServer("Attack", "Begin", sequence, sample, yaw, phaseName)
	end
	sendEvidenceIfComplete()
end)

start.OnClientEvent:Connect(function(profile)
	started = true
	activeProfile = profile
	remoteInboundBytes = 0
	remoteOutboundBytes = 0
	evidenceSent = false
	sampler = PerformanceSampler.new({
		sampleCount = SAMPLE_COUNT,
		frameWarmupSamples = FRAME_WARMUP_COUNT,
		observationWarmupSamples = OBSERVATION_WARMUP_COUNT,
		observationHz = OBSERVATION_HZ,
		intentHz = INTENT_HZ,
		intentCount = NETWORK_WARMUP_COUNT + SAMPLE_COUNT,
	})
	table.clear(sentAt)
	table.clear(ackSamplesMs)
	table.clear(convergenceSamplesMs)
	table.clear(frameDurationsMs)
	table.clear(luaHeapMiB)
	table.clear(totalMemoryMiB)
	table.clear(instanceCounts)
	table.clear(remoteInboundKiBps)
	table.clear(remoteOutboundKiBps)
	table.clear(remoteCombinedKiBps)
	player:SetAttribute("Todo12CombatProfile", profile)
	player:SetAttribute("Todo12NetworkProfileSource", "StudioNetworkSettings")
end)

ready:FireServer(player.UserId)
while not started do
	task.wait()
end
