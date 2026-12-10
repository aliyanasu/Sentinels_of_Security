--!strict
--[[
	HuntService (Script, ServerScriptService > SoSServer > HuntService)

	Phase 1, the Hunt, on the SERVER:
	  1. Builds the planet (Planet) and the 10 Data Capsules at their spots.
	  2. When the player presses "Start the hunt", puts them at the Landing Meadow
	     with every capsule back in place and 0 of 10 found.
	  3. Picks a capsule up when the player gets close to it (unless a challenge
	     still holds it back: see CapsuleGate). It then follows the
	     player as a little floating orb (drawn by HuntHUD on the player's device).
	  4. Near the Vault, every carried capsule slots in at once.
	  5. When all 10 are home, tells the player's screen to offer the lock screen.
	     VaultService only opens the vault once the player's "CapsulesCollected"
	     attribute is 10, so the lock cannot be skipped.

	The server decides what was picked up from where the player actually is, so a
	player can't claim a capsule from across the planet.

	Player attributes (the screen reads them):
	  CapsulesFound      picked up so far (carried + home)
	  CapsulesCarried    following the player, not yet in the Vault
	  CapsulesCollected  slotted into the Vault (VaultService checks this one)

	HuntEvent kinds, server -> client:
	  "started"   {}                                   the hunt (re)started
	  "picked"    { index, found, carried, position }  a capsule was picked up
	  "slotted"   { count, placed }                    carried capsules went into the Vault
	  "waiting"   { placed }                           at the Vault with nothing to slot in
	  "allHome"   {}                                   all 10 are home: the vault can be locked

	The plan uses 1 player per server. With more, the capsules are shared: whoever
	reaches one first picks it up.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(script.Parent.Config)
local Planet = require(script.Parent.Planet)
local VaultWorld = require(script.Parent.VaultWorld)
local Gate = require(script.Parent.CapsuleGate)
local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local PlanetInfo = require(Shared:WaitForChild("PlanetInfo"))

local TOTAL = PlanetInfo.CAPSULES_TOTAL
local PICKUP_RADIUS: number = (Config :: any).CAPSULE_PICKUP_RADIUS or 7
local SLOT_RADIUS: number = (Config :: any).VAULT_SLOT_RADIUS or 20
local CHECK_EVERY = 0.1 -- seconds between distance checks

local layout = Planet.build()
VaultWorld.build(layout.vault)

---------------------------------------------------------------------------
-- Remotes (added to the folder VaultService makes)
---------------------------------------------------------------------------

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")

local StartHunt = Instance.new("RemoteFunction")
StartHunt.Name = "StartHunt"
StartHunt.Parent = remotes

local HuntEvent = Instance.new("RemoteEvent")
HuntEvent.Name = "HuntEvent"
HuntEvent.Parent = remotes

---------------------------------------------------------------------------
-- The capsules
---------------------------------------------------------------------------

local CAPSULE_GOLD = Color3.fromRGB(240, 206, 120)
local CAPSULE_CREAM = Color3.fromRGB(246, 238, 220)

local capsuleFolder = Instance.new("Model")
capsuleFolder.Name = "SoSCapsules"
capsuleFolder.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
capsuleFolder.Parent = workspace

local capsuleModels: { Model } = {}

local function piece(model: Model, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, transparency: number?): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = transparency or 0
	p.Parent = model
	return p
end

local function buildCapsule(index: number, pos: Vector3): Model
	local m = Instance.new("Model")
	m.Name = `Capsule{index}`
	local home = CFrame.new(pos)
	local upright = CFrame.Angles(0, 0, math.rad(90))
	-- A soft, rounded capsule: a short cylinder with ball ends and a glowing gold band.
	local body = piece(m, Enum.PartType.Cylinder, Vector3.new(2.2, 1.6, 1.6), home * upright, CAPSULE_CREAM, Enum.Material.SmoothPlastic)
	body.Name = "Body"
	body.PivotOffset = upright:Inverse() -- so the model's pivot is the capsule's centre, standing up
	piece(m, Enum.PartType.Ball, Vector3.one * 1.6, home + Vector3.new(0, 1.1, 0), CAPSULE_GOLD, Enum.Material.Neon)
	piece(m, Enum.PartType.Ball, Vector3.one * 1.6, home - Vector3.new(0, 1.1, 0), CAPSULE_GOLD, Enum.Material.Neon)
	piece(m, Enum.PartType.Cylinder, Vector3.new(0.5, 1.75, 1.75), home * upright, CAPSULE_GOLD, Enum.Material.Neon)

	local glow = Instance.new("PointLight")
	glow.Color = CAPSULE_GOLD
	glow.Range = 14
	glow.Brightness = 1.4
	glow.Parent = body

	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(CAPSULE_GOLD)
	sparkle.LightEmission = 0.8
	sparkle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) })
	sparkle.Lifetime = NumberRange.new(0.8, 1.6)
	sparkle.Rate = 6
	sparkle.Speed = NumberRange.new(1, 2.5)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Parent = body

	if Config.CAPSULE_BEACONS ~= false then
		-- A faint column of light, to spot the capsule from across the planet.
		local beam = piece(m, Enum.PartType.Cylinder, Vector3.new(220, 1.2, 1.2), (home + Vector3.new(0, 112, 0)) * upright, CAPSULE_GOLD, Enum.Material.Neon, 0.82)
		beam.Name = "Beacon"
	end

	m.PrimaryPart = body
	m:SetAttribute("Index", index)
	m:SetAttribute("Home", home)
	m:SetAttribute("CapsuleName", PlanetInfo.CAPSULES[index].name)
	m.Parent = capsuleFolder
	return m
end

for i = 1, TOTAL do
	capsuleModels[i] = buildCapsule(i, layout.capsules[i])
end

local function setCapsuleShown(index: number, shown: boolean)
	local m = capsuleModels[index]
	if m then
		m.Parent = if shown then capsuleFolder else nil
	end
end

---------------------------------------------------------------------------
-- Per-player hunt state
---------------------------------------------------------------------------

type Hunt = {
	active: boolean,
	found: { [number]: boolean },
	carried: { number },
	placed: number,
	atVault: boolean,
}

local hunts: { [Player]: Hunt } = {}

local function countFound(h: Hunt): number
	local n = 0
	for _ in h.found do
		n += 1
	end
	return n
end

local function publish(player: Player, h: Hunt)
	player:SetAttribute("CapsulesFound", countFound(h))
	player:SetAttribute("CapsulesCarried", #h.carried)
	player:SetAttribute("CapsulesCollected", h.placed)
end

local function newHunt(): Hunt
	return { active = false, found = {}, carried = {}, placed = 0, atVault = false }
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local r = character and character:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function moveToSpawn(player: Player)
	local character = player.Character
	if character then
		character:PivotTo(layout.spawn + Vector3.new(0, 4, 0))
		local r = rootOf(player)
		if r then
			r.AssemblyLinearVelocity = Vector3.zero
		end
	end
end

local function pickUp(player: Player, h: Hunt, index: number)
	h.found[index] = true
	table.insert(h.carried, index)
	setCapsuleShown(index, false)
	publish(player, h)
	HuntEvent:FireClient(player, "picked", {
		index = index,
		found = countFound(h),
		carried = #h.carried,
		position = layout.capsules[index],
	})
end

local function slotIn(player: Player, h: Hunt)
	local count = #h.carried
	h.carried = {}
	h.placed = math.min(TOTAL, h.placed + count)
	publish(player, h)
	VaultWorld.setPlaced(h.placed)
	Planet.setHealth(h.placed)
	HuntEvent:FireClient(player, "slotted", { count = count, placed = h.placed })
	if h.placed >= TOTAL then
		h.active = false
		HuntEvent:FireClient(player, "allHome", {})
	end
end

local function check(player: Player, h: Hunt)
	local r = rootOf(player)
	if not r then
		return
	end
	local pos = r.Position
	for i = 1, TOTAL do
		if not h.found[i] and Gate.isOpen(player, i) and (pos - layout.capsules[i]).Magnitude <= PICKUP_RADIUS then
			pickUp(player, h, i)
		end
	end

	local toVault = (pos - layout.vault.Position).Magnitude
	if toVault <= SLOT_RADIUS then
		if #h.carried > 0 then
			slotIn(player, h)
		elseif not h.atVault and h.placed < TOTAL then
			HuntEvent:FireClient(player, "waiting", { placed = h.placed })
		end
		h.atVault = true
	elseif toVault > SLOT_RADIUS + 10 then
		h.atVault = false
	end
end

---------------------------------------------------------------------------
-- Remote handler. Never trust the client: it can only ask to (re)start.
---------------------------------------------------------------------------

local lastStart: { [Player]: number } = {}

StartHunt.OnServerInvoke = function(player: Player)
	local now = os.clock()
	if lastStart[player] and now - lastStart[player] < 1 then
		return { status = "busy" }
	end
	lastStart[player] = now

	local h = newHunt()
	h.active = true
	hunts[player] = h
	Gate.reset(player)
	for i = 1, TOTAL do
		setCapsuleShown(i, Gate.isShown(player, i))
	end
	publish(player, h)
	VaultWorld.setPlaced(0)
	Planet.setHealth(0)
	moveToSpawn(player)
	HuntEvent:FireClient(player, "started", {})
	-- With REQUIRE_ALL_CAPSULES off (for testing), the screen offers the lock straight away.
	return { status = "ok", total = TOTAL, canLockNow = Config.REQUIRE_ALL_CAPSULES == false }
end

-- A challenge (ChallengeService) let a held-back capsule go: show it if it is
-- still out there.
Gate.Opened.Event:Connect(function(player: Player, index: number)
	local h = hunts[player]
	if h and not h.found[index] then
		setCapsuleShown(index, true)
	end
end)

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------

-- Backup for the R6 setting: if the place still spawns R15 avatars, swap each new
-- avatar for an R6 one with the same look. (Game Settings > Avatar > R6 is better:
-- it skips this swap.)
local function forceR6(player: Player, character: Model)
	if not Config.FORCE_R6 then
		return
	end
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid or humanoid.RigType == Enum.HumanoidRigType.R6 then
		return
	end
	task.wait() -- let Roblox finish placing the avatar first
	if player.Character ~= character or not character.Parent then
		return
	end
	local ok, err = pcall(function()
		local description = humanoid:GetAppliedDescription()
		local r6 = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R6)
		r6.Name = player.Name
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local where = if root then root.CFrame else CFrame.new(0, 20, 0)
		r6:PivotTo(where)
		player.Character = r6
		r6.Parent = workspace
		character:Destroy()
	end)
	if not ok then
		warn("[SoS] Could not switch your avatar to R6 (" .. tostring(err) .. "). Set File > Game Settings > Avatar > Avatar Type to R6.")
	end
end

local function onPlayer(player: Player)
	-- Shift is the dash key, so turn off Roblox's Shift Lock for this game.
	player.DevEnableMouseLock = false
	player.CharacterAdded:Connect(function(character)
		forceR6(player, character)
	end)
	if player.Character then
		task.spawn(forceR6, player, player.Character)
	end
	hunts[player] = newHunt()
	publish(player, hunts[player])
end

Players.PlayerAdded:Connect(onPlayer)
for _, p in Players:GetPlayers() do
	onPlayer(p)
end

Players.PlayerRemoving:Connect(function(player)
	hunts[player] = nil
	lastStart[player] = nil
end)

local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < CHECK_EVERY then
		return
	end
	elapsed = 0
	for player, h in hunts do
		if h.active then
			check(player, h)
		end
	end
end)
