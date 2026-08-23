--!strict

local SecurityBoundary = require("../../src/ReplicatedStorage/Shared/Net/SecurityBoundary")

local function expect(condition: boolean, message: string)
	if not condition then
		error(message)
	end
end

local function acceptBurst(name: string, count: number)
	local now = 100
	local boundary = SecurityBoundary.newIngressBoundary(function(): number
		return now
	end)
	for sequence = 1, count do
		local decision =
			boundary:admit(name, { { intent = "test", sequence = sequence } }, sequence)
		expect(decision.ok, `{name} legitimate burst rejected at {sequence}:{decision.reason}`)
	end
	expect(boundary:diagnostics().accepted == count, `{name} accepted count`)
end

local function acceptDesktopRate()
	local now = 10
	local boundary = SecurityBoundary.newIngressBoundary(function(): number
		return now
	end)
	for sequence = 1, 120 do
		local decision = boundary:admit("desktop-rate", { sequence }, sequence)
		expect(decision.ok, `desktop 12/s rejected at {sequence}:{decision.reason}`)
		now += 1 / 12
	end
	expect(boundary:diagnostics().accepted == 120, "desktop 12/s accepted count")
end

local function run()
	acceptDesktopRate()
	acceptBurst("touch", 18)
	acceptBurst("gamepad", 20)

	local now = 200
	local boundary = SecurityBoundary.newIngressBoundary(function(): number
		return now
	end)
	for sequence = 1, SecurityBoundary.LegitimateBurstCapacity do
		expect(boundary:admit("flood", { sequence }, sequence).ok, "capacity packet rejected")
	end
	local limited = boundary:admit("flood", { 49 }, 49)
	expect(not limited.ok and limited.reason == "REMOTE_RATE_LIMITED", "flood was not bounded")
	expect(boundary:admit("isolated-player", { 1 }, 1).ok, "one player consumed another bucket")
	now += 1
	expect(boundary:admit("flood", { 50 }, 50).ok, "deterministic refill rejected")

	local stale = boundary:admit("sequence", { "request" }, 4)
	expect(stale.ok, "initial sequence rejected")
	stale = boundary:admit("sequence", { "request" }, 4)
	expect(not stale.ok and stale.reason == "REMOTE_SEQUENCE_STALE", "stale sequence accepted")

	local cyclic = {}
	cyclic.self = cyclic
	local malformedCases = {
		{ string.rep("x", 513) },
		{ function() end },
		{ cyclic },
	}
	for index, payload in malformedCases do
		local called, decision = pcall(function()
			return boundary:admit(`malformed-{index}`, payload, nil)
		end)
		expect(called, `malformed packet {index} threw`)
		expect(not decision.ok and decision.reason == "REMOTE_SHAPE_REJECTED", `malformed {index}`)
	end

	expect(boundary:admit("cleanup", { true }, 1).ok, "cleanup seed rejected")
	expect(boundary:diagnostics().trackedPlayers > 0, "missing tracked state")
	boundary:resetPlayer("cleanup")
	expect(boundary:admit("cleanup", { true }, 1).ok, "disconnect did not clear sequence")
	boundary:resetAll()
	expect(boundary:diagnostics().trackedPlayers == 0, "stop did not clear buckets")

	local diagnostics = boundary:diagnostics()
	expect(diagnostics.rateDenied == 1, "rate denial counter")
	expect(diagnostics.shapeDenied == 3, "shape denial counter")
	expect(diagnostics.sequenceDenied == 1, "sequence denial counter")
	print(
		`TODO21_SECURITY_BOUNDARY_PASS desktop=12 touch=18 gamepad=20 rateDenied={diagnostics.rateDenied} shapeDenied={diagnostics.shapeDenied} sequenceDenied={diagnostics.sequenceDenied} trackedPlayers={diagnostics.trackedPlayers}`
	)
end

run()

return table.freeze({ run = run })
