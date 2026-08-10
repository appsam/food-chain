--!strict

local Support = require(script.Parent.TestSupport)

type DecodeResult =
	{
		ok: true,
		value: {
			command: string,
			state: string,
			sequence: number,
			clientTick: number,
			cameraYaw: number,
			phase: string,
		},
	}
	| { ok: false, reason: string }
type Codec = {
	decode: ({ [number]: unknown }) -> DecodeResult,
	encode: (string, string, number, number, number, string) -> { unknown },
}

local function load(): Codec
	local loaded = require(Support.shared({ "Net", "InputIntentContract" }))
	if
		type(loaded) ~= "table"
		or type(loaded.decode) ~= "function"
		or type(loaded.encode) ~= "function"
	then
		error("TODO6_INTENT_CODEC_EXPORT_INVALID")
	end
	local codec: Codec = loaded
	return codec
end

local valid = { "Attack", "Begin", 1, 0, 0, "Phase2" }
local REPRESENTATIVE_ABSOLUTE_TICK = 107_000_000_000

local function rejected(codec: Codec, tuple: { [number]: unknown }): string
	local result = codec.decode(tuple)
	if result.ok then
		error("malformed tuple accepted")
	end
	return result.reason
end

return {
	{
		name = "scalar-intent-tuple-round-trips-exact-schema",
		class = "happy",
		run = function(_seed: number): unknown
			local codec = load()
			local tuple = codec.encode("Attack", "Begin", 9, 17, math.pi, "Phase2")
			Support.equal(#tuple, 6, "tuple length")
			local result = codec.decode(tuple)
			Support.equal(result.ok, true, "valid tuple")
			if result.ok then
				Support.equal(result.value.command, "Attack", "command")
				Support.equal(result.value.state, "Begin", "state")
				Support.equal(result.value.sequence, 9, "sequence")
				Support.equal(result.value.clientTick, 17, "client tick")
				Support.equal(result.value.cameraYaw, math.pi, "yaw")
				Support.equal(result.value.phase, "Phase2", "phase")
			end
			return { tupleLength = #tuple, scalarOnly = true }
		end,
	},
	{
		name = "absolute-server-time-tick-round-trips-without-losing-integer-authority",
		class = "happy",
		run = function(_seed: number): unknown
			local codec = load()
			local result = codec.decode({
				"Attack",
				"Begin",
				1,
				REPRESENTATIVE_ABSOLUTE_TICK,
				0,
				"Phase2",
			})
			Support.equal(result.ok, true, "absolute synchronized tick accepted")
			if result.ok then
				Support.equal(
					result.value.clientTick,
					REPRESENTATIVE_ABSOLUTE_TICK,
					"absolute tick exact round trip"
				)
			end
			for _, invalidTick in { 0 / 0, math.huge, -math.huge, 1.5, -1 } do
				Support.equal(
					rejected(codec, { "Attack", "Begin", 1, invalidTick, 0, "Phase2" }),
					"INTENT_TICK",
					"invalid absolute tick rejected"
				)
			end
			return { clientTick = REPRESENTATIVE_ABSOLUTE_TICK, invalidTicksRejected = 5 }
		end,
	},
	{
		name = "malformed-forged-scalar-payload-corpus-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			local codec = load()
			local corpus: { { [number]: unknown } } = {
				{ "Attack", "Begin", 1, 0, 0 },
				{ "Attack", "Begin", 1, 0, 0, "Phase2", "extra" },
				{ "Attack", "Begin", "1", 0, 0, "Phase2" },
				{ "Attack", "Begin", 1, 0, 0 / 0, "Phase2" },
				{ "Attack", "Begin", 1, 0, math.huge, "Phase2" },
				{ "Attack", "Begin", 0, 0, 0, "Phase2" },
				{ "Unknown", "Begin", 1, 0, 0, "Phase2" },
				{ "Attack", "Unknown", 1, 0, 0, "Phase2" },
				{ "Attack", "Begin", 1, 0, 0, "Unknown" },
			}
			local reasons = {}
			for _, tuple in corpus do
				table.insert(reasons, rejected(codec, tuple))
			end
			local sparse = table.clone(valid)
			sparse[4] = nil
			table.insert(reasons, rejected(codec, sparse))
			return { rejected = #reasons, reasons = reasons }
		end,
	},
	{
		name = "semantic-intent-carries-no-client-authority-fields",
		class = "failure",
		run = function(_seed: number): unknown
			local codec = load()
			local result = codec.decode(valid)
			Support.equal(result.ok, true, "valid authority probe")
			local forbidden = {
				"target",
				"hit",
				"damage",
				"position",
				"direction",
				"lock",
				"homing",
				"aimAssist",
			}
			if result.ok then
				for exported in pairs(result.value) do
					for _, field in forbidden do
						Support.expect(exported ~= field, `forbidden authority:{field}`)
					end
				end
			end
			return { forbiddenFields = #forbidden, scalarTuple = true }
		end,
	},
}
