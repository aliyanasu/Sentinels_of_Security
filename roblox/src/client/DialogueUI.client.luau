--!strict
--[[
	DialogueUI (LocalScript, StarterPlayerScripts > SoSClient > DialogueUI)

	The talking box at the bottom of the screen, Animal Crossing style. The
	server (Dialogue.luau) sends a speaker and their lines; each line types out
	letter by letter with a little voice blip in that character's pitch.

	  F, Space, click or tap   finish typing the line, then go to the next one
	While the box is open you stand still and the "Talk" prompts are hidden.
	After the last line the server is told, so it can start a game, trade, etc.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local DialogueRemote = remotes:WaitForChild("Dialogue") :: RemoteEvent

local CREAM = Color3.fromRGB(250, 244, 230)
local INK = Color3.fromRGB(70, 58, 70)
local EDGE = Color3.fromRGB(150, 122, 132)
local YOU = Color3.fromRGB(120, 170, 210)
local FONT = Enum.Font.FredokaOne

-- The box ------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "SoSDialogue"
gui.ResetOnSpawn = false
gui.DisplayOrder = 20
gui.IgnoreGuiInset = true
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local box = Instance.new("Frame")
box.Name = "Box"
box.AnchorPoint = Vector2.new(0.5, 1)
box.Position = UDim2.new(0.5, 0, 1, -28)
box.Size = UDim2.new(0.9, 0, 0, 150)
box.BackgroundColor3 = CREAM
box.Parent = gui
local sizeLimit = Instance.new("UISizeConstraint")
sizeLimit.MaxSize = Vector2.new(760, 150)
sizeLimit.Parent = box
Instance.new("UICorner", box).CornerRadius = UDim.new(0, 28)
local stroke = Instance.new("UIStroke")
stroke.Color = EDGE
stroke.Thickness = 3
stroke.Parent = box
local pop = Instance.new("UIScale")
pop.Parent = box

local nameTag = Instance.new("TextLabel")
nameTag.Name = "NameTag"
nameTag.AnchorPoint = Vector2.new(0, 0.5)
nameTag.Position = UDim2.new(0, 26, 0, 0)
nameTag.Size = UDim2.fromOffset(150, 38)
nameTag.AutomaticSize = Enum.AutomaticSize.X
nameTag.Rotation = -3
nameTag.Font = FONT
nameTag.TextSize = 24
nameTag.TextColor3 = Color3.new(1, 1, 1)
nameTag.Parent = box
Instance.new("UICorner", nameTag).CornerRadius = UDim.new(1, 0)
local namePad = Instance.new("UIPadding")
namePad.PaddingLeft = UDim.new(0, 18)
namePad.PaddingRight = UDim.new(0, 18)
namePad.Parent = nameTag

local text = Instance.new("TextLabel")
text.Name = "Text"
text.BackgroundTransparency = 1
text.Position = UDim2.fromOffset(34, 30)
text.Size = UDim2.new(1, -68, 1, -50)
text.Font = FONT
text.TextSize = 26
text.TextColor3 = INK
text.TextWrapped = true
text.TextXAlignment = Enum.TextXAlignment.Left
text.TextYAlignment = Enum.TextYAlignment.Top
text.Parent = box

local nextArrow = Instance.new("TextLabel")
nextArrow.Name = "Next"
nextArrow.BackgroundTransparency = 1
nextArrow.AnchorPoint = Vector2.new(1, 1)
nextArrow.Position = UDim2.new(1, -26, 1, -12)
nextArrow.Size = UDim2.fromOffset(30, 26)
nextArrow.Font = FONT
nextArrow.TextSize = 24
nextArrow.TextColor3 = Color3.fromRGB(232, 150, 120)
nextArrow.Text = "▼"
nextArrow.Visible = false
nextArrow.Parent = box

local blip = Instance.new("Sound")
blip.Name = "DialogueBlip"
blip.SoundId = "rbxasset://sounds/clickfast.wav"
blip.Volume = 0.35
blip.Parent = SoundService

-- Standing still while talking ----------------------------------------------

-- The root part is held in place on this client (it owns its own character),
-- so the platformer movement can't walk or jump while the box is open.
local function setControls(on: boolean)
	local c = player.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		if not on then
			root.AssemblyLinearVelocity = Vector3.zero
		end
		root.Anchored = not on
	end
end

-- Typing ---------------------------------------------------------------------

local advance = false -- set by F / Space / click
local busy = false
local queue: { any } = {}

local function isLetter(ch: string): boolean
	return ch:match("%w") ~= nil
end

local function typeLine(line: string, pitch: number)
	text.Text = line
	text.MaxVisibleGraphemes = 0
	nextArrow.Visible = false
	advance = false
	local count = utf8.len(line) or #line
	local chars = {}
	for _, c in utf8.codes(line) do
		table.insert(chars, utf8.char(c))
	end
	local rng = Random.new()
	for i = 1, count do
		if advance then
			break -- skip to the whole line
		end
		text.MaxVisibleGraphemes = i
		local ch = chars[i] or ""
		if isLetter(ch) and i % 2 == 1 then
			blip.PlaybackSpeed = pitch * rng:NextNumber(0.92, 1.12)
			blip:Play()
		end
		local wait = 0.032
		if ch == "." or ch == "!" or ch == "?" then
			wait = 0.2
		elseif ch == "," then
			wait = 0.1
		end
		task.wait(wait)
	end
	text.MaxVisibleGraphemes = -1
	advance = false
	nextArrow.Visible = true
	local t0 = os.clock()
	while not advance do
		nextArrow.Position = UDim2.new(1, -26, 1, -12 + math.abs(math.sin((os.clock() - t0) * 5)) * -5)
		task.wait()
	end
	advance = false
end

local function onInput(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		advance = true
	end
	return Enum.ContextActionResult.Sink
end

local function run(convo: any)
	busy = true
	gui.Enabled = true
	setControls(false)
	ProximityPromptService.Enabled = false
	ContextActionService:BindActionAtPriority("SoSDialogueNext", onInput, false, 3000, Enum.KeyCode.F, Enum.KeyCode.Space, Enum.KeyCode.Return, Enum.KeyCode.ButtonA, Enum.UserInputType.MouseButton1, Enum.UserInputType.Touch)
	pop.Scale = 0.85
	TweenService:Create(pop, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	for _, l in convo.lines do
		local mine = l.who ~= nil
		nameTag.Text = if mine then (if l.who == "You" then player.DisplayName else l.who) else convo.name
		nameTag.BackgroundColor3 = if mine then YOU else convo.color
		typeLine(l.text, if mine then 0.85 else convo.pitch)
	end
	ContextActionService:UnbindAction("SoSDialogueNext")
	gui.Enabled = false
	DialogueRemote:FireServer(convo.id)
	setControls(true)
	-- A short pause so the F that closed the box doesn't open it again.
	task.wait(0.6)
	ProximityPromptService.Enabled = true
	busy = false
	local nxt = table.remove(queue, 1)
	if nxt then
		run(nxt)
	end
end

DialogueRemote.OnClientEvent:Connect(function(convo: any)
	if type(convo) ~= "table" or type(convo.lines) ~= "table" then
		return
	end
	if busy then
		table.insert(queue, convo)
		return
	end
	task.spawn(run, convo)
end)
