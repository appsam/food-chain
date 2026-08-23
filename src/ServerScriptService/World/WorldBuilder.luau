--!strict

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local ArenaWorldBuilder = require(script.Parent.ArenaWorldBuilder)
local CollectionWorldBuilder = require(script.Parent.CollectionWorldBuilder)
local Config = require(script.Parent.WorldConfig)
local PresentationWorldBuilder = require(script.Parent.PresentationWorldBuilder)
local WorldFingerprint = require(script.Parent.WorldFingerprint)
local WorldParts = require(script.Parent.WorldParts)

local WorldBuilder = {}

local function buildCandidate(): Model
	local root = Instance.new("Model")
	root.Name = Config.RootName
	WorldParts.mark(root, {
		stableId = "FOOD-CHAIN-WORLD",
		spatialKind = "WorldRoot",
		tags = { "FoodChainWorldRoot" },
		attributes = {
			OwnedBy = Config.OwnedBy,
			BuildState = "Complete",
		},
	})
	CollectionWorldBuilder.build(root)
	ArenaWorldBuilder.build(root)
	PresentationWorldBuilder.build(root)
	root:SetAttribute("TopologyFingerprint", WorldFingerprint.compute(root))
	return root
end

function WorldBuilder.rebuild(): Instance
	local candidate = buildCandidate()
	local previous: { Instance } = {}
	for _, child in ipairs(Workspace:GetChildren()) do
		local owned = child:GetAttribute("OwnedBy") == Config.OwnedBy
			and CollectionService:HasTag(child, "FoodChainWorldRoot")
		if child.Name == Config.RootName and not owned then
			candidate:Destroy()
			error("WORLD_ROOT_OWNERSHIP_CONFLICT")
		end
		if owned then
			table.insert(previous, child)
		end
	end
	candidate.Parent = Workspace
	for _, root in ipairs(previous) do
		root:Destroy()
	end
	return candidate
end

return table.freeze(WorldBuilder)
