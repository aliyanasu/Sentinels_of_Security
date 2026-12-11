--!strict
--[[
	ForestHUD (LocalScript, StarterPlayerScripts > SoSClient > ForestHUD)

	The forest's screen bits:
	  - 3 shields in the top-left: the immunity charges against the Glitch Goo
	  - a soft fade to black when walking through a door or being beamed back
	  - a short note when a checkpoint altar lights up
	  - a little lantern on the Sentinel in dark places (the Burrow, inside
	    the Cliff and the Hollow Tree: invisible boxes tagged "SoSDark")
	  - side challenge timers, the 3-2-1 count before Breezy's race, and the
	    Breeze Lift (a wind column at the top of Cliffside) once you have won it
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local Tuning = require(Shared:WaitForChild("Tuning"))
local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local ForestEvent = remotes:WaitForChild("ForestEvent") :: RemoteEvent

local player = Players.LocalPlayer
-- A close camera: you can't zoom far out, so the forest wraps round you.
player.CameraMaxZoomDistance = 22
local MAX = Tuning.GOO_CHARGES or 3

local gui = Instance.new("ScreenGui")
gui.Name = "SoSForestHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

-- Shields --------------------------------------------------------------------

local bar = Instance.new("Frame")
bar.Name = "Shields"
bar.BackgroundTransparency = 1
bar.Position = UDim2.fromOffset(20, 64)
bar.Size = UDim2.fromOffset(MAX * 44, 52)
bar.Parent = gui
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.Padding = UDim.new(0, 6)
layout.Parent = bar

local shields: { Frame } = {}
for i = 1, MAX do
	local s = Instance.new("Frame")
	s.Name = "Shield" .. i
	s.Size = UDim2.fromOffset(38, 44)
	s.BackgroundColor3 = Color3.fromRGB(170, 220, 226)
	s.BorderSizePixel = 0
	s.LayoutOrder = i
	s.Parent = bar
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = s
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(52, 62, 96)
	stroke.Thickness = 2.5
	stroke.Parent = s
	-- A point at the bottom makes it read as a shield.
	local tip = Instance.new("Frame")
	tip.AnchorPoint = Vector2.new(0.5, 0.5)
	tip.Position = UDim2.new(0.5, 0, 1, -8)
	tip.Size = UDim2.fromOffset(20, 20)
	tip.Rotation = 45
	tip.BackgroundColor3 = s.BackgroundColor3
	tip.BorderSizePixel = 0
	tip.ZIndex = 0
	tip.Parent = s
	local mark = Instance.new("TextLabel")
	mark.BackgroundTransparency = 1
	mark.Size = UDim2.fromScale(1, 0.85)
	mark.Font = Enum.Font.GothamBlack
	mark.Text = "+"
	mark.TextScaled = true
	mark.TextColor3 = Color3.fromRGB(52, 62, 96)
	mark.ZIndex = 2
	mark.Parent = s
	table.insert(shields, s)
end

local function showCharges(n: number)
	for i, s in shields do
		local full = i <= n
		local target = if full then 0 else 0.75
		TweenService:Create(s, TweenInfo.new(0.25), { BackgroundTransparency = target }):Play()
		local tip = s:FindFirstChildOfClass("Frame")
		if tip then
			TweenService:Create(tip, TweenInfo.new(0.25), { BackgroundTransparency = target }):Play()
		end
		local mark = s:FindFirstChildOfClass("TextLabel")
		if mark then
			mark.TextTransparency = if full then 0 else 0.7
		end
	end
end

local function pulse()
	local b = bar.Position
	bar.Position = b + UDim2.fromOffset(6, 0)
	TweenService:Create(bar, TweenInfo.new(0.35, Enum.EasingStyle.Elastic), { Position = b }):Play()
end

showCharges((player:GetAttribute("Charges") :: number?) or MAX)
player:GetAttributeChangedSignal("Charges"):Connect(function()
	showCharges((player:GetAttribute("Charges") :: number?) or MAX)
end)

-- Fade -------------------------------------------------------------------------

local fade = Instance.new("Frame")
fade.Name = "Fade"
fade.Size = UDim2.fromScale(1, 1)
fade.BackgroundColor3 = Color3.fromRGB(24, 20, 30)
fade.BackgroundTransparency = 1
fade.BorderSizePixel = 0
fade.ZIndex = 50
fade.Parent = gui

local function fadeTo(t: number, time: number)
	TweenService:Create(fade, TweenInfo.new(time), { BackgroundTransparency = t }):Play()
end

-- Note -------------------------------------------------------------------------

local note = Instance.new("TextLabel")
note.Name = "Note"
note.AnchorPoint = Vector2.new(0.5, 0)
note.Position = UDim2.new(0.5, 0, 0, 120)
note.Size = UDim2.fromOffset(520, 48)
note.TextWrapped = true
note.BackgroundColor3 = Color3.fromRGB(40, 34, 44)
note.BackgroundTransparency = 1
note.Font = Enum.Font.GothamBold
note.TextSize = 20
note.TextColor3 = Color3.fromRGB(255, 226, 180)
note.TextTransparency = 1
note.Text = ""
note.Parent = gui
Instance.new("UICorner", note).CornerRadius = UDim.new(0, 12)

local noteId = 0
local function say(text: string)
	noteId += 1
	local id = noteId
	note.Text = text
	TweenService:Create(note, TweenInfo.new(0.25), { TextTransparency = 0, BackgroundTransparency = 0.35 }):Play()
	task.delay(2.6, function()
		if id == noteId then
			TweenService:Create(note, TweenInfo.new(0.5), { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		end
	end)
end

-- Lantern in the dark -----------------------------------------------------------

local function setLantern(on: boolean)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local l = root:FindFirstChild("SoSLantern")
	if on and not l then
		local pl = Instance.new("PointLight")
		pl.Name = "SoSLantern"
		pl.Color = Color3.fromRGB(255, 206, 150)
		pl.Range = 24
		pl.Brightness = 1.4
		pl.Shadows = true
		pl.Parent = root
	elseif not on and l then
		l:Destroy()
	end
end

local function inDark(pos: Vector3): boolean
	for _, v in CollectionService:GetTagged("SoSDark") do
		if v:IsA("BasePart") then
			local q = v.CFrame:PointToObjectSpace(pos)
			local h = v.Size / 2
			if math.abs(q.X) <= h.X and math.abs(q.Y) <= h.Y and math.abs(q.Z) <= h.Z then
				return true
			end
		end
	end
	return false
end

task.spawn(function()
	while true do
		task.wait(0.25)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			setLantern(inDark(root.Position))
		end
	end
end)

-- Side challenge timer ------------------------------------------------------------

local timer = Instance.new("TextLabel")
timer.Name = "SideTimer"
timer.AnchorPoint = Vector2.new(0.5, 0)
timer.Position = UDim2.new(0.5, 0, 0, 64)
timer.Size = UDim2.fromOffset(300, 44)
timer.BackgroundColor3 = Color3.fromRGB(40, 34, 44)
timer.BackgroundTransparency = 0.3
timer.Font = Enum.Font.GothamBold
timer.TextSize = 22
timer.TextColor3 = Color3.fromRGB(255, 226, 180)
timer.Visible = false
timer.Parent = gui
Instance.new("UICorner", timer).CornerRadius = UDim.new(0, 12)

local timerRun = 0
local function showTimer(name: string, limit: number?, gates: number?)
	timerRun += 1
	local id = timerRun
	local t0 = os.clock()
	local passed = 0
	timer.Visible = true
	task.spawn(function()
		while id == timerRun do
			local t = os.clock() - t0
			local text = string.format("%s  %.1f s", name, t)
			if limit then
				text ..= string.format(" / %d", limit)
			end
			if gates and gates > 0 then
				text ..= string.format("   %d/%d", passed, gates)
			end
			timer.Text = text
			task.wait(0.05)
		end
	end)
	return function(n: number)
		passed = n
	end
end
local setPassed: ((number) -> ())? = nil

local function hideTimer()
	timerRun += 1
	timer.Visible = false
end

-- The 3-2-1 count ------------------------------------------------------------------

local count = Instance.new("TextLabel")
count.Name = "Count"
count.AnchorPoint = Vector2.new(0.5, 0.5)
count.Position = UDim2.fromScale(0.5, 0.4)
count.Size = UDim2.fromOffset(240, 140)
count.BackgroundTransparency = 1
count.Font = Enum.Font.FredokaOne
count.TextSize = 110
count.TextColor3 = Color3.fromRGB(255, 240, 210)
count.TextStrokeTransparency = 0.4
count.Visible = false
count.Parent = gui
local countScale = Instance.new("UIScale")
countScale.Parent = count

local function showCount(n: number)
	count.Text = if n > 0 then tostring(n) else "GO!"
	count.Visible = true
	countScale.Scale = 1.5
	TweenService:Create(countScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	local text = count.Text
	task.delay(if n > 0 then 0.75 else 0.9, function()
		if count.Text == text then
			count.Visible = false
		end
	end)
end

-- The Breeze Lift: yours once you have beaten Breezy. A wind column of soft
-- swirls at the top of Cliffside; Movement treats it as an updraft.
local liftMade = false
local function makeLift()
	if liftMade or player:GetAttribute("Side_BreezeRace") ~= true then
		return
	end
	local planet = workspace:FindFirstChild("SoSPlanet")
	local side = planet and planet:FindFirstChild("Side Challenges")
	local course = side and side:FindFirstChild("BreezeRace")
	local spot = course and course:FindFirstChild("BreezeLift")
	if not (spot and spot:IsA("BasePart")) then
		return
	end
	liftMade = true
	local bottom = spot:GetAttribute("Bottom") :: number
	local top = spot:GetAttribute("Top") :: number
	local radius = spot:GetAttribute("Radius") :: number
	local col = Instance.new("Part")
	col.Name = "BreezeLift"
	col.Anchored = true
	col.CanCollide = false
	col.CanQuery = false
	col.CanTouch = false
	col.Transparency = 1
	col.Size = Vector3.new(radius * 2, top - bottom, radius * 2)
	col.CFrame = CFrame.new(spot.Position.X, (top + bottom) / 2, spot.Position.Z)
	col:SetAttribute("Radius", radius)
	col:SetAttribute("Bottom", bottom)
	col:SetAttribute("Top", top)
	local wind = Instance.new("ParticleEmitter")
	wind.Color = ColorSequence.new(Color3.fromRGB(220, 245, 240))
	wind.LightEmission = 0.6
	wind.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.5), NumberSequenceKeypoint.new(1, 1) })
	wind.Size = NumberSequence.new(1, 0.3)
	wind.Speed = NumberRange.new(18, 24)
	wind.Lifetime = NumberRange.new(1, 1.6)
	wind.Rate = 40
	wind.EmissionDirection = Enum.NormalId.Top
	wind.Shape = Enum.ParticleEmitterShape.Cylinder
	wind.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	wind.Parent = col
	-- A soft glowing ring on the ground marks where to step in.
	local ring = spot:Clone()
	ring.Transparency = 0.55
	ring.Parent = col
	col.Parent = workspace
	CollectionService:AddTag(col, "SoSUpdraft")
end
player:GetAttributeChangedSignal("Side_BreezeRace"):Connect(makeLift)
task.defer(makeLift)

-- Events --------------------------------------------------------------------------

ForestEvent.OnClientEvent:Connect(function(kind: string, payload: any)
	if kind == "charges" then
		showCharges(payload)
		if payload < MAX then
			pulse()
			say(if payload == 1 then "Careful! One shield left." else "Ouch, Glitch Goo! A shield took the hit.")
		end
	elseif kind == "side" then
		local action = payload.action
		if action == "start" then
			setPassed = showTimer(tostring(payload.name), payload.limit, payload.gates)
		elseif action == "gate" then
			if setPassed then
				setPassed(payload.gate)
			end
		elseif action == "done" then
			hideTimer()
			local text = "Achievement: " .. tostring(payload.name) .. "!"
			if payload.time then
				text = if payload.newBest
					then string.format("%s  New best: %.1f s!", tostring(payload.name), payload.time)
					elseif payload.first then string.format("%s  Time: %.1f s", text, payload.time)
					else string.format("%s  %.1f s (best %.1f s)", tostring(payload.name), payload.time, payload.best or payload.time)
			elseif not payload.first then
				text = tostring(payload.name) .. " done again!"
			end
			say(text)
		elseif action == "fail" then
			hideTimer()
			say(tostring(payload.text))
		elseif action == "count" then
			showCount(tonumber(payload.n) or 0)
		end
	elseif kind == "note" then
		say(tostring(payload.text))
	elseif kind == "knock" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and typeof(payload.velocity) == "Vector3" then
			root.AssemblyLinearVelocity = payload.velocity
		end
	elseif kind == "lit" then
		say("Checkpoint: " .. tostring(payload.area))
	elseif kind == "fade" then
		fadeTo(0, 0.3)
	elseif kind == "arrive" then
		task.wait(0.15)
		fadeTo(1, 0.45)
	elseif kind == "beam" then
		task.wait(0.25)
		fadeTo(1, 0.6)
		say("Shields out! Back to the " .. tostring(payload.area) .. " checkpoint. Your capsules are safe.")
	end
end)
