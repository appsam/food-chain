--!strict

local CollectionService = game:GetService("CollectionService")

local WorldFingerprint = {}

local function numberText(value: number): string
	if value == 0 then
		return "0.0000"
	end
	return string.format("%.4f", value)
end

local function attributeText(value: unknown): string
	if type(value) == "number" then
		return `n:{numberText(value)}`
	elseif type(value) == "string" then
		return `s:{value}`
	elseif type(value) == "boolean" then
		return if value then "b:true" else "b:false"
	end
	return `u:{typeof(value)}`
end

local function relativePath(root: Instance, instance: Instance): string
	local names: { string } = {}
	local current: Instance? = instance
	while current and current ~= root do
		table.insert(names, 1, current.Name)
		current = current.Parent
	end
	table.insert(names, 1, root.Name)
	return table.concat(names, "/")
end

local function metadataText(instance: Instance): string
	local fragments: { string } = {}
	local attributes = instance:GetAttributes()
	local names: { string } = {}
	for name in pairs(attributes) do
		if name ~= "TopologyFingerprint" then
			table.insert(names, name)
		end
	end
	table.sort(names)
	for _, name in ipairs(names) do
		table.insert(fragments, `a:{name}={attributeText(attributes[name])}`)
	end
	local tags = CollectionService:GetTags(instance)
	table.sort(tags)
	for _, tag in ipairs(tags) do
		table.insert(fragments, `t:{tag}`)
	end
	return table.concat(fragments, ",")
end

local function partText(part: BasePart): string
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = part.CFrame:GetComponents()
	local size = part.Size
	local color = part.Color
	local shape = if part:IsA("Part") then part.Shape.Name else part.ClassName
	return table.concat({
		`p:{numberText(x)}:{numberText(y)}:{numberText(z)}`,
		`r:{numberText(r00)}:{numberText(r01)}:{numberText(r02)}:{numberText(r10)}:{numberText(r11)}:{numberText(
			r12
		)}:{numberText(r20)}:{numberText(r21)}:{numberText(r22)}`,
		`s:{numberText(size.X)}:{numberText(size.Y)}:{numberText(size.Z)}`,
		`c:{numberText(color.R)}:{numberText(color.G)}:{numberText(color.B)}`,
		`m:{part.Material.Name}`,
		`h:{shape}`,
		`o:{tostring(part.CanCollide)}:{tostring(part.CanTouch)}:{tostring(part.CanQuery)}:{numberText(
			part.Transparency
		)}`,
	}, ",")
end

local function hashText(value: string): string
	local hash = 5381
	for index = 1, #value do
		hash = (hash * 33 + string.byte(value, index)) % 4294967296
	end
	return string.format("%08x", hash)
end

function WorldFingerprint.compute(root: Instance): string
	local instances = { root }
	for _, descendant in ipairs(root:GetDescendants()) do
		table.insert(instances, descendant)
	end
	local records: { string } = {}
	for _, instance in ipairs(instances) do
		local record =
			`{relativePath(root, instance)}|{instance.ClassName}|{metadataText(instance)}`
		if instance:IsA("BasePart") then
			record ..= `|{partText(instance)}`
		end
		table.insert(records, record)
	end
	table.sort(records)
	local canonical = table.concat(records, "\n")
	return `v1-{hashText(canonical)}-{#instances}`
end

return table.freeze(WorldFingerprint)
