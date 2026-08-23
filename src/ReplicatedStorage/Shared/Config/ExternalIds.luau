--!strict

local function disabled(id: string)
	return table.freeze({
		Id = id,
		Enabled = false,
		ExternalProductId = nil,
		BundleQuantity = nil,
		DisplayedRobuxPrice = nil,
		ReviewedConfigVersion = nil,
		PromptEnabled = false,
		PurchaseUiEnabled = false,
	})
end

return table.freeze({
	Products = table.freeze({
		disabled("SealCharmStock1"),
		disabled("ThiefGloveStock1"),
		disabled("DecoyOfferingStock1"),
		disabled("PushPlateStock1"),
	}),
})
