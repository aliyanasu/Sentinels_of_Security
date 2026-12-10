--!strict
--[[
	ForestService (Script, ServerScriptService > SoSServer > ForestService)

	The rules of the forest built by tools/ForestBuilder.luau:

	  Checkpoints          Short mossy altars with a gem; pads tagged "SoSCheckpoint"
	                       (attribute Area). Walking past one lights its gem.
	                       (Hanging lanterns are only decoration.)
	  Doors                Pads tagged "SoSDoor" (attribute Target = a marker in
	                       SoSPlanet.Markers). Walking in fades the screen and
	                       moves the player to the marker.
	  Glitch Goo           The player's device notices a dip in the goo and tells
	                       the server ("goo"). Each player has 3 immunity charges
	                       (shown as shields). A dip uses one and puts the player
	                       back where they last stood. When none are left the
	                       player is beamed to the nearest lit checkpoint, keeps every
	                       capsule, and the shields fill up again.
	  Moving platforms   Parts tagged "SoSMover" (attributes Offset = Vector3,
	                     Period = seconds) glide back and forth from where they
	                     were built. They move by physics, so they carry players.
	  The goo stays at full level. It drains only when the Vault is secured
	  (VaultService sets the planet's "GooDrained" attribute).

	ForestEvent (server -> client): (kind, payload)
	  "charges"    number of shields left
	  "lit"        { area }                 a checkpoint was reached
	  "fade"       nil                      a door: fade the screen out
	  "arrive"     { cframe, dark, area? }  moved through a door or beamed back
	  "beam"       { cframe, area }         no shields left: beamed to a checkpoint
	  "note"       { text }                 a short message (ChallengeService)
	  "knock"      { velocity }             bumped by a Batling (ChallengeService)
	ForestEvent (client -> server): "goo"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local Tuning = require(Shared:WaitForChild("Tuning"))

local CHARGES = Tuning.GOO_CHARGES or 3
local DOOR_COOLDOWN = 2
local GOO_COOLDOWN = 1
local START_AREA = "Landing Ledge"

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local ForestEvent = Instance.new("RemoteEvent")
ForestEvent.Name = "ForestEvent"
ForestEvent.Parent = remotes

type PlayerState = {
	lit: { [string]: boolean },
	lastDoorAt: number,
	lastGooAt: number,
	busy: boolean,
}

local states: { [Player]: PlayerState } = {}

local function stateOf(player: Player): PlayerState
	local s = states[player]
	if not s then
		s = { lit = { [START_AREA] = true }, lastDoorAt = 0, lastGooAt = 0, busy = false }
		states[player] = s
	end
	return s
end

local function planet(): Model?
	return workspace:FindFirstChild("SoSPlanet") :: Model?
end

local function inside(pad: BasePart, pos: Vector3): boolean
	local p = pad.CFrame:PointToObjectSpace(pos)
	local h = pad.Size / 2
	return math.abs(p.X) <= h.X and math.abs(p.Y) <= h.Y + 1 and math.abs(p.Z) <= h.Z
end

-- Is this spot inside one of the dark interiors (attribute Dark = true)?
local function isDark(pos: Vector3): boolean
	local p = planet()
	local interiors = p and p:FindFirstChild("Secret Interiors")
	if not interiors then
		return false
	end
	for _, room in interiors:GetChildren() do
		if room:IsA("Model") and room:GetAttribute("Dark") == true then
			local cf, size = room:GetBoundingBox()
			local q = cf:PointToObjectSpace(pos)
			if math.abs(q.X) <= size.X / 2 and math.abs(q.Y) <= size.Y / 2 and math.abs(q.Z) <= size.Z / 2 then
				return true
			end
		end
	end
	return false
end

local function moveTo(player: Player, cf: CFrame)
	local character = player.Character
	if character then
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			root.AssemblyLinearVelocity = Vector3.zero
		end
		character:PivotTo(cf)
	end
end

local function padStand(pad: BasePart): CFrame
	-- The pad sits 4 studs above the ground; stand on the ground, facing out.
	local pos = pad.Position - Vector3.new(0, 1, 0)
	return CFrame.lookAt(pos, pos + Vector3.new(pad.CFrame.LookVector.X, 0, pad.CFrame.LookVector.Z + 1e-3))
end

local GEM_LIT = Color3.fromRGB(170, 236, 226)
local GEM_DIM = Color3.fromRGB(92, 104, 112)

-- Light (or dim) a checkpoint altar's gem.
local function light(pad: BasePart, on: boolean)
	local m = pad.Parent
	local gem = m and m:FindFirstChild("CheckpointGem")
	if not gem then
		return
	end
	local parts = gem:GetDescendants()
	table.insert(parts, gem)
	for _, d in parts do
		if d:IsA("BasePart") then
			d.Material = if on then Enum.Material.Neon else Enum.Material.Glass
			d.Color = if on then GEM_LIT else GEM_DIM
		elseif d:IsA("PointLight") or d:IsA("ParticleEmitter") then
			d.Enabled = on
		end
	end
end

local function useDoor(player: Player, pad: BasePart, s: PlayerState)
	local target = pad:GetAttribute("Target")
	local p = planet()
	local markers = p and p:FindFirstChild("Markers")
	local marker = markers and type(target) == "string" and markers:FindFirstChild(target)
	if not (marker and marker:IsA("BasePart")) then
		warn("[ForestService] Door target not found:", target)
		return
	end
	s.busy = true
	ForestEvent:FireClient(player, "fade")
	task.wait(0.35)
	moveTo(player, marker.CFrame)
	ForestEvent:FireClient(player, "arrive", { cframe = marker.CFrame, dark = isDark(marker.Position) })
	s.lastDoorAt = os.clock()
	s.busy = false
end

local function nearestLit(player: Player, s: PlayerState, from: Vector3): (CFrame?, string?)
	local best, bestD, bestArea = nil, math.huge, nil
	for _, pad in CollectionService:GetTagged("SoSCheckpoint") do
		if pad:IsA("BasePart") and pad:IsDescendantOf(workspace) then
			local area = pad:GetAttribute("Area")
			if type(area) == "string" and s.lit[area] then
				local d = (pad.Position - from).Magnitude
				if d < bestD then
					best, bestD, bestArea = padStand(pad), d, area
				end
			end
		end
	end
	if not best then
		local p = planet()
		local spawn = p and p:FindFirstChild("Markers") and (p :: any).Markers:FindFirstChild("Spawn")
		if spawn and spawn:IsA("BasePart") then
			return spawn.CFrame, START_AREA
		end
	end
	return best, bestArea
end

ForestEvent.OnServerEvent:Connect(function(player: Player, kind: unknown)
	if kind ~= "goo" then
		return
	end
	local s = stateOf(player)
	local t = os.clock()
	if t - s.lastGooAt < GOO_COOLDOWN or s.busy then
		return
	end
	s.lastGooAt = t
	if planet() and (planet() :: Model):GetAttribute("GooDrained") then
		return
	end
	local charges = (player:GetAttribute("Charges") :: number?) or CHARGES
	charges -= 1
	if charges > 0 then
		player:SetAttribute("Charges", charges)
		ForestEvent:FireClient(player, "charges", charges)
		return
	end
	-- Out of shields: beamed to the nearest lit checkpoint, capsules kept.
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local from = if root then root.Position else Vector3.zero
	local cf, area = nearestLit(player, s, from)
	player:SetAttribute("Charges", CHARGES)
	if cf then
		s.busy = true
		ForestEvent:FireClient(player, "fade")
		task.wait(0.35)
		moveTo(player, cf)
		ForestEvent:FireClient(player, "beam", { cframe = cf, area = area, dark = isDark(cf.Position) })
		s.busy = false
	end
	ForestEvent:FireClient(player, "charges", CHARGES)
end)

Players.PlayerAdded:Connect(function(player)
	player:SetAttribute("Charges", CHARGES)
	stateOf(player)
end)
for _, player in Players:GetPlayers() do
	player:SetAttribute("Charges", CHARGES)
	stateOf(player)
end
Players.PlayerRemoving:Connect(function(player)
	states[player] = nil
end)

-- The start checkpoint is always lit.
for _, pad in CollectionService:GetTagged("SoSCheckpoint") do
	if pad:IsA("BasePart") and pad:IsDescendantOf(workspace) and pad:GetAttribute("Area") == START_AREA then
		light(pad, true)
	end
end

-- Checkpoints and doors: checked a few times a second.
local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local pads = CollectionService:GetTagged("SoSCheckpoint")
	local doors = CollectionService:GetTagged("SoSDoor")
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local s = states[player]
		if root and s and not s.busy then
			local pos = root.Position
			for _, pad in pads do
				if pad:IsA("BasePart") and pad:IsDescendantOf(workspace) then
					local area = pad:GetAttribute("Area")
					if type(area) == "string" and not s.lit[area] and inside(pad, pos) then
						s.lit[area] = true
						light(pad, true)
						ForestEvent:FireClient(player, "lit", { area = area })
					end
				end
			end
			if os.clock() - s.lastDoorAt > DOOR_COOLDOWN then
				for _, pad in doors do
					if pad:IsA("BasePart") and pad:IsDescendantOf(workspace) and inside(pad, pos) then
						task.spawn(useDoor, player, pad, s)
						break
					end
				end
			end
		end
	end
end)

-- Moving stone platforms -------------------------------------------------------

type Mover = { align: AlignPosition, base: Vector3, offset: Vector3, period: number }
local movers: { Mover } = {}

local function addMover(p: Instance)
	if not p:IsA("BasePart") or not p:IsDescendantOf(workspace) then
		return
	end
	local offset = p:GetAttribute("Offset")
	local period = p:GetAttribute("Period")
	if typeof(offset) ~= "Vector3" then
		return
	end
	local a0 = Instance.new("Attachment")
	a0.Parent = p
	local align = Instance.new("AlignPosition")
	align.Mode = Enum.PositionAlignmentMode.OneAttachment
	align.Attachment0 = a0
	align.MaxForce = 1e8
	align.MaxVelocity = 1e4
	align.Responsiveness = 60
	align.Position = p.Position
	align.Parent = p
	local turn = Instance.new("AlignOrientation")
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = a0
	turn.RigidityEnabled = true
	turn.CFrame = p.CFrame.Rotation
	turn.Parent = p
	table.insert(movers, { align = align, base = p.Position, offset = offset, period = if type(period) == "number" then period else 6 })
	p.Anchored = false
	p:SetNetworkOwner(nil)
end

for _, p in CollectionService:GetTagged("SoSMover") do
	addMover(p)
end
CollectionService:GetInstanceAddedSignal("SoSMover"):Connect(addMover)

RunService.Heartbeat:Connect(function()
	local t = os.clock()
	for _, m in movers do
		local k = 0.5 - 0.5 * math.cos(2 * math.pi * t / m.period)
		m.align.Position = m.base + m.offset * k
	end
end)

-- The goo drains only when the Vault is secured.
local function watchDrain(p: Instance)
	p:GetAttributeChangedSignal("GooDrained"):Connect(function()
		if not p:GetAttribute("GooDrained") then
			return
		end
		for _, g in CollectionService:GetTagged("SoSGoo") do
			if g:IsA("BasePart") then
				TweenService:Create(g, TweenInfo.new(8, Enum.EasingStyle.Sine), {
					CFrame = g.CFrame - Vector3.new(0, g.Size.Y + 4, 0),
					Transparency = 1,
				}):Play()
			end
		end
	end)
end
local p0 = planet()
if p0 then
	watchDrain(p0)
end
workspace.ChildAdded:Connect(function(c)
	if c.Name == "SoSPlanet" then
		watchDrain(c)
	end
end)
