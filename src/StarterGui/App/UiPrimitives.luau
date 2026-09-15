--!strict

local Tokens = require(script.Parent.DesignTokens)

type Rect = { x: number, y: number, width: number, height: number }
type Track = (RBXScriptConnection) -> ()
type Tooltip = (boolean, string, Rect) -> ()
export type ButtonStyle = "objective" | "ability" | "combat"
export type SlotEmphasis = "collection" | "muted"

local function stable(instance: Instance, id: string)
	instance.Name = id
	instance:SetAttribute("StableId", id)
end

local function corner(parent: Instance, radius: number)
	if radius <= 0 then
		return
	end
	local value = Instance.new("UICorner")
	value.CornerRadius = UDim.new(0, math.min(radius, 8))
	value.Parent = parent
end

local function stroke(
	parent: Instance,
	color: Color3,
	thickness: number,
	transparency: number
): UIStroke
	local value = Instance.new("UIStroke")
	value.Color = color
	value.Thickness = thickness
	value.Transparency = transparency
	value.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	value.Parent = parent
	return value
end

local function frame(
	parent: Instance,
	id: string,
	item: Rect,
	color: Color3,
	transparency: number,
	zIndex: number,
	radius: number?
): Frame
	local value = Instance.new("Frame")
	stable(value, id)
	value.Position = UDim2.fromOffset(item.x, item.y)
	value.Size = UDim2.fromOffset(item.width, item.height)
	value.BackgroundColor3 = color
	value.BackgroundTransparency = transparency
	value.BorderSizePixel = 0
	value.ZIndex = zIndex
	value.Parent = parent
	corner(value, radius or 0)
	return value
end

local function label(
	parent: Instance,
	id: string,
	text: string,
	item: Rect,
	textSize: number,
	color: Color3,
	zIndex: number,
	textXAlignment: Enum.TextXAlignment?,
	wrapped: boolean?
): TextLabel
	local value = Instance.new("TextLabel")
	stable(value, id)
	value.Position = UDim2.fromOffset(item.x, item.y)
	value.Size = UDim2.fromOffset(item.width, item.height)
	value.BackgroundTransparency = 1
	value.BorderSizePixel = 0
	value.Font = Enum.Font.Gotham
	value.Text = text
	value.TextColor3 = color
	value.TextSize = textSize
	value.TextXAlignment = textXAlignment or Enum.TextXAlignment.Left
	value.TextYAlignment = Enum.TextYAlignment.Center
	value.TextWrapped = wrapped == true
	value.TextTruncate = Enum.TextTruncate.None
	value.ZIndex = zIndex
	value:SetAttribute("BaseTextSize", textSize)
	value.Parent = parent
	return value
end

local function iconLine(
	parent: Instance,
	id: string,
	position: UDim2,
	size: UDim2,
	rotation: number,
	color: Color3,
	zIndex: number
)
	local value = Instance.new("Frame")
	stable(value, id)
	value.AnchorPoint = Vector2.new(0.5, 0.5)
	value.Position = position
	value.Size = size
	value.Rotation = rotation
	value.BackgroundColor3 = color
	value.BorderSizePixel = 0
	value.ZIndex = zIndex
	value.Parent = parent
	corner(value, 1)
end

local function drawIcon(parent: GuiObject, id: string, kind: string, color: Color3, zIndex: number)
	local icon = Instance.new("Frame")
	stable(icon, `{id}.icon`)
	icon.AnchorPoint = Vector2.new(0.5, 0)
	icon.Position = UDim2.new(0.5, 0, 0, 5)
	icon.Size = UDim2.fromOffset(Tokens.Controls.icon, Tokens.Controls.icon)
	icon.BackgroundTransparency = 1
	icon.BorderSizePixel = 0
	icon.ZIndex = zIndex
	icon.Parent = parent

	if kind == "attack" or kind == "close" then
		iconLine(
			icon,
			`{id}.line1`,
			UDim2.fromScale(0.5, 0.5),
			UDim2.fromOffset(3, 18),
			45,
			color,
			zIndex
		)
		iconLine(
			icon,
			`{id}.line2`,
			UDim2.fromScale(0.5, 0.5),
			UDim2.fromOffset(3, 18),
			-45,
			color,
			zIndex
		)
	elseif kind == "dash" then
		for index = 0, 1 do
			local offset = index * 7 - 3
			iconLine(
				icon,
				`{id}.upper{index}`,
				UDim2.new(0.5, offset, 0.36, 0),
				UDim2.fromOffset(3, 11),
				-45,
				color,
				zIndex
			)
			iconLine(
				icon,
				`{id}.lower{index}`,
				UDim2.new(0.5, offset, 0.64, 0),
				UDim2.fromOffset(3, 11),
				45,
				color,
				zIndex
			)
		end
	elseif kind == "inventory" then
		for index = 0, 2 do
			iconLine(
				icon,
				`{id}.row{index}`,
				UDim2.fromScale(0.58, 0.24 + index * 0.26),
				UDim2.fromOffset(3, 13),
				90,
				color,
				zIndex
			)
			local dot = frame(
				icon,
				`{id}.dot{index}`,
				{ x = 1, y = 3 + index * 5, width = 3, height = 3 },
				color,
				0,
				zIndex,
				1
			)
			dot.AnchorPoint = Vector2.zero
		end
	elseif kind == "settings" then
		for index = 0, 2 do
			iconLine(
				icon,
				`{id}.rail{index}`,
				UDim2.fromScale(0.5, 0.22 + index * 0.28),
				UDim2.fromOffset(2, 18),
				90,
				color,
				zIndex
			)
			local knob = frame(
				icon,
				`{id}.knob{index}`,
				{ x = 4 + index * 4, y = 2 + index * 6, width = 5, height = 5 },
				color,
				0,
				zIndex,
				3
			)
			knob.AnchorPoint = Vector2.zero
		end
	elseif kind == "interact" then
		local ring =
			frame(icon, `{id}.ring`, { x = 3, y = 3, width = 14, height = 14 }, color, 1, zIndex, 7)
		stroke(ring, color, 2, 0)
		local dot =
			frame(icon, `{id}.center`, { x = 8, y = 8, width = 4, height = 4 }, color, 0, zIndex, 2)
		dot.AnchorPoint = Vector2.zero
	elseif kind == "compass" then
		local ring =
			frame(icon, `{id}.ring`, { x = 2, y = 2, width = 16, height = 16 }, color, 1, zIndex, 8)
		stroke(ring, color, 2, 0)
		iconLine(
			icon,
			`{id}.needle`,
			UDim2.fromScale(0.5, 0.5),
			UDim2.fromOffset(3, 14),
			28,
			color,
			zIndex
		)
	elseif kind == "context" then
		local box =
			frame(icon, `{id}.box`, { x = 3, y = 3, width = 14, height = 14 }, color, 1, zIndex, 3)
		stroke(box, color, 2, 0)
		iconLine(
			icon,
			`{id}.spark1`,
			UDim2.fromScale(0.5, 0.5),
			UDim2.fromOffset(2, 9),
			0,
			color,
			zIndex
		)
		iconLine(
			icon,
			`{id}.spark2`,
			UDim2.fromScale(0.5, 0.5),
			UDim2.fromOffset(2, 9),
			90,
			color,
			zIndex
		)
	else
		local diamond = frame(
			icon,
			`{id}.diamond`,
			{ x = 4, y = 4, width = 12, height = 12 },
			color,
			0,
			zIndex,
			2
		)
		diamond.Rotation = 45
	end
end

local function toneColor(tone: string): Color3
	local candidate = Tokens.Colors[tone]
	return if candidate ~= nil then candidate else Tokens.Colors.surfaceRaised
end

local function button(
	parent: Instance,
	id: string,
	item: Rect,
	copy: string,
	tooltipCopy: string,
	iconKind: string,
	tone: string,
	enabled: boolean,
	zIndex: number,
	track: Track,
	showTooltip: Tooltip,
	onActivated: () -> (),
	style: ButtonStyle?
): TextButton
	local baseColor = if enabled then toneColor(tone) else Tokens.Colors.surfaceRaised
	local emphasized = style == "objective" or style == "ability" or style == "combat"
	local textColor = if enabled
			and tone ~= "danger"
			and tone ~= "neutral"
		then Tokens.Colors.textInverse
		else Tokens.Colors.text
	local value = Instance.new("TextButton")
	stable(value, id)
	value.Position = UDim2.fromOffset(item.x, item.y)
	value.Size = UDim2.fromOffset(item.width, item.height)
	value.BackgroundColor3 = baseColor
	value.BackgroundTransparency = if enabled then 0.02 else Tokens.Transparency.disabled
	value.BorderSizePixel = 0
	value.AutoButtonColor = false
	value.Active = enabled
	value.Selectable = enabled
	value.Text = ""
	value.ZIndex = zIndex
	value:SetAttribute("AccessibilityName", copy)
	value:SetAttribute("Tooltip", tooltipCopy)
	value:SetAttribute("ControlState", if enabled then "enabled" else "disabled")
	value.Parent = parent
	corner(value, Tokens.Radii.medium)
	stroke(
		value,
		if enabled
			then baseColor:Lerp(Tokens.Colors.text, if emphasized then 0.52 else 0.35)
			else Tokens.Colors.border,
		if style == "combat" then 2 else 1,
		if emphasized then 0.08 else 0.22
	)
	local focus = stroke(value, Tokens.Colors.focus, Tokens.Controls.focusStroke, 0)
	focus.Enabled = false
	if enabled and emphasized then
		frame(
			value,
			`{id}.priority`,
			{
				x = 5,
				y = 3,
				width = math.max(1, item.width - 10),
				height = if style == "combat" then 4 else 3,
			},
			baseColor:Lerp(Tokens.Colors.text, 0.12),
			if style == "combat" then 0 else 0.12,
			zIndex + 2,
			1
		)
		frame(value, `{id}.iconPlate`, {
			x = math.max(0, (item.width - 30) / 2),
			y = 4,
			width = 30,
			height = 24,
		}, Tokens.Colors.canvas, 0.72, zIndex + 1, Tokens.Radii.small)
	end
	local depthColor = if enabled
		then baseColor:Lerp(Tokens.Colors.canvas, 0.34)
		else Tokens.Colors.border
	frame(value, `{id}.depth`, {
		x = 4,
		y = math.max(0, item.height - 4),
		width = math.max(1, item.width - 8),
		height = 3,
	}, depthColor, if enabled then 0.08 else 0.45, zIndex + 1, 1)
	drawIcon(value, id, iconKind, textColor, zIndex + 1)
	local captionCopy = copy
	if iconKind == "compass" or (item.width <= Tokens.Controls.touch and utf8.len(copy) > 6) then
		captionCopy = ""
	end
	local caption = label(
		value,
		`{id}.label`,
		captionCopy,
		{ x = 3, y = math.max(25, item.height - 23), width = item.width - 6, height = 18 },
		Tokens.Typography.caption,
		if enabled then textColor else Tokens.Colors.textMuted,
		zIndex + 1,
		Enum.TextXAlignment.Center,
		true
	)
	caption.Font = Enum.Font.GothamBold
	if style == "combat" then
		caption.TextSize = Tokens.Typography.label
	end
	if enabled and style == "ability" then
		frame(
			value,
			`{id}.ready`,
			{ x = math.max(0, item.width - 10), y = 7, width = 5, height = 5 },
			baseColor:Lerp(Tokens.Colors.text, 0.18),
			0,
			zIndex + 3,
			3
		)
	end

	local function hover(active: boolean)
		focus.Enabled = active and enabled
		value.BackgroundColor3 = if active and enabled
			then baseColor:Lerp(Tokens.Colors.text, 0.12)
			else baseColor
		showTooltip(active and enabled, tooltipCopy, item)
	end
	track(value.MouseEnter:Connect(function()
		hover(true)
	end))
	track(value.MouseLeave:Connect(function()
		hover(false)
	end))
	track(value.SelectionGained:Connect(function()
		hover(true)
	end))
	track(value.SelectionLost:Connect(function()
		hover(false)
	end))
	track(value.Activated:Connect(function()
		if enabled then
			onActivated()
		end
	end))
	return value
end

local function slot(
	parent: Instance,
	id: string,
	item: Rect,
	copy: string,
	count: number,
	tone: string,
	zIndex: number,
	track: Track,
	showTooltip: Tooltip,
	emphasis: SlotEmphasis?
): TextButton
	local value = button(
		parent,
		id,
		item,
		if count > 0 then tostring(count) else copy,
		copy,
		"active",
		"neutral",
		true,
		zIndex,
		track,
		showTooltip,
		function() end
	)
	value.BackgroundColor3 = if emphasis == "collection"
		then Tokens.Colors.surfaceRaised
		elseif emphasis == "muted" then Tokens.Colors.surfaceQuiet
		else Tokens.Colors.surface
	value.BackgroundTransparency = if emphasis == "muted" then 0.2 else 0.04
	local railColor = toneColor(tone)
	frame(
		value,
		`{id}.tone`,
		{ x = 5, y = 3, width = math.max(1, item.width - 10), height = 3 },
		railColor,
		if emphasis == "muted" then 0.58 else 0.04,
		zIndex + 2,
		1
	)
	stroke(
		value,
		railColor,
		1,
		if emphasis == "collection" then 0.28 elseif emphasis == "muted" then 0.78 else 0.55
	)
	local marker = value:FindFirstChild(`{id}.icon`)
	if marker ~= nil and marker:IsA("Frame") then
		for _, descendant in marker:GetDescendants() do
			if descendant:IsA("Frame") then
				descendant.BackgroundColor3 = railColor
			end
		end
	end
	local slotLabel = value:FindFirstChild(`{id}.label`)
	if slotLabel ~= nil and slotLabel:IsA("TextLabel") then
		slotLabel.TextColor3 = if emphasis == "muted"
			then Tokens.Colors.textMuted
			else Tokens.Colors.text
		if count > 0 then
			slotLabel.Text = `×{count}`
			slotLabel.TextSize = Tokens.Typography.label
		end
	end
	return value
end

return table.freeze({
	stable = stable,
	corner = corner,
	stroke = stroke,
	frame = frame,
	label = label,
	button = button,
	slot = slot,
	toneColor = toneColor,
})
