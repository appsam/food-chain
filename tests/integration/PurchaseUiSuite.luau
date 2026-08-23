--!strict

local StarterGui = game:GetService("StarterGui")

local PurchasePresentation = require(StarterGui.App.PurchasePresentation)

type Product = {
	Id: string,
	Enabled: boolean,
	ExternalProductId: number?,
	BundleQuantity: number?,
	DisplayedRobuxPrice: number?,
	ReviewedConfigVersion: string?,
	PromptEnabled: boolean,
	PurchaseUiEnabled: boolean,
}
type Presentation = {
	Availability: { NOW: string, NEXT_INTERMISSION: string },
	resolve: (products: { Product }, state: unknown) -> { unknown },
}

local presentation = PurchasePresentation :: Presentation

local function expect(condition: boolean, label: string)
	if not condition then
		error(label)
	end
end

local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function approved(id: string): Product
	return {
		Id = id,
		Enabled = true,
		ExternalProductId = 9000 + #id,
		BundleQuantity = 1,
		DisplayedRobuxPrice = 45,
		ReviewedConfigVersion = "owner-reviewed-v1",
		PromptEnabled = true,
		PurchaseUiEnabled = true,
	}
end

local function approvedProducts(): { Product }
	return {
		approved("SealCharmStock1"),
		approved("ThiefGloveStock1"),
		approved("DecoyOfferingStock1"),
		approved("PushPlateStock1"),
	}
end

local function safeState(reason: string?): unknown
	return {
		roundPhase = "MID_ROUND",
		promptSafetyByProductId = {
			SealCharmStock1 = if reason == nil
				then { allowed = true }
				else { allowed = false, reason = reason },
			ThiefGloveStock1 = { allowed = true },
			DecoyOfferingStock1 = { allowed = true },
			PushPlateStock1 = { allowed = true },
		},
		receiptsByGadgetId = {
			SealCharm = { stock = 1, grantedMidRound = true },
		},
	}
end

local tests = {
	{
		name = "disabled-owner-commerce-config-renders-no-prompt-cards",
		class = "happy",
		run = function(_seed: number): unknown
			local rows = presentation.resolve({
				{
					Id = "SealCharmStock1",
					Enabled = false,
					ExternalProductId = nil,
					BundleQuantity = nil,
					DisplayedRobuxPrice = nil,
					ReviewedConfigVersion = nil,
					PromptEnabled = false,
					PurchaseUiEnabled = false,
				},
			}, safeState(nil))
			equal(#rows, 0, "disabled config visible rows")
			return { visibleRows = #rows }
		end,
	},
	{
		name = "reviewed-guaranteed-named-stock-produces-four-stable-prompt-rows",
		class = "happy",
		run = function(_seed: number): unknown
			local rows = presentation.resolve(approvedProducts(), safeState(nil))
			equal(#rows, 4, "approved visible rows")
			local expected = {
				"purchase.row.SealCharmStock1",
				"purchase.row.ThiefGloveStock1",
				"purchase.row.DecoyOfferingStock1",
				"purchase.row.PushPlateStock1",
			}
			for index, row in ipairs(rows) do
				local typed = row :: {
					id: string,
					productId: string,
					gadgetId: string,
					action: { enabled: boolean, reason: string },
					availability: string,
					usable: boolean,
				}
				equal(typed.id, expected[index], `stable row id {index}`)
				expect(typed.action.enabled, `approved action enabled {typed.productId}`)
				equal(typed.action.reason, "PROMPT_ALLOWED", `approved reason {typed.productId}`)
				expect(
					typed.gadgetId ~= "Ingredient" and typed.gadgetId ~= "Phase2Power",
					"non-stock row"
				)
			end
			return { visibleRows = #rows, firstId = (rows[1] :: { id: string }).id }
		end,
	},
	{
		name = "mid-round-receipt-is-next-intermission-then-usable-at-intermission",
		class = "happy",
		run = function(_seed: number): unknown
			local midRound = presentation.resolve(approvedProducts(), safeState(nil))
			local intermissionState = safeState(nil) :: {
				roundPhase: string,
				promptSafetyByProductId: { [string]: unknown },
				receiptsByGadgetId: { [string]: unknown },
			}
			intermissionState.roundPhase = "INTERMISSION"
			local intermission = presentation.resolve(approvedProducts(), intermissionState)
			local first = midRound[1] :: { availability: string, usable: boolean }
			local second = intermission[1] :: { availability: string, usable: boolean }
			equal(
				first.availability,
				presentation.Availability.NEXT_INTERMISSION,
				"mid-round availability"
			)
			equal(first.usable, false, "mid-round usable")
			equal(second.availability, presentation.Availability.NOW, "intermission availability")
			equal(second.usable, true, "intermission usable")
			return { before = first.availability, after = second.availability }
		end,
	},
	{
		name = "prompt-safety-headroom-and-cooldown-disable-with-machine-reasons",
		class = "failure",
		run = function(_seed: number): unknown
			local reasons = {
				"COMMERCE_SAFETY_UNAVAILABLE",
				"COMMERCE_HEADROOM_LOW",
				"GADGET_COOLDOWN_ACTIVE",
			}
			for _, reason in ipairs(reasons) do
				local row = presentation.resolve(approvedProducts(), safeState(reason))[1] :: {
					action: { enabled: boolean, reason: string },
				}
				equal(row.action.enabled, false, `disabled action {reason}`)
				equal(row.action.reason, reason, `machine reason {reason}`)
			end
			return { disabledReasons = reasons }
		end,
	},
	{
		name = "malformed-and-stale-config-never-reenables-a-prompt-row",
		class = "failure",
		run = function(_seed: number): unknown
			local stale = approved("SealCharmStock1")
			stale.Enabled = false
			local malformed = approved("SealCharmStock1") :: Product & { Random: boolean }
			malformed.Random = true
			equal(#presentation.resolve({ stale }, safeState(nil)), 0, "stale disabled config")
			equal(#presentation.resolve({ malformed }, safeState(nil)), 0, "random config rejected")
			return { staleRows = 0, malformedRows = 0 }
		end,
	},
	{
		name = "receipt-availability-projection-is-idempotent-across-intermission-resume",
		class = "failure",
		run = function(_seed: number): unknown
			local state = safeState(nil) :: {
				roundPhase: string,
				promptSafetyByProductId: { [string]: unknown },
				receiptsByGadgetId: { [string]: unknown },
			}
			local phases = { "MID_ROUND", "INTERMISSION", "MID_ROUND", "INTERMISSION" }
			local observed: { string } = {}
			for _, phase in ipairs(phases) do
				state.roundPhase = phase
				local row =
					presentation.resolve(approvedProducts(), state)[1] :: { availability: string }
				table.insert(observed, row.availability)
			end
			equal(
				table.concat(observed, ","),
				"NEXT_INTERMISSION,NOW,NEXT_INTERMISSION,NOW",
				"resume projection"
			)
			return { availability = observed }
		end,
	},
}

return table.freeze({ tests = tests })
