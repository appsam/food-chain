--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local RoundConfig = require(ReplicatedStorage.Shared.Config.Round)
local RoundIntentContract = require(ReplicatedStorage.Shared.Net.RoundIntentContract)
local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)
local StudioFullRoundGate = require(ReplicatedStorage.Shared.Net.StudioFullRoundGate)
local Todo13RoundRoute = require(ReplicatedStorage.Shared.Net.Todo13RoundRoute)
local DeterministicRng = require(ReplicatedStorage.Shared.Random.DeterministicRng)
local Types = require(ReplicatedStorage.Shared.Types)
local AnalyticsRuntime = require(script.Parent.AnalyticsRuntime)

type GlobalPhase = Types.GlobalPhase
type PlayerRoundState = Types.PlayerRoundState
type RoundSnapshot = Types.RoundSnapshot
type RoundTransition = Types.RoundTransition
export type Observer = (RoundSnapshot) -> ()
export type FixedStepObserver = (number) -> ()
export type HeartbeatObserver = (number) -> ()

type PhaseDurations = {
	Intermission: number,
	Phase1Opening: number,
	Phase1Main: number,
	Phase1Frenzy: number,
	Transition: number,
	Phase2: number,
	Results: number,
}
type Result = { ok: boolean, reason: string?, requestSnapshot: boolean? }
type Diagnostics = {
	acceptedSnapshotRequests: number,
	rejectedIntents: number,
	forgedIntents: number,
	rateLimitedIntents: number,
	staleCallbacks: number,
}
export type Harness = {
	addPlayer: (number, number) -> Result,
	addPlayers: ({ number }, number) -> Result,
	removePlayer: (number, number) -> Result,
	step: (number) -> Result,
	start: (number) -> Result,
	stop: (number) -> Result,
	snapshot: () -> RoundSnapshot,
	transitions: () -> { RoundTransition },
	playerState: (number) -> PlayerRoundState,
	handleClientIntent: (number, { unknown }, number) -> Result,
	makeStepCallback: () -> (number) -> Result,
	diagnostics: () -> Diagnostics,
}
export type HarnessOptions = {
	minimumPlayers: number?,
	maximumPlayers: number?,
	seed: number,
	durations: PhaseDurations?,
}
type InternalOptions = HarnessOptions & {
	onSnapshot: ((RoundSnapshot) -> ())?,
	onTransition: ((RoundTransition) -> ())?,
}
type State = {
	phase: GlobalPhase,
	roundId: number,
	revision: number,
	phaseStartedAt: number?,
	deadline: number?,
	seed: number?,
	abortReason: string?,
	rosterUserIds: { number },
	rosterSet: { [number]: boolean },
	disconnectedRoster: { [number]: boolean },
	connected: { [number]: boolean },
	lobbyOrder: { number },
	lobbySet: { [number]: boolean },
	events: { RoundTransition },
	running: boolean,
	generation: number,
	lastStateNow: number,
	nextRoundEligibleAt: number?,
}
type RemoteIngressWitness = {
	remoteName: string,
	handlerInvocations: number,
	admitted: boolean,
	reason: string?,
	mutationBefore: number,
	mutationAfter: number,
}
type Runtime = {
	harness: Harness,
	securityBoundary: SecurityBoundary.IngressBoundary,
	intentIngress: (Player, { unknown }, number?) -> RemoteIngressWitness,
	connections: { RBXScriptConnection },
	remotes: { RemoteEvent },
	ownedRemotes: { RemoteEvent },
	studioHarness: boolean,
}

local SNAPSHOT_REMOTE_NAME = "FoodChainRoundSnapshot"
local TRANSITION_REMOTE_NAME = "FoodChainRoundTransition"
local INTENT_REMOTE_NAME = "FoodChainRoundIntent"
local SNAPSHOT_REQUEST_INTERVAL_SECONDS = 0.25
local NEXT_ROUND_OBSERVATION_SECONDS = 0.25

local activeRuntime: Runtime? = nil
local activeStudioHarness: Harness? = nil
local observers: { [number]: Observer } = {}
local nextObserverId = 0
local fixedStepObservers: { [number]: FixedStepObserver } = {}
local nextFixedStepObserverId = 0
local heartbeatObservers: { [number]: HeartbeatObserver } = {}
local nextHeartbeatObserverId = 0
local latestFixedTick = 0
local productionStartPending: StudioFullRoundGate.PendingStart? = nil

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function finiteInteger(value: number): boolean
	return finite(value) and value % 1 == 0
end

local function validUserId(userId: number): boolean
	return finiteInteger(userId) and userId ~= 0
end

local function copyNumbers(values: { number }): { number }
	local copy: { number } = {}
	for _, value in values do
		table.insert(copy, value)
	end
	return copy
end

local function sortedKeys(set: { [number]: boolean }): { number }
	local values: { number } = {}
	for value, included in set do
		if included then
			table.insert(values, value)
		end
	end
	table.sort(values)
	return values
end

local function copyTransition(event: RoundTransition): RoundTransition
	return {
		index = event.index,
		roundId = event.roundId,
		from = event.from,
		to = event.to,
		at = event.at,
		deadline = event.deadline,
		reason = event.reason,
	}
end

local function copySnapshot(snapshot: RoundSnapshot): RoundSnapshot
	return {
		phase = snapshot.phase,
		roundId = snapshot.roundId,
		revision = snapshot.revision,
		phaseStartedAt = snapshot.phaseStartedAt,
		deadline = snapshot.deadline,
		seed = snapshot.seed,
		rosterUserIds = copyNumbers(snapshot.rosterUserIds),
		activeRosterUserIds = copyNumbers(snapshot.activeRosterUserIds),
		lobbyUserIds = copyNumbers(snapshot.lobbyUserIds),
		tieOrder = copyNumbers(snapshot.tieOrder),
		abortReason = snapshot.abortReason,
	}
end

local function notifyObserver(observer: Observer, snapshot: RoundSnapshot)
	local ok, observerError = pcall(observer, copySnapshot(snapshot))
	if not ok then
		warn("ROUND_OBSERVER_ERROR:" .. tostring(observerError))
	end
end

local function notifyObservers(snapshot: RoundSnapshot)
	local ids: { number } = {}
	for observerId in observers do
		table.insert(ids, observerId)
	end
	table.sort(ids)
	for _, observerId in ids do
		local observer = observers[observerId]
		if observer ~= nil then
			notifyObserver(observer, snapshot)
		end
	end
end

local function durationFor(durations: PhaseDurations, phase: GlobalPhase): number?
	if phase == "Intermission" then
		return durations.Intermission
	elseif phase == "Phase1Opening" then
		return durations.Phase1Opening
	elseif phase == "Phase1Main" then
		return durations.Phase1Main
	elseif phase == "Phase1Frenzy" then
		return durations.Phase1Frenzy
	elseif phase == "Transition" then
		return durations.Transition
	elseif phase == "Phase2" then
		return durations.Phase2
	elseif phase == "Results" then
		return durations.Results
	end
	return nil
end

local function checkedDurations(source: PhaseDurations): PhaseDurations
	local durations: PhaseDurations = {
		Intermission = source.Intermission,
		Phase1Opening = source.Phase1Opening,
		Phase1Main = source.Phase1Main,
		Phase1Frenzy = source.Phase1Frenzy,
		Transition = source.Transition,
		Phase2 = source.Phase2,
		Results = source.Results,
	}
	for _, value in
		{
			durations.Intermission,
			durations.Phase1Opening,
			durations.Phase1Main,
			durations.Phase1Frenzy,
			durations.Transition,
			durations.Phase2,
			durations.Results,
		}
	do
		if not finite(value) or value <= 0 then
			error("ROUND_DURATION_INVALID")
		end
	end
	return durations
end

local function roundSeed(baseSeed: number, roundId: number): number
	local modulus = 2147483646
	return ((baseSeed - 1 + (roundId - 1) * 104729) % modulus) + 1
end

local function makeTieOrder(rosterUserIds: { number }, seed: number): { number }
	local order = copyNumbers(rosterUserIds)
	table.sort(order)
	local rng = DeterministicRng.new(seed)
	for index = #order, 2, -1 do
		local other = rng:nextInteger(1, index)
		order[index], order[other] = order[other], order[index]
	end
	if #order > 1 then
		local rotation = seed % #order
		local rotated: { number } = {}
		for offset = 1, #order do
			local sourceIndex = ((offset + rotation - 1) % #order) + 1
			table.insert(rotated, order[sourceIndex])
		end
		return rotated
	end
	return order
end

local function createHarness(options: InternalOptions): Harness
	if not finiteInteger(options.seed) then
		error("ROUND_SEED_INVALID")
	end
	local minimumPlayers = options.minimumPlayers or RoundConfig.ProductionMinimumPlayers
	local maximumPlayers = options.maximumPlayers or RoundConfig.MaximumPlayers
	if
		not finiteInteger(minimumPlayers)
		or not finiteInteger(maximumPlayers)
		or minimumPlayers < 1
		or maximumPlayers > RoundConfig.MaximumPlayers
		or minimumPlayers > maximumPlayers
	then
		error("ROUND_ROSTER_LIMIT_INVALID")
	end
	local sourceDurations = options.durations or RoundConfig.DurationSeconds
	local durations = checkedDurations(sourceDurations)
	local onSnapshot = options.onSnapshot
	local onTransition = options.onTransition
	local lastIntentSequence: { [number]: number } = {}
	local lastSnapshotRequestAt: { [number]: number } = {}
	local diagnostics: Diagnostics = {
		acceptedSnapshotRequests = 0,
		rejectedIntents = 0,
		forgedIntents = 0,
		rateLimitedIntents = 0,
		staleCallbacks = 0,
	}
	local state: State = {
		phase = "WAITING_FOR_6",
		roundId = 0,
		revision = 0,
		phaseStartedAt = nil,
		deadline = nil,
		seed = nil,
		abortReason = nil,
		rosterUserIds = {},
		rosterSet = {},
		disconnectedRoster = {},
		connected = {},
		lobbyOrder = {},
		lobbySet = {},
		events = {},
		running = true,
		generation = 1,
		lastStateNow = -math.huge,
		nextRoundEligibleAt = nil,
	}

	local function activeRosterUserIds(): { number }
		local active: { number } = {}
		for _, userId in state.rosterUserIds do
			if state.connected[userId] and not state.disconnectedRoster[userId] then
				table.insert(active, userId)
			end
		end
		return active
	end

	local function snapshot(): RoundSnapshot
		return {
			phase = state.phase,
			roundId = state.roundId,
			revision = state.revision,
			phaseStartedAt = state.phaseStartedAt,
			deadline = state.deadline,
			seed = state.seed,
			rosterUserIds = copyNumbers(state.rosterUserIds),
			activeRosterUserIds = activeRosterUserIds(),
			lobbyUserIds = sortedKeys(state.lobbySet),
			tieOrder = if state.seed == nil
				then {}
				else makeTieOrder(state.rosterUserIds, state.seed),
			abortReason = state.abortReason,
		}
	end

	local function publishSnapshot()
		if onSnapshot ~= nil then
			onSnapshot(snapshot())
		end
	end

	local function addToLobby(userId: number)
		if not state.lobbySet[userId] then
			state.lobbySet[userId] = true
			table.insert(state.lobbyOrder, userId)
		end
	end

	local function removeFromLobby(userId: number)
		state.lobbySet[userId] = nil
		local retained: { number } = {}
		for _, lobbyUserId in state.lobbyOrder do
			if lobbyUserId ~= userId then
				table.insert(retained, lobbyUserId)
			end
		end
		state.lobbyOrder = retained
	end

	local function clearRosterIntoLobby()
		table.clear(state.rosterUserIds)
		table.clear(state.rosterSet)
		table.clear(state.disconnectedRoster)
		table.clear(state.lobbySet)
		state.lobbyOrder = sortedKeys(state.connected)
		for _, userId in state.lobbyOrder do
			state.lobbySet[userId] = true
		end
	end

	local function transitionTo(to: GlobalPhase, at: number, reason: string)
		local from = state.phase
		if not RoundConfig.canTransition(from, to) then
			error("ROUND_TRANSITION_ILLEGAL:" .. from .. ":" .. to)
		end
		state.phase = to
		local analyticsPhase = if to == "Intermission"
			then "Intermission"
			elseif to == "Phase2" then "Phase2"
			elseif to == "Results" then "Results"
			elseif to == "Phase1Opening" or to == "Phase1Main" or to == "Phase1Frenzy" then "Phase1"
			else nil
		if analyticsPhase ~= nil then
			for _, player in Players:GetPlayers() do
				AnalyticsRuntime.recordForPlayer(player, "phase_funnel", {
					phase = analyticsPhase,
					elapsedSeconds = 0,
				})
			end
		end
		if to == "Results" then
			for _, player in Players:GetPlayers() do
				AnalyticsRuntime.recordForPlayer(player, "retention_proxy", {
					completedRoundsBucket = math.clamp(state.roundId, 0, 20),
					returnedNextRound = false,
				})
			end
		end
		state.revision += 1
		state.abortReason = nil
		if to == "WAITING_FOR_6" then
			state.phaseStartedAt = nil
			state.deadline = nil
			state.seed = nil
			clearRosterIntoLobby()
			if
				reason == "ABORT_NO_CONNECTED_ROSTER"
				or reason == "INTERMISSION_ROSTER_BELOW_MINIMUM"
			then
				state.abortReason = reason
				state.nextRoundEligibleAt = nil
			else
				state.nextRoundEligibleAt = at + NEXT_ROUND_OBSERVATION_SECONDS
			end
		else
			local duration = durationFor(durations, to)
			if duration == nil then
				error("ROUND_TIMED_PHASE_DURATION_MISSING:" .. to)
			end
			state.phaseStartedAt = at
			state.deadline = at + duration
			state.nextRoundEligibleAt = nil
		end
		local event: RoundTransition = {
			index = #state.events + 1,
			roundId = state.roundId,
			from = from,
			to = to,
			at = at,
			deadline = state.deadline,
			reason = reason,
		}
		table.insert(state.events, event)
		if onTransition ~= nil then
			onTransition(copyTransition(event))
		end
		publishSnapshot()
	end

	local function eligibleLobbyCount(): number
		local count = 0
		for userId, included in state.lobbySet do
			if included and state.connected[userId] then
				count += 1
			end
		end
		return count
	end

	local function beginIntermission(now: number): boolean
		if not state.running or state.phase ~= "WAITING_FOR_6" then
			return false
		end
		local eligibleAt = state.nextRoundEligibleAt
		if eligibleAt ~= nil and now < eligibleAt then
			return false
		end
		if eligibleLobbyCount() < minimumPlayers then
			return false
		end
		state.roundId += 1
		state.seed = roundSeed(options.seed, state.roundId)
		state.abortReason = nil
		table.clear(state.events)
		transitionTo("Intermission", now, "INTERMISSION_STARTED")
		return true
	end

	local function lockRoster(at: number): boolean
		if state.phase ~= "Intermission" then
			return false
		end
		local roster: { number } = {}
		local retainedLobbyOrder: { number } = {}
		for _, userId in state.lobbyOrder do
			if state.lobbySet[userId] and state.connected[userId] then
				if #roster < maximumPlayers then
					table.insert(roster, userId)
				else
					table.insert(retainedLobbyOrder, userId)
				end
			end
		end
		if #roster < minimumPlayers then
			transitionTo("WAITING_FOR_6", at, "INTERMISSION_ROSTER_BELOW_MINIMUM")
			return false
		end
		state.rosterUserIds = roster
		table.clear(state.rosterSet)
		for _, userId in roster do
			state.rosterSet[userId] = true
			state.lobbySet[userId] = nil
		end
		state.lobbyOrder = retainedLobbyOrder
		transitionTo("Phase1Opening", at, "ROSTER_LOCKED")
		return true
	end

	local function advanceTimedPhases(now: number)
		local guard = 0
		while state.phase ~= "WAITING_FOR_6" do
			guard += 1
			if guard > 7 then
				error("ROUND_TRANSITION_GUARD")
			end
			local deadline = state.deadline
			if deadline == nil or now < deadline then
				break
			end
			if state.phase == "Intermission" then
				lockRoster(deadline)
			else
				local nextPhase = RoundConfig.normalNextPhase(state.phase)
				if nextPhase == nil then
					error("ROUND_NEXT_PHASE_MISSING:" .. state.phase)
				end
				transitionTo(nextPhase, deadline, "DEADLINE_REACHED")
			end
		end
	end

	local function validateStateTime(now: number): Result?
		if not finite(now) then
			return { ok = false, reason = "ROUND_TIME_INVALID" }
		end
		if now < state.lastStateNow then
			return { ok = false, reason = "ROUND_TIME_REGRESSION" }
		end
		state.lastStateNow = now
		return nil
	end

	local function addPlayers(userIds: { number }, now: number): Result
		local timeFailure = validateStateTime(now)
		if timeFailure ~= nil then
			return timeFailure
		end
		local incoming: { [number]: boolean } = {}
		for _, userId in userIds do
			if not validUserId(userId) then
				return { ok = false, reason = "PLAYER_ID_INVALID" }
			end
			if incoming[userId] or state.connected[userId] then
				return { ok = false, reason = "DUPLICATE_IDENTITY" }
			end
			incoming[userId] = true
		end
		if #userIds == 0 then
			return { ok = true }
		end
		advanceTimedPhases(now)
		for _, userId in userIds do
			state.connected[userId] = true
			if not (state.rosterSet[userId] and state.disconnectedRoster[userId]) then
				addToLobby(userId)
			end
		end
		state.revision += 1
		if not beginIntermission(now) then
			publishSnapshot()
		end
		return { ok = true }
	end

	local function addPlayer(userId: number, now: number): Result
		return addPlayers({ userId }, now)
	end

	local function removePlayer(userId: number, now: number): Result
		local timeFailure = validateStateTime(now)
		if timeFailure ~= nil then
			return timeFailure
		end
		if not validUserId(userId) then
			return { ok = false, reason = "PLAYER_ID_INVALID" }
		end
		if not state.connected[userId] then
			return { ok = false, reason = "PLAYER_NOT_CONNECTED" }
		end
		advanceTimedPhases(now)
		state.connected[userId] = nil
		removeFromLobby(userId)
		lastIntentSequence[userId] = nil
		lastSnapshotRequestAt[userId] = nil
		if state.rosterSet[userId] then
			state.disconnectedRoster[userId] = true
		end
		state.revision += 1
		if
			state.phase ~= "WAITING_FOR_6"
			and state.phase ~= "Intermission"
			and #activeRosterUserIds() == 0
		then
			transitionTo("WAITING_FOR_6", now, "ABORT_NO_CONNECTED_ROSTER")
		else
			publishSnapshot()
		end
		return { ok = true }
	end

	local function step(now: number): Result
		local timeFailure = validateStateTime(now)
		if timeFailure ~= nil then
			return timeFailure
		end
		if not state.running then
			return { ok = false, reason = "ROUND_SERVICE_STOPPED" }
		end
		if state.phase == "WAITING_FOR_6" then
			beginIntermission(now)
			return { ok = true }
		end
		advanceTimedPhases(now)
		return { ok = true }
	end

	local function stop(_now: number): Result
		if state.running then
			state.running = false
			state.generation += 1
		end
		return { ok = true }
	end

	local function start(now: number): Result
		local timeFailure = validateStateTime(now)
		if timeFailure ~= nil then
			return timeFailure
		end
		if not state.running then
			state.running = true
			state.generation += 1
			if state.phase == "WAITING_FOR_6" then
				beginIntermission(now)
			end
		end
		return { ok = true }
	end

	local function playerState(userId: number): PlayerRoundState
		if state.rosterSet[userId] then
			if state.disconnectedRoster[userId] then
				return if state.connected[userId] then "Waiting" else "DisconnectedRoster"
			end
			if state.connected[userId] then
				return "ActiveRoster"
			end
		end
		if state.connected[userId] and state.lobbySet[userId] then
			return "Lobby"
		end
		return "Absent"
	end

	local function handleClientIntent(userId: number, tuple: { unknown }, now: number): Result
		if not validUserId(userId) or not finite(now) then
			diagnostics.rejectedIntents += 1
			return { ok = false, reason = "ROUND_INTENT_CALLER_INVALID" }
		end
		local decoded = RoundIntentContract.decode(tuple)
		if not decoded.ok then
			diagnostics.rejectedIntents += 1
			if decoded.forged then
				diagnostics.forgedIntents += 1
			end
			return { ok = false, reason = decoded.reason }
		end
		if not state.connected[userId] then
			diagnostics.rejectedIntents += 1
			return { ok = false, reason = "ROUND_INTENT_PLAYER_UNKNOWN" }
		end
		local previousSequence = lastIntentSequence[userId] or 0
		if decoded.value.sequence <= previousSequence then
			diagnostics.rejectedIntents += 1
			return { ok = false, reason = "ROUND_INTENT_SEQUENCE_STALE" }
		end
		local previousAt = lastSnapshotRequestAt[userId]
		if previousAt ~= nil and now - previousAt < SNAPSHOT_REQUEST_INTERVAL_SECONDS then
			diagnostics.rejectedIntents += 1
			diagnostics.rateLimitedIntents += 1
			return { ok = false, reason = "ROUND_INTENT_RATE_LIMITED" }
		end
		lastIntentSequence[userId] = decoded.value.sequence
		lastSnapshotRequestAt[userId] = now
		diagnostics.acceptedSnapshotRequests += 1
		return { ok = true, requestSnapshot = true }
	end

	local function transitions(): { RoundTransition }
		local copy: { RoundTransition } = {}
		for _, event in state.events do
			table.insert(copy, copyTransition(event))
		end
		return copy
	end

	local function diagnosticsSnapshot(): Diagnostics
		return {
			acceptedSnapshotRequests = diagnostics.acceptedSnapshotRequests,
			rejectedIntents = diagnostics.rejectedIntents,
			forgedIntents = diagnostics.forgedIntents,
			rateLimitedIntents = diagnostics.rateLimitedIntents,
			staleCallbacks = diagnostics.staleCallbacks,
		}
	end

	local function makeStepCallback(): (number) -> Result
		local generation = state.generation
		return function(now: number): Result
			if generation ~= state.generation then
				diagnostics.staleCallbacks += 1
				return { ok = false, reason = "STALE_CALLBACK" }
			end
			return step(now)
		end
	end

	return {
		addPlayer = addPlayer,
		addPlayers = addPlayers,
		removePlayer = removePlayer,
		step = step,
		start = start,
		stop = stop,
		snapshot = snapshot,
		transitions = transitions,
		playerState = playerState,
		handleClientIntent = handleClientIntent,
		makeStepCallback = makeStepCallback,
		diagnostics = diagnosticsSnapshot,
	}
end

local function ensureRemote(name: string): (RemoteEvent, boolean)
	local existing = ReplicatedStorage:FindFirstChild(name)
	if existing ~= nil and not existing:IsA("RemoteEvent") then
		error("ROUND_REMOTE_TYPE_INVALID:" .. name)
	end
	if existing ~= nil and existing:IsA("RemoteEvent") then
		return existing, false
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote:SetAttribute("OwnedBy", "FoodChainRoundService")
	remote.Parent = ReplicatedStorage
	return remote, true
end

local function setRoundAttributes(snapshot: RoundSnapshot)
	ReplicatedStorage:SetAttribute("FoodChainRoundState", snapshot.phase)
	ReplicatedStorage:SetAttribute("FoodChainRoundDeadline", snapshot.deadline)
	ReplicatedStorage:SetAttribute("FoodChainRoundSeed", snapshot.seed)
	local coarsePhase = if snapshot.phase == "Phase1Opening"
			or snapshot.phase == "Phase1Main"
			or snapshot.phase == "Phase1Frenzy"
		then "Phase1"
		elseif snapshot.phase == "Phase2" then "Phase2"
		else "Lobby"
	ReplicatedStorage:SetAttribute("FoodChainPhase", coarsePhase)
end

local function mountRuntime(
	minimumPlayers: number,
	durations: PhaseDurations,
	seed: number,
	studioHarness: boolean
): Harness
	local snapshotRemote, ownsSnapshot = ensureRemote(SNAPSHOT_REMOTE_NAME)
	local transitionRemote, ownsTransition = ensureRemote(TRANSITION_REMOTE_NAME)
	local intentRemote, ownsIntent = ensureRemote(INTENT_REMOTE_NAME)
	local ownedRemotes: { RemoteEvent } = {}
	if ownsSnapshot then
		table.insert(ownedRemotes, snapshotRemote)
	end
	if ownsTransition then
		table.insert(ownedRemotes, transitionRemote)
	end
	if ownsIntent then
		table.insert(ownedRemotes, intentRemote)
	end
	local harness = createHarness({
		minimumPlayers = minimumPlayers,
		maximumPlayers = RoundConfig.MaximumPlayers,
		seed = seed,
		durations = durations,
		onSnapshot = function(snapshot: RoundSnapshot)
			setRoundAttributes(snapshot)
			snapshotRemote:FireAllClients(snapshot)
			notifyObservers(snapshot)
		end,
		onTransition = function(event: RoundTransition)
			transitionRemote:FireAllClients(event)
		end,
	})
	local connections: { RBXScriptConnection } = {}
	local securityBoundary = SecurityBoundary.newIngressBoundary()
	local function securityMutationCount(): number
		local accepted = ReplicatedStorage:GetAttribute("FoodChainSecurityAccepted")
		local denied = ReplicatedStorage:GetAttribute("FoodChainSecurityDenied")
		return (if type(accepted) == "number" then accepted else 0)
			+ (if type(denied) == "number" then denied else 0)
	end
	local function handleIntentIngress(
		player: Player,
		tuple: { unknown },
		observedNow: number?
	): RemoteIngressWitness
		local mutationBefore = securityMutationCount()
		local serverNow = observedNow or Workspace:GetServerTimeNow()
		local admission =
			securityBoundary:admit(tostring(player.UserId), tuple, tuple[2], serverNow)
		local attribute = if admission.ok
			then "FoodChainSecurityAccepted"
			else "FoodChainSecurityDenied"
		local count = ReplicatedStorage:GetAttribute(attribute)
		ReplicatedStorage:SetAttribute(
			attribute,
			(if type(count) == "number" then count else 0) + 1
		)
		local reason = admission.reason
		if admission.ok then
			local result = harness.handleClientIntent(player.UserId, tuple, serverNow)
			reason = result.reason
			if result.ok and result.requestSnapshot then
				snapshotRemote:FireClient(player, harness.snapshot())
			end
		end
		return {
			remoteName = INTENT_REMOTE_NAME,
			handlerInvocations = 1,
			admitted = admission.ok,
			reason = reason,
			mutationBefore = mutationBefore,
			mutationAfter = securityMutationCount(),
		}
	end
	table.insert(
		connections,
		intentRemote.OnServerEvent:Connect(function(player: Player, ...: unknown)
			handleIntentIngress(player, { ... }, nil)
		end)
	)
	table.insert(
		connections,
		Players.PlayerAdded:Connect(function(player: Player)
			harness.addPlayer(player.UserId, Workspace:GetServerTimeNow())
		end)
	)
	table.insert(
		connections,
		Players.PlayerRemoving:Connect(function(player: Player)
			securityBoundary:resetPlayer(tostring(player.UserId))
			harness.removePlayer(player.UserId, Workspace:GetServerTimeNow())
		end)
	)
	local heartbeatStep = harness.makeStepCallback()
	latestFixedTick = math.floor(Workspace:GetServerTimeNow() * RoundConfig.TicksPerSecond)
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(deltaSeconds: number)
			local serverNow = Workspace:GetServerTimeNow()
			heartbeatStep(serverNow)
			for observerId = 1, nextHeartbeatObserverId do
				local observer = heartbeatObservers[observerId]
				if observer ~= nil then
					observer(deltaSeconds)
				end
			end
			local targetTick = math.floor(serverNow * RoundConfig.TicksPerSecond)
			for tick = latestFixedTick + 1, targetTick do
				for observerId = 1, nextFixedStepObserverId do
					local observer = fixedStepObservers[observerId]
					if observer ~= nil then
						observer(tick)
					end
				end
			end
			latestFixedTick = targetTick
		end)
	)
	local existingUserIds: { number } = {}
	for _, player in Players:GetPlayers() do
		table.insert(existingUserIds, player.UserId)
	end
	table.sort(existingUserIds)
	if #existingUserIds > 0 then
		harness.addPlayers(existingUserIds, Workspace:GetServerTimeNow())
	else
		setRoundAttributes(harness.snapshot())
	end
	activeRuntime = {
		harness = harness,
		securityBoundary = securityBoundary,
		intentIngress = handleIntentIngress,
		connections = connections,
		remotes = { snapshotRemote, transitionRemote, intentRemote },
		ownedRemotes = ownedRemotes,
		studioHarness = studioHarness,
	}
	if studioHarness then
		activeStudioHarness = harness
	end
	notifyObservers(harness.snapshot())
	return harness
end

local function stop()
	local pendingStart = productionStartPending
	productionStartPending = nil
	if pendingStart ~= nil then
		pendingStart.cancel()
		ReplicatedStorage:SetAttribute(StudioFullRoundGate.ReleaseAttribute, nil)
	end
	local runtime = activeRuntime
	local priorSnapshot = if runtime == nil then nil else runtime.harness.snapshot()
	activeRuntime = nil
	activeStudioHarness = nil
	if runtime ~= nil then
		for _, connection in runtime.connections do
			connection:Disconnect()
		end
		runtime.harness.stop(Workspace:GetServerTimeNow())
		runtime.securityBoundary:resetAll()
		for _, remote in runtime.ownedRemotes do
			if remote.Parent ~= nil then
				remote:Destroy()
			end
		end
	end
	ReplicatedStorage:SetAttribute("FoodChainRoundState", "WAITING_FOR_6")
	ReplicatedStorage:SetAttribute("FoodChainRoundDeadline", nil)
	ReplicatedStorage:SetAttribute("FoodChainRoundSeed", nil)
	ReplicatedStorage:SetAttribute("FoodChainPhase", "Lobby")
	if priorSnapshot ~= nil then
		notifyObservers({
			phase = "WAITING_FOR_6",
			roundId = priorSnapshot.roundId,
			revision = priorSnapshot.revision + 1,
			phaseStartedAt = nil,
			deadline = nil,
			seed = nil,
			rosterUserIds = {},
			activeRosterUserIds = {},
			lobbyUserIds = copyNumbers(priorSnapshot.lobbyUserIds),
			tieOrder = {},
			abortReason = "ROUND_SERVICE_STOPPED",
		})
	end
end

local function observe(observer: Observer): () -> ()
	nextObserverId += 1
	local observerId = nextObserverId
	observers[observerId] = observer
	local runtime = activeRuntime
	if runtime ~= nil then
		notifyObserver(observer, runtime.harness.snapshot())
	end
	local disconnected = false
	return function()
		if not disconnected then
			disconnected = true
			observers[observerId] = nil
		end
	end
end

local function observeFixedStep(observer: FixedStepObserver): () -> ()
	nextFixedStepObserverId += 1
	local observerId = nextFixedStepObserverId
	fixedStepObservers[observerId] = observer
	local disconnected = false
	return function()
		if not disconnected then
			disconnected = true
			fixedStepObservers[observerId] = nil
		end
	end
end

local function observeHeartbeat(observer: HeartbeatObserver): () -> ()
	nextHeartbeatObserverId += 1
	local observerId = nextHeartbeatObserverId
	heartbeatObservers[observerId] = observer
	local disconnected = false
	return function()
		if not disconnected then
			disconnected = true
			heartbeatObservers[observerId] = nil
		end
	end
end

local function getFixedTick(): number
	return latestFixedTick
end

local function start()
	if activeRuntime ~= nil or productionStartPending ~= nil then
		return
	end
	local pendingStart = if RunService:IsStudio()
		then StudioFullRoundGate.newPendingStart(StudioTestService:GetTestArgs())
		else nil
	if pendingStart ~= nil then
		ReplicatedStorage:SetAttribute(StudioFullRoundGate.ReleaseAttribute, nil)
		productionStartPending = pendingStart
		task.spawn(function()
			while
				pendingStart.isPending()
				and not pendingStart.accepts(
					ReplicatedStorage:GetAttribute(StudioFullRoundGate.ReleaseAttribute)
				)
			do
				task.wait(0.05)
			end
			if pendingStart.isPending() and productionStartPending == pendingStart then
				productionStartPending = nil
				mountRuntime(
					RoundConfig.ProductionMinimumPlayers,
					RoundConfig.DurationSeconds,
					7302026,
					false
				)
			end
		end)
		return
	end
	mountRuntime(RoundConfig.ProductionMinimumPlayers, RoundConfig.DurationSeconds, 7302026, false)
end

local function exactTodo13RoundArgs(rawArgs: string): boolean
	local bindingModule = ReplicatedStorage:FindFirstChild("BootstrapBuildBinding")
	if bindingModule == nil or not bindingModule:IsA("ModuleScript") then
		return false
	end
	local bindingOk, bindingValue = pcall(require, bindingModule)
	return bindingOk
		and type(bindingValue) == "table"
		and Todo13RoundRoute.parse(rawArgs, bindingValue)
end

local function startForStudioTests(options: {
	seed: number,
	durations: PhaseDurations,
}): Harness
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	if
		not RunService:IsStudio()
		or type(rawArgs) ~= "string"
		or (
			string.sub(rawArgs, 1, 6) ~= "todo7:"
			and string.sub(rawArgs, 1, 16) ~= "todo9:inventory:"
			and string.sub(rawArgs, 1, 7) ~= "todo10:"
			and not exactTodo13RoundArgs(rawArgs)
		)
	then
		error("ROUND_STUDIO_DEBUG_INJECTION_DENIED")
	end
	stop()
	return mountRuntime(
		RoundConfig.StudioDebugMinimumPlayers,
		checkedDurations(options.durations),
		options.seed,
		true
	)
end

local function getActiveHarnessForStudioTests(): Harness?
	return activeStudioHarness
end

local function invokeRemoteIngressForStudioTests(
	player: Player,
	remoteName: string,
	payload: { unknown },
	observedNow: number?
): RemoteIngressWitness
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	if
		not RunService:IsStudio()
		or type(rawArgs) ~= "string"
		or string.sub(rawArgs, 1, 7) ~= "todo21:"
	then
		error("TODO21_ROUND_INGRESS_ACCESS_DENIED")
	end
	local runtime = activeRuntime
	if runtime == nil or remoteName ~= INTENT_REMOTE_NAME then
		error("TODO21_ROUND_INGRESS_UNAVAILABLE")
	end
	return runtime.intentIngress(player, payload, observedNow)
end

return table.freeze({
	newHarness = function(options: HarnessOptions): Harness
		return createHarness(options)
	end,
	start = start,
	stop = stop,
	startForStudioTests = startForStudioTests,
	getActiveHarnessForStudioTests = getActiveHarnessForStudioTests,
	invokeRemoteIngressForStudioTests = invokeRemoteIngressForStudioTests,
	observe = observe,
	observeFixedStep = observeFixedStep,
	observeHeartbeat = observeHeartbeat,
	getFixedTick = getFixedTick,
})
