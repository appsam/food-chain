--!strict

local StarterGui = game:GetService("StarterGui")

local ModalView = require(StarterGui.App.ModalView)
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

local function withRenderedRows(
	rows: { unknown },
	prompt: (string) -> (),
	translate: (string) -> string,
	verify: (Frame) -> unknown
): unknown
	local surface = Instance.new("Frame")
	local connections: { RBXScriptConnection } = {}
	local ok, result = pcall(function()
		ModalView.renderPurchaseRows(
			surface,
			{ x = 0, y = 0, width = 640, height = 400 },
			rows,
			translate,
			false,
			function(connection: RBXScriptConnection)
				table.insert(connections, connection)
			end,
			function(_visible: boolean, _copy: string, _rect: unknown) end,
			{
				close = function() end,
				settings = function(_patch: unknown) end,
				purchasePrompt = prompt,
			}
		)
		return verify(surface)
	end)
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	surface:Destroy()
	if not ok then
		error(result)
	end
	return result
end

local function horizontalOffset(axis: unknown): number
	if type(axis) == "number" then
		return axis
	end
	return (axis :: UDim).Offset
end

local function expectCaptionContained(card: Frame, button: TextButton, locale: string)
	local left = horizontalOffset(button.Position.X)
	local width = horizontalOffset(button.Size.X)
	local cardWidth = horizontalOffset(card.Size.X)
	expect(left >= 0, `action left inset {locale}`)
	expect(left + width <= cardWidth, `action card containment {locale}`)
	local caption = button:FindFirstChild(`{button.Name}.label`)
	expect(caption ~= nil and caption:IsA("TextLabel"), `action caption {locale}`)
	local label = caption :: TextLabel
	local captionLeft = horizontalOffset(label.Position.X)
	local captionWidth = horizontalOffset(label.Size.X)
	expect(captionLeft >= 0, `caption left inset {locale}`)
	expect(captionLeft + captionWidth <= width, `caption containment {locale}`)
	expect(label.Text ~= "", `caption copy {locale}`)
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
			local intermission = safeState(nil) :: {
				roundPhase: string,
				promptSafetyByProductId: { [string]: unknown },
				receiptsByGadgetId: { [string]: unknown },
			}
			intermission.roundPhase = "INTERMISSION"
			local rows = presentation.resolve(approvedProducts(), intermission)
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
			equal(first.action.enabled, false, "mid-round action disabled")
			equal(
				first.action.reason,
				"STOCK_AVAILABLE_NEXT_INTERMISSION",
				"mid-round action machine reason"
			)
			equal(second.availability, presentation.Availability.NOW, "intermission availability")
			equal(second.usable, true, "intermission usable")
			equal(second.action.enabled, true, "intermission action enabled")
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
	{
		name = "rendered-purchase-action-invokes-approved-prompt-once-and-guards-disabled-rows",
		class = "happy",
		runtime = "studio",
		run = function(_seed: number): unknown
			local promptCalls: { string } = {}
			local function prompt(productId: string)
				table.insert(promptCalls, productId)
			end
			local intermission = safeState(nil) :: {
				roundPhase: string,
				promptSafetyByProductId: { [string]: unknown },
				receiptsByGadgetId: { [string]: unknown },
			}
			intermission.roundPhase = "INTERMISSION"
			local approvedRow = presentation.resolve(approvedProducts(), intermission)[1] :: {
				id: string,
				actionId: string,
				productId: string,
				action: { enabled: boolean, reason: string },
			}
			withRenderedRows({ approvedRow }, prompt, function(key: string): string
				return key
			end, function(surface: Frame): unknown
				local card = surface:FindFirstChild(approvedRow.id)
				expect(card ~= nil and card:IsA("Frame"), "approved purchase card")
				equal(card:GetAttribute("ActionEnabled"), true, "approved card action enabled")
				equal(card:GetAttribute("ActionReason"), "PROMPT_ALLOWED", "approved card reason")
				local button = card:FindFirstChild(approvedRow.actionId)
				expect(
					button ~= nil and button:IsA("TextButton"),
					"approved purchase action button"
				)
				equal(button:GetAttribute("ControlState"), "enabled", "approved button state")
				button:Activate()
				return nil
			end)
			equal(#promptCalls, 1, "approved prompt call count")
			equal(promptCalls[1], "SealCharmStock1", "approved prompt product id")
			for _, localized in ipairs({
				{ locale = "en", buy = "Buy" },
				{ locale = "ko", buy = "구매" },
			}) do
				withRenderedRows({ approvedRow }, prompt, function(key: string): string
					return if key == "purchase.buy" then localized.buy else key
				end, function(surface: Frame): unknown
					local card = surface:FindFirstChild(approvedRow.id) :: Frame
					local button = card:FindFirstChild(approvedRow.actionId) :: TextButton
					expectCaptionContained(card, button, localized.locale)
					return nil
				end)
			end

			local disabledReasons = {
				"COMMERCE_SAFETY_UNAVAILABLE",
				"COMMERCE_HEADROOM_LOW",
				"GADGET_COOLDOWN_ACTIVE",
				"STOCK_AVAILABLE_NEXT_INTERMISSION",
			}
			for _, expectedReason in ipairs(disabledReasons) do
				local state = if expectedReason == "STOCK_AVAILABLE_NEXT_INTERMISSION"
					then safeState(nil)
					else safeState(expectedReason)
				local row = presentation.resolve(approvedProducts(), state)[1] :: {
					id: string,
					actionId: string,
					action: { enabled: boolean, reason: string },
				}
				equal(row.action.enabled, false, `disabled row {expectedReason}`)
				equal(row.action.reason, expectedReason, `disabled row reason {expectedReason}`)
				local before = #promptCalls
				withRenderedRows({ row }, prompt, function(key: string): string
					return key
				end, function(surface: Frame): unknown
					local card = surface:FindFirstChild(row.id)
					expect(
						card ~= nil and card:IsA("Frame"),
						`disabled purchase card {expectedReason}`
					)
					equal(
						card:GetAttribute("ActionEnabled"),
						false,
						`card action disabled {expectedReason}`
					)
					equal(
						card:GetAttribute("ActionReason"),
						expectedReason,
						`card reason {expectedReason}`
					)
					local button = card:FindFirstChild(row.actionId)
					expect(
						button ~= nil and button:IsA("TextButton"),
						`purchase action button {expectedReason}`
					)
					equal(
						button:GetAttribute("ControlState"),
						"disabled",
						`button state {expectedReason}`
					)
					equal(
						button:GetAttribute("ActionReason"),
						expectedReason,
						`button reason {expectedReason}`
					)
					button:Activate()
					return nil
				end)
				equal(#promptCalls, before, `disabled prompt call count {expectedReason}`)
			end
			return {
				promptCalls = #promptCalls,
				productId = promptCalls[1],
				disabledReasons = disabledReasons,
				captionLocales = { "en", "ko" },
			}
		end,
	},
}

return table.freeze({ tests = tests })
