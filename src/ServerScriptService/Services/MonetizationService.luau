--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")
local DataServiceModule = require(ServerScriptService.Services.DataService)
local AnalyticsRuntime = require(ServerScriptService.Services.AnalyticsRuntime)

type DataService = DataServiceModule.DataService
type Profile = DataServiceModule.Profile

export type Receipt = {
	PurchaseId: unknown?,
	ProductId: unknown?,
	PlayerId: unknown?,
	GrantHash: unknown?,
	Phase: unknown?,
}
export type ReceiptResult = {
	decision: "PurchaseGranted" | "NotProcessedYet",
	reason: string,
	productId: string?,
	gadgetId: string?,
	stock: number?,
	availableAt: "NOW" | "NEXT_INTERMISSION"?,
	conflictDigest: string?,
}
export type PromptResult = { allowed: boolean, reason: string }
export type Options = {
	dataService: DataService,
	configVersion: string?,
}
export type Service = {
	processReceipt: (self: Service, receipt: unknown) -> ReceiptResult,
	canPrompt: (
		self: Service,
		userId: number,
		productId: number,
		cooldownActive: boolean
	) -> PromptResult,
}

type Product = { gadgetId: string, grantHash: string }
type Internal = { _dataService: DataService, _configVersion: string }

local PRODUCTS: { [string]: Product } = table.freeze({
	["1001"] = table.freeze({ gadgetId = "SealCharm", grantHash = "SealCharm:1:fixture-v1" }),
	["1002"] = table.freeze({ gadgetId = "ThiefGlove", grantHash = "ThiefGlove:1:fixture-v1" }),
	["1003"] = table.freeze({
		gadgetId = "DecoyOffering",
		grantHash = "DecoyOffering:1:fixture-v1",
	}),
	["1004"] = table.freeze({ gadgetId = "PushPlate", grantHash = "PushPlate:1:fixture-v1" }),
})

local ServiceModel = {}
ServiceModel.__index = ServiceModel

local function internal(self: Service): Internal
	return (self :: unknown) :: Internal
end

local function isPositiveInteger(value: unknown): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and (value :: number) % 1 == 0
		and (value :: number) > 0
end

local function denied(reason: string, digest: string?): ReceiptResult
	return {
		decision = "NotProcessedYet",
		reason = reason,
		conflictDigest = digest,
	}
end

local function parseString(
	value: unknown,
	missingReason: string,
	invalidReason: string
): (string?, string?)
	if value == nil then
		return nil, missingReason
	end
	if type(value) ~= "string" or value == "" then
		return nil, invalidReason
	end
	return value :: string, nil
end

function ServiceModel.processReceipt(self: Service, input: unknown): ReceiptResult
	if type(input) ~= "table" then
		return denied("RECEIPT_INPUT_INVALID", nil)
	end
	local receipt = input :: Receipt
	local purchaseId, purchaseReason =
		parseString(receipt.PurchaseId, "PURCHASE_ID_MISSING", "PURCHASE_ID_INVALID")
	if purchaseId == nil then
		return denied(purchaseReason :: string, nil)
	end
	if receipt.ProductId == nil then
		return denied("PRODUCT_ID_MISSING", nil)
	end
	if not isPositiveInteger(receipt.ProductId) then
		return denied("PRODUCT_ID_INVALID", nil)
	end
	if receipt.PlayerId == nil then
		return denied("PLAYER_ID_MISSING", nil)
	end
	if not isPositiveInteger(receipt.PlayerId) then
		return denied("PLAYER_ID_INVALID", nil)
	end
	local grantHash, hashReason =
		parseString(receipt.GrantHash, "GRANT_HASH_MISSING", "GRANT_HASH_INVALID")
	if grantHash == nil then
		return denied(hashReason :: string, nil)
	end

	local state = internal(self)
	local userId = receipt.PlayerId :: number
	local productId = tostring(receipt.ProductId :: number)
	local profile = state._dataService:readProfile(userId)
	if profile == nil then
		return denied("PROFILE_UNAVAILABLE", nil)
	end
	local product = PRODUCTS[productId]
	local existing = profile.processedReceiptIds[purchaseId]
	if existing == nil then
		if product == nil then
			return denied("UNKNOWN_PRODUCT_ID", nil)
		end
		if grantHash ~= product.grantHash then
			return denied("GRANT_HASH_INVALID", nil)
		end
	end

	local stockDeltas: { [string]: number } = {}
	if product ~= nil then
		stockDeltas[product.gadgetId] = 1
	end
	local committed = state._dataService:commitEconomy(userId, {
		economySeq = profile.lastCommittedEconomySeq + 1,
		coinDelta = 0,
		stockDeltas = stockDeltas,
		receipt = {
			purchaseId = purchaseId,
			productId = productId,
			grantHash = grantHash,
			configVersion = state._configVersion,
		},
	})
	if not committed.ok then
		local reason = committed.reason or "PERSISTENCE_UNAVAILABLE"
		if string.find(reason, "BACKEND_OUTAGE", 1, true) ~= nil then
			reason = "PERSISTENCE_OUTAGE"
		end
		return denied(reason, committed.conflictDigest)
	end
	local committedProfile = committed.profile :: Profile
	local gadgetId = if product == nil then nil else product.gadgetId
	local receiptPlayer = Players:GetPlayerByUserId(userId)
	if gadgetId ~= nil and receiptPlayer ~= nil then
		AnalyticsRuntime.recordForPlayer(receiptPlayer, "purchase_flow", {
			gadget = gadgetId,
			stage = "result",
			outcome = "accepted",
		})
	end
	return {
		decision = "PurchaseGranted",
		reason = if committed.replay then "EXACT_RECEIPT_REPLAY" else "RECEIPT_COMMITTED",
		productId = productId,
		gadgetId = gadgetId,
		stock = if gadgetId == nil then nil else committedProfile.namedStock[gadgetId],
		availableAt = if receipt.Phase == "Intermission" then "NOW" else "NEXT_INTERMISSION",
	}
end

function ServiceModel.canPrompt(
	self: Service,
	userId: number,
	productId: number,
	cooldownActive: boolean
): PromptResult
	if not isPositiveInteger(productId) or PRODUCTS[tostring(productId)] == nil then
		return { allowed = false, reason = "UNKNOWN_PRODUCT_ID" }
	end
	local state = internal(self)
	local result = state._dataService:canPromptProduct(
		userId,
		tostring(productId),
		state._configVersion,
		cooldownActive
	)
	local product = PRODUCTS[tostring(productId)]
	local promptPlayer = Players:GetPlayerByUserId(userId)
	if product ~= nil and promptPlayer ~= nil then
		AnalyticsRuntime.recordForPlayer(promptPlayer, "purchase_flow", {
			gadget = product.gadgetId,
			stage = "prompt",
			outcome = if result.ok then "accepted" else "rejected",
		})
	end
	return { allowed = result.ok, reason = result.reason or "PROMPT_ALLOWED" }
end

local MonetizationService = {}

function MonetizationService.new(options: Options): Service
	local configVersion = options.configVersion or "fixture-v1"
	if configVersion == "" then
		error("MONETIZATION_CONFIG_VERSION_INVALID")
	end
	return setmetatable({
		_dataService = options.dataService,
		_configVersion = configVersion,
	}, ServiceModel) :: Service
end

return table.freeze(MonetizationService)
