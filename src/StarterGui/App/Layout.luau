--!strict

local Tokens = require(script.Parent.DesignTokens)

type Insets = { left: number, top: number, right: number, bottom: number }
type Rect = { x: number, y: number, width: number, height: number }
export type LayoutReport = {
	ok: boolean,
	supported: boolean,
	reason: string?,
	fingerprint: string,
	safeRect: Rect,
	controls: { [string]: Rect },
	regions: { [string]: Rect },
	issues: { string },
	minimumTouchTarget: number,
	mode: string,
	textScale: number,
	nestedCardDepth: number,
}

local Viewports = table.freeze({
	table.freeze({
		id = "desktop-1920x1080",
		name = "Desktop 1920x1080",
		size = Vector2.new(1920, 1080),
		safeInsets = table.freeze({ left = 24, top = 24, right = 24, bottom = 24 }),
	}),
	table.freeze({
		id = "desktop-1366x768",
		name = "Desktop 1366x768",
		size = Vector2.new(1366, 768),
		safeInsets = table.freeze({ left = 20, top = 20, right = 20, bottom = 20 }),
	}),
	table.freeze({
		id = "phone-iphone-14-pro-max-landscape",
		name = "Apple iPhone 14 Pro Max Landscape",
		size = Vector2.new(932, 430),
		safeInsets = table.freeze({ left = 59, top = 12, right = 59, bottom = 21 }),
	}),
	table.freeze({
		id = "tablet-ipad-pro-11-landscape",
		name = "Apple iPad Pro 11 Landscape",
		size = Vector2.new(1194, 834),
		safeInsets = table.freeze({ left = 24, top = 24, right = 24, bottom = 24 }),
	}),
})

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function bounded(value: number, minimum: number, maximum: number): number
	if not finite(value) then
		return minimum
	end
	return math.clamp(value, minimum, maximum)
end

local function normalizeInsets(viewport: Vector2, insets: Insets): Insets
	local maxHorizontal = math.max(0, viewport.X * Tokens.SafeArea.maximumInsetRatio)
	local maxVertical = math.max(0, viewport.Y * Tokens.SafeArea.maximumInsetRatio)
	return {
		left = bounded(insets.left, 0, maxHorizontal),
		top = bounded(insets.top, 0, maxVertical),
		right = bounded(insets.right, 0, maxHorizontal),
		bottom = bounded(insets.bottom, 0, maxVertical),
	}
end

local function runtimeInsets(viewport: Vector2, topLeft: Vector2, bottomRight: Vector2): Insets
	if viewport.X < 1100 or viewport.Y < 600 then
		return {
			left = topLeft.X,
			top = topLeft.Y,
			right = bottomRight.X,
			bottom = bottomRight.Y,
		}
	end

	local edge = Tokens.SafeArea.edge
	return {
		left = topLeft.X + edge,
		top = topLeft.Y + edge,
		right = bottomRight.X + edge,
		bottom = bottomRight.Y + edge,
	}
end

local function rect(x: number, y: number, width: number, height: number): Rect
	return { x = x, y = y, width = width, height = height }
end

local function right(item: Rect): number
	return item.x + item.width
end

local function bottom(item: Rect): number
	return item.y + item.height
end

local function overlaps(first: Rect, second: Rect): boolean
	return first.x < right(second)
		and right(first) > second.x
		and first.y < bottom(second)
		and bottom(first) > second.y
end

local function contained(item: Rect, container: Rect): boolean
	return item.width > 0
		and item.height > 0
		and item.x >= container.x
		and item.y >= container.y
		and right(item) <= right(container)
		and bottom(item) <= bottom(container)
end

local function rounded(value: number): number
	return math.floor(value + 0.5)
end

local function fingerprintFor(mode: string, safeRect: Rect, controls: { [string]: Rect }): string
	local records = {
		`mode={mode}`,
		`safe={rounded(safeRect.x)},{rounded(safeRect.y)},{rounded(safeRect.width)},{rounded(
			safeRect.height
		)}`,
	}
	local names: { string } = {}
	for name in pairs(controls) do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local item = controls[name]
		table.insert(
			records,
			`{name}={rounded(item.x)},{rounded(item.y)},{rounded(item.width)},{rounded(item.height)}`
		)
	end
	return table.concat(records, "|")
end

local function unsupported(viewport: Vector2, reason: string): LayoutReport
	local width = if finite(viewport.X) then math.max(0, viewport.X) else 0
	local height = if finite(viewport.Y) then math.max(0, viewport.Y) else 0
	local safeRect = rect(0, 0, width, height)
	return {
		ok = false,
		supported = false,
		reason = reason,
		fingerprint = `unsupported:{rounded(width)}x{rounded(height)}`,
		safeRect = safeRect,
		controls = {},
		regions = {},
		issues = { reason },
		minimumTouchTarget = 0,
		mode = "unsupported",
		textScale = Tokens.TextScale.default,
		nestedCardDepth = 0,
	}
end

local function validate(viewport: Vector2, insets: Insets, requestedTextScale: number): LayoutReport
	if not finite(viewport.X) or not finite(viewport.Y) or viewport.X < 640 or viewport.Y < 360 then
		return unsupported(viewport, "VIEWPORT_TOO_SMALL")
	end

	local normalizedInsets = normalizeInsets(viewport, insets)
	local safeRect = rect(
		normalizedInsets.left,
		normalizedInsets.top,
		viewport.X - normalizedInsets.left - normalizedInsets.right,
		viewport.Y - normalizedInsets.top - normalizedInsets.bottom
	)
	if safeRect.width < 700 or safeRect.height < 300 then
		return unsupported(viewport, "SAFE_AREA_TOO_SMALL")
	end

	local textScale = bounded(requestedTextScale, Tokens.TextScale.min, Tokens.TextScale.max)
	local compact = safeRect.width < 1100 or safeRect.height < 600
	local mode = if compact then "compact-landscape" else "wide-landscape"
	local edge = if compact then Tokens.SafeArea.compactEdge else Tokens.SafeArea.edge
	local gap = Tokens.Spacing.xs
	local topHeight = if compact then 54 else 64
	local healthWidth = if compact then 192 else 236
	local phaseWidth = if compact then 260 else 320
	local scoreWidth = if compact then 116 else 144
	local safeRight = right(safeRect)
	local safeBottom = bottom(safeRect)
	local systemReserve = if compact then 96 else 112
	local utilityRight = safeRight - systemReserve
	local ingredientRailWidth = 6 * Tokens.Controls.touch + 5 * 6
	local actionTotal = Tokens.Controls.attack
		+ Tokens.Controls.interact
		+ 4 * Tokens.Controls.action
		+ 5 * gap
	local notificationHeight = if compact then 72 else 64
	local unstackedWorkflowHeight = topHeight
		+ notificationHeight
		+ 3 * gap
		+ 2 * (if compact then 42 else 30)
		+ Tokens.Controls.attack
		+ Tokens.Controls.touch
	local actionStacked = compact
		and (
			safeRect.width < ingredientRailWidth + gap + Tokens.Controls.touch + actionTotal
			or safeRect.height < unstackedWorkflowHeight
		)
	local copyHeight = if compact then 42 else 30
	local copyWidth = if actionStacked then 192 else Tokens.Controls.action * 2 + gap

	local controls: { [string]: Rect } = {}
	controls.settings = rect(
		utilityRight - Tokens.Controls.touch,
		safeRect.y,
		Tokens.Controls.touch,
		Tokens.Controls.touch
	)
	controls.inventory = rect(
		safeRect.x + 6 * Tokens.Controls.touch + 5 * 6 + gap,
		safeBottom - Tokens.Controls.touch,
		Tokens.Controls.touch,
		Tokens.Controls.touch
	)
	controls.compass = rect(
		controls.inventory.x,
		controls.inventory.y - gap - Tokens.Controls.action,
		Tokens.Controls.action,
		Tokens.Controls.action
	)

	local rawX = safeRect.x
	for index = 1, 6 do
		controls[`raw{index}`] = rect(
			rawX + (index - 1) * (Tokens.Controls.touch + 6),
			safeBottom - Tokens.Controls.touch,
			Tokens.Controls.touch,
			Tokens.Controls.touch
		)
	end

	if actionStacked then
		local bottomRowWidth = Tokens.Controls.interact + 2 * Tokens.Controls.action + 2 * gap
		local topRowWidth = Tokens.Controls.attack + 2 * Tokens.Controls.action + 2 * gap
		local bottomActionX = safeRight - bottomRowWidth
		controls.interact = rect(
			bottomActionX,
			safeBottom - Tokens.Controls.interact,
			Tokens.Controls.interact,
			Tokens.Controls.interact
		)
		controls.context = rect(
			bottomActionX + Tokens.Controls.interact + gap,
			safeBottom - Tokens.Controls.action,
			Tokens.Controls.action,
			Tokens.Controls.action
		)
		controls.activeTwo = rect(
			controls.context.x + Tokens.Controls.action + gap,
			safeBottom - Tokens.Controls.action,
			Tokens.Controls.action,
			Tokens.Controls.action
		)

		local topActionBottom = controls.context.y - copyHeight - gap - gap
		local topActionX = safeRight - topRowWidth
		controls.activeOne = rect(
			topActionX,
			topActionBottom - Tokens.Controls.action,
			Tokens.Controls.action,
			Tokens.Controls.action
		)
		controls.dash = rect(
			controls.activeOne.x + Tokens.Controls.action + gap,
			controls.activeOne.y,
			Tokens.Controls.action,
			Tokens.Controls.action
		)
		controls.attack = rect(
			controls.dash.x + Tokens.Controls.action + gap,
			topActionBottom - Tokens.Controls.attack,
			Tokens.Controls.attack,
			Tokens.Controls.attack
		)
	else
		local actionX = safeRight - actionTotal
		controls.interact = rect(
			actionX,
			safeBottom - Tokens.Controls.interact,
			Tokens.Controls.interact,
			Tokens.Controls.interact
		)
		actionX += Tokens.Controls.interact + gap
		local actionNames = { "context", "activeTwo", "activeOne", "dash" }
		for _, name in ipairs(actionNames) do
			controls[name] = rect(
				actionX,
				safeBottom - Tokens.Controls.action,
				Tokens.Controls.action,
				Tokens.Controls.action
			)
			actionX += Tokens.Controls.action + gap
		end
		controls.attack = rect(
			actionX,
			safeBottom - Tokens.Controls.attack,
			Tokens.Controls.attack,
			Tokens.Controls.attack
		)
	end

	local scoreX = controls.settings.x - gap - scoreWidth
	local regions: { [string]: Rect } = {
		health = rect(safeRect.x, safeRect.y, healthWidth, topHeight),
		phase = rect(
			safeRect.x + (safeRect.width - phaseWidth) / 2,
			safeRect.y,
			phaseWidth,
			topHeight
		),
		score = rect(scoreX, safeRect.y, scoreWidth, topHeight),
		ingredientRail = rect(
			safeRect.x,
			safeBottom - Tokens.Controls.touch,
			ingredientRailWidth,
			Tokens.Controls.touch
		),
		ingredientLabel = rect(controls.raw1.x, controls.raw1.y - 20, 300, 18),
		gadgetCopy = rect(
			if actionStacked then safeRight - copyWidth else controls.context.x,
			controls.context.y - copyHeight - gap,
			copyWidth,
			copyHeight
		),
		utilityCopy = rect(
			controls.activeOne.x,
			(
				if actionStacked
					then math.min(controls.activeOne.y, controls.attack.y)
					else controls.activeOne.y
			)
				- copyHeight
				- gap,
			copyWidth,
			copyHeight
		),
	}
	local notificationWidth = math.min(if compact then 460 else 520, safeRect.width - 2 * edge)
	regions.notification = rect(
		if actionStacked
			then safeRect.x + edge
			else safeRect.x + (safeRect.width - notificationWidth) / 2,
		safeRect.y + topHeight + gap,
		notificationWidth,
		notificationHeight
	)
	regions.modal = rect(
		safeRect.x + edge,
		safeRect.y + edge,
		safeRect.width - 2 * edge,
		safeRect.height - 2 * edge
	)

	local issues: { string } = {}
	local controlNames: { string } = {}
	local minimumTouchTarget = math.huge
	for name, item in pairs(controls) do
		table.insert(controlNames, name)
		minimumTouchTarget = math.min(minimumTouchTarget, item.width, item.height)
		if not contained(item, safeRect) then
			table.insert(issues, `CONTROL_OUTSIDE_SAFE_AREA:{name}`)
		end
	end
	table.sort(controlNames)
	for firstIndex = 1, #controlNames do
		for secondIndex = firstIndex + 1, #controlNames do
			local firstName = controlNames[firstIndex]
			local secondName = controlNames[secondIndex]
			if overlaps(controls[firstName], controls[secondName]) then
				table.insert(issues, `CONTROL_OVERLAP:{firstName}:{secondName}`)
			end
		end
	end
	for name, item in pairs(regions) do
		if not contained(item, safeRect) then
			table.insert(issues, `REGION_OUTSIDE_SAFE_AREA:{name}`)
		end
	end
	if minimumTouchTarget < Tokens.Controls.touch then
		table.insert(issues, "MINIMUM_TOUCH_TARGET")
	end
	table.sort(issues)

	return {
		ok = #issues == 0,
		supported = true,
		reason = nil,
		fingerprint = fingerprintFor(mode, safeRect, controls),
		safeRect = safeRect,
		controls = controls,
		regions = regions,
		issues = issues,
		minimumTouchTarget = minimumTouchTarget,
		mode = mode,
		textScale = textScale,
		nestedCardDepth = 1,
	}
end

local function measureText(text: string, bounds: Rect, requestedTextScale: number)
	local textScale = bounded(requestedTextScale, Tokens.TextScale.min, Tokens.TextScale.max)
	local fontSize = Tokens.Typography.label * textScale
	local weightedGlyphs = 0
	for _, codepoint in utf8.codes(text) do
		if codepoint > 127 then
			weightedGlyphs += 1
		elseif codepoint == 32 then
			weightedGlyphs += 0.35
		else
			weightedGlyphs += 0.56
		end
	end
	local capacity = math.max(1, bounds.width / fontSize)
	local lines = math.max(1, math.ceil(weightedGlyphs / capacity))
	local lineHeight = math.ceil(fontSize * Tokens.Typography.lineHeightBody)
	local measuredHeight = lines * lineHeight
	local measuredWidth = if lines == 1 then math.ceil(weightedGlyphs * fontSize) else bounds.width
	local fits = bounds.width > 0 and bounds.height > 0 and measuredHeight <= bounds.height
	return {
		fits = fits,
		clipped = not fits,
		lines = lines,
		bounds = Vector2.new(measuredWidth, measuredHeight),
	}
end

return table.freeze({
	Viewports = Viewports,
	validate = validate,
	measureText = measureText,
	normalizeInsets = normalizeInsets,
	runtimeInsets = runtimeInsets,
})
