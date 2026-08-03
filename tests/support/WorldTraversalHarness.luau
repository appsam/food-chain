--!strict

local Workspace = game:GetService("Workspace")

type TraversalTarget = { kind: string, stableId: string, resultName: string }
export type TraversalResult = { count: number, names: { string } }

local WorldTraversalHarness = {}

local function target(kind: string, stableId: string, resultName: string): TraversalTarget
	return { kind = kind, stableId = stableId, resultName = resultName }
end

local function expectedTargets(): { TraversalTarget }
	local targets = {
		target("SectorSafeAnchor", "SAFE-NORTH", "SECTOR:NORTH"),
		target("SectorSafeAnchor", "SAFE-EAST", "SECTOR:EAST"),
		target("SectorSafeAnchor", "SAFE-SOUTH", "SECTOR:SOUTH"),
		target("SectorSafeAnchor", "SAFE-WEST", "SECTOR:WEST"),
		target("AltarFace", "AF-NORTH", "ALTAR_FACE:AF-NORTH"),
		target("AltarFace", "AF-EAST", "ALTAR_FACE:AF-EAST"),
		target("AltarFace", "AF-SOUTH", "ALTAR_FACE:AF-SOUTH"),
		target("AltarFace", "AF-WEST", "ALTAR_FACE:AF-WEST"),
		target("Lobby", "LOBBY-SPAWN", "LOBBY:LOBBY-SPAWN"),
		target("Staging", "TRANSITION-STAGING", "STAGING:TRANSITION-STAGING"),
	}
	for index = 1, 12 do
		local directionId = `A{string.format("%02d", index)}`
		table.insert(targets, target("ArenaSpawn", directionId, `SPAWN:{directionId}`))
		table.insert(
			targets,
			target("ArenaProjection", `P-{directionId}`, `PROJECTION:{directionId}`)
		)
	end
	return targets
end

local function findTarget(root: Instance, expected: TraversalTarget): BasePart
	for _, descendant in ipairs(root:GetDescendants()) do
		if
			descendant:IsA("BasePart")
			and descendant:GetAttribute("SpatialKind") == expected.kind
			and descendant:GetAttribute("StableId") == expected.stableId
		then
			return descendant
		end
	end
	error(`TRAVERSAL_TARGET_MISSING:{expected.resultName}`)
end

local function makeCharacter(): Model
	local character = Instance.new("Model")
	character.Name = "Todo4TraversalCharacter"
	character:SetAttribute("TaskOwned", true)
	local rootPart = Instance.new("Part")
	rootPart.Name = "HumanoidRootPart"
	rootPart.Size = Vector3.new(2, 4, 2)
	rootPart.Anchored = true
	rootPart.CanCollide = false
	rootPart.CanTouch = false
	rootPart.CanQuery = false
	rootPart.Transparency = 0.25
	rootPart.Color = Color3.fromRGB(255, 255, 255)
	rootPart.Parent = character
	character.PrimaryPart = rootPart
	character.Parent = Workspace
	return character
end

local function assertWalkable(character: Model, targetPart: BasePart, resultName: string)
	local targetPosition = targetPart.Position + Vector3.new(0, 4, 0)
	character:PivotTo(CFrame.new(targetPosition))
	local rootPart = character.PrimaryPart
	if rootPart == nil or (rootPart.Position - targetPosition).Magnitude > 0.01 then
		error(`TRAVERSAL_TELEPORT_FAILED:{resultName}`)
	end

	local raycast = RaycastParams.new()
	raycast.FilterType = Enum.RaycastFilterType.Exclude
	raycast.FilterDescendantsInstances = { character }
	local ground = Workspace:Raycast(targetPosition, Vector3.new(0, -12, 0), raycast)
	if ground == nil or not ground.Instance:IsA("BasePart") or not ground.Instance.CanCollide then
		error(`TRAVERSAL_GROUND_MISSING:{resultName}`)
	end
	if ground.Normal.Y < 0.95 then
		error(`TRAVERSAL_GROUND_NOT_WALKABLE:{resultName}`)
	end

	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { character }
	for _, part in
		ipairs(
			Workspace:GetPartBoundsInBox(CFrame.new(targetPosition), Vector3.new(2, 4, 2), overlap)
		)
	do
		if part.CanCollide and part ~= ground.Instance then
			error(`TRAVERSAL_POSITION_BLOCKED:{resultName}:{part:GetFullName()}`)
		end
	end
end

function WorldTraversalHarness.run(root: Instance): TraversalResult
	local character = makeCharacter()
	local names: { string } = {}
	local ok, message = pcall(function()
		for _, expected in ipairs(expectedTargets()) do
			local targetPart = findTarget(root, expected)
			assertWalkable(character, targetPart, expected.resultName)
			table.insert(names, expected.resultName)
		end
	end)
	character:Destroy()
	if not ok then
		error(message)
	end
	return { count = #names, names = names }
end

return table.freeze(WorldTraversalHarness)
