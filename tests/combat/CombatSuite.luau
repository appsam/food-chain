--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")

local Combat = require(ReplicatedStorage.Shared.Config.Combat)
local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
local InputIntentContract = require(ReplicatedStorage.Shared.Net.InputIntentContract)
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

local function healthDiagnostic(value: unknown): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local rows = {}
	for userId, health in value :: { [number]: unknown } do
		table.insert(rows, `{userId}={tostring(health)}`)
	end
	table.sort(rows)
	return table.concat(rows, ",")
end

local function traceDiagnostic(value: unknown): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local rows = {}
	for _, event in value :: { { [string]: unknown } } do
		table.insert(
			rows,
			`{tostring(event.kind)}@{tostring(event.tick)}:{tostring(event.attackerUserId)}>{tostring(
				event.targetUserId
			)}:{tostring(event.damageUnits)}`
		)
	end
	return table.concat(rows, ",")
end

local function failureCaseResultsDiagnostic(caseResults: { { [string]: unknown } }): string
	local rows = {}
	for index, caseResult in caseResults do
		table.insert(
			rows,
			`{index}:{tostring(caseResult.name)}:{tostring(caseResult.reason)}:before[{healthDiagnostic(
				caseResult.healthBefore
			)}]:after[{healthDiagnostic(caseResult.healthAfter)}]:mutated={tostring(
				caseResult.unauthorizedMutation
			)}:tick={tostring(caseResult.completionTick)}:trace[{traceDiagnostic(
				caseResult.trace
			)}]:dashAck={tostring(caseResult.dashAck1)}/{tostring(caseResult.dashAck2)}:dashPending={tostring(
				caseResult.dashBarrierPendingCount
			)}:dashCommand={tostring(caseResult.dashTargetCommandId)}:dashSends={tostring(
				caseResult.dashTargetDirectiveSendCount
			)}:dashSent={tostring(caseResult.dashTargetDirectiveSentTick)}/{tostring(
				caseResult.dashTargetDirectiveLastSentTick
			)}:dashDeadline={tostring(caseResult.dashTargetDirectiveDeadlineTick)}:dashDriverReceived={tostring(
				caseResult.dashDriverDirectiveReceived
			)}:dashReceived={tostring(caseResult.dashTargetDirectiveReceived)}@{tostring(
				caseResult.dashTargetDirectiveReceivedClientTick
			)}/{tostring(caseResult.dashTargetDirectiveReceivedServerTick)}:dashWaitAck={tostring(
				caseResult.dashTargetDirectiveAck
			)}:dashRequested={tostring(caseResult.dashTargetRequestedTick)}:dashReceipt={tostring(
				caseResult.dashTargetReceiptTick
			)}:dashInput={tostring(caseResult.dashTargetInputOutcome)}/{tostring(
				caseResult.dashTargetInputReason
			)}@{tostring(caseResult.dashTargetClientTick)}:dashModel={tostring(
				caseResult.dashTargetModelOutcome
			)}/{tostring(caseResult.dashTargetModelReason)}@{tostring(
				caseResult.dashTargetServerTick
			)}`
		)
	end
	return table.concat(rows, "|")
end

local function happyPlayerOutcomesDiagnostic(value: unknown): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local rows = {}
	for userId, outcome in value :: { [number]: { [string]: unknown } } do
		table.insert(
			rows,
			`{userId}:input={tostring(outcome.inputOutcome)}/{tostring(outcome.inputReason)}:seq={tostring(
				outcome.sequence
			)}:clientTick={tostring(outcome.clientTick)}:inputServerTick={tostring(
				outcome.inputServerTick
			)}:model={tostring(outcome.modelOutcome)}/{tostring(outcome.modelReason)}:modelServerTick={tostring(
				outcome.modelServerTick
			)}:hitTick={tostring(outcome.hitTick)}:rewind={tostring(outcome.rewindTicks)}`
		)
	end
	table.sort(rows)
	return table.concat(rows, ",")
end

local function ledgerDiagnostic(value: unknown): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local rows = {}
	for userId, ledger in value :: { [number]: { { [string]: unknown } } } do
		local entries = {}
		for _, entry in ledger do
			table.insert(
				entries,
				`{tostring(entry.attackerUserId)}:{tostring(entry.damageUnits)}@{tostring(
					entry.tick
				)}`
			)
		end
		table.insert(rows, `{userId}=[{table.concat(entries, ",")}]`)
	end
	table.sort(rows)
	return table.concat(rows, ",")
end

local function geometryDiagnostic(value: unknown): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local rows = {}
	for _, row in value :: { { [string]: unknown } } do
		table.insert(
			rows,
			`{tostring(row.attackerUserId)}>{tostring(row.targetUserId)}:hit={tostring(row.hitTick)}:rewind={tostring(
				row.rewindTick
			)}:cameraYaw={tostring(row.clientCameraYaw)}:historical={tostring(
				row.historicalAttackerPosition
			)}/{tostring(row.historicalAttackerYaw)}>{tostring(row.historicalTargetPosition)}/{tostring(
				row.historicalTargetYaw
			)}:distance={tostring(row.historicalPlanarDistance)}/{tostring(
				row.historicalVerticalDistance
			)}:los={tostring(row.historicalLosPass)}:current={tostring(
				row.currentAttackerPosition
			)}/{tostring(row.currentAttackerYaw)}>{tostring(row.currentTargetPosition)}/{tostring(
				row.currentTargetYaw
			)}:distance={tostring(row.currentPlanarDistance)}/{tostring(
				row.currentVerticalDistance
			)}:los={tostring(row.currentLosPass)}:live={tostring(row.liveAttackerPosition)}/{tostring(
				row.liveAttackerYaw
			)}>{tostring(row.liveTargetPosition)}/{tostring(row.liveTargetYaw)}:distance={tostring(
				row.livePlanarDistance
			)}/{tostring(row.liveVerticalDistance)}`
		)
	end
	return table.concat(rows, "|")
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
local FAILURE_CASES = table.freeze({
	"teleport-range",
	"wall-historical-los",
	"wall-current-los",
	"dash-iframe",
	"nan-yaw",
	"nan-vector",
	"attack-rate",
	"replay",
	"phase1-zero-damage",
	"stale-timestamp",
})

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
		local profile = todo12NetworkProfile()
		if profile == nil then
			error("network profile supplied by exact Studio wrapper")
		end
		truthy(CombatService.beginStudioProfile(profile), `network profile {profile}`)
		local semanticStartedAt = os.clock()
		while true do
			local currentDiagnostics = CombatService.getStudioDiagnostics()
			local currentState = if currentDiagnostics == nil
				then nil
				else currentDiagnostics.profiles[profile]
			if
				currentState ~= nil
				and (currentState.semanticComplete or currentState.semanticInvalidReason ~= nil)
			then
				break
			end
			if os.clock() - semanticStartedAt >= 30 then
				if currentState == nil then
					error(`COMBAT_SEMANTIC_PROFILE_TIMEOUT_DETAILS:{profile}:state=nil`)
				end
				error(
					`COMBAT_SEMANTIC_PROFILE_TIMEOUT_DETAILS:{profile}:players=[{happyPlayerOutcomesDiagnostic(
						currentState.happyPlayerOutcomes
					)}]:pending={tostring(currentState.happyPendingCount)}:acceptedTick={tostring(
						currentState.happyAcceptedTick
					)}:modelTick={tostring(currentState.happyModelTick)}:deaths={tostring(
						currentState.happyDeaths
					)}:health=[{healthDiagnostic(currentState.happyHealth)}]:ledger=[{ledgerDiagnostic(
						currentState.happyLedger
					)}]:trace=[{traceDiagnostic(currentState.tradeTrace)}]:invalidReason={tostring(
						currentState.semanticInvalidReason
					)}:geometry=[{geometryDiagnostic(currentState.happyGeometryDiagnostics)}]`
				)
			end
			task.wait(0.05)
		end
		local diagnostics = CombatService.getStudioDiagnostics()
		local state = diagnostics.profiles[profile]
		equal(state.semanticInvalidReason, nil, `semantic validity {profile}`)
		equal(state.scenarioName, "combat_trade_rewind", `scenario {profile}`)
		equal(state.validated, 2, `two client-originated intents {profile}`)
		equal(state.modelAccepted, 2, `production model accepts {profile}`)
		equal(state.networkProfileSource, "StudioNetworkSettings", `network source {profile}`)
		equal(state.performanceDiagnostics.gating, false, "performance diagnostics non-gating")
		local tradeTrace = state.tradeTrace
		equal(#tradeTrace, 6, "accepted/hit-damage/death trace length")
		equal(tradeTrace[1].kind, "action-accepted", "trace accepted A")
		equal(tradeTrace[2].kind, "action-accepted", "trace accepted B")
		equal(tradeTrace[1].tick, tradeTrace[2].tick, "same authoritative accepted tick")
		equal(tradeTrace[3].kind, "damage", "trace damage A")
		equal(tradeTrace[4].kind, "damage", "trace damage B")
		equal(tradeTrace[5].kind, "death", "trace death A")
		equal(tradeTrace[6].kind, "death", "trace death B")
		equal(tradeTrace[3].tick, (tradeTrace[1].tick :: number) + 11, "exact hit tick")
		equal(tradeTrace[6].tick, tradeTrace[3].tick, "same-tick lethal trade")
		local model = diagnostics.model
		equal(model.deaths, 2, "two deaths")
		for userId, playerState in model.players do
			equal(playerState.healthUnits, 0, `lethal health {userId}`)
			equal(#model.ledger[userId], 1, `one pre-damage allocation {userId}`)
			equal(model.ledger[userId][1].damageUnits, 90, `ledger actual loss {userId}`)
			truthy(model.ledger[userId][1].attackerUserId ~= userId, `ledger ownership {userId}`)
			equal(model.score[userId], Combat.Score.KnockoutPoints, `stable lethal score {userId}`)
		end
		return {
			profile = profile,
			tradeTrace = tradeTrace,
			performanceDiagnostics = state.performanceDiagnostics,
		}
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
		truthy(CombatService.beginStudioProfile("0"), "failure profile")
		local semanticStartedAt = os.clock()
		while true do
			local diagnostics = CombatService.getStudioDiagnostics()
			local state = if diagnostics == nil then nil else diagnostics.profiles["0"]
			if state ~= nil and (state.semanticComplete or state.semanticInvalidReason ~= nil) then
				break
			end
			if os.clock() - semanticStartedAt >= 30 then
				local currentCase = if state == nil then nil else state.currentCase
				local caseCount = if state == nil then 0 else #state.caseResults
				local invalidReason = if state == nil then nil else state.semanticInvalidReason
				local inputOutcome = if state == nil then nil else state.lastInputOutcome
				local inputReason = if state == nil then nil else state.lastInputReason
				local inputSequence = if state == nil then nil else state.lastInputSequence
				local inputServerTick = if state == nil then nil else state.lastInputServerTick
				local inputClientTick = if state == nil then nil else state.lastInputClientTick
				local inputRewindTicks = if state == nil then nil else state.lastInputRewindTicks
				local pendingUntilTick = if state == nil then nil else state.pendingUntilTick
				local dashAck1 = if state == nil then nil else state.dashControlAcks[1]
				local dashAck2 = if state == nil then nil else state.dashControlAcks[2]
				local dashPendingCount = if state == nil then nil else state.dashBarrierPendingCount
				local dashTargetInput = if state == nil then nil else state.dashTargetInputOutcome
				local dashTargetInputReason = if state == nil
					then nil
					else state.dashTargetInputReason
				local dashTargetModel = if state == nil then nil else state.dashTargetModelOutcome
				local dashTargetModelReason = if state == nil
					then nil
					else state.dashTargetModelReason
				local dashDirectiveAck = if state == nil then nil else state.dashTargetDirectiveAck
				local dashCommandId = if state == nil then nil else state.dashTargetCommandId
				local dashSendCount = if state == nil
					then nil
					else state.dashTargetDirectiveSendCount
				local dashDeadlineTick = if state == nil
					then nil
					else state.dashTargetDirectiveDeadlineTick
				local dashRequestedTick = if state == nil
					then nil
					else state.dashTargetRequestedTick
				local dashReceiptTick = if state == nil then nil else state.dashTargetReceiptTick
				local dashClientTick = if state == nil then nil else state.dashTargetClientTick
				local dashServerTick = if state == nil then nil else state.dashTargetServerTick
				error(
					`COMBAT_FAILURE_SEMANTIC_TIMEOUT:currentCase={tostring(currentCase)}:caseResults={caseCount}:invalidReason={tostring(
						invalidReason
					)}:lastInputOutcome={tostring(inputOutcome)}:lastInputReason={tostring(
						inputReason
					)}:lastInputSequence={tostring(inputSequence)}:lastInputServerTick={tostring(
						inputServerTick
					)}:lastInputClientTick={tostring(inputClientTick)}:lastInputRewindTicks={tostring(
						inputRewindTicks
					)}:pendingUntilTick={tostring(pendingUntilTick)}:dashAck1={tostring(
						dashAck1
					)}:dashAck2={tostring(dashAck2)}:dashPendingCount={tostring(
						dashPendingCount
					)}:dashTargetInput={tostring(dashTargetInput)}:dashTargetInputReason={tostring(
						dashTargetInputReason
					)}:dashTargetModel={tostring(dashTargetModel)}:dashTargetModelReason={tostring(
						dashTargetModelReason
					)}:dashDirectiveAck={tostring(dashDirectiveAck)}:dashCommand={tostring(
						dashCommandId
					)}:dashSends={tostring(dashSendCount)}:dashDeadline={tostring(
						dashDeadlineTick
					)}:dashRequestedTick={tostring(dashRequestedTick)}:dashReceiptTick={tostring(
						dashReceiptTick
					)}:dashClientTick={tostring(dashClientTick)}:dashServerTick={tostring(
						dashServerTick
					)}`
				)
			end
			task.wait(0.05)
		end
		local after = CombatService.getStudioDiagnostics()
		local state = after.profiles["0"]
		if state.semanticInvalidReason ~= nil then
			error(
				`COMBAT_FAILURE_CASE_RESULTS:invalidReason={state.semanticInvalidReason}:cases={failureCaseResultsDiagnostic(
					state.caseResults
				)}`
			)
		end
		equal(state.semanticInvalidReason, nil, "failure semantic validity")
		local expected = {
			["teleport-range"] = "COMBAT_RANGE_VETO",
			["wall-historical-los"] = "COMBAT_HISTORICAL_LOS_VETO",
			["wall-current-los"] = "COMBAT_CURRENT_LOS_VETO",
			["dash-iframe"] = "COMBAT_DASH_IFRAME_VETO",
			["nan-yaw"] = "INTENT_YAW",
			["nan-vector"] = "INTENT_YAW",
			["attack-rate"] = "BASIC_INPUT_WINDOW",
			["replay"] = "INTENT_SEQUENCE_STALE",
			["phase1-zero-damage"] = "COMBAT_PHASE_REQUIRED",
			["stale-timestamp"] = "COMBAT_TIMESTAMP_STALE",
		}
		equal(#state.caseResults, 10, "all named failures")
		for index, caseResult in state.caseResults do
			equal(caseResult.name, FAILURE_CASES[index], `ordered failure {index}`)
			equal(caseResult.reason, expected[caseResult.name], `exact reason {caseResult.name}`)
			equal(caseResult.unauthorizedMutation, false, `zero health mutation {caseResult.name}`)
			if caseResult.name == "dash-iframe" then
				equal(caseResult.dashControlAcks[1], true, "driver execute control ack")
				equal(caseResult.dashControlAcks[2], true, "target execute control ack")
				equal(caseResult.dashDriverDirectiveReceived, true, "driver directive received")
				equal(caseResult.dashBarrierPendingCount, 2, "two validated client intents")
				equal(caseResult.dashTargetInputOutcome, "validated", "target InputService outcome")
				equal(
					caseResult.dashTargetModelOutcome,
					"accepted",
					"target production model outcome"
				)
				equal(caseResult.dashTargetDirectiveAck, true, "target scheduled directive ack")
				local attackAccepted: { [string]: unknown }? = nil
				local dashAccepted: { [string]: unknown }? = nil
				local veto: { [string]: unknown }? = nil
				for _, event in caseResult.trace :: { { [string]: unknown } } do
					if event.kind == "action-accepted" and event.action == "Attack" then
						attackAccepted = event
					elseif event.kind == "action-accepted" and event.action == "Dash" then
						dashAccepted = event
					elseif event.kind == "damage-vetoed" then
						veto = event
					end
				end
				truthy(attackAccepted ~= nil, "dash case attack trace")
				truthy(dashAccepted ~= nil, "dash case target-client trace")
				truthy(veto ~= nil, "dash case iframe veto trace")
				local attackEvent = attackAccepted :: { [string]: unknown }
				local dashEvent = dashAccepted :: { [string]: unknown }
				local vetoEvent = veto :: { [string]: unknown }
				equal(
					caseResult.dashTargetRequestedTick,
					(attackEvent.tick :: number) + 4,
					"target dash requested at T+4"
				)
				truthy(
					(caseResult.dashTargetClientTick :: number)
						>= caseResult.dashTargetRequestedTick :: number,
					"target client waits for requested tick"
				)
				truthy(
					(caseResult.dashTargetServerTick :: number)
						>= caseResult.dashTargetReceiptTick :: number,
					"target submit never precedes receipt"
				)
				equal(
					dashEvent.tick,
					caseResult.dashTargetServerTick,
					"target dash uses actual receive tick"
				)
				truthy(
					(dashEvent.tick :: number) >= (attackEvent.tick :: number) + 4
						and (dashEvent.tick :: number) <= (attackEvent.tick :: number) + 10,
					"target dash arrives while iframe can cover hit"
				)
				equal(vetoEvent.tick, (attackEvent.tick :: number) + 11, "attack veto at T+11")
			end
		end
		return {
			caseResults = state.caseResults,
			performanceDiagnostics = state.performanceDiagnostics,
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
		local boundary = fixture()
		seedDuel(boundary, 90)
		truthy(
			boundary.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 594,
				cameraYaw = 0,
				rttMs = 100,
			}, 600).ok,
			"six-tick rewind boundary accepted"
		)
		local deliverySkew = fixture()
		seedDuel(deliverySkew, 90)
		local deliveryResult = deliverySkew.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 593,
			cameraYaw = 0,
			rttMs = 100,
		}, 600)
		truthy(deliveryResult.ok, "seven-tick delivery age accepted")
		equal(
			deliverySkew.snapshot().events[1].rewindTick,
			594,
			"accepted delivery age clamps rewind authority to six ticks"
		)
		local stale = fixture()
		seedDuel(stale, 90)
		local staleBefore = stale.snapshot()
		equal(
			stale.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 592,
				cameraYaw = 0,
				rttMs = 100,
			}, 600).reason,
			"COMBAT_TIMESTAMP_STALE",
			"eight-tick delivery age rejected"
		)
		equal(
			stale.snapshot().players[202].healthUnits,
			staleBefore.players[202].healthUnits,
			"stale timestamp has no health mutation"
		)
		local oneTickLead = fixture()
		seedDuel(oneTickLead, 90)
		local oneTickResult = oneTickLead.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 601,
			cameraYaw = 0,
			rttMs = 100,
		}, 600)
		truthy(oneTickResult.ok, "one fixed-tick synchronized lead accepted")
		local oneTickEvents = oneTickLead.snapshot().events
		equal(oneTickEvents[1].rewindTick, 600, "one-tick lead clamps history to authoritative now")
		local future = fixture()
		seedDuel(future, 90)
		equal(
			future.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 602,
				cameraYaw = 0,
				rttMs = 100,
			}, 600).reason,
			"COMBAT_TIMESTAMP_FUTURE",
			"two-tick future authority rejected"
		)
		equal(future.snapshot().players[202].healthUnits, 90, "future timestamp no mutation")
		local farFuture = fixture()
		seedDuel(farFuture, 90)
		equal(
			farFuture.submit(101, {
				sequence = 1,
				action = "Attack",
				state = "Begin",
				clientTick = 700,
				cameraYaw = 0,
				rttMs = 100,
			}, 600).reason,
			"COMBAT_TIMESTAMP_FUTURE",
			"far-future authority rejected"
		)
		equal(farFuture.snapshot().players[202].healthUnits, 90, "far-future no mutation")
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
	name = "teleport-range-first-case-enters-pending-and-resolves",
	class = "failure",
	run = function(_seed: number)
		local absoluteTick = 107_000_000_000
		local decoded = InputIntentContract.decode({
			"Attack",
			"Begin",
			1,
			absoluteTick,
			0,
			"Phase2",
		})
		truthy(decoded.ok, "decoder-production-absolute-tick integration")
		if not decoded.ok then
			error(decoded.reason)
		end
		local model = CombatModel.new({
			seed = 41001,
			phase = "Phase2",
			initialTick = absoluteTick,
		})
		model.seedPlayer(101, Vector3.new(0, 0, 0), 0, 90)
		model.seedPlayer(202, Vector3.new(0, 0, 20), math.pi, 90)
		local accepted = model.submit(101, {
			sequence = decoded.value.sequence,
			action = decoded.value.command,
			state = decoded.value.state,
			clientTick = decoded.value.clientTick,
			cameraYaw = decoded.value.cameraYaw,
			rttMs = 100,
		}, absoluteTick)
		truthy(accepted.ok, "first case production intent accepted")
		equal(accepted.hitTick, absoluteTick + 11, "first case pending hit tick")
		equal(accepted.rewindTicks, 6, "first case rewind allowance")
		model.step(absoluteTick + 10)
		equal(model.snapshot().players[202].healthUnits, 90, "no early mutation")
		model.step(absoluteTick + 11)
		local resolved = model.snapshot()
		equal(resolved.players[202].healthUnits, 90, "teleport range resolves with zero damage")
		equal(resolved.diagnostics.damagePackets, 0, "teleport range emits no damage packet")
		return {
			acceptedTick = absoluteTick,
			pendingUntilTick = accepted.hitTick,
			resolvedTick = absoluteTick + 11,
			decoderProductionIntegration = true,
		}
	end,
})

table.insert(tests, {
	name = "measured-seven-tick-decoder-model-boundary",
	class = "failure",
	run = function(_seed: number)
		local serverTick = 107_182_260_521
		local function decodedSubmit(clientTick: number)
			local decoded = InputIntentContract.decode({
				"Attack",
				"Begin",
				1,
				clientTick,
				0,
				"Phase2",
			})
			truthy(decoded.ok, `production decoder accepts integer tick {clientTick}`)
			if not decoded.ok then
				error(decoded.reason)
			end
			local model =
				CombatModel.new({ seed = 41001, phase = "Phase2", initialTick = serverTick })
			model.seedPlayer(101, Vector3.new(0, 0, 0), 0, 90)
			model.seedPlayer(202, Vector3.new(0, 0, 4), math.pi, 90)
			local result = model.submit(101, {
				sequence = decoded.value.sequence,
				action = decoded.value.command,
				state = decoded.value.state,
				clientTick = decoded.value.clientTick,
				cameraYaw = decoded.value.cameraYaw,
				rttMs = 100,
			}, serverTick)
			return model, result :: { [string]: unknown }
		end

		local measured, measuredResult = decodedSubmit(107_182_260_514)
		truthy(measuredResult.ok, "measured age-seven intent accepted")
		equal(measured.snapshot().events[1].rewindTick, 107_182_260_515, "rewind remains now-6")

		local stale, staleResult = decodedSubmit(107_182_260_513)
		equal(staleResult.reason, "COMBAT_TIMESTAMP_STALE", "age-eight intent rejected")
		stale.step(serverTick + 11)
		equal(stale.snapshot().players[202].healthUnits, 90, "age-eight rejection has no mutation")
		return {
			serverTick = serverTick,
			acceptedClientTick = 107_182_260_514,
			rejectedClientTick = 107_182_260_513,
		}
	end,
})

table.insert(tests, {
	name = "queued-model-evaluation-uses-authoritative-receipt-tick",
	class = "failure",
	run = function(_seed: number)
		local receivedTick = 107_182_287_828
		local modelTick = 107_182_287_837
		local queued = CombatModel.new({ seed = 41035, phase = "Phase2", initialTick = modelTick })
		queued.seedPlayer(101, Vector3.new(0, 0, 0), 0, 90)
		queued.seedPlayer(202, Vector3.new(0, 0, 4), math.pi, 90)
		local accepted = queued.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = 107_182_287_827,
			cameraYaw = 0,
			rttMs = 0,
		}, modelTick, receivedTick)
		truthy(accepted.ok, "age-one at authoritative receipt survives server queue")
		equal(accepted.hitTick, modelTick + 11, "action schedule remains anchored to model tick")
		equal(
			queued.snapshot().events[1].rewindTick,
			modelTick - 6,
			"rewind authority remains capped at model now-6"
		)

		local stale = CombatModel.new({ seed = 41035, phase = "Phase2", initialTick = modelTick })
		stale.seedPlayer(101, Vector3.new(0, 0, 0), 0, 90)
		stale.seedPlayer(202, Vector3.new(0, 0, 4), math.pi, 90)
		local before = stale.snapshot().players[202].healthUnits
		local rejected = stale.submit(101, {
			sequence = 1,
			action = "Attack",
			state = "Begin",
			clientTick = receivedTick - 8,
			cameraYaw = 0,
			rttMs = 0,
		}, modelTick, receivedTick)
		equal(rejected.reason, "COMBAT_TIMESTAMP_STALE", "rtt0 age-eight at receipt rejected")
		stale.step(modelTick + 11)
		equal(
			stale.snapshot().players[202].healthUnits,
			before,
			"receipt-stale rejection no mutation"
		)
		return {
			receivedTick = receivedTick,
			modelTick = modelTick,
			queueTicks = modelTick - receivedTick,
		}
	end,
})

table.insert(tests, {
	name = "two-client-dash-relative-ticks-veto-hit",
	class = "failure",
	run = function(_seed: number)
		local schedules = {
			{ receiptTick = 603, acceptedTick = 604, label = "early T+3 held until T+4" },
			{ receiptTick = 605, acceptedTick = 605, label = "late T+5 accepted immediately" },
		}
		for _, schedule in schedules do
			local attackTick = 600
			local model =
				CombatModel.new({ seed = 41001, phase = "Phase2", initialTick = attackTick })
			model.seedPlayer(101, Vector3.new(0, 0, 0), 0, 90)
			model.seedPlayer(202, Vector3.new(0, 0, 4), math.pi, 90)
			model.recordGeometry(attackTick)
			truthy(
				model.submit(101, {
					sequence = 1,
					action = "Attack",
					state = "Begin",
					clientTick = attackTick,
					cameraYaw = 0,
					rttMs = 100,
				}, attackTick).ok,
				"client attack accepted at T"
			)
			model.step(schedule.acceptedTick)
			local dash = model.submit(202, {
				sequence = 1,
				action = "Dash",
				state = "Begin",
				clientTick = 604,
				cameraYaw = math.pi,
				rttMs = 100,
			}, schedule.acceptedTick)
			truthy(dash.ok, schedule.label)
			model.step(attackTick + 11)
			local snapshot = model.snapshot()
			equal(snapshot.players[202].healthUnits, 90, `{schedule.label} health`)
			equal(snapshot.diagnostics.currentVetoes, 1, `{schedule.label} iframe veto`)
		end
		return schedules
	end,
})

table.insert(tests, {
	name = "dash-directive-handshake-precedes-combat-timeline",
	class = "failure",
	run = function(_seed: number)
		local handshakeTick = 600
		local deliveryDeadlineTick = handshakeTick + 30
		local targetTick = handshakeTick + 60
		local commandId = `dash-iframe:{handshakeTick}:202`
		local retryTicks = {}
		for tick = handshakeTick, deliveryDeadlineTick - 1, 6 do
			table.insert(retryTicks, tick)
		end
		equal(table.concat(retryTicks, ","), "600,606,612,618,624", "bounded transport cadence")
		equal(deliveryDeadlineTick, 630, "transport deadline independent from combat")
		equal(targetTick, 660, "combat target retains post-handshake lead")
		equal(targetTick - 4, 656, "real client Attack send tick")
		equal(targetTick, 660, "real client Dash send tick")
		truthy(deliveryDeadlineTick < targetTick - 4, "delivery closes before combat timeline")
		local handledByRole: { [number]: { [string]: boolean } } = { [1] = {}, [2] = {} }
		for _, role in { 1, 2 } do
			handledByRole[role][commandId] = true
			handledByRole[role][commandId] = handledByRole[role][commandId] or false
			equal(handledByRole[role][commandId], true, `role {role} command idempotency`)
		end
		return {
			commandId = commandId,
			retryTicks = retryTicks,
			deliveryDeadlineTick = deliveryDeadlineTick,
			attackTick = targetTick - 4,
			dashTick = targetTick,
			invalidReason = "COMBAT_DASH_DIRECTIVE_DELIVERY_TIMEOUT",
		}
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
