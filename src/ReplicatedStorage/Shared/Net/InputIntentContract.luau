--!strict

export type Command =
	"Attack"
	| "Dash"
	| "Active1"
	| "Active2"
	| "Interact"
	| "Phase1Gadget"
	| "Phase2Utility"
	| "Compass"
	| "Inventory"
	| "Jump"
export type InputState = "Begin" | "End" | "Cancel"
export type Phase = "Lobby" | "Phase1" | "Phase2"
export type Intent = {
	command: Command,
	state: InputState,
	sequence: number,
	clientTick: number,
	cameraYaw: number,
	phase: Phase,
}
export type DecodeResult = { ok: true, value: Intent } | { ok: false, reason: string }

local COMMANDS: { [string]: boolean } = table.freeze({
	Attack = true,
	Dash = true,
	Active1 = true,
	Active2 = true,
	Interact = true,
	Phase1Gadget = true,
	Phase2Utility = true,
	Compass = true,
	Inventory = true,
	Jump = true,
})
local STATES: { [string]: boolean } = table.freeze({ Begin = true, End = true, Cancel = true })
local PHASES: { [string]: boolean } = table.freeze({ Lobby = true, Phase1 = true, Phase2 = true })
local MAX_SAFE_INTEGER = 9_007_199_254_740_991

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function decode(raw: { unknown }): DecodeResult
	if #raw ~= 6 or getmetatable(raw) ~= nil then
		return { ok = false, reason = "INTENT_SHAPE" }
	end
	for key in pairs(raw) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > 6 then
			return { ok = false, reason = "INTENT_SHAPE" }
		end
	end

	local command = raw[1]
	local state = raw[2]
	local sequence = raw[3]
	local clientTick = raw[4]
	local cameraYaw = raw[5]
	local phase = raw[6]
	if type(command) ~= "string" or not COMMANDS[command] then
		return { ok = false, reason = "INTENT_COMMAND" }
	end
	if type(state) ~= "string" or not STATES[state] then
		return { ok = false, reason = "INTENT_STATE" }
	end
	if
		type(sequence) ~= "number"
		or not finite(sequence)
		or sequence % 1 ~= 0
		or sequence < 1
		or sequence > 2147483647
	then
		return { ok = false, reason = "INTENT_SEQUENCE" }
	end
	if
		type(clientTick) ~= "number"
		or not finite(clientTick)
		or clientTick % 1 ~= 0
		or clientTick < 0
		or clientTick > MAX_SAFE_INTEGER
	then
		return { ok = false, reason = "INTENT_TICK" }
	end
	if type(cameraYaw) ~= "number" or not finite(cameraYaw) or math.abs(cameraYaw) > math.pi then
		return { ok = false, reason = "INTENT_YAW" }
	end
	if type(phase) ~= "string" or not PHASES[phase] then
		return { ok = false, reason = "INTENT_PHASE" }
	end

	return {
		ok = true,
		value = {
			command = command,
			state = state,
			sequence = sequence,
			clientTick = clientTick,
			cameraYaw = cameraYaw,
			phase = phase,
		},
	}
end

local function encode(
	command: Command,
	state: InputState,
	sequence: number,
	clientTick: number,
	cameraYaw: number,
	phase: Phase
): { unknown }
	return { command, state, sequence, clientTick, cameraYaw, phase }
end

return table.freeze({
	decode = decode,
	encode = encode,
})
