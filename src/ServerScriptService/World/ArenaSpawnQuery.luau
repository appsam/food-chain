--!strict

local ArenaValidator = require(script.Parent.ArenaValidator)
local WorldConfig = require(script.Parent.WorldConfig)

export type Anchor = { id: string, direction: Vector3, lastUsedTick: number, walkable: boolean }

local ArenaSpawnQuery = {}

function ArenaSpawnQuery.anchors(root: Instance): { Anchor }
	local report = ArenaValidator.validate(root)
	if #report.errors > 0 then
		error(`ARENA_RESPAWN_METADATA_INVALID:{table.concat(report.errors, "|")}`)
	end
	local anchors: { Anchor } = {}
	for _, descendant in root:GetDescendants() do
		if
			descendant:IsA("BasePart")
			and descendant:GetAttribute("SpatialKind") == "ArenaSpawn"
		then
			local id = descendant:GetAttribute("DirectionId")
			if type(id) == "string" then
				local offset = descendant.Position - WorldConfig.Arena.Center
				table.insert(anchors, {
					id = id,
					direction = Vector3.new(offset.X, 0, offset.Z).Unit,
					lastUsedTick = -math.huge,
					walkable = true,
				})
			end
		end
	end
	table.sort(anchors, function(left, right)
		return left.id < right.id
	end)
	if #anchors ~= 12 then
		error("ARENA_RESPAWN_ANCHOR_COUNT")
	end
	return anchors
end

return table.freeze(ArenaSpawnQuery)
