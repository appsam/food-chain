--!strict

local CollectionService = game:GetService("CollectionService")

local Config = require(script.Parent.WorldConfig)

export type AttributeValue = string | number | boolean
export type Metadata = {
	stableId: string,
	spatialKind: string,
	tags: { string },
	attributes: { [string]: AttributeValue }?,
}
export type PartSpec = {
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	metadata: Metadata,
	transparency: number?,
	canCollide: boolean?,
	canTouch: boolean?,
	canQuery: boolean?,
	castShadow: boolean?,
	shape: Enum.PartType?,
}

local WorldParts = {}

function WorldParts.mark(instance: Instance, metadata: Metadata)
	instance:SetAttribute("StableId", metadata.stableId)
	instance:SetAttribute("SpatialKind", metadata.spatialKind)
	instance:SetAttribute("WorldVersion", Config.Version)
	for name, value in pairs(metadata.attributes or {}) do
		instance:SetAttribute(name, value)
	end
	for _, tag in ipairs(metadata.tags) do
		CollectionService:AddTag(instance, tag)
	end
end

function WorldParts.createModel(parent: Instance, name: string, metadata: Metadata): Model
	local model = Instance.new("Model")
	model.Name = name
	WorldParts.mark(model, metadata)
	model.Parent = parent
	return model
end

function WorldParts.createPart(parent: Instance, spec: PartSpec): Part
	local part = Instance.new("Part")
	part.Name = spec.name
	part.Size = spec.size
	part.CFrame = spec.cframe
	part.Color = spec.color
	part.Material = spec.material
	part.Anchored = true
	part.CanCollide = if spec.canCollide == nil then true else spec.canCollide
	part.CanTouch = if spec.canTouch == nil then true else spec.canTouch
	part.CanQuery = if spec.canQuery == nil then true else spec.canQuery
	part.CastShadow = if spec.castShadow == nil then true else spec.castShadow
	part.Transparency = spec.transparency or 0
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if spec.shape then
		part.Shape = spec.shape
	end
	WorldParts.mark(part, spec.metadata)
	part.Parent = parent
	return part
end

return table.freeze(WorldParts)
