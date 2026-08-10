--!strict

export type Binding = {
	schemaVersion: unknown,
	projectName: unknown,
	sourcesClean: unknown,
	commitSha: unknown,
	treeSha: unknown,
}

local function isLowerHex(value: string, length: number): boolean
	return #value == length and string.find(value, "[^0-9a-f]") == nil
end

local function parse(rawArgs: string, binding: Binding): boolean
	local parts = string.split(rawArgs, ":")
	local placeBytes = tonumber(parts[9])
	if
		#parts ~= 10
		or parts[1] ~= "todo13"
		or parts[2] ~= "round"
		or parts[3] ~= "failure"
		or (parts[5] ~= "" and parts[5] ~= "studio-forged-intents-and-transition-drop-recover")
		or not isLowerHex(parts[6], 40)
		or not isLowerHex(parts[7], 40)
		or not isLowerHex(parts[8], 64)
		or placeBytes == nil
		or placeBytes % 1 ~= 0
		or placeBytes <= 0
		or parts[10] ~= table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")
		or binding.schemaVersion ~= 2
		or binding.projectName ~= "FoodChain"
		or binding.sourcesClean ~= true
		or binding.commitSha ~= parts[6]
		or binding.treeSha ~= parts[7]
	then
		return false
	end
	return true
end

return table.freeze({ parse = parse })
