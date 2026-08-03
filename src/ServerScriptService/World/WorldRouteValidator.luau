--!strict

local CollectionService = game:GetService("CollectionService")

local Config = require(script.Parent.WorldConfig)

export type Report = {
	mandatoryRoutePairs: number,
	legalTrapLayouts: number,
	blockedFaceId: string?,
	blockedRouteId: string?,
	errors: { string },
}
type BlockedRoute = { routeId: string, sectorId: string, faceId: string }

local WorldRouteValidator = {}
local ROUTE_WIDTH = 10

local function kindInstances(root: Instance, kind: string): { Instance }
	local matches: { Instance } = {}
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:GetAttribute("SpatialKind") == kind then
			table.insert(matches, descendant)
		end
	end
	return matches
end

local function pointSegmentDistance(point: Vector3, first: Vector3, second: Vector3): number
	local segment = Vector2.new(second.X - first.X, second.Z - first.Z)
	local offset = Vector2.new(point.X - first.X, point.Z - first.Z)
	local lengthSquared = segment:Dot(segment)
	if lengthSquared == 0 then
		return offset.Magnitude
	end
	local alpha = math.clamp(offset:Dot(segment) / lengthSquared, 0, 1)
	return (offset - segment * alpha).Magnitude
end

local function padRadius(pad: BasePart): number
	return math.sqrt((pad.Size.X / 2) ^ 2 + (pad.Size.Z / 2) ^ 2)
end

local function overlapsForbidden(pad: BasePart, forbidden: BasePart): boolean
	local delta = pad.Position - forbidden.Position
	local right = forbidden.CFrame.RightVector
	local up = forbidden.CFrame.UpVector
	local look = forbidden.CFrame.LookVector
	local halfX = math.abs(right.X) * forbidden.Size.X / 2
		+ math.abs(up.X) * forbidden.Size.Y / 2
		+ math.abs(look.X) * forbidden.Size.Z / 2
	local halfZ = math.abs(right.Z) * forbidden.Size.X / 2
		+ math.abs(up.Z) * forbidden.Size.Y / 2
		+ math.abs(look.Z) * forbidden.Size.Z / 2
	local radius = padRadius(pad) + 1
	return math.abs(delta.X) <= halfX + radius and math.abs(delta.Z) <= halfZ + radius
end

local function routeWaypoints(route: Instance): { BasePart }
	local waypoints: { BasePart } = {}
	for _, descendant in ipairs(route:GetDescendants()) do
		if
			descendant:IsA("BasePart")
			and descendant:GetAttribute("SpatialKind") == "RouteWaypoint"
		then
			table.insert(waypoints, descendant)
		end
	end
	table.sort(waypoints, function(left, right)
		local leftIndex = left:GetAttribute("WaypointIndex")
		local rightIndex = right:GetAttribute("WaypointIndex")
		return (if type(leftIndex) == "number" then leftIndex else 0)
			< (if type(rightIndex) == "number" then rightIndex else 0)
	end)
	return waypoints
end

local function horizontalHalfExtent(part: BasePart, axis: Vector2): number
	local right = Vector2.new(part.CFrame.RightVector.X, part.CFrame.RightVector.Z)
	local up = Vector2.new(part.CFrame.UpVector.X, part.CFrame.UpVector.Z)
	local look = Vector2.new(part.CFrame.LookVector.X, part.CFrame.LookVector.Z)
	return math.abs(right:Dot(axis)) * part.Size.X / 2
		+ math.abs(up:Dot(axis)) * part.Size.Y / 2
		+ math.abs(look:Dot(axis)) * part.Size.Z / 2
end

local function blocksSegment(blocker: BasePart, first: Vector3, second: Vector3): boolean
	if not blocker.CanCollide or blocker:GetAttribute("BlocksMandatoryRoute") ~= true then
		return false
	end
	local segment = Vector2.new(second.X - first.X, second.Z - first.Z)
	local length = segment.Magnitude
	if length == 0 then
		return false
	end
	local direction = segment / length
	local normal = Vector2.new(-direction.Y, direction.X)
	local offset = Vector2.new(blocker.Position.X - first.X, blocker.Position.Z - first.Z)
	local along = offset:Dot(direction)
	local across = offset:Dot(normal)
	local halfAlong = horizontalHalfExtent(blocker, direction)
	local halfAcross = horizontalHalfExtent(blocker, normal)
	local overlapsLength = along + halfAlong >= 0 and along - halfAlong <= length
	local coversWidth = math.abs(across) + ROUTE_WIDTH / 2 <= halfAcross + 0.001
	local routeY = (first.Y + second.Y) / 2
	local bottom = blocker.Position.Y - blocker.Size.Y / 2
	local top = blocker.Position.Y + blocker.Size.Y / 2
	local overlapsWalkingHeight = bottom <= routeY + 5 and top >= routeY
	return overlapsLength and coversWidth and overlapsWalkingHeight
end

function WorldRouteValidator.validate(root: Instance): Report
	local errors: { string } = {}
	local blockedFaceId: string? = nil
	local blockedRouteId: string? = nil
	local pairCounts: { [string]: number } = {}
	local blockedPairs: { [string]: BlockedRoute } = {}
	local availableByFace: { [string]: number } = {}
	local routes = kindInstances(root, "MandatoryRoute")
	local pads: { BasePart } = {}
	for _, instance in ipairs(kindInstances(root, "TrapPad")) do
		if instance:IsA("BasePart") then
			table.insert(pads, instance)
		end
	end
	local forbidden: { BasePart } = {}
	local blockers: { BasePart } = {}
	for _, descendant in ipairs(root:GetDescendants()) do
		if
			descendant:IsA("BasePart")
			and descendant:GetAttribute("ForbiddenTrapSurface") == true
		then
			table.insert(forbidden, descendant)
		end
		if
			descendant:IsA("BasePart")
			and descendant:GetAttribute("BlocksMandatoryRoute") == true
		then
			table.insert(blockers, descendant)
		end
	end

	local trapTopologySafe = true
	for _, pad in ipairs(pads) do
		local padId = tostring(pad:GetAttribute("StableId"))
		if
			pad:GetAttribute("ForbiddenTrapSurface") == true
			or CollectionService:HasTag(pad, "ForbiddenTrapSurface")
		then
			trapTopologySafe = false
			table.insert(errors, `TRAP_PAD_FORBIDDEN_SURFACE:{padId}`)
		end
		for _, surface in ipairs(forbidden) do
			if surface ~= pad and overlapsForbidden(pad, surface) then
				trapTopologySafe = false
				table.insert(
					errors,
					`TRAP_PAD_EXCLUSION_VIOLATION:{padId}:{tostring(
						surface:GetAttribute("StableId")
					)}`
				)
			end
		end
	end

	for _, route in ipairs(routes) do
		local routeId = tostring(route:GetAttribute("StableId"))
		local sectorId = tostring(route:GetAttribute("SectorId"))
		local faceId = tostring(route:GetAttribute("FaceId"))
		local pairKey = `{sectorId}|{faceId}`
		pairCounts[pairKey] = (pairCounts[pairKey] or 0) + 1
		local waypoints = routeWaypoints(route)
		local routeBlocked = false
		if #waypoints < 3 or route:GetAttribute("WaypointCount") ~= #waypoints then
			table.insert(errors, `MANDATORY_ROUTE_WAYPOINTS_INVALID:{routeId}`)
		end
		for index = 1, #waypoints - 1 do
			local first = waypoints[index].Position
			local second = waypoints[index + 1].Position
			for _, blocker in ipairs(blockers) do
				if blocksSegment(blocker, first, second) then
					routeBlocked = true
					break
				end
			end
			for _, pad in ipairs(pads) do
				if pointSegmentDistance(pad.Position, first, second) <= padRadius(pad) + 5 then
					trapTopologySafe = false
					table.insert(
						errors,
						`TRAP_PAD_ROUTE_OVERLAP:{tostring(pad:GetAttribute("StableId"))}:{routeId}`
					)
				end
			end
		end
		if routeBlocked then
			blockedPairs[pairKey] = { routeId = routeId, sectorId = sectorId, faceId = faceId }
		else
			availableByFace[faceId] = (availableByFace[faceId] or 0) + 1
		end
	end

	for _, face in ipairs(Config.Faces) do
		if (availableByFace[face.Id] or 0) == 0 then
			for _, sector in ipairs(Config.Sectors) do
				local blocked = blockedPairs[`{sector.Id}|{face.Id}`]
				if blocked then
					blockedFaceId = blocked.faceId
					blockedRouteId = blocked.routeId
					table.insert(
						errors,
						`ALTAR_FACE_BLOCKED:sector={blocked.sectorId}:face={blocked.faceId}`
					)
					break
				end
			end
		end
	end

	local mandatoryRoutePairs = 0
	for _, sector in ipairs(Config.Sectors) do
		for _, face in ipairs(Config.Faces) do
			local key = `{sector.Id}|{face.Id}`
			local count = pairCounts[key] or 0
			if count ~= 1 then
				table.insert(errors, `MANDATORY_ROUTE_PAIR_COUNT:{sector.Id}:{face.Id}:{count}`)
			else
				mandatoryRoutePairs += 1
			end
		end
	end
	if #routes ~= 16 then
		table.insert(errors, `MANDATORY_ROUTE_COUNT:{#routes}`)
	end

	table.sort(errors)
	return {
		mandatoryRoutePairs = mandatoryRoutePairs,
		legalTrapLayouts = if trapTopologySafe then 2 ^ #pads else 0,
		blockedFaceId = blockedFaceId,
		blockedRouteId = blockedRouteId,
		errors = errors,
	}
end

return table.freeze(WorldRouteValidator)
