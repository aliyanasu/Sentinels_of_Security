--!strict
--[[
	ChallengeService (Script, ServerScriptService > SoSServer > ChallengeService)

	The capsule challenges that need more than a jump:
	  Fuzzling trade (capsule 4)  Shy Fuzzlings hug the capsule at their camp on the
	                              Mushroom Shelf. Talk to them, pick a Glowberry from
	                              the bush on The Canopy, bring it back and talk to
	                              them again: they trade.
	  The Peeper (capsule 9)      The Peeper waits in the Vault Clearing with the
	                              capsule. Talk to it and it starts hide-and-seek:
	                              find it at three hiding spots (press F when you do),
	                              then it puts the capsule back in the log.
	  Batlings                    Little bats swoop through the Root Tunnels by the
	                              side pocket. Bumping one knocks you back. They
	                              never hurt.
	Every creature has a soft idle: a breathing bob, a gentle sway and a small hop
	now and then. You talk to them with F (Dialogue.luau): the lines show in the
	box at the bottom of the screen, and the creature bounces and faces you.

	Uses markers from tools/ForestBuilder.luau (Capsule4, PeeperSpot1-3,
	Batling1-3) and the Canopy's GlowberryBush. CapsuleGate holds capsules 4 and 9
	back until these challenges open them.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Gate = require(script.Parent.CapsuleGate)
local Dialogue = require(script.Parent.Dialogue)

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local ForestEvent = remotes:WaitForChild("ForestEvent") :: RemoteEvent

local planet = workspace:WaitForChild("SoSPlanet", 30) :: Model?
if not planet then
	warn("[ChallengeService] No SoSPlanet: run the ForestBuilder first.")
	return
end
local markers = planet:WaitForChild("Markers") :: Instance

local rng = Random.new()

local function markerPos(name: string): Vector3?
	local m = markers:FindFirstChild(name)
	return if m and m:IsA("BasePart") then m.Position else nil
end

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

local function note(player: Player, text: string)
	ForestEvent:FireClient(player, "note", { text = text })
end

---------------------------------------------------------------------------
-- Creatures: idle animation, and talking through the dialogue box
---------------------------------------------------------------------------

type Creature = {
	model: Model,
	base: CFrame,
	phase: number,
	talkUntil: number,
	face: Vector3?,
	hopAt: number,
	hopStart: number,
	moveFrom: CFrame?,
	moveTo: CFrame?,
	moveStart: number,
	moveTime: number,
	bob: number,
}

local creatures: { Creature } = {}

local function addCreature(model: Model, bob: number?): Creature
	local c: Creature = {
		model = model,
		base = model:GetPivot(),
		phase = rng:NextNumber(0, 10),
		talkUntil = 0,
		face = nil,
		hopAt = os.clock() + rng:NextNumber(1, 5),
		hopStart = -10,
		moveFrom = nil,
		moveTo = nil,
		moveStart = 0,
		moveTime = 0.6,
		bob = bob or 0.12,
	}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	table.insert(creatures, c)
	return c
end

-- Hop the creature over to a new spot in a little arc.
local function moveCreature(c: Creature, to: CFrame, seconds: number?)
	c.moveFrom = c.base
	c.moveTo = to
	c.moveStart = os.clock()
	c.moveTime = seconds or 0.6
end

-- Talk to the player in the dialogue box. The creature bounces and faces them
-- until the box is closed, then onDone runs.
local function converse(player: Player, cs: { Creature }, speaker: Dialogue.Speaker, lines: { Dialogue.Line }, onDone: ((Player) -> ())?)
	local root = rootOf(player)
	for _, c in cs do
		c.talkUntil = math.huge
		c.face = root and root.Position
	end
	Dialogue.talk(player, speaker, lines, function(pl)
		for _, c in cs do
			c.talkUntil = 0
			c.face = nil
		end
		if onDone then
			onDone(pl)
		end
	end)
end

RunService.Heartbeat:Connect(function()
	local t = os.clock()
	for _, c in creatures do
		if c.moveTo and c.moveFrom then
			local k = math.clamp((t - c.moveStart) / c.moveTime, 0, 1)
			local arc = math.sin(k * math.pi) * 2.5
			c.base = c.moveFrom:Lerp(c.moveTo, k) + Vector3.new(0, arc, 0)
			if k >= 1 then
				c.base = c.moveTo
				c.moveTo = nil
				c.moveFrom = nil
			end
		end
		local talking = t < c.talkUntil
		local bob = math.sin((t + c.phase) * (if talking then 10 else 2.2)) * (if talking then c.bob * 1.6 else c.bob)
		if t > c.hopAt then
			c.hopAt = t + rng:NextNumber(3, 6)
			c.hopStart = t
		end
		local ht = t - c.hopStart
		local hop = if ht < 0.35 then math.sin(ht / 0.35 * math.pi) * 0.6 else 0
		local sway = math.sin((t + c.phase) * 1.3) * math.rad(6)
		local cf = c.base
		if c.face then
			local p = cf.Position
			local flat = Vector3.new(c.face.X - p.X, 0, c.face.Z - p.Z)
			if flat.Magnitude > 0.1 then
				cf = CFrame.lookAt(p, p + flat)
			end
		end
		c.model:PivotTo(cf * CFrame.new(0, bob + hop, 0) * CFrame.Angles(0, 0, sway))
	end
end)

local function ball(parent: Instance, size: number, cf: CFrame, color: Color3, name: string, neon: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * size
	p.CFrame = cf
	p.Color = color
	p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

local function block(parent: Instance, size: Vector3, cf: CFrame, color: Color3, name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

local creatureFolder = Instance.new("Model")
creatureFolder.Name = "SoSCreatures"
creatureFolder.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
creatureFolder.Parent = workspace

---------------------------------------------------------------------------
-- The Fuzzling trade (capsule 4)
---------------------------------------------------------------------------

type PlayerState = {
	berry: boolean,
	traded: boolean,
	peeperStep: number, -- 0 not started, 1-3 hiding at that spot, 4 done
	berryPart: BasePart?,
	batNoteShown: boolean,
	lastBump: number,
	peeperBusy: boolean,
}

local states: { [Player]: PlayerState } = {}

local function stateOf(player: Player): PlayerState
	local s = states[player]
	if not s then
		s = { berry = false, traded = false, peeperStep = 0, berryPart = nil, batNoteShown = false, lastBump = 0, peeperBusy = false }
		states[player] = s
	end
	return s
end

local fuzzlings: { Creature } = {}
local fuzzHomes: { CFrame } = {}
local campPos = markerPos("Capsule4")
local camp = planet:FindFirstChild("FuzzlingCamp", true)
if camp then
	for _, child in camp:GetChildren() do
		local m: Instance = child
		if m.Name == "Fuzzling" and m:IsA("BasePart") then
			-- A Fuzzling is one bush mesh with its eyes inside: wrap it in a model
			-- so the eyes move with it.
			local wrap = Instance.new("Model")
			wrap.Name = "Fuzzling"
			wrap.Parent = camp
			m.Parent = wrap
			wrap.PrimaryPart = m
			m = wrap
		end
		if m:IsA("Model") and m.Name == "Fuzzling" then
			local c = addCreature(m, 0.1)
			table.insert(fuzzlings, c)
			table.insert(fuzzHomes, c.base)
		end
	end
end

local bush = planet:FindFirstChild("GlowberryBush", true) :: PVInstance?
local BERRY = Color3.fromRGB(236, 176, 150)

local function setBerry(player: Player, s: PlayerState, on: boolean)
	s.berry = on
	player:SetAttribute("Glowberry", on)
	if s.berryPart then
		s.berryPart:Destroy()
		s.berryPart = nil
	end
	local root = rootOf(player)
	if on and root then
		local b = Instance.new("Part")
		b.Name = "CarriedGlowberry"
		b.Shape = Enum.PartType.Ball
		b.Size = Vector3.one * 1.1
		b.Color = BERRY
		b.Material = Enum.Material.Neon
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.Massless = true
		b.CFrame = root.CFrame * CFrame.new(1.6, 1.4, 0)
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = b
		w.Parent = b
		local l = Instance.new("PointLight")
		l.Color = BERRY
		l.Range = 8
		l.Brightness = 1
		l.Parent = b
		b.Parent = player.Character
		s.berryPart = b
	end
end

local function resetFuzzlings()
	for i, c in fuzzlings do
		moveCreature(c, fuzzHomes[i], 0.4)
	end
end

local FUZZ: Dialogue.Speaker = { name = "Fuzzlings", color = Color3.fromRGB(120, 176, 104), pitch = 1.45 }

local function trade(player: Player, s: PlayerState)
	s.traded = true
	setBerry(player, s, false)
	for i, c in fuzzlings do
		-- Hop aside so the capsule is free.
		if campPos then
			local home = fuzzHomes[i].Position
			local out = Vector3.new(home.X - campPos.X, 0, home.Z - campPos.Z)
			if out.Magnitude > 0.1 then
				moveCreature(c, fuzzHomes[i] + out.Unit * 3.5, 0.5)
			end
		end
	end
	Gate.open(player, 4)
	note(player, "The Fuzzlings traded the capsule for your Glowberry!")
end

local function talkFuzzlings(player: Player)
	local s = stateOf(player)
	if s.traded then
		converse(player, fuzzlings, FUZZ, { "Mrrp! Berry was sooo yummy.", "Thank you, friend! Mrrp!" })
	elseif s.berry then
		converse(player, fuzzlings, FUZZ, {
			"Mrrp?! Glowberry! For us?",
			{ who = "You", text = "It's yours, if I can have the capsule." },
			"Yum! Deal! Shiny for you!",
		}, function(pl)
			trade(pl, stateOf(pl))
		end)
	else
		converse(player, fuzzlings, FUZZ, {
			"Mrrp! Shiny! Ours!",
			"...Unless? You bring us a Glowberry?",
			"Glowberries grow up high, on The Canopy. Berry for shiny. Fair trade! Mrrp!",
		})
	end
end

local function pickBerry(player: Player)
	local s = stateOf(player)
	if s.traded then
		note(player, "The Fuzzlings already have their Glowberry.")
	elseif s.berry then
		note(player, "You're already carrying a Glowberry.")
	else
		setBerry(player, s, true)
		note(player, "You picked a Glowberry. Someone shy might love this.")
	end
end

if #fuzzlings > 0 then
	local talkPart = fuzzlings[1].model.PrimaryPart
	if talkPart then
		Dialogue.prompt(talkPart, "Fuzzlings", "Talk", talkFuzzlings)
	end
end
if bush then
	local part: BasePart? = if bush:IsA("BasePart") then bush elseif bush:IsA("Model") then (bush.PrimaryPart or bush:FindFirstChildWhichIsA("BasePart", true)) else nil
	if part then
		Dialogue.prompt(part, "Glowberry Bush", "Pick a Glowberry", pickBerry)
	end
end

---------------------------------------------------------------------------
-- The Peeper (capsule 9)
---------------------------------------------------------------------------

local spots: { Vector3 } = {}
for i = 1, 3 do
	local p = markerPos("PeeperSpot" .. i)
	if p then
		table.insert(spots, p)
	end
end

local peeper: Creature? = nil
local PEEPER_BODY = Color3.fromRGB(170, 150, 196)

local function buildPeeper(at: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "Peeper"
	local base = CFrame.new(at + Vector3.new(0, 1.1, 0))
	local body = ball(m, 2.2, base, PEEPER_BODY, "Body")
	ball(m, 1.3, base * CFrame.new(0, 0.35, -0.75), Color3.fromRGB(250, 248, 240), "Eye")
	ball(m, 0.6, base * CFrame.new(0, 0.35, -1.3), Color3.fromRGB(40, 34, 44), "Pupil")
	for s = -1, 1, 2 do
		block(m, Vector3.new(0.4, 0.9, 0.3), base * CFrame.new(s * 0.55, 1.15, 0) * CFrame.Angles(0, 0, math.rad(-s * 20)), Color3.fromRGB(128, 92, 140), "Tuft")
		ball(m, 0.6, base * CFrame.new(s * 0.55, -1, -0.2), Color3.fromRGB(128, 92, 140), "Foot")
	end
	m.PrimaryPart = body
	m.Parent = creatureFolder
	return m
end

local function spotFrame(i: number): CFrame
	local p = spots[i]
	local look = markerPos("Vault") or (p + Vector3.new(0, 0, 1))
	local at = p + Vector3.new(0, -2 + 1.1, 0) -- markers sit 2 studs up; the body's centre is 1.1 up
	return CFrame.lookAt(at, Vector3.new(look.X, at.Y, look.Z))
end

-- Before the game the Peeper sits out in the open, on the path into the glade.
local homePos = markerPos("PeeperHome")
local function homeFrame(): CFrame
	local p = homePos or spots[1]
	local at = p + Vector3.new(0, -2 + 1.1, 0)
	local look = markerPos("Vault") or (p + Vector3.new(0, 0, 1))
	local gate = Vector3.new(look.X - 62, at.Y, look.Z) -- face the way you come in
	return CFrame.lookAt(at, gate)
end

if #spots == 3 then
	local m = buildPeeper((homePos or spots[1]) - Vector3.new(0, 2, 0))
	local pc = addCreature(m, 0.15)
	pc.base = homeFrame()
	peeper = pc
end

local PEEPER: Dialogue.Speaker = { name = "Peeper", color = Color3.fromRGB(150, 118, 190), pitch = 1.25 }

local function peeperPrompt(text: string)
	local p = peeper
	local part = p and p.model.PrimaryPart
	local prompt = part and part:FindFirstChild("TalkPrompt") :: ProximityPrompt?
	if prompt then
		prompt.ActionText = text
	end
end

local function talkPeeper(player: Player)
	local p = peeper
	local s = stateOf(player)
	if not p or s.peeperBusy or p.moveTo then
		return -- still hopping to its next spot
	end
	local step = s.peeperStep
	if step == 0 then
		converse(player, { p }, PEEPER, {
			"Hey! Have you seen any of the glowy capsules around?",
			"Hehe, I found one! Finders keepers!",
			{ who = "You", text = "Hmm... what about a game? If I win, the capsule's mine." },
			"Ooooh! Peeper likes games!",
			"Peeper hides, you seek! Find me three times and you win. No peeking!",
		}, function(pl)
			s.peeperStep = 1
			moveCreature(p, spotFrame(1), 0.9)
			peeperPrompt("Found you!")
			note(pl, "The Peeper is hiding! Look behind the bushes in the Vault Clearing.")
		end)
	elseif step == 1 or step == 2 then
		s.peeperBusy = true
		converse(player, { p }, PEEPER, {
			if step == 1 then "Eep! Found me! Okay, Peeper hides better this time!" else "Eep! Found me again?! One more time!",
		}, function()
			moveCreature(p, spotFrame(step + 1), 0.9)
			s.peeperStep = step + 1
			s.peeperBusy = false
		end)
	elseif step == 3 then
		s.peeperBusy = true
		converse(player, { p }, PEEPER, {
			"Eep! You found me AGAIN?!",
			"Okay, okay, you win! A deal's a deal.",
			"I put the capsule back in the hollow log. Go look!",
		}, function(pl)
			s.peeperStep = 4
			s.peeperBusy = false
			peeperPrompt("Talk")
			Gate.open(pl, 9)
			note(pl, "The Peeper gave the capsule back. Look in the hollow log!")
		end)
	else
		converse(player, { p }, PEEPER, { "Peeper had so much fun! Play again some time?" })
	end
end

if peeper and peeper.model.PrimaryPart then
	Dialogue.prompt(peeper.model.PrimaryPart, "Peeper", "Talk", talkPeeper)
end

local function resetPeeper(s: PlayerState)
	s.peeperStep = 0
	s.peeperBusy = false
	if peeper then
		moveCreature(peeper, homeFrame(), 0.3)
	end
	peeperPrompt("Talk")
end

---------------------------------------------------------------------------
-- Batlings (Root Tunnels)
---------------------------------------------------------------------------

type Bat = { model: Model, center: Vector3, radius: number, speed: number, phase: number, wings: { BasePart }, wingOffsets: { CFrame }, body: BasePart, pos: Vector3 }
local bats: { Bat } = {}
local BAT = Color3.fromRGB(60, 52, 72)

local function buildBat(center: Vector3): Bat
	local m = Instance.new("Model")
	m.Name = "Batling"
	local base = CFrame.new(center)
	local body = ball(m, 1.3, base, BAT, "Body")
	ball(m, 0.32, base * CFrame.new(-0.28, 0.15, -0.56), Color3.fromRGB(255, 220, 160), "Eye", true)
	ball(m, 0.32, base * CFrame.new(0.28, 0.15, -0.56), Color3.fromRGB(255, 220, 160), "Eye", true)
	local wings, offsets = {}, {}
	for s = -1, 1, 2 do
		block(m, Vector3.new(0.35, 0.8, 0.25), base * CFrame.new(s * 0.35, 0.8, 0) * CFrame.Angles(0, 0, math.rad(-s * 18)), BAT, "Ear")
		local off = CFrame.new(s * 1.1, 0.1, 0.1)
		local w = block(m, Vector3.new(1.6, 0.12, 0.9), base * off, Color3.fromRGB(84, 70, 100), "Wing")
		table.insert(wings, w)
		table.insert(offsets, off)
	end
	m.PrimaryPart = body
	m.Parent = creatureFolder
	return { model = m, center = center, radius = 4, speed = rng:NextNumber(1.4, 2), phase = rng:NextNumber(0, 6), wings = wings, wingOffsets = offsets, body = body, pos = center }
end

for i = 1, 3 do
	local p = markerPos("Batling" .. i)
	if p then
		table.insert(bats, buildBat(p))
	end
end

RunService.Heartbeat:Connect(function()
	local t = os.clock()
	for _, b in bats do
		local a = (t + b.phase) * b.speed
		local p = b.center + Vector3.new(math.cos(a) * b.radius, math.sin(a * 2) * 1.2, math.sin(a) * b.radius * 0.7)
		local vel = Vector3.new(-math.sin(a), 0, math.cos(a) * 0.7)
		local cf = CFrame.lookAt(p, p + vel)
		b.pos = p
		local flap = math.sin(t * 22 + b.phase) * math.rad(35)
		for i, w in b.wings do
			local s = if i == 1 then -1 else 1
			w.CFrame = cf * b.wingOffsets[i] * CFrame.Angles(0, 0, s * flap)
		end
		-- Move the rest of the bat (body, eyes, ears) with the body.
		local old = b.body.CFrame
		for _, d in b.model:GetChildren() do
			if d:IsA("BasePart") and d.Name ~= "Wing" then
				d.CFrame = cf * old:ToObjectSpace(d.CFrame)
			end
		end
	end
end)

local function checkBats(player: Player, s: PlayerState, pos: Vector3, t: number)
	if t - s.lastBump < 1 then
		return
	end
	for _, b in bats do
		local d = pos - b.pos
		if d.Magnitude < 3.4 then
			s.lastBump = t
			local away = Vector3.new(d.X, 0, d.Z)
			away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
			ForestEvent:FireClient(player, "knock", { velocity = away * 38 + Vector3.new(0, 22, 0) })
			if not s.batNoteShown then
				s.batNoteShown = true
				note(player, "A Batling bumped you! They never hurt, but time your way past.")
			end
			return
		end
	end
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------

Gate.Reset.Event:Connect(function(player: Player)
	local s = stateOf(player)
	s.traded = false
	setBerry(player, s, false)
	resetFuzzlings()
	resetPeeper(s)
end)

Players.PlayerRemoving:Connect(function(player)
	local s = states[player]
	if s and s.berryPart then
		s.berryPart:Destroy()
	end
	states[player] = nil
	Gate.forget(player)
end)

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local t = os.clock()
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root then
			local s = stateOf(player)
			if s.berry and not s.berryPart then
				setBerry(player, s, true) -- the avatar respawned: give the berry back
			end
			local pos = root.Position
			checkBats(player, s, pos, t)
		end
	end
end)
