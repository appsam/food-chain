--!strict

export type Availability = "NOW" | "NEXT_INTERMISSION"
export type ProductConfig = {
	Id: string,
	Enabled: boolean,
	ExternalProductId: number?,
	BundleQuantity: number?,
	DisplayedRobuxPrice: number?,
	ReviewedConfigVersion: string?,
	PromptEnabled: boolean,
	PurchaseUiEnabled: boolean,
}
export type PromptSafety = { allowed: boolean, reason: string? }
export type ReceiptStock = { stock: number, grantedMidRound: boolean }
export type State = {
	roundPhase: "MID_ROUND" | "INTERMISSION",
	promptSafetyByProductId: { [string]: PromptSafety },
	receiptsByGadgetId: { [string]: ReceiptStock },
}
export type Row = {
	id: string,
	actionId: string,
	productId: string,
	gadgetId: string,
	labelKey: string,
	price: number,
	quantity: number,
	stock: number,
	availability: Availability,
	usable: boolean,
	action: { enabled: boolean, reason: string },
}

local GuaranteedStock: { [string]: { gadgetId: string, labelKey: string } } = table.freeze({
	SealCharmStock1 = table.freeze({ gadgetId = "SealCharm", labelKey = "purchase.sealCharm" }),
	ThiefGloveStock1 = table.freeze({ gadgetId = "ThiefGlove", labelKey = "purchase.thiefGlove" }),
	DecoyOfferingStock1 = table.freeze({
		gadgetId = "DecoyOffering",
		labelKey = "purchase.decoyOffering",
	}),
	PushPlateStock1 = table.freeze({ gadgetId = "PushPlate", labelKey = "purchase.pushPlate" }),
})

local OrderedProductIds = table.freeze({
	"SealCharmStock1",
	"ThiefGloveStock1",
	"DecoyOfferingStock1",
	"PushPlateStock1",
})

local AllowedConfigKeys = table.freeze({
	Id = true,
	Enabled = true,
	ExternalProductId = true,
	BundleQuantity = true,
	DisplayedRobuxPrice = true,
	ReviewedConfigVersion = true,
	PromptEnabled = true,
	PurchaseUiEnabled = true,
})

local function positiveInteger(value: number?): boolean
	return value ~= nil
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value > 0
		and value % 1 == 0
end

local function validConfig(config: ProductConfig): boolean
	for key in pairs(config) do
		if AllowedConfigKeys[key] ~= true then
			return false
		end
	end
	return GuaranteedStock[config.Id] ~= nil
		and config.Enabled
		and config.PromptEnabled
		and config.PurchaseUiEnabled
		and positiveInteger(config.ExternalProductId)
		and positiveInteger(config.BundleQuantity)
		and positiveInteger(config.DisplayedRobuxPrice)
		and type(config.ReviewedConfigVersion) == "string"
		and config.ReviewedConfigVersion ~= ""
end

local function configById(products: { ProductConfig }): { [string]: ProductConfig }
	local result: { [string]: ProductConfig } = {}
	for _, product in ipairs(products) do
		if
			type(product) == "table"
			and type(product.Id) == "string"
			and result[product.Id] == nil
		then
			result[product.Id] = product
		end
	end
	return result
end

local function availability(state: State?, gadgetId: string): (number, Availability, boolean)
	if state == nil then
		return 0, "NOW", true
	end
	local receipt = state.receiptsByGadgetId[gadgetId]
	if receipt == nil then
		return 0, "NOW", true
	end
	local delayed = receipt.grantedMidRound and state.roundPhase ~= "INTERMISSION"
	return receipt.stock, if delayed then "NEXT_INTERMISSION" else "NOW", not delayed
end

local function action(state: State?, productId: string): { enabled: boolean, reason: string }
	if state == nil then
		return { enabled = false, reason = "PROMPT_SAFETY_UNAVAILABLE" }
	end
	local safety = state.promptSafetyByProductId[productId]
	if safety == nil then
		return { enabled = false, reason = "PROMPT_SAFETY_UNAVAILABLE" }
	end
	if safety.allowed then
		return { enabled = true, reason = "PROMPT_ALLOWED" }
	end
	return { enabled = false, reason = safety.reason or "PROMPT_SAFETY_UNAVAILABLE" }
end

local function resolve(products: { ProductConfig }, state: State?): { Row }
	local rows: { Row } = {}
	local configured = configById(products)
	for _, productId in ipairs(OrderedProductIds) do
		local product = configured[productId]
		local guarantee = GuaranteedStock[productId]
		if product ~= nil and guarantee ~= nil and validConfig(product) then
			local stock, availableAt, usable = availability(state, guarantee.gadgetId)
			local actionState = action(state, productId)
			if actionState.enabled and not usable then
				actionState = { enabled = false, reason = "STOCK_AVAILABLE_NEXT_INTERMISSION" }
			end
			table.insert(rows, {
				id = `purchase.row.{productId}`,
				actionId = `purchase.action.{productId}`,
				productId = productId,
				gadgetId = guarantee.gadgetId,
				labelKey = guarantee.labelKey,
				price = product.DisplayedRobuxPrice :: number,
				quantity = product.BundleQuantity :: number,
				stock = stock,
				availability = availableAt,
				usable = usable,
				action = actionState,
			})
		end
	end
	return rows
end

return table.freeze({
	Availability = table.freeze({ NOW = "NOW", NEXT_INTERMISSION = "NEXT_INTERMISSION" }),
	resolve = resolve,
})
