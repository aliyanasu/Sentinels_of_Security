--!strict
--[[
	Zipline (LocalScript, StarterPlayerScripts > SoSClient > Zipline)

	One-way ziplines built by tools/ForestBuilder.luau: an invisible box tagged
	"SoSZip" by the top post, with attributes From (the top of the rope) and To
	(the bottom). Walk into it and you hang from a handle and slide down the
	rope, speeding up (your body is moved each frame, not anchored, so the
	server and other players see the ride), then drop off at the bottom with a little push forward.
	The one in the forest runs from the ledge outside the cliff's high door
	down to Breezy on the first terrace of Cliffside.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer

local TOP_SPEED = 42 -- studs a second
local ACCEL = 30
local HANG = 3.2 -- how far below the rope your body hangs

local riding = false

local function ride(pad: BasePart)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local a = pad:GetAttribute("From")
	local b = pad:GetAttribute("To")
	if typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" then
		return
	end
	riding = true
	local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Unit
	local handle = Instance.new("Part")
	handle.Name = "ZipHandle"
	handle.Size = Vector3.new(2.4, 0.4, 0.4)
	handle.Color = Color3.fromRGB(255, 214, 140)
	handle.Material = Enum.Material.Neon
	handle.Anchored = true
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Parent = workspace
	local len = (b - a).Magnitude
	local d, speed = 0, 8
	while d < len and root.Parent do
		local dt = RunService.Heartbeat:Wait()
		speed = math.min(TOP_SPEED, speed + ACCEL * dt)
		d = math.min(len, d + speed * dt)
		local p = a:Lerp(b, d / len)
		local body = p - Vector3.new(0, HANG, 0)
		root.CFrame = CFrame.lookAt(body, body + flat)
		root.AssemblyLinearVelocity = (b - a).Unit * speed
		handle.CFrame = CFrame.lookAt(p, p + flat) * CFrame.Angles(0, math.rad(90), 0)
	end
	handle:Destroy()
	root.AssemblyLinearVelocity = flat * 16
	task.wait(1.5)
	riding = false
end

RunService.Heartbeat:Connect(function()
	if riding then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	for _, pad in CollectionService:GetTagged("SoSZip") do
		if pad:IsA("BasePart") and pad:IsDescendantOf(workspace) then
			local o = pad.CFrame:PointToObjectSpace(root.Position)
			local h = pad.Size / 2
			if math.abs(o.X) <= h.X and math.abs(o.Y) <= h.Y and math.abs(o.Z) <= h.Z then
				task.spawn(ride, pad)
				break
			end
		end
	end
end)
