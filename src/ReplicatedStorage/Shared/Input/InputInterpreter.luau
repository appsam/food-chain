--!strict

local ActionMap = require(script.Parent.ActionMap)
local TouchContactGate = require(script.Parent.TouchContactGate)
local InputIntentContract = require(script.Parent.Parent.Net.InputIntentContract)

export type Emission = InputIntentContract.Intent
type Command = InputIntentContract.Command
type InputState = InputIntentContract.InputState
type Phase = InputIntentContract.Phase
type Active = { command: Command, phase: Phase, touchId: string? }
export type Interpreter = {
	handle: (
		device: string,
		physical: string,
		state: string,
		phase: string,
		clientTick: number,
		cameraYaw: number,
		touchId: string?
	) -> boolean,
	transition: (phase: string, clientTick: number, cameraYaw: number) -> (),
	cancelAll: (clientTick: number, cameraYaw: number) -> (),
	jump: (phase: string, clientTick: number, cameraYaw: number) -> boolean,
	resetCharacter: () -> (),
	activeCount: () -> number,
}

local SEMANTIC_COMMANDS: { [string]: Command } = table.freeze({
	Attack = "Attack",
	Dash = "Dash",
	Active1 = "Active1",
	Active2 = "Active2",
	Interact = "Interact",
	Phase1Gadget = "Phase1Gadget",
	Phase2Utility = "Phase2Utility",
	Compass = "Compass",
	Inventory = "Inventory",
})
local SEMANTIC_PHASES: { [string]: Phase } = table.freeze({
	Lobby = "Lobby",
	Phase1 = "Phase1",
	Phase2 = "Phase2",
})

local function new(emit: (Emission) -> ()): Interpreter
	local active: { [string]: Active } = {}
	local sequence = 0
	local touchGate = TouchContactGate.new(2)
	local interpreter: Interpreter

	local function send(
		command: Command,
		state: InputState,
		phase: Phase,
		clientTick: number,
		cameraYaw: number
	)
		sequence += 1
		emit({
			command = command,
			state = state,
			sequence = sequence,
			clientTick = clientTick,
			cameraYaw = cameraYaw,
			phase = phase,
		})
	end

	local function cancelAll(clientTick: number, cameraYaw: number)
		for command, held in pairs(active) do
			send(command, "Cancel", held.phase, clientTick, cameraYaw)
			if held.touchId ~= nil then
				touchGate.finish(held.touchId)
			end
			active[command] = nil
		end
	end

	interpreter = {
		handle = function(
			device: string,
			physical: string,
			state: string,
			phase: string,
			clientTick: number,
			cameraYaw: number,
			touchId: string?
		): boolean
			local command = ActionMap.resolve(device, physical, phase)
			if
				command == nil
				or command == "Move"
				or string.sub(command, 1, 4) == "Move"
				or command == "Camera"
			then
				return false
			end
			local semanticCommand = SEMANTIC_COMMANDS[command]
			local semanticPhase = SEMANTIC_PHASES[phase]
			if semanticCommand == nil or semanticPhase == nil then
				return false
			end
			if state == "Begin" then
				if active[semanticCommand] ~= nil then
					return false
				end
				if device == "Touch" then
					if touchId == nil or not touchGate.begin(touchId) then
						return false
					end
				end
				active[semanticCommand] = {
					command = semanticCommand,
					phase = semanticPhase,
					touchId = touchId,
				}
				send(semanticCommand, "Begin", semanticPhase, clientTick, cameraYaw)
				return true
			elseif state == "End" then
				local held = active[semanticCommand]
				if held == nil then
					return false
				end
				active[semanticCommand] = nil
				if held.touchId ~= nil then
					touchGate.finish(held.touchId)
				end
				send(semanticCommand, "End", semanticPhase, clientTick, cameraYaw)
				return true
			end
			return false
		end,
		transition = function(phase: string, clientTick: number, cameraYaw: number)
			local semanticPhase = SEMANTIC_PHASES[phase]
			if semanticPhase == nil then
				return
			end
			for command, held in pairs(active) do
				send(command, "Cancel", semanticPhase, clientTick, cameraYaw)
				if held.touchId ~= nil then
					touchGate.finish(held.touchId)
				end
				active[command] = nil
			end
		end,
		cancelAll = function(clientTick: number, cameraYaw: number)
			cancelAll(clientTick, cameraYaw)
		end,
		jump = function(phase: string, clientTick: number, cameraYaw: number): boolean
			if phase ~= "Phase1" then
				return false
			end
			send("Jump", "Begin", "Phase1", clientTick, cameraYaw)
			return true
		end,
		resetCharacter = function()
			cancelAll(0, 0)
			touchGate.reset()
		end,
		activeCount = function(): number
			local count = 0
			for _ in pairs(active) do
				count += 1
			end
			return count
		end,
	}
	return interpreter
end

return table.freeze({ new = new })
