--!strict

type GlobalPhase =
	"WAITING_FOR_6"
	| "Intermission"
	| "Phase1Opening"
	| "Phase1Main"
	| "Phase1Frenzy"
	| "Transition"
	| "Phase2"
	| "Results"
type PlayerRoundState = "Absent" | "Lobby" | "ActiveRoster" | "DisconnectedRoster" | "Waiting"
type PhaseDurations = {
	Intermission: number,
	Phase1Opening: number,
	Phase1Main: number,
	Phase1Frenzy: number,
	Transition: number,
	Phase2: number,
	Results: number,
}
type Snapshot = {
	phase: GlobalPhase,
	roundId: number,
	revision: number,
	phaseStartedAt: number?,
	deadline: number?,
	seed: number?,
	rosterUserIds: { number },
	activeRosterUserIds: { number },
	lobbyUserIds: { number },
	tieOrder: { number },
	abortReason: string?,
}
type TransitionEvent = {
	index: number,
	roundId: number,
	from: GlobalPhase,
	to: GlobalPhase,
	at: number,
	deadline: number?,
	reason: string,
}
type Result = { ok: boolean, reason: string?, requestSnapshot: boolean? }
type Diagnostics = {
	acceptedSnapshotRequests: number,
	rejectedIntents: number,
	forgedIntents: number,
	rateLimitedIntents: number,
	staleCallbacks: number,
}
type Harness = {
	addPlayer: (number, number) -> Result,
	addPlayers: ({ number }, number) -> Result,
	removePlayer: (number, number) -> Result,
	step: (number) -> Result,
	start: (number) -> Result,
	stop: (number) -> Result,
	snapshot: () -> Snapshot,
	transitions: () -> { TransitionEvent },
	playerState: (number) -> PlayerRoundState,
	handleClientIntent: (number, { unknown }, number) -> Result,
	makeStepCallback: () -> (number) -> Result,
	diagnostics: () -> Diagnostics,
}
type HarnessOptions = {
	minimumPlayers: number?,
	maximumPlayers: number?,
	seed: number,
	durations: PhaseDurations?,
}
type StudioOptions = {
	seed: number,
	durations: PhaseDurations,
}
type RoundServiceModule = {
	newHarness: (HarnessOptions) -> Harness,
	startForStudioTests: (StudioOptions) -> Harness,
	getActiveHarnessForStudioTests: () -> Harness?,
	stop: () -> (),
}
type RoundConfigModule = {
	TicksPerSecond: number,
	ProductionMinimumPlayers: number,
	StudioDebugMinimumPlayers: number,
	MaximumPlayers: number,
	NormalTotalSeconds: number,
	PhaseOrder: { GlobalPhase },
	DurationSeconds: PhaseDurations,
	durationForPhase: (GlobalPhase) -> number?,
	normalNextPhase: (GlobalPhase) -> GlobalPhase?,
	canTransition: (GlobalPhase, GlobalPhase) -> boolean,
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local cachedRoundService: RoundServiceModule? = nil

local function getRoundService(): RoundServiceModule
	local cached = cachedRoundService
	if cached ~= nil then
		return cached
	end
	local services = ServerScriptService:FindFirstChild("Services")
	local serviceScript = if services then services:FindFirstChild("RoundService") else nil
	if serviceScript == nil or not serviceScript:IsA("ModuleScript") then
		error("TODO7_BEHAVIOR_MISSING:RoundService")
	end
	local loadedService = require(serviceScript)
	if
		type(loadedService) ~= "table"
		or type(loadedService.newHarness) ~= "function"
		or type(loadedService.startForStudioTests) ~= "function"
		or type(loadedService.getActiveHarnessForStudioTests) ~= "function"
		or type(loadedService.stop) ~= "function"
	then
		error("TODO7_ROUND_SERVICE_EXPORT_INVALID")
	end
	local service: RoundServiceModule = loadedService
	cachedRoundService = service
	return service
end

local roundScript = ReplicatedStorage.Shared.Config:FindFirstChild("Round")
if roundScript == nil or not roundScript:IsA("ModuleScript") then
	error("TODO7_ROUND_CONFIG_MISSING")
end
local Round: RoundConfigModule = require(roundScript)

local EXPECTED_PHASES: { GlobalPhase } = {
	"WAITING_FOR_6",
	"Intermission",
	"Phase1Opening",
	"Phase1Main",
	"Phase1Frenzy",
	"Transition",
	"Phase2",
	"Results",
}
local TIMED_PHASES: { GlobalPhase } = {
	"Intermission",
	"Phase1Opening",
	"Phase1Main",
	"Phase1Frenzy",
	"Transition",
	"Phase2",
	"Results",
}
local LOCKED_PHASES: { GlobalPhase } = {
	"Phase1Opening",
	"Phase1Main",
	"Phase1Frenzy",
	"Transition",
	"Phase2",
	"Results",
}
local PRODUCTION_DURATIONS: PhaseDurations = {
	Intermission = 20,
	Phase1Opening = 30,
	Phase1Main = 150,
	Phase1Frenzy = 30,
	Transition = 10,
	Phase2 = 180,
	Results = 20,
}
local SHORT_DURATIONS: PhaseDurations = {
	Intermission = 0.08,
	Phase1Opening = 0.08,
	Phase1Main = 0.08,
	Phase1Frenzy = 0.08,
	Transition = 0.08,
	Phase2 = 0.08,
	Results = 0.08,
}

local function expect(condition: boolean, label: string)
	if not condition then
		error(label)
	end
end

local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(
			string.format("%s: expected=%s actual=%s", label, tostring(expected), tostring(actual))
		)
	end
end

local function equalArray(actual: { number }, expected: { number }, label: string)
	equal(#actual, #expected, label .. ":length")
	for index, value in expected do
		equal(actual[index], value, string.format("%s:%d", label, index))
	end
end

local function copyNumbers(values: { number }): { number }
	local copy: { number } = {}
	for _, value in values do
		table.insert(copy, value)
	end
	return copy
end

local function contains(values: { number }, expected: number): boolean
	for _, value in values do
		if value == expected then
			return true
		end
	end
	return false
end

local function make(minimumPlayers: number?, seed: number?): Harness
	return getRoundService().newHarness({
		minimumPlayers = minimumPlayers,
		seed = seed or 41007,
		durations = PRODUCTION_DURATIONS,
	})
end

local function advanceTo(harness: Harness, target: GlobalPhase)
	local guard = 0
	while harness.snapshot().phase ~= target do
		guard += 1
		if guard > 8 then
			error("TODO7_ADVANCE_GUARD")
		end
		local deadline = harness.snapshot().deadline
		if deadline == nil then
			error("TODO7_ADVANCE_UNTIMED")
		end
		local result = harness.step(deadline)
		expect(result.ok, "advance step")
	end
end

local function waitUntil(label: string, timeoutSeconds: number, predicate: () -> boolean)
	local deadline = os.clock() + timeoutSeconds
	while not predicate() do
		if os.clock() >= deadline then
			error("TODO7_WAIT_TIMEOUT:" .. label)
		end
		task.wait()
	end
end

local tests = {
	{
		name = "exact-duration-and-transition-contract-is-complete",
		class = "happy",
		run = function(_seed: number): unknown
			equal(Round.TicksPerSecond, 60, "ticks per second")
			equal(Round.ProductionMinimumPlayers, 6, "production minimum")
			equal(Round.StudioDebugMinimumPlayers, 1, "debug minimum")
			equal(Round.MaximumPlayers, 12, "maximum")
			equal(#Round.PhaseOrder, #EXPECTED_PHASES, "phase count")
			equal(Round.DurationSeconds.Intermission, 20, "Intermission duration")
			equal(Round.DurationSeconds.Phase1Opening, 30, "Phase1Opening duration")
			equal(Round.DurationSeconds.Phase1Main, 150, "Phase1Main duration")
			equal(Round.DurationSeconds.Phase1Frenzy, 30, "Phase1Frenzy duration")
			equal(Round.DurationSeconds.Transition, 10, "Transition duration")
			equal(Round.DurationSeconds.Phase2, 180, "Phase2 duration")
			equal(Round.DurationSeconds.Results, 20, "Results duration")
			for index, phase in EXPECTED_PHASES do
				equal(Round.PhaseOrder[index], phase, "phase order")
				if phase ~= "WAITING_FOR_6" then
					expect(Round.durationForPhase(phase) ~= nil, "duration:" .. phase)
					expect(Round.canTransition(phase, "WAITING_FOR_6"), "abort edge:" .. phase)
				end
				local nextPhase = EXPECTED_PHASES[index + 1]
				if nextPhase ~= nil then
					equal(Round.normalNextPhase(phase), nextPhase, "normal next:" .. phase)
					expect(Round.canTransition(phase, nextPhase), "normal edge:" .. phase)
				end
				expect(not Round.canTransition(phase, phase), "self edge:" .. phase)
			end
			for _, from in EXPECTED_PHASES do
				for _, to in EXPECTED_PHASES do
					local expected = Round.normalNextPhase(from) == to
						or (from ~= "WAITING_FOR_6" and to == "WAITING_FOR_6")
					equal(
						Round.canTransition(from, to),
						expected,
						"transition table:" .. from .. ":" .. to
					)
				end
			end
			equal(Round.normalNextPhase("Results"), "WAITING_FOR_6", "results recovery")
			local total = Round.DurationSeconds.Intermission
				+ Round.DurationSeconds.Phase1Opening
				+ Round.DurationSeconds.Phase1Main
				+ Round.DurationSeconds.Phase1Frenzy
				+ Round.DurationSeconds.Transition
				+ Round.DurationSeconds.Phase2
				+ Round.DurationSeconds.Results
			equal(total, 440, "summed total")
			equal(Round.NormalTotalSeconds, 440, "configured total")
			return { phases = #EXPECTED_PHASES, timedPhases = #TIMED_PHASES, totalSeconds = total }
		end,
	},
	{
		name = "virtual-clock-normal-round-has-exact-monotonic-edges",
		class = "happy",
		run = function(_seed: number): unknown
			local harness = make(1, 41001)
			expect(harness.addPlayer(101, 100).ok, "join")
			equal(harness.snapshot().phase, "Intermission", "round start")
			expect(harness.step(540).ok, "catch-up")
			local expectedFrom: { GlobalPhase } = {
				"WAITING_FOR_6",
				"Intermission",
				"Phase1Opening",
				"Phase1Main",
				"Phase1Frenzy",
				"Transition",
				"Phase2",
				"Results",
			}
			local expectedTo: { GlobalPhase } = {
				"Intermission",
				"Phase1Opening",
				"Phase1Main",
				"Phase1Frenzy",
				"Transition",
				"Phase2",
				"Results",
				"WAITING_FOR_6",
			}
			local expectedAt = { 100, 120, 150, 300, 330, 340, 520, 540 }
			local expectedDeadline: { number? } = { 120, 150, 300, 330, 340, 520, 540 }
			local transitions = harness.transitions()
			equal(#transitions, 8, "edge count")
			local seenEdges: { [string]: boolean } = {}
			for index, event in transitions do
				equal(event.index, index, "event index")
				equal(event.from, expectedFrom[index], "from")
				equal(event.to, expectedTo[index], "to")
				equal(event.at, expectedAt[index], "at")
				equal(event.deadline, expectedDeadline[index], "deadline")
				if index > 1 then
					expect(event.at >= transitions[index - 1].at, "monotonic event time")
				end
				if event.deadline ~= nil then
					expect(event.deadline > event.at, "deadline after transition")
				end
				local edge = event.from .. "->" .. event.to
				expect(not seenEdges[edge], "duplicate edge:" .. edge)
				seenEdges[edge] = true
			end
			equal(harness.snapshot().phase, "WAITING_FOR_6", "recovered phase")
			equal(expectedAt[8] - expectedAt[1], 440, "normal total")
			expect(harness.step(540.249).ok, "untimed waiting observation")
			equal(harness.snapshot().phase, "WAITING_FOR_6", "waiting remains untimed")
			equal(#harness.transitions(), 8, "no early next-round edge")
			expect(harness.step(540.25).ok, "next-round eligibility")
			equal(harness.snapshot().phase, "Intermission", "next round starts")
			equal(harness.snapshot().roundId, 2, "next round id")
			equal(#harness.transitions(), 1, "per-round transition history reset")
			equal(#harness.snapshot().rosterUserIds, 0, "next roster remains unlocked")
			expect(harness.step(560.25).ok, "next round roster lock")
			equal(harness.snapshot().phase, "Phase1Opening", "next round opening")
			equal(#harness.snapshot().rosterUserIds, 1, "next round locked roster")
			equal(#harness.transitions(), 2, "next round lock edge")
			return {
				edges = #transitions,
				startAt = 100,
				recoveredAt = 540,
				nextRoundAt = 540.25,
				totalSeconds = 440,
			}
		end,
	},
	{
		name = "intermission-join-is-locked-once-at-phase1-opening",
		class = "failure",
		run = function(_seed: number): unknown
			local harness = make(nil, 41002)
			expect(harness.addPlayers({ 1, 2, 3, 4, 5, 6 }, 0).ok, "start candidates")
			equal(harness.snapshot().phase, "Intermission", "intermission started")
			equal(#harness.snapshot().rosterUserIds, 0, "roster remains unlocked")
			expect(harness.addPlayer(7, 10).ok, "halfway intermission join")
			equal(harness.playerState(7), "Lobby", "candidate before lock")
			expect(harness.step(20).ok, "phase1 opening boundary")
			local locked = harness.snapshot()
			equal(locked.phase, "Phase1Opening", "phase1 opening")
			equal(#locked.rosterUserIds, 7, "locked roster size")
			local occurrences = 0
			for _, userId in locked.rosterUserIds do
				if userId == 7 then
					occurrences += 1
				end
			end
			equal(occurrences, 1, "halfway join locked exactly once")
			expect(harness.addPlayer(8, 20.001).ok, "post-lock join")
			equal(harness.playerState(8), "Lobby", "post-lock lobby")
			expect(not contains(harness.snapshot().rosterUserIds, 8), "post-lock isolation")
			local lockEvent = harness.transitions()[2]
			equal(lockEvent.from, "Intermission", "lock from")
			equal(lockEvent.to, "Phase1Opening", "lock to")
			equal(lockEvent.at, 20, "lock at")
			equal(lockEvent.deadline, 50, "opening deadline")
			equal(lockEvent.reason, "ROSTER_LOCKED", "lock reason")
			return { halfwayUserOccurrences = occurrences, locked = 7, postLockLobby = 1 }
		end,
	},
	{
		name = "deadline-ordered-join-is-isolated-after-atomic-lock",
		class = "failure",
		run = function(_seed: number): unknown
			local before = make(nil, 41003)
			expect(before.addPlayers({ 1, 2, 3, 4, 5, 6 }, 0).ok, "before candidates")
			expect(before.addPlayer(7, 19.999).ok, "before-deadline join")
			expect(before.step(20).ok, "before lock")
			equal(#before.snapshot().rosterUserIds, 7, "before-deadline admitted")

			local at = make(nil, 41004)
			expect(at.addPlayers({ 1, 2, 3, 4, 5, 6 }, 0).ok, "deadline candidates")
			expect(at.addPlayer(7, 20).ok, "deadline-ordered join")
			equal(at.snapshot().phase, "Phase1Opening", "deadline advances first")
			equal(#at.snapshot().rosterUserIds, 6, "deadline roster snapshot")
			equal(at.playerState(7), "Lobby", "deadline join isolated")
			return { beforeDeadlineRoster = 7, atDeadlineRoster = 6, atDeadlineLobby = 1 }
		end,
	},
	{
		name = "production-player-count-matrix-locks-six-to-twelve",
		class = "happy",
		run = function(_seed: number): unknown
			local matrix = { 0, 1, 5, 6, 8, 12, 13 }
			local observations: { string } = {}
			for _, count in matrix do
				local harness = make(nil, 41002)
				local ids: { number } = {}
				for userId = 1, count do
					table.insert(ids, userId)
				end
				expect(harness.addPlayers(ids, 0).ok, "batch join")
				local snapshot = harness.snapshot()
				if count < 6 then
					equal(snapshot.phase, "WAITING_FOR_6", "below-minimum phase")
					equal(#snapshot.rosterUserIds, 0, "below-minimum roster")
				else
					equal(snapshot.phase, "Intermission", "eligible phase")
					equal(#snapshot.rosterUserIds, 0, "intermission roster unlocked")
					equal(#snapshot.lobbyUserIds, count, "intermission candidates")
					expect(harness.step(20).ok, "lock boundary")
					snapshot = harness.snapshot()
					equal(snapshot.phase, "Phase1Opening", "locked phase")
					equal(#snapshot.rosterUserIds, math.min(count, 12), "locked roster")
					equal(#snapshot.lobbyUserIds, math.max(count - 12, 0), "overflow lobby")
				end
				table.insert(
					observations,
					string.format(
						"%d:%s:%d:%d",
						count,
						snapshot.phase,
						#snapshot.rosterUserIds,
						#snapshot.lobbyUserIds
					)
				)
			end
			return { matrix = observations, productionMinimum = 6, maximum = 12 }
		end,
	},
	{
		name = "studio-debug-minimum-requires-explicit-injection",
		class = "happy",
		run = function(_seed: number): unknown
			local production = make(nil, 41003)
			expect(production.addPlayer(1, 0).ok, "production join")
			equal(production.snapshot().phase, "WAITING_FOR_6", "production remains waiting")
			local debugHarness = make(1, 41003)
			expect(debugHarness.addPlayer(1, 0).ok, "debug join")
			equal(debugHarness.snapshot().phase, "Intermission", "debug starts")
			equal(#debugHarness.snapshot().rosterUserIds, 0, "debug intermission unlocked")
			expect(debugHarness.step(20).ok, "debug lock")
			equal(#debugHarness.snapshot().rosterUserIds, 1, "debug locked roster")
			return { productionMinimum = 6, explicitlyInjectedDebugMinimum = 1 }
		end,
	},
	{
		name = "late-joiners-stay-lobby-after-roster-lock",
		class = "failure",
		run = function(_seed: number): unknown
			local observed: { string } = {}
			for index, phase in LOCKED_PHASES do
				local harness = make(1, 41100 + index)
				expect(harness.addPlayer(1, 0).ok, "roster join")
				advanceTo(harness, phase)
				local now = harness.snapshot().phaseStartedAt or 0
				local lateUserId = 1000 + index
				expect(harness.addPlayer(lateUserId, now + 0.001).ok, "late join")
				equal(harness.playerState(lateUserId), "Lobby", "late player state")
				expect(
					not contains(harness.snapshot().rosterUserIds, lateUserId),
					"late player roster isolation"
				)
				table.insert(observed, phase)
			end
			return { phases = observed, isolated = #observed }
		end,
	},
	{
		name = "disconnect-reconnect-before-and-after-lock-does-not-duplicate-identity",
		class = "failure",
		run = function(_seed: number): unknown
			local before = make(nil, 41201)
			expect(before.addPlayers({ 1, 2, 3, 4, 5, 6 }, 0).ok, "before batch")
			expect(before.removePlayer(5, 1).ok, "before disconnect")
			equal(before.snapshot().phase, "Intermission", "countdown remains active")
			expect(before.addPlayer(5, 2).ok, "before reconnect")
			expect(before.addPlayer(7, 3).ok, "additional candidate")
			equal(before.snapshot().phase, "Intermission", "before-lock reconnect eligible")
			expect(before.step(20).ok, "before-lock boundary")
			equal(#before.snapshot().rosterUserIds, 7, "before-lock roster")
			local identityOccurrences = 0
			for _, userId in before.snapshot().rosterUserIds do
				if userId == 5 then
					identityOccurrences += 1
				end
			end
			equal(identityOccurrences, 1, "reconnected identity once")

			local after = make(2, 41202)
			expect(after.addPlayers({ 10, 20 }, 0).ok, "after batch")
			expect(after.step(20).ok, "after lock")
			local tieBefore = copyNumbers(after.snapshot().tieOrder)
			expect(after.removePlayer(10, 21).ok, "locked disconnect")
			equal(after.playerState(10), "DisconnectedRoster", "disconnected roster state")
			expect(after.addPlayer(10, 22).ok, "locked reconnect")
			equal(after.playerState(10), "Waiting", "locked reconnect waiting")
			equal(#after.snapshot().rosterUserIds, 2, "locked roster identity count")
			equal(#after.snapshot().activeRosterUserIds, 1, "active roster count")
			equalArray(after.snapshot().tieOrder, tieBefore, "tie state unchanged")
			local duplicate = after.addPlayer(10, 23)
			equal(duplicate.ok, false, "duplicate rejected")
			equal(duplicate.reason, "DUPLICATE_IDENTITY", "duplicate reason")
			return {
				beforeLockRoster = 7,
				afterLockRoster = 2,
				activeAfterReconnect = 1,
				reconnectState = "Waiting",
			}
		end,
	},
	{
		name = "zero-connected-roster-aborts-from-every-timed-phase",
		class = "failure",
		run = function(_seed: number): unknown
			local intermission = make(nil, 41300)
			expect(intermission.addPlayers({ 1, 2, 3, 4, 5, 6 }, 0).ok, "candidates")
			expect(intermission.removePlayer(6, 10).ok, "candidate drop")
			equal(intermission.snapshot().phase, "Intermission", "countdown remains deterministic")
			expect(intermission.step(20).ok, "undersized boundary")
			equal(intermission.snapshot().phase, "WAITING_FOR_6", "undersized recovery")
			equal(
				intermission.snapshot().abortReason,
				"INTERMISSION_ROSTER_BELOW_MINIMUM",
				"undersized snapshot reason"
			)
			local intermissionTransitions = intermission.transitions()
			local intermissionRecovery = intermissionTransitions[#intermissionTransitions]
			equal(
				intermissionRecovery.reason,
				"INTERMISSION_ROSTER_BELOW_MINIMUM",
				"undersized reason"
			)
			expect(intermission.addPlayer(7, 20.001).ok, "replacement candidate")
			equal(intermission.snapshot().phase, "Intermission", "fresh countdown")
			equal(intermission.snapshot().roundId, 2, "fresh round id")
			expect(
				math.abs((intermission.snapshot().deadline or 0) - 40.001) < 0.000001,
				"fresh countdown deadline"
			)

			local observed: { string } = { "Intermission" }
			for index, phase in LOCKED_PHASES do
				local harness = make(1, 41300 + index)
				expect(harness.addPlayer(1, 0).ok, "join")
				advanceTo(harness, phase)
				local now = (harness.snapshot().phaseStartedAt or 0) + 0.001
				expect(harness.removePlayer(1, now).ok, "drop")
				local snapshot = harness.snapshot()
				equal(snapshot.phase, "WAITING_FOR_6", "abort recovery")
				equal(snapshot.abortReason, "ABORT_NO_CONNECTED_ROSTER", "abort reason")
				local transitions = harness.transitions()
				local last = transitions[#transitions]
				equal(last.from, phase, "abort source")
				equal(last.to, "WAITING_FOR_6", "abort target")
				equal(last.reason, "ABORT_NO_CONNECTED_ROSTER", "abort event reason")
				expect(harness.step(now + 1000).ok, "post-abort step")
				equal(harness.snapshot().phase, "WAITING_FOR_6", "post-abort no deadlock")
				table.insert(observed, phase)
			end
			return { abortedPhases = observed, recoveryCount = #observed }
		end,
	},
	{
		name = "malformed-forged-and-rate-limited-intents-have-zero-round-mutation",
		class = "failure",
		run = function(_seed: number): unknown
			local harness = make(1, 41401)
			expect(harness.addPlayer(1, 0).ok, "join")
			local before = harness.snapshot()
			local beforeTie = copyNumbers(before.tieOrder)
			local beforeTransitions = #harness.transitions()
			local corpus: { { unknown } } = {
				{},
				{ "phaseAdvance", 1 },
				{ "phaseAdvance", 1, "Phase2", 0 },
				{ "rematch", 2 },
				{ "RequestSnapshot", 0 },
				{ "RequestSnapshot", 1, "extra" },
				{ 5, 1 },
			}
			for index, tuple in corpus do
				local result = harness.handleClientIntent(1, tuple, 1)
				equal(result.ok, false, "forged intent:" .. tostring(index))
			end
			local accepted = harness.handleClientIntent(1, { "RequestSnapshot", 1 }, 2)
			expect(accepted.ok and accepted.requestSnapshot == true, "valid snapshot request")
			local limited = harness.handleClientIntent(1, { "RequestSnapshot", 2 }, 2)
			equal(limited.ok, false, "rate limited")
			equal(limited.reason, "ROUND_INTENT_RATE_LIMITED", "rate reason")
			local after = harness.snapshot()
			equal(after.phase, before.phase, "phase unchanged")
			equal(after.deadline, before.deadline, "deadline unchanged")
			equal(after.seed, before.seed, "seed unchanged")
			equal(after.revision, before.revision, "revision unchanged")
			equalArray(after.tieOrder, beforeTie, "tie unchanged")
			equal(#harness.transitions(), beforeTransitions, "transition count unchanged")
			local diagnostics = harness.diagnostics()
			equal(diagnostics.rejectedIntents, #corpus + 1, "rejected count")
			equal(diagnostics.forgedIntents, 3, "forged count")
			equal(diagnostics.rateLimitedIntents, 1, "rate-limited count")
			return {
				malformedRejected = #corpus,
				forgedRejected = diagnostics.forgedIntents,
				acceptedSnapshotRequests = diagnostics.acceptedSnapshotRequests,
				stateMutations = 0,
			}
		end,
	},
	{
		name = "seeded-tie-order-is-repeatable-and-valid",
		class = "happy",
		run = function(_seed: number): unknown
			local ids = { 101, 202, 303, 404, 505, 606, 707, 808 }
			local first = make(6, 41001)
			local second = make(6, 41001)
			local different = make(6, 41002)
			expect(first.addPlayers(ids, 0).ok, "first roster")
			expect(second.addPlayers(ids, 0).ok, "second roster")
			expect(different.addPlayers(ids, 0).ok, "different roster")
			expect(first.step(20).ok, "first lock")
			expect(second.step(20).ok, "second lock")
			expect(different.step(20).ok, "different lock")
			local firstOrder = first.snapshot().tieOrder
			local secondOrder = second.snapshot().tieOrder
			local differentOrder = different.snapshot().tieOrder
			equalArray(firstOrder, secondOrder, "same-seed tie order")
			expect(
				table.concat(firstOrder, ",") ~= table.concat(differentOrder, ","),
				"chosen seeds diverge"
			)
			local sorted = copyNumbers(differentOrder)
			table.sort(sorted)
			equalArray(sorted, ids, "different-seed permutation")
			return {
				seed = 41001,
				repeated = table.concat(firstOrder, ","),
				differentSeed = 41002,
				different = table.concat(differentOrder, ","),
			}
		end,
	},
	{
		name = "repeated-stop-start-and-stale-callbacks-cannot-duplicate-edges",
		class = "failure",
		run = function(_seed: number): unknown
			local harness = make(1, 41501)
			expect(harness.addPlayer(1, 0).ok, "join")
			local stale = harness.makeStepCallback()
			expect(harness.stop(1).ok, "first stop")
			expect(harness.stop(1).ok, "second stop")
			expect(harness.start(2).ok, "first start")
			expect(harness.start(2).ok, "second start")
			local before = harness.snapshot()
			local beforeTransitions = #harness.transitions()
			local staleResult = stale(10000)
			equal(staleResult.ok, false, "stale callback rejected")
			equal(staleResult.reason, "STALE_CALLBACK", "stale callback reason")
			local after = harness.snapshot()
			equal(after.phase, before.phase, "stale phase")
			equal(after.deadline, before.deadline, "stale deadline")
			equal(after.revision, before.revision, "stale revision")
			equal(#harness.transitions(), beforeTransitions, "stale edge count")
			equal(harness.diagnostics().staleCallbacks, 1, "stale diagnostic")
			return { stops = 2, starts = 2, staleCallbacks = 1, duplicateEdges = 0 }
		end,
	},
	{
		name = "studio-shortened-happy-round-traverses-normal-edges-once",
		class = "happy",
		run = function(seed: number): unknown
			waitUntil("studio player", 45, function(): boolean
				return #Players:GetPlayers() >= 1
			end)
			local roundService = getRoundService()
			roundService.stop()
			local ok, observable = pcall(function(): unknown
				local harness = roundService.startForStudioTests({
					seed = seed,
					durations = SHORT_DURATIONS,
				})
				local recovered, recoveryError = pcall(function()
					waitUntil("happy recovery", 8, function(): boolean
						return harness.snapshot().phase == "WAITING_FOR_6"
							and #harness.transitions() == 8
					end)
				end)
				if not recovered then
					local stalled = harness.snapshot()
					error(
						string.format(
							"%s phase=%s transitions=%d deadline=%s roster=%d active=%d players=%d",
							tostring(recoveryError),
							stalled.phase,
							#harness.transitions(),
							tostring(stalled.deadline),
							#stalled.rosterUserIds,
							#stalled.activeRosterUserIds,
							#Players:GetPlayers()
						)
					)
				end
				local transitions = harness.transitions()
				for index, event in transitions do
					equal(event.from, EXPECTED_PHASES[index], "studio from")
					equal(event.to, EXPECTED_PHASES[(index % #EXPECTED_PHASES) + 1], "studio to")
				end
				return {
					runtime = "RobloxStudio",
					players = #Players:GetPlayers(),
					edges = #transitions,
					finalPhase = harness.snapshot().phase,
					seed = seed,
					transitions = transitions,
				}
			end)
			roundService.stop()
			if not ok then
				error(tostring(observable))
			end
			return observable
		end,
	},
	{
		name = "studio-forged-intents-and-transition-drop-recover",
		class = "failure",
		run = function(seed: number): unknown
			waitUntil("studio player", 45, function(): boolean
				return #Players:GetPlayers() >= 1
			end)
			local roundService = getRoundService()
			roundService.stop()
			ReplicatedStorage:SetAttribute("FoodChainTodo7FailureReady", nil)
			local ok, observable = pcall(function(): unknown
				local durations: PhaseDurations = {
					Intermission = 0.08,
					Phase1Opening = 0.08,
					Phase1Main = 0.08,
					Phase1Frenzy = 0.08,
					Transition = 1,
					Phase2 = 0.08,
					Results = 0.08,
				}
				local harness =
					roundService.startForStudioTests({ seed = seed, durations = durations })
				ReplicatedStorage:SetAttribute("FoodChainTodo7FailureReady", true)
				waitUntil("transition", 8, function(): boolean
					return harness.snapshot().phase == "Transition"
				end)
				local before = harness.snapshot()
				local tieBefore = copyNumbers(before.tieOrder)
				waitUntil("forged intents", 8, function(): boolean
					return harness.diagnostics().forgedIntents >= 2
				end)
				equal(harness.snapshot().phase, "Transition", "forged phase unchanged")
				equal(harness.snapshot().deadline, before.deadline, "forged deadline unchanged")
				equalArray(harness.snapshot().tieOrder, tieBefore, "forged tie unchanged")
				local player = Players:GetPlayers()[1]
				if player == nil then
					error("TODO7_STUDIO_PLAYER_MISSING")
				end
				expect(
					harness.removePlayer(player.UserId, workspace:GetServerTimeNow()).ok,
					"transition roster drop"
				)
				equal(harness.snapshot().phase, "WAITING_FOR_6", "abort phase")
				equal(harness.snapshot().abortReason, "ABORT_NO_CONNECTED_ROSTER", "abort reason")
				expect(harness.step(workspace:GetServerTimeNow() + 2).ok, "post-abort step")
				equal(harness.snapshot().phase, "WAITING_FOR_6", "no deadlock")
				local diagnostics = harness.diagnostics()
				return {
					runtime = "RobloxStudio",
					forgedIntents = diagnostics.forgedIntents,
					stateMutationsFromForgery = 0,
					dropPhase = "Transition",
					recoveryPhase = harness.snapshot().phase,
					abortReason = harness.snapshot().abortReason,
					deadlocked = false,
				}
			end)
			ReplicatedStorage:SetAttribute("FoodChainTodo7FailureReady", nil)
			roundService.stop()
			if not ok then
				error(tostring(observable))
			end
			return observable
		end,
	},
}

return table.freeze({ name = "round", tests = table.freeze(tests) })
