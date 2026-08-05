--!strict

export type SnapshotIntent = {
	kind: "RequestSnapshot",
	sequence: number,
}
export type DecodeResult =
	{ ok: true, value: SnapshotIntent }
	| { ok: false, reason: string, forged: boolean }

local function finiteInteger(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

local function reject(reason: string, forged: boolean): DecodeResult
	return { ok = false, reason = reason, forged = forged }
end

local function decode(raw: { unknown }): DecodeResult
	local kind = raw[1]
	if kind == "phaseAdvance" or kind == "rematch" then
		return reject("ROUND_INTENT_FORGED", true)
	end
	if #raw ~= 2 or getmetatable(raw) ~= nil then
		return reject("ROUND_INTENT_SHAPE", false)
	end
	for key in pairs(raw) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > 2 then
			return reject("ROUND_INTENT_SHAPE", false)
		end
	end
	if kind ~= "RequestSnapshot" then
		return reject("ROUND_INTENT_KIND", false)
	end
	local sequence = raw[2]
	if
		type(sequence) ~= "number"
		or not finiteInteger(sequence)
		or sequence < 1
		or sequence > 2147483647
	then
		return reject("ROUND_INTENT_SEQUENCE", false)
	end
	return { ok = true, value = { kind = "RequestSnapshot", sequence = sequence } }
end

local function encodeSnapshotRequest(sequence: number): { unknown }
	return { "RequestSnapshot", sequence }
end

return table.freeze({
	decode = decode,
	encodeSnapshotRequest = encodeSnapshotRequest,
})
