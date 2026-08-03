--!strict

local AltarWorldBuilder = require(script.Parent.AltarWorldBuilder)
local CollectionSectorBuilder = require(script.Parent.CollectionSectorBuilder)
local Config = require(script.Parent.WorldConfig)
local WorldParts = require(script.Parent.WorldParts)

local CollectionWorldBuilder = {}

local function buildBoundary(parent: Instance)
	local half = Config.Collection.Size / 2
	local definitions = {
		{ id = "NORTH", size = Vector3.new(520, 8, 4), position = Vector3.new(0, 4, -half) },
		{ id = "SOUTH", size = Vector3.new(520, 8, 4), position = Vector3.new(0, 4, half) },
		{ id = "EAST", size = Vector3.new(4, 8, 520), position = Vector3.new(half, 4, 0) },
		{ id = "WEST", size = Vector3.new(4, 8, 520), position = Vector3.new(-half, 4, 0) },
	}
	for _, definition in ipairs(definitions) do
		WorldParts.createPart(parent, {
			name = `Boundary{definition.id}`,
			size = definition.size,
			cframe = CFrame.new(definition.position),
			color = Config.Collection.BoundaryColor,
			material = Enum.Material.Concrete,
			metadata = {
				stableId = `BOUNDARY-{definition.id}`,
				spatialKind = "Boundary",
				tags = { "CollectionBoundary", "ForbiddenTrapSurface" },
				attributes = { ForbiddenTrapSurface = true },
			},
		})
	end
end

function CollectionWorldBuilder.build(root: Instance)
	local collection = WorldParts.createModel(root, "CollectionMap", {
		stableId = "COLLECTION-MAP",
		spatialKind = "CollectionMap",
		tags = { "CollectionMap" },
		attributes = { MapSize = Config.Collection.Size },
	})
	WorldParts.createPart(collection, {
		name = "CollectionFloor",
		size = Vector3.new(Config.Collection.Size, 2, Config.Collection.Size),
		cframe = CFrame.new(0, -1, 0),
		color = Config.Collection.FloorColor,
		material = Enum.Material.Concrete,
		metadata = {
			stableId = "COLLECTION-FLOOR",
			spatialKind = "CollectionFloor",
			tags = { "WalkableSurface" },
			attributes = { MapSize = Config.Collection.Size },
		},
	})
	buildBoundary(collection)
	CollectionSectorBuilder.build(collection)
	AltarWorldBuilder.build(collection)
end

return table.freeze(CollectionWorldBuilder)
