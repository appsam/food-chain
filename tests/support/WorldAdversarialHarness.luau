--!strict

type ValidationReport = {
	ok: boolean,
	fingerprint: string,
	blockedFaceId: string?,
	blockedRouteId: string?,
	errors: { string },
}
type ContractReport = { ok: boolean, errors: { string } }
type Validator = {
	validate: (Instance) -> ValidationReport,
	validateContract: (unknown) -> ContractReport,
}
type LegacyCaller = {
	validate: (Instance, { blockedRouteId: string? }?) -> ValidationReport,
}
type Builder = { rebuild: () -> Instance }

local WorldAdversarialHarness = {}

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function expectError(errors: { string }, expected: string)
	for _, message in ipairs(errors) do
		if message == expected then
			return
		end
	end
	error(`VALIDATOR_ERROR_MISSING: expected={expected} actual={table.concat(errors, "|")}`)
end

local function routeById(root: Instance, routeId: string): Instance
	for _, descendant in ipairs(root:GetDescendants()) do
		if
			descendant:GetAttribute("SpatialKind") == "MandatoryRoute"
			and descendant:GetAttribute("StableId") == routeId
		then
			return descendant
		end
	end
	error(`MANDATORY_ROUTE_FIXTURE_MISSING:{routeId}`)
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
		return (left:GetAttribute("WaypointIndex") :: number)
			< right:GetAttribute("WaypointIndex") :: number
	end)
	return waypoints
end

local function addRouteBlocker(
	root: Instance,
	width: number,
	stableId: string,
	segmentIndex: number
): BasePart
	local route = routeById(root, "R-NORTH-AF-NORTH")
	local waypoints = routeWaypoints(route)
	if #waypoints < 2 then
		error(`MANDATORY_ROUTE_FIXTURE_WAYPOINTS_INVALID:{#waypoints}`)
	end
	if segmentIndex < 1 or segmentIndex >= #waypoints then
		error(`MANDATORY_ROUTE_FIXTURE_SEGMENT_INVALID:{segmentIndex}`)
	end
	local first = waypoints[segmentIndex].Position
	local second = waypoints[segmentIndex + 1].Position
	local midpoint = first:Lerp(second, 0.5)
	local blockerPosition = Vector3.new(midpoint.X, 4, midpoint.Z)
	local lookAt = Vector3.new(second.X, blockerPosition.Y, second.Z)
	local blocker = Instance.new("Part")
	blocker.Name = stableId
	blocker.Size = Vector3.new(width, 8, 2)
	blocker.CFrame = CFrame.lookAt(blockerPosition, lookAt)
	blocker.Anchored = true
	blocker.CanCollide = true
	blocker.CanQuery = true
	blocker:SetAttribute("StableId", stableId)
	blocker:SetAttribute("SpatialKind", "RouteObstruction")
	blocker:SetAttribute("WorldVersion", root:GetAttribute("WorldVersion"))
	blocker:SetAttribute("BlocksMandatoryRoute", true)
	blocker:SetAttribute("ClaimedRouteId", "R-SPOOFED-UNKNOWN")
	blocker.Parent = root
	return blocker
end

local function rebindFixtureFingerprint(root: Instance, validator: Validator): ValidationReport
	local initial = validator.validate(root)
	root:SetAttribute("TopologyFingerprint", initial.fingerprint)
	return validator.validate(root)
end

function WorldAdversarialHarness.blockedMandatoryRoute(
	root: Instance,
	validator: Validator
): unknown
	local productionBefore = validator.validate(root)
	expectEqual(productionBefore.ok, true, "production world before route fixture")
	local legacyCaller = (validator :: unknown) :: LegacyCaller
	local callerClaim = legacyCaller.validate(root, {
		blockedRouteId = "R-NORTH-AF-NORTH",
	})
	if callerClaim.blockedFaceId ~= nil or callerClaim.blockedRouteId ~= nil then
		error(
			`CALLER_ROUTE_ID_FALSE_POSITIVE:route={tostring(callerClaim.blockedRouteId)}:face={tostring(
				callerClaim.blockedFaceId
			)}:errors={table.concat(callerClaim.errors, "|")}`
		)
	end
	expectEqual(callerClaim.ok, true, "caller route ID must be ignored")
	local unknownClaim = legacyCaller.validate(root, { blockedRouteId = "R-SPOOFED-UNKNOWN" })
	expectEqual(unknownClaim.ok, true, "unknown caller route ID must be ignored")

	local metadataOnly = root:Clone()
	local claim = Instance.new("Folder")
	claim.Name = "MetadataOnlyRouteClaim"
	claim:SetAttribute("StableId", "TEST-METADATA-ONLY-ROUTE-CLAIM")
	claim:SetAttribute("SpatialKind", "RouteClaim")
	claim:SetAttribute("WorldVersion", metadataOnly:GetAttribute("WorldVersion"))
	claim:SetAttribute("BlockedRouteId", "R-NORTH-AF-NORTH")
	claim:SetAttribute("BlocksMandatoryRoute", true)
	claim.Parent = metadataOnly
	local metadataOnlyReport = rebindFixtureFingerprint(metadataOnly, validator)
	metadataOnly:Destroy()
	expectEqual(metadataOnlyReport.ok, true, "metadata-only claim")

	local partialFixture = root:Clone()
	local alternativeBlocker =
		addRouteBlocker(partialFixture, 12, "TEST-ALTERNATIVE-ROUTE-BLOCKER", 1)
	local alternativeBlockerPosition = alternativeBlocker.Position
	local partialReport = rebindFixtureFingerprint(partialFixture, validator)
	partialFixture:Destroy()
	expectEqual(partialReport.ok, true, "blocked north approach leaves alternate routes")

	local blockedFixture = root:Clone()
	local fixtureFingerprintBefore = tostring(blockedFixture:GetAttribute("TopologyFingerprint"))
	local targetWaypoints = routeWaypoints(routeById(blockedFixture, "R-NORTH-AF-NORTH"))
	local blocker =
		addRouteBlocker(blockedFixture, 12, "TEST-FULL-ROUTE-BLOCKER", #targetWaypoints - 1)
	local blockerPath = blocker:GetFullName()
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = blocker.CFrame:GetComponents()
	local receipt = {
		instancePath = blockerPath,
		stableId = blocker:GetAttribute("StableId"),
		spatialKind = blocker:GetAttribute("SpatialKind"),
		blocksMandatoryRoute = blocker:GetAttribute("BlocksMandatoryRoute"),
		claimedRouteId = blocker:GetAttribute("ClaimedRouteId"),
		canCollide = blocker.CanCollide,
		size = { blocker.Size.X, blocker.Size.Y, blocker.Size.Z },
		cframe = { x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 },
	}
	local report = rebindFixtureFingerprint(blockedFixture, validator)
	local fixtureFingerprintAfter = report.fingerprint
	blockedFixture:Destroy()
	expectEqual(report.ok, false, "physically blocked route validation")
	expectEqual(report.blockedFaceId, "AF-NORTH", "blocked altar face")
	expectEqual(report.blockedRouteId, "R-NORTH-AF-NORTH", "blocked route")
	expectError(report.errors, "ALTAR_FACE_BLOCKED:sector=NORTH:face=AF-NORTH")

	local productionAfter = validator.validate(root)
	expectEqual(productionAfter.ok, true, "production world after route fixture")
	expectEqual(productionAfter.fingerprint, productionBefore.fingerprint, "production fingerprint")
	expectEqual(
		root:GetAttribute("TopologyFingerprint"),
		productionBefore.fingerprint,
		"production fingerprint attribute"
	)
	return {
		blockedFaceId = report.blockedFaceId,
		blockedRouteId = report.blockedRouteId,
		errors = report.errors,
		fixtureMutation = receipt,
		fixtureFingerprintBefore = fixtureFingerprintBefore,
		fixtureFingerprintAfter = fixtureFingerprintAfter,
		productionFingerprintBefore = productionBefore.fingerprint,
		productionFingerprintAfter = productionAfter.fingerprint,
		spoofedCallerIdsIgnored = true,
		metadataOnlyClaimIgnored = true,
		alternativeRoutesRemainedOpen = true,
		alternativeBlockerPosition = {
			alternativeBlockerPosition.X,
			alternativeBlockerPosition.Y,
			alternativeBlockerPosition.Z,
		},
		fixtureDestroyed = blocker.Parent == nil,
	}
end

function WorldAdversarialHarness.malformedContract(validator: Validator): unknown
	local report = validator.validateContract({
		worldVersion = 0 / 0,
		collectionSize = 0,
		sectorCount = 3,
		socketsPerSector = 17,
		altarFaceCount = 5,
		arenaDiameter = 239,
		startingSafeRadius = 119,
		spawnDirectionCount = 11,
		spawnRadius = math.huge,
		corridorMinimumRadius = 41,
		corridorMaximumRadius = 89,
		lateSafeRadius = 65,
		projectionMargin = 7,
		projectionRadius = 57,
	})
	expectEqual(report.ok, false, "malformed contract validation")
	expectError(report.errors, "WORLD_VERSION_INVALID")
	expectError(report.errors, "COLLECTION_SIZE_LOCK_VIOLATION")
	expectError(report.errors, "SPAWN_RADIUS_NOT_FINITE")
	return { rejected = true, errors = report.errors }
end

function WorldAdversarialHarness.duplicateSocketId(root: Instance, validator: Validator): unknown
	local clone = root:Clone()
	local sockets: { Instance } = {}
	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:GetAttribute("SpatialKind") == "PickupSocket" then
			table.insert(sockets, descendant)
		end
	end
	table.sort(sockets, function(left, right)
		return left.Name < right.Name
	end)
	if #sockets ~= 72 then
		clone:Destroy()
		error(`SOCKET_FIXTURE_COUNT_INVALID:{#sockets}`)
	end
	local duplicateId = sockets[1]:GetAttribute("StableId")
	sockets[2]:SetAttribute("StableId", duplicateId)
	local report = validator.validate(clone)
	clone:Destroy()
	expectEqual(report.ok, false, "duplicate ID validation")
	expectError(report.errors, `DUPLICATE_STABLE_ID:{tostring(duplicateId)}`)
	return { duplicateId = duplicateId, errors = report.errors }
end

function WorldAdversarialHarness.forbiddenTrapMetadata(
	root: Instance,
	validator: Validator
): unknown
	local clone = root:Clone()
	local trapPad: Instance? = nil
	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:GetAttribute("SpatialKind") == "TrapPad" then
			trapPad = descendant
			break
		end
	end
	if trapPad == nil then
		clone:Destroy()
		error("TRAP_PAD_FIXTURE_MISSING")
	end
	trapPad:SetAttribute("ForbiddenTrapSurface", true)
	local trapId = tostring(trapPad:GetAttribute("StableId"))
	local report = validator.validate(clone)
	clone:Destroy()
	expectEqual(report.ok, false, "forbidden trap metadata validation")
	expectError(report.errors, `TRAP_PAD_FORBIDDEN_SURFACE:{trapId}`)
	return { trapPadId = trapId, errors = report.errors }
end

function WorldAdversarialHarness.staleWorldVersion(root: Instance, validator: Validator): unknown
	local clone = root:Clone()
	clone:SetAttribute("WorldVersion", "food-chain-world-v0")
	local report = validator.validate(clone)
	clone:Destroy()
	expectEqual(report.ok, false, "stale world validation")
	expectError(report.errors, "INSTANCE_WORLD_VERSION_INVALID:FOOD-CHAIN-WORLD")
	expectError(report.errors, "WORLD_FINGERPRINT_ATTRIBUTE_STALE")
	return {
		staleVersion = "food-chain-world-v0",
		computedFingerprint = report.fingerprint,
		errors = report.errors,
	}
end

function WorldAdversarialHarness.unownedRootConflict(
	root: Instance,
	builder: Builder,
	validator: Validator
): unknown
	local blocker = Instance.new("Model")
	blocker.Name = "FoodChainWorld"
	blocker.Parent = workspace
	local rebuilt, message = pcall(builder.rebuild)
	blocker:Destroy()
	expectEqual(rebuilt, false, "unowned root conflict")
	if not string.find(tostring(message), "WORLD_ROOT_OWNERSHIP_CONFLICT", 1, true) then
		error(`OWNERSHIP_CONFLICT_ERROR_MISSING:{tostring(message)}`)
	end
	local report = validator.validate(root)
	expectEqual(report.ok, true, "owned root preserved after conflict")
	return {
		error = "WORLD_ROOT_OWNERSHIP_CONFLICT",
		ownedRootPreserved = true,
		fingerprint = report.fingerprint,
	}
end

return table.freeze(WorldAdversarialHarness)
