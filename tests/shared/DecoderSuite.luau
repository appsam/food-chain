--!strict

type DecodeResult = { ok: boolean, reason: string?, value: unknown? }
type Decoder = (unknown) -> DecodeResult
type Rejection = { name: string, value: unknown, reason: string }

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:FindFirstChild("Shared")
local Net = if Shared then Shared:FindFirstChild("Net") else nil
local moduleScript = if Net then Net:FindFirstChild("RemoteContract") else nil
if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
	error("CONTRACT_MODULE_MISSING: RemoteContract")
end
local Contract = require(moduleScript) :: {
	decodeActionRequest: Decoder,
	decodePickupReplaceRequest: Decoder,
	decodeCraftRequest: Decoder,
	decodeCraftChoiceRequest: Decoder,
	decodeStockPurchaseRequest: Decoder,
}

local function copyWith(
	source: { [string]: unknown },
	key: string,
	value: unknown
): { [string]: unknown }
	local copy = table.clone(source)
	copy[key] = value
	return copy
end

local function action(): { [string]: unknown }
	return { actionId = "Basic", sequence = 1, clientTick = 120, cameraYaw = 0.5 }
end

local function pickup(): { [string]: unknown }
	return {
		pickupId = "spawn:Claw:1",
		pickupVersion = 2,
		selectedSlot = 3,
		slotVersions = { 1, 2, 3, 4, 5, 6 },
		sequence = 2,
	}
end

local function craft(): { [string]: unknown }
	return {
		recipeId = "Predator",
		faceId = 2,
		slotA = 1,
		slotB = 4,
		slotAVersion = 8,
		slotBVersion = 9,
		sequence = 3,
	}
end

local function stock(): { [string]: unknown }
	return { sku = "SealCharmStock1", sequence = 4 }
end

local function craftChoice(): { [string]: unknown }
	return { choice = "Active1", sequence = 4 }
end

local function expectSuccess(result: DecodeResult, label: string)
	if not result.ok or result.value == nil or result.reason ~= nil then
		error(`{label}: expected success, reason={tostring(result.reason)}`)
	end
end

local function decodeThen(
	decoder: Decoder,
	value: unknown,
	downstream: (unknown) -> ()
): DecodeResult
	local result = decoder(value)
	if result.ok then
		downstream(result.value)
	end
	return result
end

local function rejectAll(decoder: Decoder, cases: { Rejection }): unknown
	local downstreamCalls = 0
	local reasons: { string } = {}
	local failures: { string } = {}
	for _, case in ipairs(cases) do
		local result = decodeThen(decoder, case.value, function(_value: unknown)
			downstreamCalls += 1
		end)
		if result.ok or result.reason ~= case.reason then
			table.insert(
				failures,
				`{case.name}: expected={case.reason} actual={tostring(result.reason)}`
			)
		end
		table.insert(reasons, `{case.name}={result.reason}`)
	end
	if #failures > 0 or downstreamCalls ~= 0 then
		error(
			`DECODER_REJECTIONS_FAILED: {table.concat(failures, "; ")} downstreamCalls={downstreamCalls}`
		)
	end
	return { rejected = #cases, downstreamCalls = downstreamCalls, reasons = reasons }
end

local tests = {
	{
		name = "valid-requests-are-decoded",
		class = "happy",
		run = function(_seed: number): unknown
			expectSuccess(Contract.decodeActionRequest(action()), "action")
			expectSuccess(Contract.decodePickupReplaceRequest(pickup()), "pickup")
			expectSuccess(Contract.decodeCraftRequest(craft()), "craft")
			expectSuccess(Contract.decodeCraftChoiceRequest(craftChoice()), "craft choice")
			expectSuccess(Contract.decodeStockPurchaseRequest(stock()), "stock")
			return { decoders = 5, valid = 5 }
		end,
	},
	{
		name = "action-malformed-corpus-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			local spoof = Instance.new("Folder")
			local unexpected = action()
			unexpected.target = 123
			local result = rejectAll(Contract.decodeActionRequest, {
				{ name = "nil", value = nil, reason = "REQUEST_NOT_TABLE" },
				{ name = "primitive", value = "Basic", reason = "REQUEST_NOT_TABLE" },
				{ name = "unexpected", value = unexpected, reason = "UNEXPECTED_KEY" },
				{
					name = "instance",
					value = copyWith(action(), "actionId", spoof),
					reason = "FIELD_TYPE:actionId",
				},
				{
					name = "unknown-id",
					value = copyWith(action(), "actionId", "Execute"),
					reason = "FIELD_UNKNOWN_ID:actionId",
				},
				{
					name = "nan-seq",
					value = copyWith(action(), "sequence", 0 / 0),
					reason = "FIELD_NOT_FINITE:sequence",
				},
				{
					name = "infinite-seq",
					value = copyWith(action(), "sequence", math.huge),
					reason = "FIELD_NOT_FINITE:sequence",
				},
				{
					name = "fractional-seq",
					value = copyWith(action(), "sequence", 1.5),
					reason = "FIELD_NOT_INTEGER:sequence",
				},
				{
					name = "zero-seq",
					value = copyWith(action(), "sequence", 0),
					reason = "FIELD_OUT_OF_RANGE:sequence",
				},
				{
					name = "timestamp-table",
					value = copyWith(action(), "clientTick", { tick = 120 }),
					reason = "FIELD_TYPE:clientTick",
				},
				{
					name = "negative-timestamp",
					value = copyWith(action(), "clientTick", -1),
					reason = "FIELD_OUT_OF_RANGE:clientTick",
				},
				{
					name = "yaw-string",
					value = copyWith(action(), "cameraYaw", "0"),
					reason = "FIELD_TYPE:cameraYaw",
				},
				{
					name = "yaw-nan",
					value = copyWith(action(), "cameraYaw", 0 / 0),
					reason = "FIELD_NOT_FINITE:cameraYaw",
				},
				{
					name = "yaw-infinite",
					value = copyWith(action(), "cameraYaw", -math.huge),
					reason = "FIELD_NOT_FINITE:cameraYaw",
				},
				{
					name = "yaw-range",
					value = copyWith(action(), "cameraYaw", math.pi + 0.01),
					reason = "FIELD_OUT_OF_RANGE:cameraYaw",
				},
			})
			spoof:Destroy()
			return result
		end,
	},
	{
		name = "pickup-malformed-corpus-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			local unexpected = pickup()
			unexpected.expiresAt = 999
			local stringKeyVersions: { [number | string]: unknown } = { 1, 2, 3, 4, 5, 6 }
			stringKeyVersions.clientTimestamp = 999
			local stringAliasVersions: { [number | string]: unknown } = { 1, 2, 3, 4, 5, 6 }
			stringAliasVersions["1"] = 999
			local zeroIndexVersions: { [number]: unknown } = { 1, 2, 3, 4, 5, 6 }
			zeroIndexVersions[0] = 999
			local fractionalIndexVersions: { [number]: unknown } = { 1, 2, 3, 4, 5, 6 }
			fractionalIndexVersions[1.5] = 999
			local metatableVersions = setmetatable({ 1, 2, 3, 4, 5, 6 }, {
				__index = function(_table, _key)
					return 999
				end,
			})
			return rejectAll(Contract.decodePickupReplaceRequest, {
				{ name = "nil", value = nil, reason = "REQUEST_NOT_TABLE" },
				{ name = "unexpected", value = unexpected, reason = "UNEXPECTED_KEY" },
				{
					name = "id-table",
					value = copyWith(pickup(), "pickupId", {}),
					reason = "FIELD_TYPE:pickupId",
				},
				{
					name = "id-empty",
					value = copyWith(pickup(), "pickupId", ""),
					reason = "FIELD_OUT_OF_RANGE:pickupId",
				},
				{
					name = "id-format",
					value = copyWith(pickup(), "pickupId", "bad id"),
					reason = "FIELD_FORMAT:pickupId",
				},
				{
					name = "version-fraction",
					value = copyWith(pickup(), "pickupVersion", 2.2),
					reason = "FIELD_NOT_INTEGER:pickupVersion",
				},
				{
					name = "slot-range",
					value = copyWith(pickup(), "selectedSlot", 7),
					reason = "FIELD_OUT_OF_RANGE:selectedSlot",
				},
				{
					name = "versions-primitive",
					value = copyWith(pickup(), "slotVersions", 1),
					reason = "FIELD_TYPE:slotVersions",
				},
				{
					name = "versions-sparse",
					value = copyWith(pickup(), "slotVersions", { 1, 2, 3, 4, 5 }),
					reason = "ARRAY_LENGTH:slotVersions",
				},
				{
					name = "versions-extra",
					value = copyWith(pickup(), "slotVersions", { 1, 2, 3, 4, 5, 6, 7 }),
					reason = "ARRAY_LENGTH:slotVersions",
				},
				{
					name = "versions-string-key",
					value = copyWith(pickup(), "slotVersions", stringKeyVersions),
					reason = "ARRAY_KEYS:slotVersions",
				},
				{
					name = "versions-zero-index",
					value = copyWith(pickup(), "slotVersions", zeroIndexVersions),
					reason = "ARRAY_KEYS:slotVersions",
				},
				{
					name = "versions-string-alias",
					value = copyWith(pickup(), "slotVersions", stringAliasVersions),
					reason = "ARRAY_KEYS:slotVersions",
				},
				{
					name = "versions-fractional-index",
					value = copyWith(pickup(), "slotVersions", fractionalIndexVersions),
					reason = "ARRAY_KEYS:slotVersions",
				},
				{
					name = "versions-metatable",
					value = copyWith(pickup(), "slotVersions", metatableVersions),
					reason = "ARRAY_KEYS:slotVersions",
				},
				{
					name = "versions-nan",
					value = copyWith(pickup(), "slotVersions", { 1, 2, 3, 0 / 0, 5, 6 }),
					reason = "FIELD_NOT_FINITE:slotVersions[4]",
				},
			})
		end,
	},
	{
		name = "craft-and-stock-malformed-corpora-are-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			local craftUnexpected = craft()
			craftUnexpected.clientTimestamp = 100
			local stockUnexpected = stock()
			stockUnexpected.ExternalProductId = 123456
			local craftResult = rejectAll(Contract.decodeCraftRequest, {
				{ name = "primitive", value = false, reason = "REQUEST_NOT_TABLE" },
				{ name = "timestamp", value = craftUnexpected, reason = "UNEXPECTED_KEY" },
				{
					name = "recipe-table",
					value = copyWith(craft(), "recipeId", {}),
					reason = "FIELD_TYPE:recipeId",
				},
				{
					name = "recipe-unknown",
					value = copyWith(craft(), "recipeId", "PassiveAura"),
					reason = "FIELD_UNKNOWN_ID:recipeId",
				},
				{
					name = "face-zero",
					value = copyWith(craft(), "faceId", 0),
					reason = "FIELD_OUT_OF_RANGE:faceId",
				},
				{
					name = "face-five",
					value = copyWith(craft(), "faceId", 5),
					reason = "FIELD_OUT_OF_RANGE:faceId",
				},
				{
					name = "same-slot",
					value = copyWith(craft(), "slotB", 1),
					reason = "CRAFT_SLOTS_NOT_DISTINCT",
				},
				{
					name = "version-infinite",
					value = copyWith(craft(), "slotAVersion", math.huge),
					reason = "FIELD_NOT_FINITE:slotAVersion",
				},
			})
			local stockResult = rejectAll(Contract.decodeStockPurchaseRequest, {
				{ name = "missing", value = {}, reason = "MISSING_FIELD:sku" },
				{ name = "spoof-product", value = stockUnexpected, reason = "UNEXPECTED_KEY" },
				{
					name = "sku-number",
					value = copyWith(stock(), "sku", 12),
					reason = "FIELD_TYPE:sku",
				},
				{
					name = "unknown-sku",
					value = copyWith(stock(), "sku", "PaidPhase2DamageSku"),
					reason = "FIELD_UNKNOWN_ID:sku",
				},
				{
					name = "zero-seq",
					value = copyWith(stock(), "sequence", 0),
					reason = "FIELD_OUT_OF_RANGE:sequence",
				},
			})
			local choiceResult = rejectAll(Contract.decodeCraftChoiceRequest, {
				{ name = "missing", value = {}, reason = "MISSING_FIELD:choice" },
				{
					name = "unknown-choice",
					value = copyWith(craftChoice(), "choice", "Refund"),
					reason = "FIELD_UNKNOWN_ID:choice",
				},
				{
					name = "nan-sequence",
					value = copyWith(craftChoice(), "sequence", 0 / 0),
					reason = "FIELD_NOT_FINITE:sequence",
				},
			})
			return { craft = craftResult, choice = choiceResult, stock = stockResult }
		end,
	},
}

return table.freeze({ name = "decoder", tests = table.freeze(tests) })
