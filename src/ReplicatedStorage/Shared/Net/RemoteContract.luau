--!strict

export type DecodeResult = { ok: boolean, reason: string?, value: unknown? }

local ACTION_IDS =
	table.freeze({ Basic = true, Dash = true, Active1 = true, Active2 = true, Utility = true })
local RECIPE_IDS = table.freeze({
	Predator = true,
	Serpent = true,
	Bulwark = true,
	Brute = true,
	Raptor = true,
	Tracker = true,
	Turtle = true,
	Scavenger = true,
	Stalker = true,
	Swift = true,
})
local CRAFT_CHOICES = table.freeze({ Active1 = true, Active2 = true, New = true })
local STOCK_SKUS = table.freeze({
	SealCharmStock1 = true,
	ThiefGloveStock1 = true,
	DecoyOfferingStock1 = true,
	PushPlateStock1 = true,
})

local function reject(reason: string): DecodeResult
	return { ok = false, reason = reason }
end

local function accept(value: unknown): DecodeResult
	return { ok = true, value = value }
end

local function requestTable(
	raw: unknown,
	allowed: { [string]: boolean }
): ({ [string]: unknown }?, string?)
	if type(raw) ~= "table" then
		return nil, "REQUEST_NOT_TABLE"
	end
	local request = raw :: { [string]: unknown }
	for key in pairs(request) do
		if type(key) ~= "string" or not allowed[key] then
			return nil, "UNEXPECTED_KEY"
		end
	end
	return request, nil
end

local function required(request: { [string]: unknown }, field: string): (unknown, string?)
	local value = request[field]
	if value == nil then
		return nil, `MISSING_FIELD:{field}`
	end
	return value, nil
end

local function finiteNumber(value: unknown, field: string): (number?, string?)
	if type(value) ~= "number" then
		return nil, `FIELD_TYPE:{field}`
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return nil, `FIELD_NOT_FINITE:{field}`
	end
	return value, nil
end

local function integerInRange(
	value: unknown,
	field: string,
	minimum: number,
	maximum: number
): (number?, string?)
	local numberValue, reason = finiteNumber(value, field)
	if reason ~= nil or numberValue == nil then
		return nil, reason
	end
	if numberValue % 1 ~= 0 then
		return nil, `FIELD_NOT_INTEGER:{field}`
	end
	if numberValue < minimum or numberValue > maximum then
		return nil, `FIELD_OUT_OF_RANGE:{field}`
	end
	return numberValue, nil
end

local function knownString(
	value: unknown,
	field: string,
	known: { [string]: boolean }
): (string?, string?)
	if type(value) ~= "string" then
		return nil, `FIELD_TYPE:{field}`
	end
	if not known[value] then
		return nil, `FIELD_UNKNOWN_ID:{field}`
	end
	return value, nil
end

local RemoteContract = {}

function RemoteContract.decodeActionRequest(raw: unknown): DecodeResult
	local request, shapeReason =
		requestTable(raw, { actionId = true, sequence = true, clientTick = true, cameraYaw = true })
	if request == nil then
		return reject(shapeReason :: string)
	end
	local actionRaw, missing = required(request, "actionId")
	local actionId, reason = knownString(actionRaw, "actionId", ACTION_IDS)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local sequenceRaw
	sequenceRaw, missing = required(request, "sequence")
	local sequence
	sequence, reason = integerInRange(sequenceRaw, "sequence", 1, 2147483647)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local tickRaw
	tickRaw, missing = required(request, "clientTick")
	local clientTick
	clientTick, reason = integerInRange(tickRaw, "clientTick", 0, 2147483647)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local yawRaw
	yawRaw, missing = required(request, "cameraYaw")
	local cameraYaw
	cameraYaw, reason = finiteNumber(yawRaw, "cameraYaw")
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	if (cameraYaw :: number) < -math.pi or (cameraYaw :: number) > math.pi then
		return reject("FIELD_OUT_OF_RANGE:cameraYaw")
	end
	return accept({
		actionId = actionId,
		sequence = sequence,
		clientTick = clientTick,
		cameraYaw = cameraYaw,
	})
end

function RemoteContract.decodePickupReplaceRequest(raw: unknown): DecodeResult
	local request, shapeReason = requestTable(raw, {
		pickupId = true,
		pickupVersion = true,
		selectedSlot = true,
		slotVersions = true,
		sequence = true,
	})
	if request == nil then
		return reject(shapeReason :: string)
	end
	local pickupRaw, missing = required(request, "pickupId")
	if missing then
		return reject(missing)
	end
	if type(pickupRaw) ~= "string" then
		return reject("FIELD_TYPE:pickupId")
	end
	if #pickupRaw < 1 or #pickupRaw > 96 then
		return reject("FIELD_OUT_OF_RANGE:pickupId")
	end
	if string.match(pickupRaw, "^[%w:_%-]+$") == nil then
		return reject("FIELD_FORMAT:pickupId")
	end
	local versionRaw
	versionRaw, missing = required(request, "pickupVersion")
	local pickupVersion, reason = integerInRange(versionRaw, "pickupVersion", 0, 2147483647)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local slotRaw
	slotRaw, missing = required(request, "selectedSlot")
	local selectedSlot
	selectedSlot, reason = integerInRange(slotRaw, "selectedSlot", 1, 6)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local versionsRaw
	versionsRaw, missing = required(request, "slotVersions")
	if missing then
		return reject(missing)
	end
	if type(versionsRaw) ~= "table" then
		return reject("FIELD_TYPE:slotVersions")
	end
	local versionsTable = versionsRaw :: { [number]: unknown }
	if getmetatable(versionsTable) ~= nil then
		return reject("ARRAY_KEYS:slotVersions")
	end
	if #versionsTable ~= 6 then
		return reject("ARRAY_LENGTH:slotVersions")
	end
	for key in pairs(versionsTable) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > 6 then
			return reject("ARRAY_KEYS:slotVersions")
		end
	end
	local slotVersions: { number } = {}
	for index = 1, 6 do
		local version, versionReason =
			integerInRange(versionsTable[index], `slotVersions[{index}]`, 0, 2147483647)
		if versionReason then
			return reject(versionReason)
		end
		table.insert(slotVersions, version :: number)
	end
	local sequenceRaw
	sequenceRaw, missing = required(request, "sequence")
	local sequence
	sequence, reason = integerInRange(sequenceRaw, "sequence", 1, 2147483647)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	return accept({
		pickupId = pickupRaw,
		pickupVersion = pickupVersion,
		selectedSlot = selectedSlot,
		slotVersions = slotVersions,
		sequence = sequence,
	})
end

function RemoteContract.decodeCraftRequest(raw: unknown): DecodeResult
	local request, shapeReason = requestTable(raw, {
		recipeId = true,
		faceId = true,
		slotA = true,
		slotB = true,
		slotAVersion = true,
		slotBVersion = true,
		sequence = true,
	})
	if request == nil then
		return reject(shapeReason :: string)
	end
	local recipeRaw, missing = required(request, "recipeId")
	local recipeId, reason = knownString(recipeRaw, "recipeId", RECIPE_IDS)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local decoded: { [string]: unknown } = { recipeId = recipeId }
	for _, descriptor in ipairs({
		{ "faceId", 1, 4 },
		{ "slotA", 1, 6 },
		{ "slotB", 1, 6 },
		{ "slotAVersion", 0, 2147483647 },
		{ "slotBVersion", 0, 2147483647 },
		{ "sequence", 1, 2147483647 },
	}) do
		local field = descriptor[1] :: string
		local rawValue
		rawValue, missing = required(request, field)
		local value
		value, reason =
			integerInRange(rawValue, field, descriptor[2] :: number, descriptor[3] :: number)
		if missing or reason then
			return reject((missing or reason) :: string)
		end
		decoded[field] = value
	end
	if decoded.slotA == decoded.slotB then
		return reject("CRAFT_SLOTS_NOT_DISTINCT")
	end
	return accept(decoded)
end

function RemoteContract.decodeCraftChoiceRequest(raw: unknown): DecodeResult
	local request, shapeReason = requestTable(raw, { choice = true, sequence = true })
	if request == nil then
		return reject(shapeReason :: string)
	end
	local choiceRaw, missing = required(request, "choice")
	local choice, reason = knownString(choiceRaw, "choice", CRAFT_CHOICES)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	local sequenceRaw
	sequenceRaw, missing = required(request, "sequence")
	local sequence
	sequence, reason = integerInRange(sequenceRaw, "sequence", 1, 2147483647)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	return accept({ choice = choice, sequence = sequence })
end

function RemoteContract.decodeStockPurchaseRequest(raw: unknown): DecodeResult
	local request, shapeReason = requestTable(raw, { sku = true, sequence = true })
	if request == nil then
		return reject(shapeReason :: string)
	end
	local skuRaw, missing = required(request, "sku")
	if missing then
		return reject(missing)
	end
	local sku, reason = knownString(skuRaw, "sku", STOCK_SKUS)
	if reason then
		return reject(reason)
	end
	local sequenceRaw
	sequenceRaw, missing = required(request, "sequence")
	local sequence
	sequence, reason = integerInRange(sequenceRaw, "sequence", 1, 2147483647)
	if missing or reason then
		return reject((missing or reason) :: string)
	end
	return accept({ sku = sku, sequence = sequence })
end

return table.freeze(RemoteContract)
