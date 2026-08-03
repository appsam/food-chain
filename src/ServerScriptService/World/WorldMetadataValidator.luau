--!strict

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.WorldConfig)

export type Counts = {
	ownedRoots: number,
	sectors: number,
	sockets: number,
	altarFaces: number,
	trapPads: number,
	spawnDirections: number,
	corridors: number,
	lobby: number,
	staging: number,
	killPlane: number,
}
export type Report = {
	counts: Counts,
	socketsPerSector: { [string]: number },
	tagsPresent: boolean,
	attributesPresent: boolean,
	errors: { string },
}

local WorldMetadataValidator = {}

local REQUIRED_TAGS = table.freeze({
	Sector = "CollectionSector",
	PickupSocket = "PickupSocket",
	AltarFace = "AltarFace",
	TrapPad = "TrapPad",
	MandatoryRoute = "MandatoryRoute",
	ArenaSpawn = "ArenaSpawn",
	ArenaProjection = "ArenaProjection",
	ArenaCorridor = "ArenaCorridor",
	LineOfSightBlocker = "LineOfSightBlocker",
	Lobby = "Lobby",
	Staging = "TransitionStaging",
	KillPlane = "KillPlane",
})

local REQUIRED_ATTRIBUTES = table.freeze({
	Sector = table.freeze({ "SectorId" }),
	PickupSocket = table.freeze({ "SectorId", "SocketIndex" }),
	AltarFace = table.freeze({ "FaceIndex" }),
	TrapPad = table.freeze({ "TrapPadIndex", "ForbiddenTrapSurface" }),
	MandatoryRoute = table.freeze({ "SectorId", "FaceId", "WaypointCount" }),
	ArenaSpawn = table.freeze({ "DirectionId", "DirectionIndex", "Radius" }),
	ArenaProjection = table.freeze({ "DirectionId", "DirectionIndex", "Radius", "SafeRadius" }),
	ArenaCorridor = table.freeze({ "DirectionId", "MinimumRadius", "MaximumRadius" }),
})

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function allInstances(root: Instance): { Instance }
	local instances = { root }
	for _, descendant in ipairs(root:GetDescendants()) do
		table.insert(instances, descendant)
	end
	return instances
end

local function geometryFinite(part: BasePart): boolean
	local position = part.Position
	local size = part.Size
	return finite(position.X)
		and finite(position.Y)
		and finite(position.Z)
		and finite(size.X)
		and finite(size.Y)
		and finite(size.Z)
		and size.X > 0
		and size.Y > 0
		and size.Z > 0
end

local function ownedRootCount(): number
	local count = 0
	for _, child in ipairs(Workspace:GetChildren()) do
		if
			child:GetAttribute("OwnedBy") == Config.OwnedBy
			and CollectionService:HasTag(child, "FoodChainWorldRoot")
		then
			count += 1
		end
	end
	return count
end

function WorldMetadataValidator.validate(root: Instance): Report
	local errors: { string } = {}
	local counts: Counts = {
		ownedRoots = ownedRootCount(),
		sectors = 0,
		sockets = 0,
		altarFaces = 0,
		trapPads = 0,
		spawnDirections = 0,
		corridors = 0,
		lobby = 0,
		staging = 0,
		killPlane = 0,
	}
	local socketsPerSector: { [string]: number } = { NORTH = 0, EAST = 0, SOUTH = 0, WEST = 0 }
	local stableIds: { [string]: boolean } = {}
	local tagsPresent = true
	local attributesPresent = true
	for _, instance in ipairs(allInstances(root)) do
		local stableId = instance:GetAttribute("StableId")
		if type(stableId) ~= "string" or stableId == "" then
			table.insert(errors, `STABLE_ID_MISSING:{instance:GetFullName()}`)
			attributesPresent = false
		elseif stableIds[stableId] then
			table.insert(errors, `DUPLICATE_STABLE_ID:{stableId}`)
		else
			stableIds[stableId] = true
		end
		if instance:GetAttribute("WorldVersion") ~= Config.Version then
			table.insert(errors, `INSTANCE_WORLD_VERSION_INVALID:{tostring(stableId)}`)
			attributesPresent = false
		end
		if instance:IsA("BasePart") and not geometryFinite(instance) then
			table.insert(errors, `GEOMETRY_NOT_FINITE:{tostring(stableId)}`)
		end

		local kind = instance:GetAttribute("SpatialKind")
		if type(kind) == "string" then
			local requiredTag = REQUIRED_TAGS[kind]
			if requiredTag and not CollectionService:HasTag(instance, requiredTag) then
				table.insert(errors, `REQUIRED_TAG_MISSING:{stableId}:{requiredTag}`)
				tagsPresent = false
			end
			local requiredAttributes = REQUIRED_ATTRIBUTES[kind]
			if requiredAttributes then
				for _, name in ipairs(requiredAttributes) do
					if instance:GetAttribute(name) == nil then
						table.insert(errors, `REQUIRED_ATTRIBUTE_MISSING:{stableId}:{name}`)
						attributesPresent = false
					end
				end
			end
			if kind == "Sector" then
				counts.sectors += 1
			elseif kind == "PickupSocket" then
				counts.sockets += 1
				local sectorId = instance:GetAttribute("SectorId")
				if type(sectorId) == "string" and socketsPerSector[sectorId] ~= nil then
					socketsPerSector[sectorId] += 1
				else
					table.insert(errors, `SOCKET_SECTOR_INVALID:{tostring(stableId)}`)
				end
			elseif kind == "AltarFace" then
				counts.altarFaces += 1
			elseif kind == "TrapPad" then
				counts.trapPads += 1
			elseif kind == "ArenaSpawn" then
				counts.spawnDirections += 1
			elseif kind == "ArenaCorridor" then
				counts.corridors += 1
			elseif kind == "Lobby" then
				counts.lobby += 1
			elseif kind == "Staging" then
				counts.staging += 1
			elseif kind == "KillPlane" then
				counts.killPlane += 1
			end
		end
	end

	if root.Name ~= Config.RootName or root:GetAttribute("OwnedBy") ~= Config.OwnedBy then
		table.insert(errors, "WORLD_ROOT_IDENTITY_INVALID")
	end
	if not CollectionService:HasTag(root, "FoodChainWorldRoot") then
		table.insert(errors, "WORLD_ROOT_TAG_MISSING")
		tagsPresent = false
	end
	local expectedCounts = {
		ownedRoots = 1,
		sectors = 4,
		sockets = 72,
		altarFaces = 4,
		trapPads = 12,
		spawnDirections = 12,
		corridors = 12,
		lobby = 1,
		staging = 1,
		killPlane = 1,
	}
	for name, expected in pairs(expectedCounts) do
		if counts[name] ~= expected then
			table.insert(errors, `WORLD_COUNT_INVALID:{name}:{counts[name]}:{expected}`)
		end
	end
	for sectorId, socketCount in pairs(socketsPerSector) do
		if socketCount ~= 18 then
			table.insert(errors, `SECTOR_SOCKET_COUNT_INVALID:{sectorId}:{socketCount}`)
		end
	end

	return {
		counts = counts,
		socketsPerSector = socketsPerSector,
		tagsPresent = tagsPresent,
		attributesPresent = attributesPresent,
		errors = errors,
	}
end

return table.freeze(WorldMetadataValidator)
