--!strict
--[[
	VaultWorld (ModuleScript, ServerScriptService > SoSServer > VaultWorld)

	Builds the Data Vault in the Workspace when the game starts, and makes it react
	to the hunt and the attack waves: capsules slot into their glowing holders as
	the player brings them home, the attacker drone fires a beam, the shield
	flickers, a shield stone breaks when a wave gets in, and capsules float away
	when they are stolen.

	The Vault is a round stone drum with a glowing gold ring (design doc, "Shapes").
	It stands on top of Vault Hill: the Planet module tells it where. Everything is
	made in code, so there is nothing to place by hand. Swap these parts for your
	own models later: keep the part names, or update the names used below.

	The server changes these parts, and Roblox copies the changes to the player.
	The plan uses 1 player per server, so everyone sees the same vault.
]]

local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Config = require(script.Parent.Config)

local VaultWorld = {}

local SHIELD_COLOR = Color3.fromRGB(126, 196, 210) -- dusty teal
local BROKEN_COLOR = Color3.fromRGB(96, 70, 72)
local CAPSULE_COLOR = Color3.fromRGB(240, 206, 120) -- soft gold, like the capsules on the planet
local EMPTY_COLOR = Color3.fromRGB(150, 144, 136)
local STONE = Color3.fromRGB(170, 162, 150) -- warm grey
local STONE_DARK = Color3.fromRGB(138, 130, 122)
local GOLD = Color3.fromRGB(232, 198, 120)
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
local placed = 0 -- capsules slotted in during the hunt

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
	p.Material = material or Enum.Material.SmoothPlastic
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

--- Builds the vault. `at` is where it stands (its base), facing the way the player arrives.
--- Without it, the vault stands at a "VaultSpot" part or Config.VAULT_POSITION, as before.
function VaultWorld.build(at: CFrame?)
	if model then
		return
	end
	origin = at or findOrigin()
	local m = Instance.new("Model")
	m.Name = "SoSVault"
	-- Always send the whole vault to the player, so the wave camera can find it from anywhere.
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	model = m

	-- origin's LookVector points at the player (object-space -Z), so +z here means "toward the front".
	local function at(x: number, y: number, z: number): CFrame
		return origin * CFrame.new(x, y, -z)
	end

	local upright = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's axis to point up

	-- A round stone plinth, and the drum on top of it.
	local pad = part("Pad", Vector3.new(1.2, 30, 30), at(0, 0, 0) * upright, STONE_DARK, nil, true)
	pad.Shape = Enum.PartType.Cylinder
	parts.Body = part("Body", Vector3.new(11, 13, 13), at(0, 6, -1) * upright, STONE, nil, true)
	parts.Body.Shape = Enum.PartType.Cylinder
	local cap = part("Cap", Vector3.new(1.6, 14, 14), at(0, 12, -1) * upright, STONE_DARK, nil, true)
	cap.Shape = Enum.PartType.Cylinder
	local dome = part("Dome", Vector3.new(9, 9, 9), at(0, 12.4, -1), STONE, nil, true)
	dome.Shape = Enum.PartType.Ball
	-- The glowing gold ring around the drum.
	local ring = part("Ring", Vector3.new(0.9, 13.6, 13.6), at(0, 9, -1) * upright, GOLD, Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	parts.Ring = ring
	parts.Door = part("Door", Vector3.new(5, 7, 0.8), at(0, 4.6, 5.6), STONE_DARK, nil, true)
	parts.Dial = part("Dial", Vector3.new(0.5, 2.4, 2.4), at(0, 5, 6.1) * CFrame.Angles(0, math.rad(90), 0), GOLD)
	parts.Dial.Shape = Enum.PartType.Cylinder

	-- The three shield stones (vault health), above the door.
	for i = 1, 3 do
		local s = part(`Segment{i}`, Vector3.new(1.6, 1.6, 1.6), at((i - 2) * 2.6, 10.6, 5.9), SHIELD_COLOR, Enum.Material.Neon)
		s.Shape = Enum.PartType.Ball
		table.insert(segments, s)
	end

	-- The shield bubble the attacks hit.
	local shield = part("Shield", Vector3.new(24, 24, 24), at(0, 7, -1), SHIELD_COLOR, Enum.Material.ForceField)
	shield.Shape = Enum.PartType.Ball
	shield.Transparency = 1 -- the shield only shows once the vault is locked
	parts.Shield = shield

	-- Ten capsule holders in an arc in front of the vault. They start empty and
	-- light up as the player brings each capsule home.
	for i = 1, 10 do
		local a = math.rad(-58 + (i - 1) * (116 / 9))
		local x, z = math.sin(a) * 10, -1 + math.cos(a) * 10
		local post = part(`Holder{i}`, Vector3.new(1.6, 1.4, 1.4), at(x, 0.8, z) * upright, STONE_DARK, nil, true)
		post.Shape = Enum.PartType.Cylinder
		local cf = at(x, 2.4, z) * upright
		local c = part(`Capsule{i}`, Vector3.new(1.6, 0.9, 0.9), cf, CAPSULE_COLOR, Enum.Material.Neon)
		c.Shape = Enum.PartType.Cylinder
		table.insert(capsules, c)
		table.insert(capsuleHome, cf)
	end
	parts.Shelf = capsules[1]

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
	sign.StudsOffsetWorldSpace = Vector3.new(0, 13, 0)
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
	local cam = part("CameraSpot", Vector3.new(1, 1, 1), CFrame.lookAt((at(11, 11, 30)).Position, (at(0, 6, 0)).Position), Color3.new(), nil)
	cam.Transparency = 1
	parts.CameraSpot = cam

	m.PrimaryPart = parts.Body
	m.Parent = workspace
	VaultWorld.setPlaced(0)
end

local function showCapsules(n: number)
	for i, c in capsules do
		c.CFrame = capsuleHome[i]
		if i <= n then
			c.Color = CAPSULE_COLOR
			c.Material = Enum.Material.Neon
			c.Transparency = 0
		else
			-- An empty holder: a faint ghost of the capsule that belongs there.
			c.Color = EMPTY_COLOR
			c.Material = Enum.Material.SmoothPlastic
			c.Transparency = 0.75
		end
	end
end

--- The hunt: `n` capsules are home. New ones pop into their holders with a little bounce.
function VaultWorld.setPlaced(n: number)
	if not model then
		return
	end
	local before = placed
	placed = math.clamp(n, 0, #capsules)
	showCapsules(placed)
	for i = before + 1, placed do
		local c = capsules[i]
		c.CFrame = capsuleHome[i] + Vector3.new(0, 4, 0)
		tween(c, 0.5, { CFrame = capsuleHome[i] }, Enum.EasingStyle.Bounce)
	end
	local glow = 0.6 + 1.4 * (placed / math.max(1, #capsules))
	parts.Light.Color = GOLD
	parts.Light.Brightness = glow
	if placed >= #capsules then
		VaultWorld.setStatus("DATA VAULT · READY", Color3.fromRGB(240, 220, 160))
	else
		VaultWorld.setStatus(`DATA VAULT · {placed} / {#capsules}`, Color3.fromRGB(240, 236, 220))
	end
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
	-- A new lock attempt starts with every capsule home (the re-hunt comes in a later stage).
	placed = #capsules
	showCapsules(placed)
	parts.Shield.Transparency = 0.35
	parts.Shield.Color = SHIELD_COLOR
	parts.Door.CFrame = origin * CFrame.new(0, 4.6, -5.6)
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
