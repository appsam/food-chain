--!strict

local connections: { RBXScriptConnection } = {}

type CameraSettings = {
	CameraMode: EnumItem,
	CameraMinZoomDistance: number,
	CameraMaxZoomDistance: number,
}

local function enforce(player: CameraSettings, camera: Camera)
	player.CameraMode = Enum.CameraMode.Classic
	player.CameraMinZoomDistance = 12
	player.CameraMaxZoomDistance = 18
	camera.FieldOfView = 70
end

local function normalizeYaw(yaw: number): number
	local normalized = (yaw + math.pi) % (2 * math.pi) - math.pi
	return if normalized == -math.pi and yaw > 0 then math.pi else normalized
end

local function yawFromCamera(camera: Camera): number
	local look = camera.CFrame.LookVector
	return normalizeYaw(math.atan2(-look.X, -look.Z))
end

local function stop()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
end

local function start(player: Player, camera: Camera)
	stop()
	enforce(player, camera)
	local function restore()
		enforce(player, camera)
	end
	table.insert(connections, player:GetPropertyChangedSignal("CameraMode"):Connect(restore))
	table.insert(
		connections,
		player:GetPropertyChangedSignal("CameraMinZoomDistance"):Connect(restore)
	)
	table.insert(
		connections,
		player:GetPropertyChangedSignal("CameraMaxZoomDistance"):Connect(restore)
	)
	table.insert(connections, camera:GetPropertyChangedSignal("FieldOfView"):Connect(restore))
end

return table.freeze({
	enforce = enforce,
	normalizeYaw = normalizeYaw,
	yawFromCamera = yawFromCamera,
	start = start,
	stop = stop,
})
