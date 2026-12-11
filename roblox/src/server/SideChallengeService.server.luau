--!strict
--[[
	SideChallengeService (Script, ServerScriptService > SoSServer > SideChallengeService)

	Runs the two side challenges that tools/ForestBuilder.luau builds under
	workspace.SoSPlanet["Side Challenges"]. Each one is also how you earn a
	Data Capsule (CapsuleGate keeps the capsule hidden until you win):

	  BreezeRace   talk to Breezy the wind sprite (F) at the foot of Cliffside; after
	               a 3-2-1 count, race it to the top terrace. Win and capsule 8
	               appears on the finish. The first win also gives you the Breeze
	               Lift there (ForestHUD makes it on your client)
	  EchoStones   in the Burrow: step on the hum stone in the middle, then on the
	               coloured stones in the order they light up and sing, three rounds.
	               Win and capsule 7 appears over the hum stone

	Each one gives an achievement the first time; the race also keeps your best
	time. Both are player attributes for now ("Side_<id>" = true and
	"SideBest_<id>" = seconds); the save system will keep them between visits.

	ForestEvent kinds it sends (ForestHUD shows them):
	  "side"   { action = "start" | "done" | "fail" | "count", name, limit?, time?, best?, n? }
	  "note"   { text }
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local ForestEvent = remotes:WaitForChild("ForestEvent") :: RemoteEvent
local Dialogue = require(script.Parent.Dialogue)
local Gate = require(script.Parent.CapsuleGate)

local planet = workspace:WaitForChild("SoSPlanet", 30) :: Model?
if not planet then
	return
end

type Info = { name: string, kind: string, limit: number? }
local INFO: { [string]: Info } = {
	BreezeRace = { name = "Breezy's Race", kind = "race", limit = 34 },
	EchoStones = { name = "Echo Stones", kind = "echo" },
}
-- The capsule each challenge gives.
local CAPSULE = { BreezeRace = 8, EchoStones = 7 }

local function send(player: Player, kind: string, payload: any)
	ForestEvent:FireClient(player, kind, payload)
end

local function note(player: Player, text: string)
	send(player, "note", { text = text })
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
	ways: { Vector3 },
	stones: { BasePart },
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
			ways = ways,
			stones = numbered(m, "Stone"),
		})
	end
end

---------------------------------------------------------------------------
-- Per-player runs
---------------------------------------------------------------------------

type Run = {
	course: Course,
	startedAt: number,
	sprite: Model?,
}

type Echo = { round: number, seq: { number }, step: number, showing: boolean, lastStone: number, active: boolean, leftHum: boolean, showId: number }

type PState = { run: Run?, echo: Echo?, lastFail: number }
local pstates: { [Player]: PState } = {}

local function pstateOf(player: Player): PState
	local s = pstates[player]
	if not s then
		s = { run = nil, echo = nil, lastFail = 0 }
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
	local cap = CAPSULE[c.id]
	if cap and not Gate.isOpen(player, cap) then
		Gate.open(player, cap)
		task.delay(2.5, function()
			note(player, if c.id == "BreezeRace" then "A Data Capsule appeared on the finish!" else "A Data Capsule appeared over the hum stone!")
		end)
	end
end

local breezyShow: (boolean) -> () = function(_on: boolean) end -- set once Breezy is built

local function endRun(s: PState)
	local r = s.run
	if r and r.sprite then
		r.sprite:Destroy()
		breezyShow(true)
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
	r.startedAt = now
	send(player, "side", { action = "start", name = c.info.name, limit = c.info.limit, gates = 0 })
	if c.info.kind == "race" and c.start then
		r.sprite = makeSprite(c.start.Position + Vector3.new(0, 4, 0))
		breezyShow(false)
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
	if not r then
		return
	end
	local c = r.course
	local t = now - r.startedAt
	if c.info.limit and t > c.info.limit then
		fail(player, s, "Breezy won this time! Talk to it at the foot of the cliff to race again.")
		return
	end
	if c.finish and onPad(c.finish, pos, 2) then
		local time = math.floor(t * 10 + 0.5) / 10
		local firstWin = player:GetAttribute("Side_BreezeRace") ~= true
		endRun(s)
		award(player, c, time)
		if firstWin then
			task.delay(6, function()
				note(player, "You beat Breezy! A Breeze Lift now swirls at the top of the cliff. Ride it up and glide to The Canopy.")
			end)
		end
	end
end

---------------------------------------------------------------------------
-- Breezy, the Breeze Race's wind sprite. It waits at the start; talk to it
-- (F) and it counts you in, 3-2-1, then races you up the cliff.
---------------------------------------------------------------------------

local BREEZY: Dialogue.Speaker = { name = "Breezy", color = Color3.fromRGB(110, 190, 190), pitch = 1.6 }
local breezeCourse: Course? = nil
for _, c in courses do
	if c.id == "BreezeRace" then
		breezeCourse = c
	end
end
local counting: { [Player]: boolean } = {}

local function countIn(player: Player, c: Course)
	if counting[player] then
		return
	end
	counting[player] = true
	local s = pstateOf(player)
	if s.run then
		endRun(s)
	end
	for n = 3, 1, -1 do
		send(player, "side", { action = "count", n = n })
		task.wait(0.8)
	end
	send(player, "side", { action = "count", n = 0 })
	counting[player] = nil
	if player.Parent then
		s.run = { course = c, startedAt = 0, sprite = nil }
		startRun(player, s, c, os.clock())
	end
end

local function talkBreezy(player: Player)
	local c = breezeCourse
	if not c or counting[player] then
		return
	end
	local s = pstateOf(player)
	if s.run and s.run.course == c then
		return -- already racing
	end
	local lines: { Dialogue.Line } = if player:GetAttribute("Side_BreezeRace") == true
		then {
			"Whoosh! You're as fast as the wind!",
			"The Breeze Lift at the top of the cliff is yours. Jump in, float up high, then glide over to The Canopy!",
			"Want a rematch? I'll count you in!",
		}
		else {
			"Whoosh! Hi! I'm Breezy, the fastest wind in the whole forest.",
			"Bet you can't beat me to the top of the cliff!",
			"Beat me and I'll show you where a shiny Data Capsule is hiding.",
			{ who = "You", text = "You're on!" },
			"Hehe! Ready? I'll count you in!",
		}
	Dialogue.talk(player, BREEZY, lines, function(pl)
		countIn(pl, c)
	end)
end

do
	local c = breezeCourse
	if c and c.start then
		local base = c.start.Position + Vector3.new(0, 3, 0)
		local b = makeSprite(base)
		b.Name = "Breezy"
		local core = b.PrimaryPart :: BasePart
		core.Size = Vector3.one * 2.6
		-- Two little eyes, facing the way in from the log bridge.
		local look = CFrame.lookAt(base, Vector3.new(-96, base.Y, -60))
		local eyes: { BasePart } = {}
		for side = -1, 1, 2 do
			local e = Instance.new("Part")
			e.Name = "Eye"
			e.Shape = Enum.PartType.Ball
			e.Size = Vector3.one * 0.45
			e.Color = Color3.fromRGB(40, 50, 60)
			e.Anchored = true
			e.CanCollide = false
			e.CanQuery = false
			e.CanTouch = false
			e.Parent = b
			table.insert(eyes, e)
		end
		local prompt = Dialogue.prompt(core, "Breezy", "Talk", talkBreezy)
		breezyShow = function(on: boolean)
			core.Transparency = if on then 0 else 1
			for _, e in eyes do
				e.Transparency = core.Transparency
			end
			prompt.Enabled = on
			for _, d in core:GetChildren() do
				if d:IsA("Trail") or d:IsA("PointLight") then
					d.Enabled = on
				end
			end
		end
		RunService.Heartbeat:Connect(function()
			local t = os.clock()
			local cf = look.Rotation + base + Vector3.new(math.cos(t * 1.4) * 1.2, math.sin(t * 2.8) * 0.5, math.sin(t * 1.4) * 1.2)
			core.CFrame = cf
			eyes[1].CFrame = cf * CFrame.new(-0.45, 0.3, -1.2)
			eyes[2].CFrame = cf * CFrame.new(0.45, 0.3, -1.2)
		end)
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
-- Each stone sings its own note (a pentatonic scale: C D E G A).
local NOTES = { 1, 1.122, 1.26, 1.498, 1.682 }

local function lightStone(stone: BasePart, on: boolean)
	local lit = stone:GetAttribute("Lit")
	local dim = stone:GetAttribute("Dim")
	stone.Color = if on then (if typeof(lit) == "Color3" then lit else STONE_LIT) else (if typeof(dim) == "Color3" then dim else STONE_DIM)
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
		hum(st, NOTES[i] or 1)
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
		hum(st, NOTES[on] or 1)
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

-- Breezy's racing sprite flies its route smoothly.
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	for _, ps in pstates do
		local r = ps.run
		if r and r.sprite and r.course.info.limit then
			local t = now - r.startedAt
			r.sprite:PivotTo(CFrame.new(spriteAt(r.course, t / r.course.info.limit) + Vector3.new(0, math.sin(t * 6) * 0.6, 0)))
		end
	end
end)

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------

Players.PlayerRemoving:Connect(function(player)
	local s = pstates[player]
	if s then
		endRun(s)
	end
	pstates[player] = nil
	counting[player] = nil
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
			checkEcho(player, s, pos)
		end
	end
end)
