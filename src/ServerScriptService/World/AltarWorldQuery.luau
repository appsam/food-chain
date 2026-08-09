--!strict

local CollectionService = game:GetService("CollectionService")

local AltarWorldQuery = {}

function AltarWorldQuery.root(): Instance?
	local found: Instance? = nil
	for _, candidate in CollectionService:GetTagged("FoodChainWorldRoot") do
		if
			candidate:GetAttribute("SpatialKind") == "WorldRoot"
			and candidate:GetAttribute("StableId") == "FOOD-CHAIN-WORLD"
		then
			if found ~= nil then
				error("ALTAR_WORLD_ROOT_METADATA_DUPLICATE")
			end
			found = candidate
		end
	end
	return found
end

function AltarWorldQuery.face(root: Instance, faceIndex: number): BasePart?
	if faceIndex % 1 ~= 0 or faceIndex < 1 or faceIndex > 4 then
		return nil
	end
	local found: BasePart? = nil
	for _, candidate in CollectionService:GetTagged("AltarFace") do
		if
			candidate:IsA("BasePart")
			and candidate:IsDescendantOf(root)
			and candidate:GetAttribute("SpatialKind") == "AltarFace"
			and candidate:GetAttribute("FaceIndex") == faceIndex
			and type(candidate:GetAttribute("StableId")) == "string"
		then
			if found ~= nil then
				error(`ALTAR_FACE_METADATA_DUPLICATE:{faceIndex}`)
			end
			found = candidate
		end
	end
	return found
end

return table.freeze(AltarWorldQuery)
