--!strict

type Scalar = string | number | boolean
export type Payload = { [string]: Scalar }
export type Sink = (eventName: string, payload: Payload) -> ()

type FieldRule = {
	kind: "string" | "number" | "boolean",
	values: { [string]: boolean }?,
	minimum: number?,
	maximum: number?,
}
type Schema = { [string]: FieldRule }

local function enum(values: { string }): { [string]: boolean }
	local result: { [string]: boolean } = {}
	for _, value in values do
		result[value] = true
	end
	return table.freeze(result)
end

local category = enum({ "Phase1", "Intermission", "Phase2", "Results" })
local gadget = enum({ "SealCharm", "ThiefGlove", "DecoyOffering", "PushPlate" })
local utility = enum({ "RushBoots", "GuardShell", "CleanseHerb", "RecoveryMeat", "SmokeVeil" })
local source = enum({ "earned", "purchased" })
local result = enum({ "accepted", "rejected", "cancelled", "failed" })

local Schemas: { [string]: Schema } = table.freeze({
	phase_funnel = table.freeze({
		phase = { kind = "string", values = category },
		elapsedSeconds = { kind = "number", minimum = 0, maximum = 600 },
	}),
	pickup_craft_timing = table.freeze({
		action = { kind = "string", values = enum({ "pickup", "craft" }) },
		elapsedSeconds = { kind = "number", minimum = 0, maximum = 240 },
	}),
	recipe_loadout = table.freeze({
		recipeIndex = { kind = "number", minimum = 1, maximum = 10 },
		loadoutPairIndex = { kind = "number", minimum = 1, maximum = 45 },
	}),
	gadget_activity = table.freeze({
		gadget = { kind = "string", values = gadget },
		source = { kind = "string", values = source },
		outcome = { kind = "string", values = result },
		countered = { kind = "boolean" },
	}),
	purchase_flow = table.freeze({
		gadget = { kind = "string", values = gadget },
		stage = { kind = "string", values = enum({ "prompt", "result" }) },
		outcome = { kind = "string", values = result },
	}),
	combat_utility = table.freeze({
		utility = { kind = "string", values = utility },
		damageBucket = { kind = "number", minimum = 0, maximum = 20 },
		outcome = { kind = "string", values = result },
	}),
	retention_proxy = table.freeze({
		completedRoundsBucket = { kind = "number", minimum = 0, maximum = 20 },
		returnedNextRound = { kind = "boolean" },
	}),
	error = table.freeze({
		code = {
			kind = "string",
			values = enum({ "decode", "state", "timeout", "backend", "commerce" }),
		},
		phase = { kind = "string", values = category },
	}),
})

local PII_TOKENS = table.freeze({
	"user",
	"name",
	"chat",
	"email",
	"phone",
	"address",
	"receipt",
	"secret",
	"token",
})

local AnalyticsService = {}
AnalyticsService.__index = AnalyticsService

local function validate(eventName: string, payload: Payload): (boolean, string?)
	local schema = Schemas[eventName]
	if schema == nil then
		return false, `ANALYTICS_UNKNOWN_EVENT:{eventName}`
	end
	for fieldName, value in payload do
		local lowered = string.lower(fieldName)
		for _, token in PII_TOKENS do
			if string.find(lowered, token, 1, true) ~= nil then
				return false, `ANALYTICS_PII_FIELD:{fieldName}`
			end
		end
		local rule = schema[fieldName]
		if rule == nil then
			return false, `ANALYTICS_UNKNOWN_FIELD:{eventName}.{fieldName}`
		end
		if type(value) ~= rule.kind then
			return false, `ANALYTICS_FIELD_TYPE:{eventName}.{fieldName}`
		end
		if type(value) == "string" and rule.values ~= nil and not rule.values[value] then
			return false, `ANALYTICS_CARDINALITY:{eventName}.{fieldName}`
		end
		if type(value) == "number" then
			if
				(rule.minimum ~= nil and value < rule.minimum)
				or (rule.maximum ~= nil and value > rule.maximum)
				or value % 1 ~= 0
			then
				return false, `ANALYTICS_RANGE:{eventName}.{fieldName}`
			end
		end
	end
	for fieldName in schema do
		if payload[fieldName] == nil then
			return false, `ANALYTICS_REQUIRED_FIELD:{eventName}.{fieldName}`
		end
	end
	return true
end

function AnalyticsService.new(sink: Sink)
	return setmetatable({ _sink = sink }, AnalyticsService)
end

function AnalyticsService:record(eventName: string, payload: Payload): (boolean, string?)
	local valid, diagnostic = validate(eventName, payload)
	if not valid then
		return false, diagnostic
	end
	self._sink(eventName, table.clone(payload))
	return true
end

AnalyticsService.Schemas = Schemas
AnalyticsService.validate = validate

return table.freeze(AnalyticsService)
