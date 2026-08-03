--!strict

type ValidationReport = { ok: boolean, errors: { string } }
type Validator = { validate: (Instance) -> ValidationReport }

local WorldGeometryProbe = {}

local function byId(root: Instance, stableId: string): BasePart
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant:GetAttribute("StableId") == stableId then
			return descendant
		end
	end
	error(`GEOMETRY_PROBE_ID_MISSING:{stableId}`)
end

local function probe(root: Instance, padId: string, targetId: string): string
	local pad = byId(root, padId)
	local target = byId(root, targetId)
	local localPoint = target.CFrame:PointToObjectSpace(pad.Position)
	local dx = pad.Position.X - target.Position.X
	local dz = pad.Position.Z - target.Position.Z
	local worldDistance = math.sqrt(dx * dx + dz * dz)
	return string.format(
		"%s>%s world=%.3f local=(%.3f,%.3f,%.3f) size=(%.3f,%.3f,%.3f)",
		padId,
		targetId,
		worldDistance,
		localPoint.X,
		localPoint.Y,
		localPoint.Z,
		target.Size.X,
		target.Size.Y,
		target.Size.Z
	)
end

function WorldGeometryProbe.run(root: Instance, validator: Validator): unknown
	local observations = {
		probe(root, "TRAP-PAD-02", "A02"),
		probe(root, "TRAP-PAD-01", "ALTAR-BEACON"),
		probe(root, "TRAP-PAD-01", "WALKWAY-EAST"),
	}
	local report = validator.validate(root)
	if not report.ok then
		error(
			`TRAP_EXCLUSION_PLANE_REGRESSION:{table.concat(observations, "|")}:errors={table.concat(
				report.errors,
				"|"
			)}`
		)
	end
	return { observations = observations }
end

return table.freeze(WorldGeometryProbe)
