--!strict

local Support = require(script.Parent.TestSupport)

type CameraSettings = {
	CameraMode: EnumItem,
	CameraMinZoomDistance: number,
	CameraMaxZoomDistance: number,
}
type CameraController = {
	enforce: (CameraSettings, Camera) -> (),
	normalizeYaw: (number) -> number,
	yawFromCamera: (Camera) -> number,
}

local function load(): CameraController
	local loaded = require(Support.controller("CameraController"))
	if
		type(loaded) ~= "table"
		or type(loaded.enforce) ~= "function"
		or type(loaded.normalizeYaw) ~= "function"
		or type(loaded.yawFromCamera) ~= "function"
	then
		error("TODO6_CAMERA_CONTROLLER_EXPORT_INVALID")
	end
	local controller: CameraController = loaded
	return controller
end

local function playerSettings(): CameraSettings
	return {
		CameraMode = Enum.CameraMode.LockFirstPerson,
		CameraMinZoomDistance = 0,
		CameraMaxZoomDistance = 0.5,
	}
end

return {
	{
		name = "classic-camera-exact-zoom-and-fov-survive-repeated-tampering",
		class = "failure",
		run = function(_seed: number): unknown
			local controller = load()
			local currentPlayer = playerSettings()
			local camera = Instance.new("Camera")
			for _, attempt in ipairs({
				{ min = 0, max = 0.5, fov = 15 },
				{ min = 18, max = 400, fov = 120 },
				{ min = 0.25, max = 12, fov = 1 },
			}) do
				currentPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
				currentPlayer.CameraMinZoomDistance = attempt.min
				currentPlayer.CameraMaxZoomDistance = attempt.max
				camera.FieldOfView = attempt.fov
				controller.enforce(currentPlayer, camera)
				Support.equal(currentPlayer.CameraMode, Enum.CameraMode.Classic, "camera mode")
				Support.equal(currentPlayer.CameraMinZoomDistance, 12, "minimum zoom")
				Support.equal(currentPlayer.CameraMaxZoomDistance, 18, "maximum zoom")
				Support.equal(camera.FieldOfView, 70, "field of view")
			end
			camera:Destroy()
			return { attempts = 3, zoom = { 12, 18 }, fieldOfView = 70 }
		end,
	},
	{
		name = "camera-forward-yaw-is-normalized",
		class = "happy",
		run = function(_seed: number): unknown
			local controller = load()
			local camera = Instance.new("Camera")
			local samples = {
				{ look = Vector3.new(0, 0, -1), expected = 0 },
				{ look = Vector3.new(-1, 0, 0), expected = math.pi / 2 },
				{ look = Vector3.new(1, 0, 0), expected = -math.pi / 2 },
			}
			for _, sample in samples do
				camera.CFrame = CFrame.lookAt(Vector3.zero, sample.look)
				local yaw = controller.yawFromCamera(camera)
				Support.expect(yaw >= -math.pi and yaw <= math.pi, "yaw range")
				Support.expect(math.abs(yaw - sample.expected) < 0.000001, "yaw direction")
			end
			for _, raw in ipairs({ -9 * math.pi, -math.pi, 0, math.pi, 11 * math.pi }) do
				local normalized = controller.normalizeYaw(raw)
				Support.expect(normalized >= -math.pi and normalized <= math.pi, "normalized range")
			end
			camera:Destroy()
			return { sampleCount = 8, minimum = -math.pi, maximum = math.pi }
		end,
	},
	{
		name = "camera-controller-exposes-no-target-lock-authority",
		class = "failure",
		run = function(_seed: number): unknown
			local controller = load()
			for exported in pairs(controller) do
				for _, forbidden in ipairs({ "target", "lock", "homing", "aimAssist" }) do
					Support.expect(exported ~= forbidden, `forbidden export:{forbidden}`)
				end
			end
			return { forbiddenExports = 4 }
		end,
	},
}
