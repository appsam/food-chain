--!strict

local Gate = require("../../src/ReplicatedStorage/Shared/Net/StudioFullRoundGate")
local Round = require("../../src/ReplicatedStorage/Shared/Config/Round")

local now = 0
local function clock(): number
	return now
end

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local parsed = Gate.parse("task23-stress-8")
if parsed == nil then
	error("canonical N=8 case did not parse")
end
expectEqual(parsed.expectedPlayers, 8, "canonical expected players")
expectEqual(Gate.parse("task23-round-6:unknown"), nil, "unknown fixture rejected")
expectEqual(Gate.parse("task23-round-six"), nil, "malformed player count rejected")
expectEqual(Gate.parse("bootstrap-6"), nil, "ordinary bootstrap does not gain full-round gate")
expectEqual(Round.ProductionMinimumPlayers, 6, "production minimum remains six")
expectEqual(Round.DurationSeconds.Intermission, 20, "intermission duration")
expectEqual(Round.DurationSeconds.Phase1Opening, 30, "opening duration")
expectEqual(Round.DurationSeconds.Phase1Main, 150, "main duration")
expectEqual(Round.DurationSeconds.Phase1Frenzy, 30, "frenzy duration")
expectEqual(Round.DurationSeconds.Transition, 10, "transition duration")
expectEqual(Round.DurationSeconds.Phase2, 180, "phase two duration")
expectEqual(Round.DurationSeconds.Results, 20, "results duration")

local canceledStart = Gate.newPendingStart("task23-round-6")
if canceledStart == nil then
	error("canonical pending start unavailable")
end
expectEqual(canceledStart.accepts("task23-round-6"), true, "matching release accepted")
canceledStart.cancel()
expectEqual(canceledStart.isPending(), false, "stop cancels pending start")
expectEqual(
	canceledStart.accepts("task23-round-6"),
	false,
	"canceled pending start cannot mount from later release"
)
local restartedStart = Gate.newPendingStart("task23-round-6")
if restartedStart == nil then
	error("replacement pending start unavailable")
end
expectEqual(restartedStart.accepts(nil), false, "cleared stale release remains held")
expectEqual(restartedStart.accepts("task23-round-6"), true, "fresh release starts replacement")

local gate = Gate.new("task23-stress-8", clock)
if gate == nil then
	error("canonical N=8 gate unavailable")
end

local release, reason = gate.step(6, 6, nil)
expectEqual(release, false, "six-player early start held")
expectEqual(reason, nil, "six-player join is still pre-barrier")

now = 5
release, reason = gate.step(8, 7, nil)
expectEqual(release, false, "seventh readiness held")
expectEqual(reason, nil, "ordered readiness remains pending")

now = 10
release, reason = gate.step(8, 8, nil)
expectEqual(release, false, "warmup starts at exact readiness")
expectEqual(reason, nil, "exact readiness accepted")

now = 69.999
release = gate.step(8, 8, nil)
expectEqual(release, false, "no release before real 60 seconds")

now = 70
local warmupSeconds
release, reason, warmupSeconds = gate.step(8, 8, nil)
expectEqual(release, true, "release at real 60 seconds")
expectEqual(reason, nil, "completed warmup has no failure")
expectEqual(warmupSeconds, 60, "measured warmup")

local duplicateGate = Gate.new("task23-round-6", clock)
if duplicateGate == nil then
	error("canonical N=6 gate unavailable")
end
now = 100
duplicateGate.step(6, 6, nil)
now = 101
release, reason = duplicateGate.step(6, 6, "duplicate-ready")
expectEqual(release, false, "duplicate never releases")
expectEqual(reason, "duplicate-ready", "late duplicate failure preserved")

local disconnectGate = Gate.new("task23-stress-8", clock)
if disconnectGate == nil then
	error("disconnect gate unavailable")
end
disconnectGate.step(8, 8, nil)
now = 120
release, reason = disconnectGate.step(7, 8, nil)
expectEqual(release, false, "disconnect during warmup never releases")
expectEqual(reason, "player-isolation", "disconnect failure preserved")

print(
	"STUDIO_FULL_ROUND_GATE_GREEN",
	"productionMinimum=6",
	"warmupSeconds=60",
	"lifecycleSeconds=440",
	"releaseAt=70",
	"lateDuplicate=duplicate-ready",
	"disconnect=player-isolation",
	"pendingCancel=held",
	"restartStaleRelease=cleared"
)
