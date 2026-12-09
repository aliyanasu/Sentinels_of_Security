--!strict
--[[
	VaultWorld (ModuleScript, ServerScriptService > SoSServer > VaultWorld)

	Builds a simple greybox Data Vault in the Workspace when the game starts, and
	makes it react to the attack waves: the attacker drone fires a beam, the shield
	flickers, a segment breaks when a wave gets in, and capsules float away when
	they are stolen.

	Everything is made in code, so there is nothing to place by hand. To move the
	vault, put an anchored Part named "VaultSpot" in the Workspace where you want it
	(the vault faces the same way as the part's front), or change VAULT_POSITION in
	Config. Swap these parts for your own models later: keep the part names, or
	update the names used below.

	The server changes these parts, and Roblox copies the changes to the player.
	The plan uses 1 player per server, so everyone sees the same vault.
]]

local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Config = require(script.Parent.Config)

local VaultWorld = {}

local SHIELD_COLOR = Color3.fromRGB(80, 200, 255)
local BROKEN_COLOR = Color3.fromRGB(90, 25, 25)
local CAPSULE_COLOR = Color3.fromRGB(90, 255, 200)
local WAVE_COLORS = {
	Color3.fromRGB(255, 220, 70), -- Wave 1: dictionary
	Color3.fromRGB(255, 140, 40), -- Wave 2: rules
	Color3.fromRGB(255, 50, 50), -- Wave 3: brute force
}

local model: Model? = nil
local parts: { [string]: any } = {}
local segments: { BasePart } = {}
local capsules: { BasePart } = {}
local capsuleHome: { CFrame } = {}
local origin = CFrame.new()

local function tween(instance: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?)
	local t = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad), goal)
	t:Play()
	return t
end

local function part(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = collide == true
	p.CanTouch = false
	p.CastShadow = collide == true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.Metal
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

-- Where the vault stands: a "VaultSpot" part, or Config.VAULT_POSITION dropped onto the ground.
local function findOrigin(): CFrame
	local spot = workspace:FindFirstChild("VaultSpot")
	if spot and spot:IsA("BasePart") then
		spot.Transparency = 1
		spot.CanCollide = false
		local look = spot.CFrame.LookVector
		local base = spot.Position - Vector3.new(0, spot.Size.Y / 2, 0)
		return CFrame.lookAt(base, base + Vector3.new(look.X, 0, look.Z))
	end
	local pos: Vector3 = (Config :: any).VAULT_POSITION or Vector3.new(0, 0, -40)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {}
	local hit = workspace:Raycast(pos + Vector3.new(0, 200, 0), Vector3.new(0, -400, 0), params)
	local ground = if hit then hit.Position else pos
	-- Face the default spawn point at (0, 0, 0).
	local toward = Vector3.new(0, ground.Y, 0)
	if (toward - ground).Magnitude < 1 then
		toward = ground + Vector3.new(0, 0, 1)
	end
	return CFrame.lookAt(ground, toward)
end

function VaultWorld.build()
	if model then
		return
	end
	origin = findOrigin()
	local m = Instance.new("Model")
	m.Name = "SoSVault"
	model = m

	-- origin's LookVector points at the player (object-space -Z), so +z here means "toward the front".
	local function at(x: number, y: number, z: number): CFrame
		return origin * CFrame.new(x, y, -z)
	end

	part("Pad", Vector3.new(22, 1, 22), at(0, 0.5, 0), Color3.fromRGB(45, 50, 60), Enum.Material.DiamondPlate, true)
	parts.Body = part("Body", Vector3.new(10, 11, 7), at(0, 6.5, -2), Color3.fromRGB(70, 78, 92), Enum.Material.Metal, true)
	parts.Door = part("Door", Vector3.new(6, 7, 0.6), at(0, 5, 1.8), Color3.fromRGB(150, 160, 175), Enum.Material.Metal, true)
	parts.Dial = part("Dial", Vector3.new(0.5, 2.4, 2.4), at(0, 5.5, 2.3) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(60, 65, 75))
	parts.Dial.Shape = Enum.PartType.Cylinder

	-- The three shield segments (vault health), above the door.
	for i = 1, 3 do
		local s = part(`Segment{i}`, Vector3.new(2.8, 0.9, 0.4), at((i - 2) * 3.1, 10.2, 1.6), SHIELD_COLOR, Enum.Material.Neon)
		table.insert(segments, s)
	end

	-- The shield bubble the attacks hit.
	local shield = part("Shield", Vector3.new(20, 20, 20), at(0, 6, -1), SHIELD_COLOR, Enum.Material.ForceField)
	shield.Shape = Enum.PartType.Ball
	shield.Transparency = 0.35
	parts.Shield = shield

	-- Ten Data Capsules on a shelf in front of the vault.
	part("Shelf", Vector3.new(11, 0.6, 1.6), at(0, 1.3, 5), Color3.fromRGB(55, 60, 70), Enum.Material.Metal, true)
	for i = 1, 10 do
		local cf = at((i - 5.5) * 1.05, 2.3, 5) * CFrame.Angles(0, 0, math.rad(90))
		local c = part(`Capsule{i}`, Vector3.new(1.4, 0.7, 0.7), cf, CAPSULE_COLOR, Enum.Material.Neon)
		c.Shape = Enum.PartType.Cylinder
		table.insert(capsules, c)
		table.insert(capsuleHome, cf)
	end

	-- The attacker drone, hovering in front and above.
	local drone = part("AttackerDrone", Vector3.new(2.5, 2.5, 2.5), at(0, 16, 22), Color3.fromRGB(40, 10, 10), Enum.Material.Neon)
	drone.Shape = Enum.PartType.Ball
	drone.Transparency = 1
	parts.Drone = drone

	local from = Instance.new("Attachment")
	from.Parent = drone
	local impact = Instance.new("Attachment")
	impact.Name = "Impact"
	impact.Parent = shield
	impact.WorldCFrame = at(0, 7, 9)

	local beam = Instance.new("Beam")
	beam.Attachment0 = from
	beam.Attachment1 = impact
	beam.Width0 = 1.2
	beam.Width1 = 0.4
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Enabled = false
	beam.Parent = drone
	parts.Beam = beam

	local sparks = Instance.new("ParticleEmitter")
	sparks.Rate = 0
	sparks.Lifetime = NumberRange.new(0.3, 0.7)
	sparks.Speed = NumberRange.new(8, 18)
	sparks.SpreadAngle = Vector2.new(70, 70)
	sparks.Size = NumberSequence.new(0.4, 0)
	sparks.LightEmission = 1
	sparks.Parent = impact
	parts.Sparks = sparks

	local light = Instance.new("PointLight")
	light.Range = 24
	light.Brightness = 2
	light.Color = SHIELD_COLOR
	light.Parent = parts.Body
	parts.Light = light

	-- Status sign above the vault.
	local sign = Instance.new("BillboardGui")
	sign.Size = UDim2.fromOffset(320, 70)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 8, 0)
	sign.AlwaysOnTop = false
	sign.Adornee = parts.Body
	sign.Parent = parts.Body
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.Text = "DATA VAULT"
	label.Parent = sign
	parts.Sign = label

	-- Where the camera watches the waves from (the client reads this).
	local cam = part("CameraSpot", Vector3.new(1, 1, 1), CFrame.lookAt((at(9, 9, 26)).Position, (at(0, 6, 0)).Position), Color3.new(), nil)
	cam.Transparency = 1
	parts.CameraSpot = cam

	m.PrimaryPart = parts.Body
	m.Parent = workspace
end

function VaultWorld.setStatus(text: string, color: Color3?)
	if parts.Sign then
		parts.Sign.Text = text
		parts.Sign.TextColor3 = color or Color3.new(1, 1, 1)
	end
end

--- Back to a full, intact vault: before each new attempt.
function VaultWorld.reset()
	if not model then
		return
	end
	for _, s in segments do
		s.Color = SHIELD_COLOR
		s.Material = Enum.Material.Neon
		s.Transparency = 0
	end
	for i, c in capsules do
		c.CFrame = capsuleHome[i]
		c.Transparency = 0
		c.Color = CAPSULE_COLOR
	end
	parts.Shield.Transparency = 0.35
	parts.Shield.Color = SHIELD_COLOR
	parts.Door.CFrame = origin * CFrame.new(0, 5, -1.8)
	parts.Beam.Enabled = false
	parts.Drone.Transparency = 1
	parts.Light.Color = SHIELD_COLOR
	parts.Light.Brightness = 2
	VaultWorld.setStatus("DATA VAULT · LOCKING")
end

--- A wave starts: the drone appears and fires at the shield.
function VaultWorld.attackStart(wave: number)
	if not model then
		return
	end
	local color = WAVE_COLORS[wave] or WAVE_COLORS[3]
	parts.Drone.Color = color
	tween(parts.Drone, 0.4, { Transparency = 0 })
	parts.Beam.Color = ColorSequence.new(color)
	parts.Beam.Enabled = true
	parts.Sparks.Color = ColorSequence.new(color)
	parts.Sparks.Rate = 40 + wave * 40
	VaultWorld.setStatus(`WAVE {wave} INCOMING`, color)
	-- The shield flickers while it is hit.
	task.spawn(function()
		while parts.Beam.Enabled do
			parts.Shield.Transparency = 0.2 + math.random() * 0.3
			task.wait(0.08)
		end
	end)
end

--- A wave ends. `segmentsLeft` and `capsulesKept` are the totals after this wave.
function VaultWorld.attackEnd(wave: number, survived: boolean, segmentsLeft: number, capsulesKept: number)
	if not model then
		return
	end
	parts.Beam.Enabled = false
	parts.Sparks.Rate = 0
	tween(parts.Drone, 0.4, { Transparency = 1 })
	parts.Shield.Transparency = 0.35 + (3 - segmentsLeft) * 0.2

	if survived then
		VaultWorld.setStatus(`WAVE {wave} BLOCKED`, Color3.fromRGB(110, 230, 150))
		parts.Light.Color = SHIELD_COLOR
		return
	end

	VaultWorld.setStatus(`WAVE {wave} GOT IN`, Color3.fromRGB(255, 90, 90))
	-- Break the next segment, right to left.
	local broken = segments[segmentsLeft + 1]
	if broken then
		broken.Color = BROKEN_COLOR
		broken.Material = Enum.Material.CorrodedMetal
	end
	parts.Light.Color = Color3.fromRGB(255, 60, 60)
	task.spawn(function()
		for _ = 1, 3 do
			parts.Light.Brightness = 5
			task.wait(0.15)
			parts.Light.Brightness = 1
			task.wait(0.15)
		end
		parts.Light.Brightness = 2
	end)
	VaultWorld.setCapsules(capsulesKept)
end

--- Float away every capsule beyond `kept`, from the right end of the shelf.
function VaultWorld.setCapsules(kept: number)
	for i = #capsules, kept + 1, -1 do
		local c = capsules[i]
		if c.Transparency < 1 then
			c.Color = Color3.fromRGB(255, 80, 80)
			tween(c, 1.2, { CFrame = c.CFrame + Vector3.new(0, 10, 0), Transparency = 1 })
			task.wait(0.12)
		end
	end
end

function VaultWorld.outcome(kind: string, capsulesKept: number)
	if not model then
		return
	end
	VaultWorld.setCapsules(capsulesKept)
	if kind == "secured" then
		VaultWorld.setStatus("VAULT SECURED", Color3.fromRGB(110, 230, 150))
		parts.Light.Color = Color3.fromRGB(110, 230, 150)
		parts.Light.Brightness = 4
		tween(parts.Shield, 0.6, { Color = Color3.fromRGB(110, 230, 150), Transparency = 0.1 })
	elseif kind == "damaged" then
		VaultWorld.setStatus("VAULT DAMAGED", Color3.fromRGB(255, 180, 60))
		parts.Light.Color = Color3.fromRGB(255, 180, 60)
	else
		VaultWorld.setStatus("VAULT BREACHED", Color3.fromRGB(255, 70, 70))
		parts.Light.Color = Color3.fromRGB(255, 40, 40)
		tween(parts.Shield, 0.4, { Transparency = 1 })
		-- The door swings open.
		local door = parts.Door :: BasePart
		local hinge = door.CFrame * CFrame.new(-door.Size.X / 2, 0, 0)
		local open = hinge * CFrame.Angles(0, math.rad(-100), 0) * CFrame.new(door.Size.X / 2, 0, 0)
		tween(door, 1.2, { CFrame = open }, Enum.EasingStyle.Back)
		local boom = Instance.new("Explosion")
		boom.BlastPressure = 0
		boom.BlastRadius = 0
		boom.DestroyJointRadiusPercent = 0
		boom.Position = door.Position + door.CFrame.LookVector * 2
		boom.Parent = workspace
		Debris:AddItem(boom, 3)
	end
end

return VaultWorld
