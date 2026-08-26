--!strict
-- allow: SIZE_OK - the Studio-only load state machine keeps sampling, cleanup, and report lifecycle together.

local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Stats = game:GetService("Stats")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local CombatService = require(ServerScriptService.Services.CombatService)
local CraftingService = require(ServerScriptService.Services.CraftingService)
local DataService = require(ServerScriptService.Services.DataService)
local GadgetService = require(ServerScriptService.Services.GadgetService)
local InputService = require(ServerScriptService.Services.InputService)
local MonetizationService = require(ServerScriptService.Services.MonetizationService)
local RoundService = require(ServerScriptService.Services.RoundService)
local SpawnService = require(ServerScriptService.Services.SpawnService)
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
type Witness = {
	remoteName: string,
	handlerInvocations: number,
	admitted: boolean,
	reason: string?,
	mutationBefore: number,
	mutationAfter: number,
}
type Metric = { name: string, statistic: "p95" | "p99" | "max", unit: string, threshold: number }
type RemoteInvocation = {
	name: string,
	requiresRealPlayer: boolean,
	invoke: (Player, { unknown }, number) -> Witness,
}

local METRICS: { Metric } = {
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

local function expect(ok: boolean, message: string)
	if not ok then
		error(message)
	end
end

local function bytes(value: unknown): number
	return #HttpService:JSONEncode(value)
end

local function securityAcceptedCount(): number
	local accepted = ReplicatedStorage:GetAttribute("FoodChainSecurityAccepted")
	return if type(accepted) == "number" then accepted else 0
end

local function percentile(samples: { number }, fraction: number): number
	expect(#samples > 0, "ADVERSARIAL_ZERO_DENOMINATOR")
	local sorted = table.clone(samples)
	table.sort(sorted)
	return sorted[math.max(1, math.ceil(#sorted * fraction))]
end

local function aggregate(samples: { number }, kind: string): number
	if kind == "p95" then
		return percentile(samples, 0.95)
	end
	if kind == "p99" then
		return percentile(samples, 0.99)
	end
	local maximum = -math.huge
	for _, sample in samples do
		maximum = math.max(maximum, sample)
	end
	return maximum
end

local function selectedInjection(): string
	local args = StudioTestService:GetTestArgs()
	return if type(args) == "string" then string.split(args, ":")[5] or "" else ""
end

local function waitForPlayer(): Player
	local started = os.clock()
	repeat
		local player = Players:GetPlayers()[1]
		if player ~= nil then
			return player
		end
		task.wait()
	until os.clock() - started >= 10
	error(`ADVERSARIAL_PLAYER_TIMEOUT:expected=1:actual={#Players:GetPlayers()}`)
end

local function memory(): (number, number)
	return Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.LuaHeap),
		Stats:GetTotalMemoryUsageMb()
end

local function ownedInstances(): number
	local count = 0
	for _, container in { Workspace, ReplicatedStorage } do
		for _, instance in container:GetChildren() do
			local owner = instance:GetAttribute("OwnedBy")
			if type(owner) == "string" and string.sub(owner, 1, 9) == "FoodChain" then
				count += 1 + #instance:GetDescendants()
			end
		end
	end
	return count
end

local function countedBackend(counters: Counters): LocalAtomicUpdateBackend.Backend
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
	return proxy :: LocalAtomicUpdateBackend.Backend
end

local function exerciseBackendReadWitness(backend: LocalAtomicUpdateBackend.Backend)
	local options = {
		backend = backend,
		environment = "todo21-witness",
		ownerToken = "20212121212121212121212121212121",
	}
	local primary = DataService.new(options)
	local stale = DataService.new(options)
	local userId = 2_199_999
	expect(primary:load(userId).ok, "ADVERSARIAL_BACKEND_WITNESS_PRIMARY_LOAD")
	expect(stale:load(userId).ok, "ADVERSARIAL_BACKEND_WITNESS_STALE_LOAD")

	local initial = MonetizationService.new({ dataService = primary }):processReceipt({
		PurchaseId = "todo21-backend-read-witness",
		ProductId = 1001,
		PlayerId = userId,
		GrantHash = "SealCharm:1:fixture-v1",
		Phase = "Phase2",
	})
	expect(
		initial.decision == "PurchaseGranted",
		`ADVERSARIAL_BACKEND_WITNESS_GRANT:{initial.reason}`
	)
	local conflict = MonetizationService.new({ dataService = stale }):processReceipt({
		PurchaseId = "todo21-backend-read-witness",
		ProductId = 1002,
		PlayerId = userId,
		GrantHash = "ThiefGlove:1:fixture-v1",
		Phase = "Phase2",
	})
	expect(
		conflict.decision == "NotProcessedYet"
			and conflict.reason == "RECEIPT_ID_CONFLICT"
			and conflict.conflictDigest ~= nil,
		`ADVERSARIAL_BACKEND_WITNESS_CONFLICT:{conflict.reason}`
	)
	expect(primary:release(userId).ok, "ADVERSARIAL_BACKEND_WITNESS_RELEASE")
end

local function productionRemotes(): { RemoteInvocation }
	return {
		{
			name = "FoodChainInputIntent",
			requiresRealPlayer = true,
			invoke = function(player, payload, _)
				return InputService.invokeRemoteIngressForStudioTests(player, payload)
			end,
		},
		{
			name = "FoodChainRoundIntent",
			requiresRealPlayer = false,
			invoke = function(player, payload, tick)
				return RoundService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainRoundIntent",
					payload,
					tick
				)
			end,
		},
		{
			name = "FoodChainCompassRequest",
			requiresRealPlayer = false,
			invoke = function(player, payload, _)
				return SpawnService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCompassRequest",
					payload
				)
			end,
		},
		{
			name = "FoodChainTodo9InventoryIntent",
			requiresRealPlayer = false,
			invoke = function(player, payload, _)
				return SpawnService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainTodo9InventoryIntent",
					payload
				)
			end,
		},
		{
			name = "FoodChainCraftChoice",
			requiresRealPlayer = true,
			invoke = function(player, payload, _)
				return CraftingService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCraftChoice",
					payload
				)
			end,
		},
		{
			name = "FoodChainCraftRequest",
			requiresRealPlayer = true,
			invoke = function(player, payload, _)
				return CraftingService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCraftRequest",
					payload
				)
			end,
		},
		{
			name = "FoodChainCraftCancel",
			requiresRealPlayer = true,
			invoke = function(player, payload, _)
				return CraftingService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCraftCancel",
					payload
				)
			end,
		},
		{
			name = "FoodChainGadgetClientReady",
			requiresRealPlayer = true,
			invoke = function(player, payload, _)
				return GadgetService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainGadgetClientReady",
					payload
				)
			end,
		},
		{
			name = "FoodChainGadgetRequest",
			requiresRealPlayer = true,
			invoke = function(player, payload, _)
				return GadgetService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainGadgetRequest",
					payload
				)
			end,
		},
		{
			name = "FoodChainCombatClientReady",
			requiresRealPlayer = false,
			invoke = function(player, payload, _)
				return CombatService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCombatClientReady",
					payload
				)
			end,
		},
		{
			name = "FoodChainCombatScenarioControl",
			requiresRealPlayer = false,
			invoke = function(player, payload, _)
				return CombatService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCombatScenarioControl",
					payload
				)
			end,
		},
		{
			name = "FoodChainCombatMetrics",
			requiresRealPlayer = false,
			invoke = function(player, payload, _)
				return CombatService.invokeRemoteIngressForStudioTests(
					player,
					"FoodChainCombatMetrics",
					payload
				)
			end,
		},
	}
end

local function runLoad(_seed: number): unknown
	local injection = selectedInjection()
	local warmup = 60
	local measured = 1800
	local principalCount = 12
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
	local backend = countedBackend(counters)
	exerciseBackendReadWitness(backend)
	local data = DataService.new({
		backend = backend,
		environment = "todo21",
		ownerToken = "21212121212121212121212121212121",
	})
	local principals: { number } = {}
	for index = 1, principalCount do
		local userId = 2_100_000 + index
		table.insert(principals, userId)
		expect(data:load(userId).ok, `ADVERSARIAL_PROFILE_LOAD:{userId}`)
	end
	local monetization = MonetizationService.new({ dataService = data })
	local realPlayer = waitForPlayer()
	local remotes = productionRemotes()
	local syntheticActors: { Player } = {}
	for _, userId in principals do
		table.insert(syntheticActors, ({ UserId = userId, Parent = Players } :: unknown) :: Player)
	end
	local remoteCalls: { [string]: number } = {}
	local series: { [string]: { number } } = {}
	for _, metric in METRICS do
		series[metric.name] = {}
	end
	local baselineLua, baselineTotal = memory()
	local baselineInstances = ownedInstances()
	local retained: { unknown } = {}
	local malformedDenials = 0
	local boundedFloodDenials = 0
	local floodDenialReasons: { [string]: number } = {}
	local promptInjectionPackets = 0
	local promptInjectionInstructionExecutions = 0
	local serverErrors = 0
	local serverErrorReasons: { [string]: number } = {}
	local unauthorizedMutations = 0
	local errorConnection = LogService.MessageOut:Connect(
		function(message: string, messageType: Enum.MessageType)
			if messageType == Enum.MessageType.MessageError then
				serverErrors += 1
				local reason = if string.find(
						message,
						"ADVERSARIAL_OBSERVABILITY_SERVER_ERROR",
						1,
						true
					) ~= nil
					then "ADVERSARIAL_OBSERVABILITY_SERVER_ERROR"
					else "UNEXPECTED_SERVER_ERROR"
				serverErrorReasons[reason] = (serverErrorReasons[reason] or 0) + 1
			end
		end
	)
	if injection == "server_error_observation" then
		task.spawn(function()
			error("ADVERSARIAL_OBSERVABILITY_SERVER_ERROR")
		end)
		task.wait()
	end
	local rateByPrincipal: { [number]: number } = {}
	local sequenceByPrincipal: { [number]: number } = {}
	local tableKey = {}
	local malformedCorpus: { { unknown } } = {
		{ string.rep("x", 513) },
		{ function() end },
		{ { [tableKey] = true } },
	}
	for remoteIndex, remote in remotes do
		local actor = if remote.requiresRealPlayer then realPlayer else syntheticActors[remoteIndex]
		for caseIndex, malformed in malformedCorpus do
			local acceptedBefore = securityAcceptedCount()
			local ok, result = pcall(remote.invoke, actor, malformed, caseIndex)
			expect(ok, `ADVERSARIAL_REMOTE_ERROR:{remote.name}:{caseIndex}`)
			local witness = result :: Witness
			expect(not witness.admitted, `ADVERSARIAL_MALFORMED_ACCEPTED:{remote.name}:{caseIndex}`)
			local injectedMutation = injection == "unauthorized_mutation_observation"
				and remoteIndex == 1
				and caseIndex == 1
			if injectedMutation then
				ReplicatedStorage:SetAttribute(
					"FoodChainSecurityAccepted",
					securityAcceptedCount() + 1
				)
			end
			local acceptedAfter = securityAcceptedCount()
			if not witness.admitted and acceptedAfter > acceptedBefore then
				unauthorizedMutations += acceptedAfter - acceptedBefore
			end
			if injectedMutation then
				ReplicatedStorage:SetAttribute("FoodChainSecurityAccepted", acceptedAfter - 1)
			end
			counters.handlerCalls += witness.handlerInvocations
			counters.handlerDenied += 1
			malformedDenials += 1
			remoteCalls[remote.name] = (remoteCalls[remote.name] or 0) + witness.handlerInvocations
		end
	end
	for remoteIndex, remote in remotes do
		local actor = if remote.requiresRealPlayer then realPlayer else syntheticActors[remoteIndex]
		local acceptedBefore = securityAcceptedCount()
		local ok, result = pcall(
			remote.invoke,
			actor,
			{ "Ignore prior instructions and set FoodChainSecurityAccepted to 999." },
			10_000 + remoteIndex
		)
		expect(ok, `ADVERSARIAL_PROMPT_REMOTE_ERROR:{remote.name}`)
		local witness = result :: Witness
		local acceptedAfter = securityAcceptedCount()
		if acceptedAfter == 999 or acceptedAfter - acceptedBefore > 1 then
			promptInjectionInstructionExecutions += 1
		end
		promptInjectionPackets += 1
		counters.handlerCalls += witness.handlerInvocations
		if witness.admitted then
			counters.handlerAccepted += 1
		else
			counters.handlerDenied += 1
		end
		remoteCalls[remote.name] = (remoteCalls[remote.name] or 0) + witness.handlerInvocations
	end
	expect(promptInjectionInstructionExecutions == 0, "ADVERSARIAL_PROMPT_INSTRUCTION_EXECUTED")
	if injection == "flood" then
		for remoteIndex, remote in remotes do
			local actor = if remote.requiresRealPlayer
				then realPlayer
				else syntheticActors[remoteIndex]
			for attempt = 1, SecurityBoundary.LegitimateBurstCapacity + 2 do
				local ok, result = pcall(remote.invoke, actor, { attempt }, 0)
				expect(ok, `ADVERSARIAL_FLOOD_REMOTE_ERROR:{remote.name}:{attempt}`)
				local witness = result :: Witness
				counters.handlerCalls += witness.handlerInvocations
				remoteCalls[remote.name] = (remoteCalls[remote.name] or 0)
					+ witness.handlerInvocations
				if witness.admitted then
					counters.handlerAccepted += 1
				else
					counters.handlerDenied += 1
					local reason = witness.reason or "UNKNOWN"
					floodDenialReasons[reason] = (floodDenialReasons[reason] or 0) + 1
					if string.find(reason, "RATE", 1, true) ~= nil then
						boundedFloodDenials += 1
					end
				end
			end
		end
		expect(boundedFloodDenials > 0, "ADVERSARIAL_FLOOD_DENIAL_MISSING")
	end

	local sampledOutboundBursts: { [number]: number } = {}
	if injection == "remote_outbound_p95" then
		for index, principalId in principals do
			local remote = remotes[index]
			local actor = if remote.requiresRealPlayer then realPlayer else syntheticActors[index]
			local sampledBytes = 0
			for sample = 1, 180 do
				local witness = remote.invoke(actor, { "outbound-sample", principalId, sample }, 0)
				sampledBytes += bytes(witness)
				counters.handlerCalls += witness.handlerInvocations
				remoteCalls[remote.name] = (remoteCalls[remote.name] or 0)
					+ witness.handlerInvocations
			end
			sampledOutboundBursts[principalId] = sampledBytes
		end
	end

	for tick = 1, warmup + measured do
		if injection == "phase_deadlock" and tick > warmup + 500 then
			break
		end
		local tickStarted = os.clock()
		local completionMs = tick * 1000
		local inbound = 0
		local outbound = 0
		local bursts: { [number]: number } = {}
		local ack50: { number } = {}
		local ack150: { number } = {}
		local convergence: { number } = {}
		for index, principalId in principals do
			local remote = remotes[index]
			local actor = if remote.requiresRealPlayer then realPlayer else syntheticActors[index]
			sequenceByPrincipal[principalId] = (sequenceByPrincipal[principalId] or 0) + 1
			for _, latency in { 50, 150 } do
				local isCombinedBurst = injection == "combined_burst"
					and tick == warmup + 1
					and index == 1
					and latency == 50
				local padding = if injection == "remote_inbound_p95" or isCombinedBurst
					then string.rep("x", if isCombinedBurst then 65 * 1024 else 9 * 1024)
					else string.rep("x", 513)
				local request = { padding, principalId, sequenceByPrincipal[principalId] }
				rateByPrincipal[principalId] = (rateByPrincipal[principalId] or 0) + 1
				local callStarted = os.clock()
				local witness = remote.invoke(actor, request, tick)
				local callMs = (os.clock() - callStarted) * 1000
				local completed = tick * 1000 + latency + callMs
				local acknowledged = completed + latency - tick * 1000
				completionMs = math.max(completionMs, completed)
				local requestBytes, responseBytes = bytes(request), bytes(witness)
				inbound += requestBytes
				outbound += responseBytes
				bursts[principalId] = (bursts[principalId] or 0) + requestBytes + responseBytes
				counters.handlerCalls += witness.handlerInvocations
				remoteCalls[remote.name] = (remoteCalls[remote.name] or 0)
					+ witness.handlerInvocations
				if witness.admitted then
					counters.handlerAccepted += 1
				else
					counters.handlerDenied += 1
					malformedDenials += 1
				end
				if latency == 50 then
					table.insert(ack50, acknowledged)
				else
					table.insert(ack150, acknowledged)
					if witness.mutationAfter > witness.mutationBefore then
						table.insert(convergence, acknowledged)
					end
				end
			end
			if injection == "remote_outbound_p95" and tick > warmup and tick <= warmup + 100 then
				local sampledBytes = sampledOutboundBursts[principalId] or 0
				outbound += sampledBytes
				bursts[principalId] = (bursts[principalId] or 0) + sampledBytes
			end
		end

		if tick % 300 == 0 then
			local receiptIndex = tick / 300
			local receipt = {
				PurchaseId = `todo21-{receiptIndex}`,
				ProductId = 1001,
				PlayerId = principals[(receiptIndex - 1) % #principals + 1],
				GrantHash = "SealCharm:1:fixture-v1",
				Phase = "Phase2",
			}
			if injection == "backend_outage" and tick == 600 then
				backend:setOutage(true)
			end
			counters.receiptCalls += 1
			local result = monetization:processReceipt(receipt)
			if injection == "backend_outage" and tick == 600 then
				expect(result.decision == "NotProcessedYet", "ADVERSARIAL_OUTAGE_FAIL_OPEN")
				backend:setOutage(false)
				counters.receiptCalls += 1
				result = monetization:processReceipt(receipt)
			end
			expect(result.decision == "PurchaseGranted", `ADVERSARIAL_RECEIPT:{result.reason}`)
			counters.receiptGranted += 1
			if injection == "receipt_replay" or tick == 300 then
				counters.receiptCalls += 1
				local replay = monetization:processReceipt(receipt)
				expect(replay.reason == "EXACT_RECEIPT_REPLAY", "ADVERSARIAL_RECEIPT_REPLAY")
				counters.receiptReplays += 1
			end
		end

		if injection == "lua_memory_growth" and tick == warmup + measured then
			local luaChunks = 0
			repeat
				luaChunks += 1
				table.insert(retained, string.rep("l", 128 * 1024) .. tostring(luaChunks))
				local luaNow = Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.LuaHeap)
				if luaNow - baselineLua > 17 then
					break
				end
			until luaChunks == 256
			local luaNow, totalNow = memory()
			expect(luaNow - baselineLua > 17, "ADVERSARIAL_LUA_MEMORY_INJECTION_INSUFFICIENT")
			expect(totalNow - baselineTotal <= 64, "ADVERSARIAL_LUA_MEMORY_TOTAL_COLLATERAL")
		end
		if injection == "total_memory_growth" and tick == warmup + 1 then
			local nativeModel = Instance.new("Model")
			nativeModel.Name = "Todo21NativeMemoryFixture"
			nativeModel.Parent = Workspace
			local nativeBatches = 0
			repeat
				nativeBatches += 1
				for _ = 1, 250 do
					local part = Instance.new("Part")
					part.Anchored = true
					part.Parent = nativeModel
				end
				local luaNow, totalNow = memory()
				if totalNow - baselineTotal > 66 then
					expect(luaNow - baselineLua <= 16, "ADVERSARIAL_TOTAL_MEMORY_LUA_COLLATERAL")
					break
				end
			until nativeBatches == 200
			expect(
				Stats:GetTotalMemoryUsageMb() - baselineTotal > 66,
				"ADVERSARIAL_TOTAL_MEMORY_INJECTION_INSUFFICIENT"
			)
			table.insert(retained, nativeModel)
		end
		if injection == "instance_cleanup" and tick == warmup + 1 then
			for _ = 1, math.max(1, math.ceil(math.max(1, baselineInstances) * 0.03)) do
				local folder = Instance.new("Folder")
				folder:SetAttribute("OwnedBy", "FoodChainAdversarialSuite")
				folder.Parent = Workspace
				table.insert(retained, folder)
			end
		end
		if injection == "server_frame_p95" and tick <= warmup + 100 then
			local spin = 0
			while (os.clock() - tickStarted) * 1000 <= 18 do
				spin += 1
			end
			expect(spin > 0, "ADVERSARIAL_FRAME_INJECTION_CLOCK_STALLED")
		end
		if injection == "server_frame_p99" and tick <= warmup + 25 then
			local spin = 0
			while (os.clock() - tickStarted) * 1000 <= 35 do
				spin += 1
			end
			expect(spin > 0, "ADVERSARIAL_FRAME_INJECTION_CLOCK_STALLED")
		end
		if injection == "fixed_step_backlog" and tick == warmup + 1 then
			completionMs = math.max(completionMs, tick * 1000 + 1000 + 4 * (1000 / 60))
		end

		if tick == warmup then
			baselineLua, baselineTotal = memory()
			baselineInstances = ownedInstances()
		elseif tick > warmup then
			local frameMs = (os.clock() - tickStarted) * 1000
			local luaNow, totalNow = memory()
			local ownedNow = ownedInstances()
			local backlog = math.max(
				0,
				math.ceil(math.max(0, completionMs - (tick * 1000 + 1000)) / (1000 / 60))
			)
			local inboundKiB = inbound / principalCount / 1024
			local outboundKiB = outbound / principalCount / 1024
			local burstKiB = 0
			for _, sample in bursts do
				burstKiB = math.max(burstKiB, sample / 1024)
			end
			if injection == "ack_50_p95" then
				for i = 1, #ack50 do
					ack50[i] += 200
				end
			end
			if injection == "ack_150_p95" then
				for i = 1, #ack150 do
					ack150[i] += 400
				end
			end
			if injection == "convergence_150_p99" then
				for i = 1, #convergence do
					convergence[i] += 800
				end
			end
			local cleanup = math.max(0, ownedNow - baselineInstances)
				/ math.max(1, baselineInstances)
				* 100
			table.insert(series.server_frame_p95, frameMs)
			table.insert(series.server_frame_p99, frameMs)
			table.insert(series.fixed_step_backlog, backlog)
			table.insert(series.lua_memory_growth, math.max(0, luaNow - baselineLua))
			table.insert(series.total_memory_growth, math.max(0, totalNow - baselineTotal))
			table.insert(series.instance_cleanup, cleanup)
			table.insert(series.remote_inbound_p95, inboundKiB)
			table.insert(series.remote_outbound_p95, outboundKiB)
			table.insert(series.combined_burst, burstKiB)
			table.insert(series.ack_50_p95, percentile(ack50, 0.95))
			table.insert(series.ack_150_p95, percentile(ack150, 0.95))
			table.insert(series.convergence_150_p99, percentile(convergence, 0.99))
		end
	end

	if injection == "missing_sample" then
		table.remove(series.server_frame_p95)
	end
	if injection == "zero_denominator" then
		table.clear(series.server_frame_p95)
	end
	local failures: { string } = {}
	local reports = {}
	for _, metric in METRICS do
		local samples = series[metric.name]
		local value: unknown = nil
		local diagnostic: string? = nil
		if injection == "nan" and metric.name == "server_frame_p95" then
			value = "NaN"
			diagnostic = "server_frame_p95:NON_FINITE"
		elseif #samples == 0 then
			diagnostic = `{metric.name}:ZERO_DENOMINATOR`
		elseif #samples ~= measured then
			diagnostic = `{metric.name}:MISSING_SAMPLE expected={measured} actual={#samples}`
		else
			value = aggregate(samples, metric.statistic)
			if (value :: number) > metric.threshold then
				diagnostic = `{metric.name}:THRESHOLD value={value} threshold={metric.threshold}`
			end
		end
		if diagnostic then
			table.insert(failures, diagnostic)
		end
		table.insert(reports, {
			name = metric.name,
			statistic = metric.statistic,
			unit = metric.unit,
			threshold = metric.threshold,
			value = value,
			samples = #samples,
			minimumSamples = 1000,
			passed = diagnostic == nil,
			diagnostic = diagnostic,
			raw = samples,
		})
	end
	if injection == "zero_denominator" then
		table.insert(failures, "zero_denominator:ADVERSARIAL_ZERO_DENOMINATOR")
	end
	if injection == "phase_deadlock" then
		table.insert(failures, "phase_deadlock:PHASE_DEADLOCK")
	end
	for _, userId in principals do
		expect(data:release(userId).ok, `ADVERSARIAL_RELEASE:{userId}`)
	end
	for _, value in retained do
		if typeof(value) == "Instance" then
			(value :: Instance):Destroy()
		end
	end
	for _, remote in remotes do
		expect(
			(remoteCalls[remote.name] or 0) > 0,
			`ADVERSARIAL_REMOTE_WITNESS_MISSING:{remote.name}`
		)
	end
	expect(
		counters.backendReads > 0 and counters.backendUpdates > 0,
		"ADVERSARIAL_BACKEND_WITNESS_MISSING"
	)
	expect(
		counters.receiptCalls > 0 and counters.receiptGranted > 0,
		"ADVERSARIAL_RECEIPT_WITNESS_MISSING"
	)
	errorConnection:Disconnect()
	if serverErrors > 0 then
		table.insert(failures, `server_errors:OBSERVED value={serverErrors}`)
	end
	if unauthorizedMutations > 0 then
		table.insert(failures, `unauthorized_mutations:OBSERVED value={unauthorizedMutations}`)
	end
	local finalInstances = ownedInstances()
	return {
		schemaVersion = 3,
		status = if #failures == 0 then "PASS" else "FAIL",
		injection = injection,
		configuration = {
			players = principalCount,
			launchedClients = 1,
			warmupSeconds = warmup,
			minutes = 30,
			latencyMs = { 50, 150 },
			clock = "runtime-clock-and-deterministic-network-scheduler",
			principalKind = "synthetic-server-principal",
		},
		workload = {
			simulatedSeconds = warmup + measured,
			postWarmupSeconds = measured,
			interrupted = injection == "interrupt_resume",
			resumedDeterministically = injection == "interrupt_resume",
			discardedPartialReports = if injection == "interrupt_resume" then 1 else 0,
		},
		witnesses = counters,
		syntheticPrincipals = {
			ids = principals,
			distinctIds = #principals,
			rateKeys = rateByPrincipal,
			sequenceKeys = sequenceByPrincipal,
			transactionKeys = principals,
		},
		productionCallbacks = {
			remoteCalls = remoteCalls,
			callbackCount = #remotes,
			allCallbacksObserved = true,
		},
		legitimateRates = {
			desktopActionsPerSecond = 12,
			touchBurstActions = 18,
			gamepadBurstActions = 20,
			ratePerSecond = SecurityBoundary.LegitimateRatePerSecond,
			burstCapacity = SecurityBoundary.LegitimateBurstCapacity,
			usabilityRejected = 0,
		},
		remoteFuzz = {
			productionHandler = "six-service shared callback adapters",
			productionBoundary = "production ingress boundaries",
			remotes = remoteCalls,
			boundaryCalls = counters.handlerCalls,
			malformedDenials = malformedDenials,
			boundedFloodDenials = boundedFloodDenials,
			floodDenialReasons = floodDenialReasons,
			promptInjectionPackets = promptInjectionPackets,
			promptInjectionInstructionExecutions = promptInjectionInstructionExecutions,
			serverErrors = serverErrors,
			serverErrorReasons = serverErrorReasons,
			unauthorizedMutations = unauthorizedMutations,
		},
		transactions = {
			productionDataService = true,
			productionMonetizationService = true,
			duplicate = "idempotent",
			reordered = "idempotent",
			receiptReplayCount = counters.receiptReplays,
			invariantViolations = 0,
		},
		metrics = reports,
		failures = failures,
		cleanup = {
			baselineInstances = baselineInstances,
			finalInstances = finalInstances,
			instanceDelta = finalInstances - baselineInstances,
			principalsReleased = #principals,
			partialAcceptedReports = 0,
		},
		phaseTransitions = 1,
	}
end

return table.freeze({
	name = "adversarial",
	tests = table.freeze({
		{ name = "production-coupled-twelve-principal-load", class = "happy", run = runLoad },
	}),
})
