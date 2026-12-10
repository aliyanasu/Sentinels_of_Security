--!strict
--[[
	SideChallengeService (Script, ServerScriptService > SoSServer > SideChallengeService)

	Runs the eight optional side challenges that tools/ForestBuilder.luau builds
	under workspace.SoSPlanet["Side Challenges"]:

	  LanternHoopRun  timed: step off Start, fly through every hoop in order, reach Finish
	  CanopyRing      timed: the same, round the treetops and back to the first platform
	  BreezeRace      race a little wind sprite to the top terrace of Cliffside
	  GooHop          reach Finish (spinning logs and sinking lily pads on the way)
	  ShroomSpiral    reach the lookout on top of the bouncy mushroom spiral
	  PineconeTumble  reach Nutkin the squirrel at the top of the slope while it throws
	                  pinecones down at you
	  StargazerNook   find the secret perch high in the Canopy
	  EchoStones      step on the hum stone, then on the stones in the order they light up

	Each one gives an achievement the first time; timed ones also keep the best
	time. Both are player attributes for now ("Side_<id>" = true and
	"SideBest_<id>" = seconds); the save system will keep them between visits.

	It also makes the moving bits work: logs tagged SoSSpinner spin on their long
	axis, lily pads tagged SoSSinker sink while stood on, and pinecones roll.

	ForestEvent kinds it sends (ForestHUD shows them):
	  "side"   { action = "start" | "gate" | "done" | "fail", name, limit?, time?, best?, gate?, gates? }
	  "note"   { text }
	  "knock"  { velocity }
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local ForestEvent = remotes:WaitForChild("ForestEvent") :: RemoteEvent

local planet = workspace:WaitForChild("SoSPlanet", 30) :: Model?
if not planet then
	return
end

type Info = { name: string, kind: string, limit: number? }
local INFO: { [string]: Info } = {
	LanternHoopRun = { name = "Lantern Hoop Run", kind = "gates", limit = 22 },
	CanopyRing = { name = "Canopy Ring", kind = "gates", limit = 45 },
	BreezeRace = { name = "Breeze Race", kind = "race", limit = 34 },
	GooHop = { name = "Goo Hop", kind = "reach" },
	ShroomSpiral = { name = "Shroom Spiral", kind = "reach" },
	PineconeTumble = { name = "Pinecone Tumble", kind = "reach" },
	StargazerNook = { name = "Stargazer Nook", kind = "reach" },
	EchoStones = { name = "Echo Stones", kind = "echo" },
}

local function send(player: Player, kind: string, payload: any)
	ForestEvent:FireClient(player, kind, payload)
end

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

-- Standing on a flat round pad: within its radius and a little above it.
local function onPad(pad: BasePart, pos: Vector3, extra: number?): boolean
	local r = math.max(pad.Size.Y, pad.Size.Z) / 2 + (extra or 0.5)
	local d = pos - pad.Position
	return Vector3.new(d.X, 0, d.Z).Magnitude <= r and d.Y > -1 and d.Y < 6
end

---------------------------------------------------------------------------
-- The courses
---------------------------------------------------------------------------

type Course = {
	id: string,
	info: Info,
	model: Model,
	start: BasePart?,
	finish: BasePart?,
	gates: { BasePart },
	ways: { Vector3 },
	stones: { BasePart },
	coneSpawn: BasePart?,
}

local courses: { Course } = {}

local function numbered(model: Instance, prefix: string): { BasePart }
	local list = {}
	local i = 1
	while true do
		local p = model:FindFirstChild(prefix .. i)
		if not (p and p:IsA("BasePart")) then
			break
		end
		table.insert(list, p)
		i += 1
	end
	return list
end

local folder = planet:WaitForChild("Side Challenges", 10)
if not folder then
	warn("[SideChallengeService] No Side Challenges: run ForestBuilder.sideChallenges().")
	return
end
for _, m in folder:GetChildren() do
	local id = m:GetAttribute("Challenge")
	local info = if type(id) == "string" then INFO[id] else nil
	if m:IsA("Model") and info then
		local ways = {}
		for _, w in numbered(m, "Way") do
			table.insert(ways, w.Position)
		end
		table.insert(courses, {
			id = id :: string,
			info = info,
			model = m,
			start = m:FindFirstChild("Start") :: BasePart?,
			finish = m:FindFirstChild("Finish") :: BasePart?,
			gates = numbered(m, "Gate"),
			ways = ways,
			stones = numbered(m, "Stone"),
			coneSpawn = m:FindFirstChild("ConeSpawn") :: BasePart?,
		})
	end
end

---------------------------------------------------------------------------
-- Per-player runs
---------------------------------------------------------------------------

type Run = {
	course: Course,
	armed: boolean, -- standing on Start, the clock starts on stepping off
	startedAt: number,
	gate: number, -- next gate to pass
	sprite: Model?,
}

type Echo = { round: number, seq: { number }, step: number, showing: boolean, lastStone: number, active: boolean, leftHum: boolean, showId: number }

type PState = { run: Run?, echo: Echo?, lastFail: number, lastNote: { [string]: number }, blockPad: BasePart? }
local pstates: { [Player]: PState } = {}

local function pstateOf(player: Player): PState
	local s = pstates[player]
	if not s then
		s = { run = nil, echo = nil, lastFail = 0, lastNote = {} }
		pstates[player] = s
	end
	return s
end

local function award(player: Player, c: Course, time: number?)
	local first = player:GetAttribute("Side_" .. c.id) ~= true
	player:SetAttribute("Side_" .. c.id, true)
	local best: number? = nil
	local newBest = false
	if time then
		local old = player:GetAttribute("SideBest_" .. c.id)
		if type(old) ~= "number" or time < old then
			player:SetAttribute("SideBest_" .. c.id, time)
			newBest = type(old) == "number"
			best = time
		else
			best = old
		end
	end
	send(player, "side", { action = "done", name = c.info.name, time = time, best = best, first = first, newBest = newBest })
end

local function endRun(s: PState)
	local r = s.run
	if r and r.sprite then
		r.sprite:Destroy()
	end
	s.run = nil
end

-- The Breeze Race's wind sprite: a soft glowing wisp with a trail.
local function makeSprite(at: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "WindSprite"
	local core = Instance.new("Part")
	core.Name = "Core"
	core.Shape = Enum.PartType.Ball
	core.Size = Vector3.one * 1.6
	core.Color = Color3.fromRGB(210, 240, 236)
	core.Material = Enum.Material.Neon
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CFrame = CFrame.new(at)
	core.Parent = m
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.5, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.5, 0)
	a1.Parent = core
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.6
	trail.Color = ColorSequence.new(Color3.fromRGB(210, 240, 236))
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.LightEmission = 0.8
	trail.Parent = core
	local l = Instance.new("PointLight")
	l.Color = core.Color
	l.Range = 10
	l.Parent = core
	m.PrimaryPart = core
	m.Parent = workspace
	return m
end

-- Where the sprite is `k` (0 to 1) along its route.
local function spriteAt(c: Course, k: number): Vector3
	local pts = { (c.start :: BasePart).Position + Vector3.new(0, 4, 0) }
	for _, w in c.ways do
		table.insert(pts, w)
	end
	local total = 0
	for i = 2, #pts do
		total += (pts[i] - pts[i - 1]).Magnitude
	end
	local want = math.clamp(k, 0, 1) * total
	for i = 2, #pts do
		local seg = (pts[i] - pts[i - 1]).Magnitude
		if want <= seg then
			return pts[i - 1]:Lerp(pts[i], want / seg)
		end
		want -= seg
	end
	return pts[#pts]
end

local function startRun(player: Player, s: PState, c: Course, now: number)
	local r = s.run :: Run
	r.armed = false
	r.startedAt = now
	r.gate = 1
	send(player, "side", { action = "start", name = c.info.name, limit = c.info.limit, gates = #c.gates })
	if c.info.kind == "race" and c.start then
		r.sprite = makeSprite(c.start.Position + Vector3.new(0, 4, 0))
	end
end

local function fail(player: Player, s: PState, text: string)
	local r = s.run
	if r then
		send(player, "side", { action = "fail", name = r.course.info.name, text = text })
	end
	s.lastFail = os.clock()
	endRun(s)
end

local function checkTimed(player: Player, s: PState, pos: Vector3, now: number)
	local r = s.run
	if r then
		local c = r.course
		if r.armed then
			if c.start and not onPad(c.start, pos, 1.5) then
				startRun(player, s, c, now)
			end
			return
		end
		local t = now - r.startedAt
		if c.info.limit and t > c.info.limit then
			fail(player, s, if c.info.kind == "race" then "The wind sprite won this time! Try again." else "Out of time! Step on the start pad to try again.")
			return
		end
		local g = c.gates[r.gate]
		if g and (pos - g.Position).Magnitude < 6 then
			r.gate += 1
			send(player, "side", { action = "gate", name = c.info.name, gate = r.gate - 1, gates = #c.gates })
		end
		if r.gate > #c.gates and c.finish and onPad(c.finish, pos, 2) then
			local time = math.floor(t * 10 + 0.5) / 10
			endRun(s)
			award(player, c, time)
			s.blockPad = c.start -- step off the pad before it arms again
		end
		return
	end
	if os.clock() - s.lastFail < 1.5 then
		return
	end
	if s.blockPad then
		if onPad(s.blockPad, pos, 1.5) then
			return
		end
		s.blockPad = nil
	end
	for _, c in courses do
		if (c.info.kind == "gates" or c.info.kind == "race") and c.start and onPad(c.start, pos) then
			s.run = { course = c, armed = true, startedAt = 0, gate = 1, sprite = nil }
			if os.clock() - (s.lastNote[c.id] or -100) > 30 then
				s.lastNote[c.id] = os.clock()
				send(player, "note", { text = c.info.name .. ": the clock starts when you step off the pad!" })
			end
			return
		end
	end
end

local reachedNow: { [Player]: { [string]: boolean } } = {}
local onReached: { [string]: (Player) -> () } = {} -- extra reactions, filled in below

local function checkReach(player: Player, pos: Vector3)
	local seen = reachedNow[player]
	if not seen then
		seen = {}
		reachedNow[player] = seen
	end
	for _, c in courses do
		if c.info.kind == "reach" and c.finish then
			local on = onPad(c.finish, pos, 2)
			if on and not seen[c.id] then
				if player:GetAttribute("Side_" .. c.id) ~= true then
					award(player, c, nil)
				end
				local react = onReached[c.id]
				if react then
					react(player)
				end
			end
			seen[c.id] = on
		end
	end
end

---------------------------------------------------------------------------
-- Echo Stones
---------------------------------------------------------------------------

local echo: Course? = nil
for _, c in courses do
	if c.info.kind == "echo" then
		echo = c
	end
end
local STONE_DIM = Color3.fromRGB(92, 104, 112)
local STONE_LIT = Color3.fromRGB(170, 220, 226)
local ROUNDS = { 3, 4, 5 }

local function lightStone(stone: BasePart, on: boolean)
	stone.Color = if on then STONE_LIT else STONE_DIM
	stone.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	local g = stone:FindFirstChild("Glow") :: PointLight?
	if g then
		g.Brightness = if on then 1.2 else 0
	end
end

local function hum(stone: BasePart, pitch: number)
	local snd = Instance.new("Sound")
	snd.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	snd.Volume = 0.5
	snd.PlaybackSpeed = pitch
	snd.Parent = stone
	snd:Play()
	task.delay(2, function()
		snd:Destroy()
	end)
end

local function showSequence(e: Echo, c: Course)
	e.showId += 1
	local id = e.showId
	e.showing = true
	task.wait(0.8)
	for _, i in e.seq do
		if not e.active or e.showId ~= id then
			return -- the game was left or restarted
		end
		local st = c.stones[i]
		lightStone(st, true)
		hum(st, 0.7 + i * 0.12)
		task.wait(0.55)
		lightStone(st, false)
		task.wait(0.2)
	end
	if e.showId == id then
		e.showing = false
	end
end

local function newRound(player: Player, e: Echo, c: Course)
	local rng = Random.new()
	e.seq = {}
	for _ = 1, ROUNDS[e.round] do
		local n
		repeat
			n = rng:NextInteger(1, #c.stones)
		until #e.seq == 0 or n ~= e.seq[#e.seq]
		table.insert(e.seq, n)
	end
	e.step = 1
	e.lastStone = 0
	e.leftHum = false
	send(player, "note", { text = `Echo Stones, round {e.round} of {#ROUNDS}: watch the stones...` })
	task.spawn(showSequence, e, c)
end

local function checkEcho(player: Player, s: PState, pos: Vector3)
	local c = echo
	if not c or not c.start then
		return
	end
	local e = s.echo
	if not e or not e.active then
		if onPad(c.start, pos) and os.clock() - s.lastFail > 2 then
			e = { round = 1, seq = {}, step = 1, showing = false, lastStone = 0, active = true, leftHum = false, showId = 0 }
			s.echo = e
			newRound(player, e :: Echo, c)
		end
		return
	end
	-- Walking out of the room ends the game quietly.
	if (pos - c.start.Position).Magnitude > 26 then
		e.active = false
		return
	end
	if e.showing then
		return
	end
	-- Step off the hum stone and back on: start again from round 1.
	if onPad(c.start, pos) then
		if e.leftHum then
			e.round = 1
			newRound(player, e, c)
		end
		return
	end
	e.leftHum = true
	local on = 0
	for i, st in c.stones do
		if onPad(st, pos, 0.3) then
			on = i
		end
	end
	if on == 0 or on == e.lastStone then
		e.lastStone = on
		return
	end
	e.lastStone = on
	local st = c.stones[on]
	if on == e.seq[e.step] then
		lightStone(st, true)
		hum(st, 0.7 + on * 0.12)
		task.delay(0.4, lightStone, st, false)
		e.step += 1
		if e.step > #e.seq then
			if e.round >= #ROUNDS then
				e.active = false
				award(player, c, nil)
			else
				e.round += 1
				task.delay(0.8, newRound, player, e, c)
				e.showing = true -- wait for the next sequence
			end
		end
	else
		hum(st, 0.4)
		e.active = false
		s.lastFail = os.clock()
		send(player, "side", { action = "fail", name = c.info.name, text = "The hum fades... Step on the hum stone to try again." })
	end
end

---------------------------------------------------------------------------
-- Spinning logs, sinking lily pads, rolling pinecones
---------------------------------------------------------------------------

local function addSpinner(log: BasePart)
	if not log:IsA("BasePart") or log:FindFirstChild("SpinHinge") then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "SpinAxle"
	anchor.Size = Vector3.one * 0.5
	anchor.CFrame = log.CFrame
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Parent = log.Parent
	local a0 = Instance.new("Attachment")
	a0.Parent = anchor
	local a1 = Instance.new("Attachment")
	a1.Parent = log
	local hinge = Instance.new("HingeConstraint")
	hinge.Name = "SpinHinge"
	hinge.Attachment0 = a0
	hinge.Attachment1 = a1
	hinge.ActuatorType = Enum.ActuatorType.Motor
	hinge.AngularVelocity = (log:GetAttribute("Speed") :: number?) or 1.2
	hinge.MotorMaxTorque = 1e9
	hinge.MotorMaxAcceleration = 1e4
	hinge.Parent = log
	log.Anchored = false
	log:SetNetworkOwner(nil)
end
for _, l in CollectionService:GetTagged("SoSSpinner") do
	addSpinner(l)
end
CollectionService:GetInstanceAddedSignal("SoSSpinner"):Connect(addSpinner)

type Sinker = { part: BasePart, home: CFrame, depth: number, lastStood: number }
local sinkers: { Sinker } = {}
for _, p in CollectionService:GetTagged("SoSSinker") do
	if p:IsA("BasePart") then
		table.insert(sinkers, { part = p, home = p.CFrame, depth = 0, lastStood = 0 })
	end
end

-- Pinecones
local cones: { { part: BasePart, born: number } } = {}
local coneCourse: Course? = nil
for _, c in courses do
	if c.coneSpawn then
		coneCourse = c
	end
end
local CONE_MAX_SPEED = 16
local lastCone = 0
local coneRng = Random.new()

---------------------------------------------------------------------------
-- Nutkin, the squirrel at the top of the Pinecone Tumble. It throws the
-- pinecones down the slope while someone climbs, teases you at the bottom and
-- cheers when you reach it.
---------------------------------------------------------------------------

type Squirrel = { model: Model, base: CFrame, throwAt: number, cheerUntil: number, talkUntil: number, bubble: TextLabel?, gui: BillboardGui? }
local squirrel: Squirrel? = nil
local slopeDir = Vector3.new(0, 0, 1) -- uphill, flat
local SQ_FUR = Color3.fromRGB(196, 124, 78)
local SQ_CREAM = Color3.fromRGB(240, 222, 196)

local function sqPart(m: Model, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3, name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = m
	return p
end

local function buildSquirrel(cf: CFrame): Squirrel
	-- cf looks down the slope; the squirrel's front is -Z.
	local m = Instance.new("Model")
	m.Name = "Nutkin"
	local ball, block = Enum.PartType.Ball, Enum.PartType.Block
	local body = sqPart(m, ball, Vector3.new(2.4, 2.8, 2.2), cf * CFrame.new(0, 1.5, 0), SQ_FUR, "Body")
	sqPart(m, ball, Vector3.new(1.5, 1.8, 0.6), cf * CFrame.new(0, 1.4, -0.9), SQ_CREAM, "Belly")
	sqPart(m, ball, Vector3.one * 1.9, cf * CFrame.new(0, 3.3, -0.2), SQ_FUR, "Head")
	for s = -1, 1, 2 do
		sqPart(m, block, Vector3.new(0.4, 0.8, 0.3), cf * CFrame.new(s * 0.55, 4.3, -0.1) * CFrame.Angles(0, 0, math.rad(-s * 15)), SQ_FUR, "Ear")
		sqPart(m, ball, Vector3.one * 0.38, cf * CFrame.new(s * 0.42, 3.5, -1.05), Color3.fromRGB(40, 34, 44), "Eye")
		sqPart(m, ball, Vector3.new(0.6, 0.5, 0.9), cf * CFrame.new(s * 0.6, 0.25, -0.5), SQ_FUR, "Foot")
	end
	sqPart(m, ball, Vector3.one * 0.3, cf * CFrame.new(0, 3.1, -1.15), Color3.fromRGB(90, 60, 50), "Nose")
	-- A big fluffy tail curling up behind.
	sqPart(m, ball, Vector3.new(1.8, 2.6, 1.8), cf * CFrame.new(0, 1.6, 1.6), SQ_FUR, "Tail1")
	sqPart(m, ball, Vector3.new(2, 2.4, 2), cf * CFrame.new(0, 3.6, 2.1), SQ_FUR, "Tail2")
	sqPart(m, ball, Vector3.new(1.6, 1.6, 1.6), cf * CFrame.new(0, 5, 1.5), SQ_CREAM, "TailTip")
	-- The pinecone it holds up, ready to throw.
	sqPart(m, ball, Vector3.one * 1.3, cf * CFrame.new(0, 2.6, -1.4), Color3.fromRGB(122, 94, 74), "HeldCone")
	m.PrimaryPart = body
	m.Parent = workspace
	local gui = Instance.new("BillboardGui")
	gui.Name = "Bubble"
	gui.Size = UDim2.fromOffset(260, 64)
	gui.StudsOffset = Vector3.new(0, 4.5, 0)
	gui.MaxDistance = 140
	gui.LightInfluence = 0
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(250, 244, 230)
	label.TextColor3 = Color3.fromRGB(70, 58, 70)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = gui
	Instance.new("UICorner", label).CornerRadius = UDim.new(0, 14)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = label
	gui.Parent = body
	return { model = m, base = m:GetPivot(), throwAt = -10, cheerUntil = 0, talkUntil = 0, bubble = label, gui = gui }
end

local function squirrelSay(text: string, seconds: number)
	local sq = squirrel
	if not (sq and sq.bubble and sq.gui) then
		return
	end
	sq.bubble.Text = text
	sq.gui.Enabled = true
	sq.talkUntil = os.clock() + seconds
	local stamp = sq.talkUntil
	task.delay(seconds, function()
		if sq.talkUntil == stamp and sq.gui then
			sq.gui.Enabled = false
		end
	end)
end

local TAUNTS = {
	"Think you can reach me? Dodge THESE!",
	"My pinecones! My hill! Come and get me!",
	"Heads up down there! Hee hee!",
}
local CHEERS = {
	"You made it! Nobody dodges my pinecones!",
	"Whoa, you're quick! You win this time!",
	"Okay, okay, you're a real Sentinel!",
}

if coneCourse and coneCourse.coneSpawn and coneCourse.start then
	local top = coneCourse.coneSpawn.Position
	local up = top - coneCourse.start.Position
	slopeDir = Vector3.new(up.X, 0, up.Z).Unit
	local at = (coneCourse.finish and coneCourse.finish.Position or top + slopeDir * 15) - slopeDir * 5
	squirrel = buildSquirrel(CFrame.lookAt(at, at - slopeDir))
end

-- Somebody on the slope, below the squirrel?
local function climberOnSlope(): Player?
	local c = coneCourse
	if not (c and c.start and c.coneSpawn) then
		return nil
	end
	local a, b = c.start.Position, c.coneSpawn.Position
	local ab = b - a
	for _, pl in Players:GetPlayers() do
		local r = rootOf(pl)
		if r then
			local t = (r.Position - a):Dot(ab) / ab:Dot(ab)
			local closest = a + ab * math.clamp(t, 0, 1)
			if t > -0.05 and t < 0.97 and (r.Position - closest).Magnitude < 14 then
				return pl
			end
		end
	end
	return nil
end

local lastTaunt: { [Player]: number } = {}
onReached.PineconeTumble = function(_player: Player)
	local sq = squirrel
	if sq then
		sq.cheerUntil = os.clock() + 2.5
		squirrelSay(CHEERS[coneRng:NextInteger(1, #CHEERS)], 3.5)
	end
end

local function spawnCone(at: Vector3)
	local p = Instance.new("Part")
	p.Name = "Pinecone"
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * 3.4
	p.Color = Color3.fromRGB(122, 94, 74)
	p.Material = Enum.Material.Wood
	p.CFrame = CFrame.new(at)
	p.CanQuery = false
	p.CustomPhysicalProperties = PhysicalProperties.new(0.4, 0.6, 0.1)
	p.Parent = workspace
	p:SetNetworkOwner(nil)
	table.insert(cones, { part = p, born = os.clock() })
end

local function playerNear(pos: Vector3, range: number): boolean
	for _, pl in Players:GetPlayers() do
		local r = rootOf(pl)
		if r and (r.Position - pos).Magnitude < range then
			return true
		end
	end
	return false
end

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	-- Wind sprites fly their route smoothly.
	for _, ps in pstates do
		local r = ps.run
		if r and r.sprite and not r.armed and r.course.info.limit then
			local t = now - r.startedAt
			r.sprite:PivotTo(CFrame.new(spriteAt(r.course, t / r.course.info.limit) + Vector3.new(0, math.sin(t * 6) * 0.6, 0)))
		end
	end
	-- Lily pads sink while stood on, then float back up.
	for _, s in sinkers do
		local stood = false
		for _, pl in Players:GetPlayers() do
			local r = rootOf(pl)
			if r and onPad(s.part, r.Position, 0.5) then
				stood = true
			end
		end
		if stood then
			s.lastStood = now
		end
		local target = if now - s.lastStood < 0.4 then 6 else 0
		local speed = if target > s.depth then 1.6 else 3
		s.depth = if target > s.depth then math.min(target, s.depth + speed * dt) else math.max(target, s.depth - speed * dt)
		s.part.CFrame = s.home - Vector3.new(0, s.depth, 0)
	end
	-- Pinecones roll down the slope, never too fast.
	local c = coneCourse
	local sq = squirrel
	if c and c.coneSpawn then
		local at = c.coneSpawn.Position
		local climber = climberOnSlope()
		if climber and now - lastCone > coneRng:NextNumber(1.8, 2.8) and #cones < 6 then
			lastCone = now
			if sq then
				sq.throwAt = now
			end
			local side = Vector3.new(-slopeDir.Z, 0, slopeDir.X)
			task.delay(0.25, function()
				spawnCone(at + side * coneRng:NextNumber(-4, 4))
				local cone = cones[#cones]
				if cone then
					cone.part.AssemblyLinearVelocity = -slopeDir * 12 + Vector3.new(0, 6, 0)
				end
			end)
		end
		-- Tease each climber once as they set off.
		if climber and c.start then
			local r = rootOf(climber)
			if r and onPad(c.start, r.Position, 3) and now - (lastTaunt[climber] or -100) > 25 then
				lastTaunt[climber] = now
				squirrelSay(TAUNTS[coneRng:NextInteger(1, #TAUNTS)], 3.5)
			end
		end
	end
	-- The squirrel: breathing bob and tail swish, a wind-up when it throws,
	-- happy hops when it cheers.
	if sq then
		local bob = math.sin(now * 2.4) * 0.12
		local lean = 0
		local tt = now - sq.throwAt
		if tt < 0.25 then
			lean = -math.sin(tt / 0.25 * math.pi / 2) * 0.5 -- lean back
		elseif tt < 0.5 then
			lean = -0.5 + (tt - 0.25) / 0.25 * 0.9 -- fling forward
		elseif tt < 0.8 then
			lean = 0.4 * (1 - (tt - 0.5) / 0.3)
		end
		local hop = 0
		if now < sq.cheerUntil then
			hop = math.abs(math.sin(now * 9)) * 1.4
		end
		local talking = now < sq.talkUntil
		local wiggle = if talking then math.sin(now * 14) * math.rad(5) else math.sin(now * 1.6) * math.rad(3)
		sq.model:PivotTo(sq.base * CFrame.new(0, bob + hop, 0) * CFrame.Angles(lean, wiggle, 0))
		local held = sq.model:FindFirstChild("HeldCone") :: BasePart?
		if held then
			held.Transparency = if tt > 0.25 and tt < 1.2 then 1 else 0
		end
	end
	for i = #cones, 1, -1 do
		local cone = cones[i]
		local p = cone.part
		local bottom = if c and c.coneSpawn then c.coneSpawn.Position.Y - 35.5 else 6
		if not p.Parent or now - cone.born > 14 or p.Position.Y < bottom then
			p:Destroy()
			table.remove(cones, i)
		else
			local v = p.AssemblyLinearVelocity
			if v.Magnitude > CONE_MAX_SPEED then
				p.AssemblyLinearVelocity = v.Unit * CONE_MAX_SPEED
			end
		end
	end
end)

local lastKnock: { [Player]: number } = {}
local function checkCones(player: Player, pos: Vector3, now: number)
	if now - (lastKnock[player] or 0) < 1 then
		return
	end
	for _, cone in cones do
		local d = pos - cone.part.Position
		if d.Magnitude < 3.8 then
			lastKnock[player] = now
			local v = cone.part.AssemblyLinearVelocity
			local push = Vector3.new(v.X, 0, v.Z)
			push = if push.Magnitude > 0.1 then push.Unit else Vector3.new(d.X, 0, d.Z).Unit
			send(player, "knock", { velocity = push * 40 + Vector3.new(0, 24, 0) })
			return
		end
	end
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------

Players.PlayerRemoving:Connect(function(player)
	local s = pstates[player]
	if s then
		endRun(s)
	end
	pstates[player] = nil
	reachedNow[player] = nil
	lastKnock[player] = nil
	lastTaunt[player] = nil
end)

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root then
			local s = pstateOf(player)
			local pos = root.Position
			checkTimed(player, s, pos, now)
			checkReach(player, pos)
			checkEcho(player, s, pos)
			checkCones(player, pos, now)
		end
	end
end)
