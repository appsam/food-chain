--!strict

local Localization = require(script.Parent.Localization)
local Primitives = require(script.Parent.UiPrimitives)
local Tokens = require(script.Parent.DesignTokens)

local function mount(parent: Instance, locale: string): ScreenGui
	local existing = parent:FindFirstChild("FoodChainPrimitiveShowcase")
	if existing ~= nil then
		existing:Destroy()
	end
	local screenGui = Instance.new("ScreenGui")
	Primitives.stable(screenGui, "showcase.screen")
	screenGui.Name = "FoodChainPrimitiveShowcase"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Global
	screenGui.Parent = parent

	local connections: { RBXScriptConnection } = {}
	local function track(connection: RBXScriptConnection)
		table.insert(connections, connection)
	end
	local tooltip = Primitives.frame(
		screenGui,
		"showcase.tooltip",
		{ x = 320, y = 420, width = 320, height = 40 },
		Tokens.Colors.surfaceRaised,
		0,
		Tokens.Z.tooltip,
		Tokens.Radii.small
	)
	tooltip.Visible = false
	local tooltipText = Primitives.label(
		tooltip,
		"showcase.tooltip.text",
		"",
		{ x = 12, y = 0, width = 296, height = 40 },
		Tokens.Typography.label,
		Tokens.Colors.text,
		Tokens.Z.tooltip + 1,
		Enum.TextXAlignment.Center,
		true
	)
	local function showTooltip(visible: boolean, copy: string, _rect)
		tooltip.Visible = visible
		tooltipText.Text = copy
	end
	local function t(key: string): string
		return Localization.translate(locale, key, nil)
	end

	local canvas = Primitives.frame(
		screenGui,
		"showcase.canvas",
		{ x = 0, y = 0, width = 960, height = 540 },
		Tokens.Colors.canvas,
		0,
		Tokens.Z.background,
		0
	)
	Primitives.label(
		canvas,
		"showcase.title",
		t("app.name"),
		{ x = 36, y = 28, width = 420, height = 40 },
		Tokens.Typography.display,
		Tokens.Colors.text,
		Tokens.Z.hud,
		nil,
		false
	)
	local tones = { "accent", "success", "warning", "danger" }
	for index, tone in ipairs(tones) do
		Primitives.frame(
			canvas,
			`showcase.swatch.{tone}`,
			{ x = 36 + (index - 1) * 116, y = 88, width = 104, height = 40 },
			Primitives.toneColor(tone),
			0,
			Tokens.Z.hud,
			Tokens.Radii.small
		)
	end
	local definitions = {
		{ "attack", "control.attack", "tooltip.attack", "attack", "danger", 72 },
		{ "dash", "control.dash", "tooltip.dash", "dash", "accent", 56 },
		{ "active", "control.activeOne", "tooltip.activeOne", "active", "success", 56 },
		{ "context", "control.gadget", "tooltip.gadget", "context", "warning", 56 },
		{ "inventory", "control.inventory", "tooltip.inventory", "inventory", "neutral", 56 },
		{ "settings", "control.settings", "tooltip.settings", "settings", "neutral", 56 },
	}
	local x = 36
	for _, definition in ipairs(definitions) do
		local size = definition[6] :: number
		Primitives.button(
			canvas,
			`showcase.button.{definition[1]}`,
			{ x = x, y = 164, width = size, height = size },
			t(definition[2] :: string),
			t(definition[3] :: string),
			definition[4] :: string,
			definition[5] :: string,
			true,
			Tokens.Z.hud,
			track,
			showTooltip,
			function() end
		)
		x += size + 16
	end
	Primitives.button(
		canvas,
		"showcase.button.disabled",
		{ x = 36, y = 276, width = 72, height = 72 },
		t("status.disabled"),
		t("tooltip.activeTwo"),
		"active",
		"neutral",
		false,
		Tokens.Z.hud,
		track,
		showTooltip,
		function() end
	)
	for index, ingredient in ipairs({
		"ingredient.tideKelp",
		"ingredient.sunPepper",
		"ingredient.mossCap",
		"ingredient.emberSalt",
		"ingredient.crispRoot",
		"ingredient.cloudBerry",
	}) do
		Primitives.slot(
			canvas,
			`showcase.slot.{index}`,
			{ x = 142 + (index - 1) * 58, y = 288, width = 48, height = 48 },
			t(ingredient),
			index,
			tones[(index - 1) % #tones + 1],
			Tokens.Z.hud,
			track,
			showTooltip
		)
	end
	screenGui.Destroying:Once(function()
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
	end)
	return screenGui
end

return table.freeze({ mount = mount })
