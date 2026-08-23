--!strict

local Support = require(script.Parent.TestSupport)

type Emission = {
	command: string,
	state: string,
	sequence: number,
	clientTick: number,
	cameraYaw: number,
	phase: string,
}
type Interpreter = {
	handle: (string, string, string, string, number, number, string?) -> boolean,
	transition: (string, number, number) -> (),
	cancelAll: (number, number) -> (),
	resetCharacter: () -> (),
	activeCount: () -> number,
}
type InterpreterModule = { new: ((Emission) -> ()) -> Interpreter }
type ServiceHarness = {
	handle: (string, { [number]: unknown }, number?) -> { ok: boolean, reason: string? },
	resetPlayer: (string) -> (),
}
type ServiceModule = {
	newHarness: ((string) -> string) -> ServiceHarness,
	start: () -> RemoteEvent,
	stop: () -> (),
}

local function loadInterpreter(): InterpreterModule
	local loaded = require(Support.shared({ "Input", "InputInterpreter" }))
	if type(loaded) ~= "table" or type(loaded.new) ~= "function" then
		error("TODO6_INTERPRETER_EXPORT_INVALID")
	end
	local module: InterpreterModule = loaded
	return module
end

local function loadService(): ServiceModule
	local loaded = require(Support.service("InputService"))
	if
		type(loaded) ~= "table"
		or type(loaded.newHarness) ~= "function"
		or type(loaded.start) ~= "function"
		or type(loaded.stop) ~= "function"
	then
		error("TODO6_INPUT_SERVICE_EXPORT_INVALID")
	end
	local module: ServiceModule = loaded
	return module
end

local function trace(device: string, physical: string): { Emission }
	local interpreterModule = loadInterpreter()
	local emissions: { Emission } = {}
	local interpreter = interpreterModule.new(function(intent: Emission)
		table.insert(emissions, intent)
	end)
	Support.equal(
		interpreter.handle(device, physical, "Begin", "Phase2", 10, 0, "touch-1"),
		true,
		`{device}:begin`
	)
	Support.equal(
		interpreter.handle(device, physical, "End", "Phase2", 11, 0, "touch-1"),
		true,
		`{device}:end`
	)
	return emissions
end

return {
	{
		name = "server-token-bucket-admits-legitimate-device-bursts-and-bounds-floods",
		class = "failure",
		run = function(_seed: number): unknown
			local service = loadService()
			local harness = service.newHarness(function(_playerKey: string): string
				return "Phase2"
			end)
			for sequence = 1, 48 do
				Support.equal(
					harness.handle("burst", { "Attack", "Begin", sequence, 0, 0, "Phase2" }, 10).ok,
					true,
					`legitimate burst:{sequence}`
				)
			end
			local limited = harness.handle("burst", { "Attack", "Begin", 49, 0, 0, "Phase2" }, 10)
			Support.equal(limited.ok, false, "flood bounded")
			Support.equal(limited.reason, "REMOTE_RATE_LIMITED", "stable denial")
			Support.equal(
				harness.handle("burst", { "Attack", "Begin", 49, 0, 0, "Phase2" }, 11).ok,
				true,
				"tokens refill"
			)
			harness.resetPlayer("burst")
			Support.equal(
				harness.handle("burst", { "Attack", "Begin", 1, 0, 0, "Phase2" }, 11).ok,
				true,
				"disconnect clears sequence and bucket"
			)
			return { admittedBurst = 48, ratePerSecond = 24, boundedDenials = 1 }
		end,
	},
	{
		name = "input-service-start-is-idempotent-and-mounts-one-owned-remote",
		class = "failure",
		run = function(_seed: number): unknown
			local service = loadService()
			local first = service.start()
			local second = service.start()
			Support.equal(first, second, "idempotent remote")
			Support.equal(first.Name, "FoodChainInputIntent", "remote name")
			Support.equal(first.Parent, game:GetService("ReplicatedStorage"), "remote parent")
			local matches = 0
			for _, child in game:GetService("ReplicatedStorage"):GetChildren() do
				if child.Name == "FoodChainInputIntent" and child:IsA("RemoteEvent") then
					matches += 1
				end
			end
			Support.equal(matches, 1, "mounted remote count")
			service.stop()
			Support.equal(first.Parent, nil, "owned remote cleanup")
			service.start()
			return { mounted = 1, duplicateRemotes = 0, restartable = true }
		end,
	},
	{
		name = "touch-compass-emits-typed-semantic-intent",
		class = "happy",
		run = function(_seed: number): unknown
			local emissions = trace("Touch", "hud.control.compass")
			Support.equal(emissions[1].command, "Compass", "compass begin command")
			Support.equal(emissions[1].state, "Begin", "compass begin state")
			Support.equal(emissions[2].command, "Compass", "compass end command")
			Support.equal(emissions[2].state, "End", "compass end state")
			return {
				stableId = "hud.control.compass",
				command = "Compass",
				sequence = { "Begin", "End" },
			}
		end,
	},
	{
		name = "keyboard-emulated-gamepad-and-touch-produce-identical-semantic-sequences",
		class = "happy",
		run = function(_seed: number): unknown
			local desktop = trace("Desktop", "MouseButton1")
			local gamepad = trace("Gamepad", "ButtonR2")
			local touch = trace("Touch", "hud.control.attack")
			for index = 1, 2 do
				for _, observed in ipairs({ gamepad[index], touch[index] }) do
					Support.equal(observed.command, desktop[index].command, `command:{index}`)
					Support.equal(observed.state, desktop[index].state, `state:{index}`)
					Support.equal(observed.sequence, desktop[index].sequence, `sequence:{index}`)
					Support.equal(observed.phase, desktop[index].phase, `phase:{index}`)
				end
			end
			return {
				sequence = { "Attack:Begin", "Attack:End" },
				devices = { "keyboard-mouse", "official-emulated-gamepad-seam", "touch" },
			}
		end,
	},
	{
		name = "phase-switch-cancel-resume-and-character-reset-clear-stale-input",
		class = "failure",
		run = function(_seed: number): unknown
			local interpreterModule = loadInterpreter()
			local emissions: { Emission } = {}
			local interpreter = interpreterModule.new(function(intent: Emission)
				table.insert(emissions, intent)
			end)
			Support.expect(
				interpreter.handle("Desktop", "LeftShift", "Begin", "Phase1", 1, 0, nil),
				"dash begin"
			)
			Support.equal(interpreter.activeCount(), 1, "active before transition")
			interpreter.transition("Phase2", 2, 0)
			Support.equal(interpreter.activeCount(), 0, "active after transition")
			Support.equal(emissions[2].state, "Cancel", "transition cancellation")
			Support.expect(
				interpreter.handle("Desktop", "MouseButton1", "Begin", "Phase2", 3, 0, nil),
				"resume"
			)
			interpreter.cancelAll(4, 0)
			Support.equal(interpreter.activeCount(), 0, "cancel active")
			interpreter.resetCharacter()
			Support.equal(interpreter.activeCount(), 0, "respawn active")
			return { emissions = #emissions, staleInputs = 0 }
		end,
	},
	{
		name = "server-rejects-phase-two-jump-replay-stale-and-phase-forgery",
		class = "failure",
		run = function(_seed: number): unknown
			local phases = { alpha = "Phase2" }
			local serviceModule = loadService()
			local harness = serviceModule.newHarness(function(playerKey: string): string
				return phases[playerKey] or "Lobby"
			end)
			local jump = { "Jump", "Begin", 1, 0, 0, "Phase2" }
			local attack = { "Attack", "Begin", 2, 0, 0, "Phase2" }
			Support.equal(harness.handle("alpha", jump).ok, false, "phase two jump")
			Support.equal(harness.handle("alpha", attack).ok, true, "attack")
			Support.equal(harness.handle("alpha", attack).ok, false, "replay")
			Support.equal(
				harness.handle("alpha", { "Dash", "Begin", 1, 0, 0, "Phase2" }).ok,
				false,
				"stale"
			)
			Support.equal(
				harness.handle("alpha", { "Attack", "End", 3, 0, 0, "Phase1" }).ok,
				false,
				"phase forgery"
			)
			phases.alpha = "Phase1"
			harness.resetPlayer("alpha")
			Support.equal(
				harness.handle("alpha", { "Jump", "Begin", 1, 0, 0, "Phase1" }).ok,
				true,
				"phase one jump"
			)
			return {
				phaseTwoJumpRejected = true,
				replayRejected = true,
				staleRejected = true,
				phaseOneJump = true,
			}
		end,
	},
	{
		name = "server-decoder-rejects-extra-missing-and-nonfinite-arguments",
		class = "failure",
		run = function(_seed: number): unknown
			local serviceModule = loadService()
			local harness = serviceModule.newHarness(function(_playerKey: string): string
				return "Phase2"
			end)
			local corpus: { { [number]: unknown } } = {
				{ "Attack", "Begin", 1, 0, 0 },
				{ "Attack", "Begin", 1, 0, 0, "Phase2", "extra" },
				{ "Attack", "Begin", 1, 0 / 0, 0, "Phase2" },
				{ "Attack", "Begin", 1, 0, math.huge, "Phase2" },
			}
			for index, tuple in corpus do
				Support.equal(harness.handle("forged", tuple).ok, false, `corpus:{index}`)
			end
			return { rejected = #corpus }
		end,
	},
}
