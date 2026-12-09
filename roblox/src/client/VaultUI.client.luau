--!strict
--[[
	VaultUI (LocalScript, StarterPlayer > StarterPlayerScripts > SoSClient > VaultUI)

	All the mission screens, built in code so there is nothing to place by hand:

	  1. Welcome      participant code for the study, and the "never type your real password" warning
	  2. Briefing     the Sentinel's mission and the three attacks that are coming
	     Hunt         no screen: the player explores the planet (HuntHUD draws the counter)
	     Ready        all 10 capsules are home: lock the vault
	  3. Vault        passphrase, 60-second timer, password box and the LIVE STRENGTH METER
	  4. Waves        each attack plays one at a time while the camera watches the vault
	  5. Outcome      Secured, Damaged or Breached
	  6. Debrief      what got in, how long it took, and how to make the password stronger
	  7. Done         results saved

	This script only draws. The server owns the timer, the passphrase, the result and the
	pace of the waves (VaultService), and the capsules (HuntService). The meter runs on
	the device with Strength.luau and never calls the API.

	It keeps the player's "SoSScreen" attribute (on this device only) set to the current
	screen, so Movement knows to hold the character still while a screen is up, and
	HuntHUD knows when to show the capsule counter.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local Strength = require(Shared:WaitForChild("Strength"))
local Mission = require(Shared:WaitForChild("Mission"))
local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local StartSession = remotes:WaitForChild("StartSession") :: RemoteFunction
local OpenVault = remotes:WaitForChild("OpenVault") :: RemoteFunction
local UpdateDraft = remotes:WaitForChild("UpdateDraft") :: RemoteEvent
local SubmitPassword = remotes:WaitForChild("SubmitPassword") :: RemoteFunction
local RetrySubmit = remotes:WaitForChild("RetrySubmit") :: RemoteFunction
local FinishSession = remotes:WaitForChild("FinishSession") :: RemoteFunction
local VaultEvent = remotes:WaitForChild("VaultEvent") :: RemoteEvent
local StartHunt = remotes:WaitForChild("StartHunt") :: RemoteFunction
local HuntEvent = remotes:WaitForChild("HuntEvent") :: RemoteEvent

local player = Players.LocalPlayer

local COLORS = {
	panel = Color3.fromRGB(18, 24, 36),
	field = Color3.fromRGB(38, 46, 64),
	text = Color3.fromRGB(230, 235, 245),
	muted = Color3.fromRGB(160, 170, 190),
	warn = Color3.fromRGB(255, 170, 120),
	good = Color3.fromRGB(95, 211, 138),
	bad = Color3.fromRGB(255, 110, 110),
	blue = Color3.fromRGB(50, 120, 220),
	grey = Color3.fromRGB(80, 90, 110),
	shield = Color3.fromRGB(80, 200, 255),
	capsule = Color3.fromRGB(90, 255, 200),
}
local LABEL_COLORS = {
	["Very Weak"] = Color3.fromRGB(220, 60, 60),
	["Weak"] = Color3.fromRGB(235, 130, 50),
	["Fair"] = Color3.fromRGB(230, 200, 60),
	["Strong"] = Color3.fromRGB(120, 200, 90),
	["Very Strong"] = Color3.fromRGB(40, 170, 90),
}

local function hex(c: Color3): string
	return "#" .. c:ToHex()
end
local function rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

---------------------------------------------------------------------------
-- UI building blocks
---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "SoSVault"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function corner(parent: Instance, radius: number)
	Instance.new("UICorner", parent).CornerRadius = UDim.new(0, radius)
end

local function pad(parent: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.Parent = parent
end

-- A screen: a centred card that stacks its children top to bottom and grows to fit.
local function card(name: string, width: number, anchorY: number?, posY: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, anchorY or 0.5)
	f.Position = UDim2.fromScale(0.5, posY or 0.5)
	f.Size = UDim2.fromOffset(width, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	f.BackgroundColor3 = COLORS.panel
	f.BackgroundTransparency = 0.05
	f.Visible = false
	f.Parent = gui
	corner(f, 14)
	pad(f, 18)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = f
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(60, 80, 110)
	stroke.Thickness = 1.5
	stroke.Parent = f
	return f
end

local orderCounter = 0
local function nextOrder(): number
	orderCounter += 1
	return orderCounter
end

local function label(parent: Instance, size: number?, font: Enum.Font?): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, 0, 0, 0)
	t.AutomaticSize = Enum.AutomaticSize.Y
	t.BackgroundTransparency = 1
	t.TextColor3 = COLORS.text
	t.Font = font or Enum.Font.GothamMedium
	t.TextSize = size or 16
	t.TextWrapped = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.RichText = true
	t.Text = ""
	t.LayoutOrder = nextOrder()
	t.Parent = parent
	return t
end

local function input(parent: Instance, placeholder: string): TextBox
	local box = Instance.new("TextBox")
	box.Size = UDim2.new(1, 0, 0, 42)
	box.BackgroundColor3 = COLORS.field
	box.TextColor3 = Color3.new(1, 1, 1)
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = COLORS.muted
	box.Text = ""
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.Code
	box.TextSize = 20
	box.LayoutOrder = nextOrder()
	box.Parent = parent
	corner(box, 8)
	return box
end

local function button(parent: Instance, text: string, color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 42)
	b.BackgroundColor3 = color or COLORS.blue
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 18
	b.Text = text
	b.AutoButtonColor = true
	b.LayoutOrder = nextOrder()
	b.Parent = parent
	corner(b, 8)
	return b
end

local function bar(parent: Instance, height: number): (Frame, Frame)
	local back = Instance.new("Frame")
	back.Size = UDim2.new(1, 0, 0, height)
	back.BackgroundColor3 = Color3.fromRGB(45, 52, 70)
	back.LayoutOrder = nextOrder()
	back.Parent = parent
	corner(back, height // 2)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = COLORS.blue
	fill.Parent = back
	corner(fill, height // 2)
	return back, fill
end

local function setHint(t: TextLabel, message: string?, default: string)
	t.Text = message or default
	t.TextColor3 = if message then COLORS.warn else COLORS.muted
end

---------------------------------------------------------------------------
-- 1. Welcome: participant code
---------------------------------------------------------------------------

local welcome = card("Welcome", 480)
local welcomeTitle = label(welcome, 26, Enum.Font.GothamBlack)
welcomeTitle.Text = "Sentinels of Security"
welcomeTitle.TextXAlignment = Enum.TextXAlignment.Center
local welcomeWarn = label(welcome, 16)
welcomeWarn.Text = "<b>Before you start:</b> later you will make up a <b>new</b> password for a vault in this game. "
	.. "<font color='#ffaa78'><b>Never type your real Roblox password, or any password you use anywhere else.</b></font>"
local welcomeAsk = label(welcome, 15)
welcomeAsk.Text = "Type the participant code your researcher gave you. It keeps your results anonymous: we never ask for your name."
welcomeAsk.TextColor3 = COLORS.muted
local codeBox = input(welcome, "Participant code, e.g. P001")
local welcomeHint = label(welcome, 14)
local welcomeGo = button(welcome, "Continue")

---------------------------------------------------------------------------
-- 2. Briefing
---------------------------------------------------------------------------

local briefing = card("Briefing", 540)
local briefTitle = label(briefing, 24, Enum.Font.GothamBlack)
briefTitle.Text = "Mission briefing"
local briefBody = label(briefing, 16)
briefBody.Text = table.concat({
	"Sentinel, the Vault's safety system flung all <b>10 Data Capsules</b> across this little planet. Find every one and bring them home to the <b>Vault on the hill</b>.",
	"",
	"<b>Move</b> with WASD or the thumbstick. <b>Space</b> jumps, press it again in the air to <b>double jump</b>. <b>Shift</b> rolls; jump during a roll for a <b>long jump</b>. Shift in the air is an <b>air dash</b>.",
	"",
	"Once all 10 are home, you lock the Vault. You will get a <b>passphrase</b>: a word your password must contain. Build the rest of the password around it. You have <b>60 seconds</b>, and when time runs out, whatever you have typed is used.",
	"",
	"Then three attack waves will try to crack your password:",
	string.format("  <b>Wave 1</b>  %s", Mission.WAVES[1].name),
	string.format("  <b>Wave 2</b>  %s", Mission.WAVES[2].name),
	string.format("  <b>Wave 3</b>  %s", Mission.WAVES[3].name),
	"",
	"Every wave that gets in breaks a shield segment and steals <b>3 capsules</b>. If all three get in, the vault is breached and every capsule is lost.",
}, "\n")
local briefHint = label(briefing, 14)
local briefGo = button(briefing, "Start the hunt")

---------------------------------------------------------------------------
-- 2b. Ready: all 10 capsules are home
---------------------------------------------------------------------------

local ready = card("Ready", 480)
local readyTitle = label(ready, 24, Enum.Font.GothamBlack)
readyTitle.Text = "All 10 capsules are home!"
local readyBody = label(ready, 16)
readyBody.Text = "The Vault hums with light. Now lock it with a password, before the attackers arrive.\n\n"
	.. "Remember: make up a <b>new</b> password. Never type a password you use anywhere else."
local readyHint = label(ready, 14)
local readyGo = button(ready, "Lock the vault")

---------------------------------------------------------------------------
-- 3. Vault: build the password
---------------------------------------------------------------------------

local vaultCard = card("Vault", 500)
local vaultTitle = label(vaultCard, 22, Enum.Font.GothamBlack)
local _timerBack, timerFill = bar(vaultCard, 8)
local vaultInfo = label(vaultCard, 16)
local passwordBox = input(vaultCard, "Type a NEW password for the vault")
local _meterBack, meterFill = bar(vaultCard, 14)
local meterText = label(vaultCard, 16)
local vaultHint = label(vaultCard, 14)
local vaultGo = button(vaultCard, "Confirm")

---------------------------------------------------------------------------
-- 3b. Can't reach the server
---------------------------------------------------------------------------

local unreachable = card("Unreachable", 460)
local unreachableTitle = label(unreachable, 22, Enum.Font.GothamBlack)
unreachableTitle.Text = "Can't reach the vault server"
local unreachableInfo = label(unreachable, 16)
local unreachableGo = button(unreachable, "Retry")

---------------------------------------------------------------------------
-- 4. Waves: banner at the top, status strip at the bottom
---------------------------------------------------------------------------

local waveCard = card("Wave", 560, 0, 0.04)
local waveTitle = label(waveCard, 22, Enum.Font.GothamBlack)
waveTitle.TextXAlignment = Enum.TextXAlignment.Center
local waveExplain = label(waveCard, 15)
waveExplain.TextXAlignment = Enum.TextXAlignment.Center
local waveTicker = label(waveCard, 20, Enum.Font.Code)
waveTicker.TextXAlignment = Enum.TextXAlignment.Center
local _waveBack, waveFill = bar(waveCard, 10)
local waveResult = label(waveCard, 17)
waveResult.TextXAlignment = Enum.TextXAlignment.Center

local strip = Instance.new("Frame")
strip.Name = "VaultStatus"
strip.AnchorPoint = Vector2.new(0.5, 1)
strip.Position = UDim2.new(0.5, 0, 1, -24)
strip.Size = UDim2.fromOffset(460, 64)
strip.BackgroundColor3 = COLORS.panel
strip.BackgroundTransparency = 0.1
strip.Visible = false
strip.Parent = gui
corner(strip, 12)
pad(strip, 10)
local stripLayout = Instance.new("UIListLayout")
stripLayout.FillDirection = Enum.FillDirection.Horizontal
stripLayout.VerticalAlignment = Enum.VerticalAlignment.Center
stripLayout.Padding = UDim.new(0, 8)
stripLayout.SortOrder = Enum.SortOrder.LayoutOrder
stripLayout.Parent = strip

local function stripLabel(text: string, width: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromOffset(width, 40)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextSize = 15
	t.TextColor3 = COLORS.text
	t.Text = text
	t.LayoutOrder = nextOrder()
	t.Parent = strip
	return t
end
stripLabel("Shield", 54)
local segmentBoxes: { Frame } = {}
for _ = 1, Mission.SEGMENTS_TOTAL do
	local s = Instance.new("Frame")
	s.Size = UDim2.fromOffset(46, 22)
	s.BackgroundColor3 = COLORS.shield
	s.LayoutOrder = nextOrder()
	s.Parent = strip
	corner(s, 5)
	table.insert(segmentBoxes, s)
end
local capsuleLabel = stripLabel("", 190)

local function setStatus(segmentsLeft: number, capsulesKept: number)
	for i, s in segmentBoxes do
		local intact = i <= segmentsLeft
		TweenService:Create(s, TweenInfo.new(0.3), {
			BackgroundColor3 = if intact then COLORS.shield else Color3.fromRGB(90, 30, 30),
		}):Play()
	end
	capsuleLabel.Text = string.format("Data Capsules  <font color='%s'>%d / 10</font>", hex(COLORS.capsule), capsulesKept)
	capsuleLabel.RichText = true
end

---------------------------------------------------------------------------
-- 5. Outcome banner
---------------------------------------------------------------------------

local outcomeCard = card("Outcome", 560)
local outcomeTitle = label(outcomeCard, 38, Enum.Font.GothamBlack)
outcomeTitle.TextXAlignment = Enum.TextXAlignment.Center
local outcomeSub = label(outcomeCard, 18)
outcomeSub.TextXAlignment = Enum.TextXAlignment.Center

---------------------------------------------------------------------------
-- 6. Debrief
---------------------------------------------------------------------------

local debrief = card("Debrief", 600)
local debriefTitle = label(debrief, 24, Enum.Font.GothamBlack)
local debriefScroll = Instance.new("ScrollingFrame")
debriefScroll.Size = UDim2.new(1, 0, 0, 300)
debriefScroll.BackgroundTransparency = 1
debriefScroll.BorderSizePixel = 0
debriefScroll.ScrollBarThickness = 6
debriefScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
debriefScroll.CanvasSize = UDim2.new()
debriefScroll.LayoutOrder = nextOrder()
debriefScroll.Parent = debrief
local debriefBody = label(debriefScroll, 16)
debriefBody.Size = UDim2.new(1, -10, 0, 0)
local debriefHint = label(debrief, 14)
local debriefRetry = button(debrief, "Try again with a new passphrase")
local debriefFinish = button(debrief, "Finish mission", COLORS.grey)

---------------------------------------------------------------------------
-- 7. Done
---------------------------------------------------------------------------

local done = card("Done", 460)
local doneTitle = label(done, 24, Enum.Font.GothamBlack)
doneTitle.Text = "Mission complete"
local doneBody = label(done, 16)
doneBody.Text = "Thanks, Sentinel. Your results are saved. Remember: use a long, different password for every account, and never type your real password into a game."
local doneAgain = button(done, "Play again")

---------------------------------------------------------------------------
-- Screen switching and camera
---------------------------------------------------------------------------

type Screen = "welcome" | "briefing" | "hunt" | "ready" | "vault" | "sending" | "unreachable" | "waves" | "outcome" | "debrief" | "done"
local screen: Screen = "welcome"
local cards = { welcome, briefing, ready, vaultCard, unreachable, waveCard, outcomeCard, debrief, done }

-- Every screen change goes through here, so Movement and HuntHUD can follow along.
local function setScreen(s: Screen)
	screen = s
	player:SetAttribute("SoSScreen", s)
end

local function show(which: Frame?, withStrip: boolean?)
	for _, c in cards do
		c.Visible = c == which
	end
	strip.Visible = withStrip == true
end

local camera = workspace.CurrentCamera
local watchingVault = false

local function watchVault()
	if watchingVault then
		return
	end
	local vaultModel = workspace:FindFirstChild("SoSVault")
	local spot = vaultModel and vaultModel:FindFirstChild("CameraSpot")
	if not (spot and spot:IsA("BasePart")) then
		return
	end
	watchingVault = true
	camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	TweenService:Create(camera, TweenInfo.new(1.2, Enum.EasingStyle.Sine), { CFrame = spot.CFrame }):Play()
end

local function releaseCamera()
	if not watchingVault then
		return
	end
	watchingVault = false
	camera.CameraType = Enum.CameraType.Custom
end

---------------------------------------------------------------------------
-- Vault screen
---------------------------------------------------------------------------

local passphrase = ""
local roundSeconds = 60
local draftDirty = false

local function updateMeter()
	local estimate = Strength.estimate(passwordBox.Text, passphrase)
	meterFill.Size = UDim2.fromScale(estimate.fraction, 1)
	meterFill.BackgroundColor3 = LABEL_COLORS[estimate.label]
	meterText.Text = string.format("<b>%s</b>  ·  %.1f bits (estimate)", estimate.label, estimate.bits)
	setHint(vaultHint, estimate.message, "Longer passwords with mixed characters are harder to crack.")
end

local function setTimer(secondsLeft: number)
	vaultTitle.Text = string.format("Lock the vault  ·  %d s", secondsLeft)
	timerFill.Size = UDim2.fromScale(math.clamp(secondsLeft / roundSeconds, 0, 1), 1)
	timerFill.BackgroundColor3 = if secondsLeft <= 10 then COLORS.bad else COLORS.blue
end

local function showVault(reply: any)
	setScreen("vault")
	passphrase = reply.passphrase
	roundSeconds = math.max(reply.secondsLeft, 1)
	setTimer(reply.secondsLeft)
	vaultInfo.Text = string.format(
		'Your passphrase is <b><font color="%s">"%s"</font></b>. Your password must contain it. Add more to make it strong. <font color="%s">(Attempt %d)</font>',
		hex(COLORS.capsule),
		passphrase,
		hex(COLORS.muted),
		reply.attemptNo
	)
	passwordBox.Text = ""
	passwordBox.TextEditable = true
	vaultGo.Text = "Confirm"
	updateMeter()
	show(vaultCard)
	passwordBox:CaptureFocus()
end

local function showUnreachable(message: string)
	setScreen("unreachable")
	unreachableInfo.Text = message
	unreachableGo.Text = "Retry"
	show(unreachable)
end

local function openVault(hintLabel: TextLabel)
	local reply = OpenVault:InvokeServer()
	if reply and reply.status == "ok" then
		showVault(reply)
	else
		setHint(hintLabel, reply and reply.message or "Something went wrong.", "")
	end
end

---------------------------------------------------------------------------
-- Waves, outcome and debrief (driven by the server's VaultEvent)
---------------------------------------------------------------------------

local waveToken = 0 -- stops the ticker of an old wave

local function showSealed(timerExpired: boolean)
	setScreen("waves")
	passwordBox.TextEditable = false
	passwordBox.Text = "" -- don't keep the password on screen
	waveTitle.Text = if timerExpired then "Time's up! The vault is sealed." else "Vault sealed."
	waveExplain.Text = "The attackers are coming. Watch the vault."
	waveTicker.Text = ""
	waveResult.Text = ""
	waveFill.Size = UDim2.fromScale(0, 1)
	setStatus(Mission.SEGMENTS_TOTAL, Mission.CAPSULES_TOTAL)
	show(waveCard, true)
	watchVault()
end

local function onWaveStart(p: any)
	if screen ~= "waves" then
		showSealed(false)
	end
	local info = Mission.waveInfo(p.wave)
	waveToken += 1
	local token = waveToken
	waveTitle.Text = string.format("WAVE %d OF %d  ·  %s", p.index, p.count, string.upper(info.name))
	waveExplain.Text = string.format("%s\n<font color='%s'>%s</font>", info.explain, hex(COLORS.muted), info.rate)
	waveResult.Text = ""
	waveFill.Size = UDim2.fromScale(0, 1)
	waveFill.BackgroundColor3 = Color3.fromRGB(255, 160, 60)
	TweenService:Create(waveFill, TweenInfo.new(p.seconds or 5, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) }):Play()

	-- Cosmetic guesses scrolling past. Never the player's password.
	task.spawn(function()
		local n = 0
		local rng = Random.new()
		while waveToken == token and screen == "waves" do
			n += 1
			waveTicker.Text = "Trying:  " .. Mission.demoGuess(p.wave, n, rng)
			task.wait(if p.wave == 3 then 0.04 else 0.09)
		end
	end)
end

local function onWaveEnd(p: any)
	waveToken += 1
	local info = Mission.waveInfo(p.wave)
	waveFill.Size = UDim2.fromScale(1, 1)
	if p.survived then
		waveFill.BackgroundColor3 = COLORS.good
		waveTicker.Text = "<font color='" .. hex(COLORS.good) .. "'>BLOCKED</font>"
		waveResult.Text = string.format(
			"The %s gave up. Cracking your password this way would take <b>%s</b>.",
			string.lower(info.name),
			Strength.formatDuration(p.ttc_seconds)
		)
	else
		waveFill.BackgroundColor3 = COLORS.bad
		waveTicker.Text = string.format(
			"<font color='%s'>CRACKED in %s</font>",
			hex(COLORS.bad),
			Strength.formatDuration(p.ttc_seconds)
		)
		waveResult.Text = Mission.crackReason(p.wave, p.cracked_by)
			.. string.format("\n<font color='%s'>A shield segment broke and capsules were stolen.</font>", hex(COLORS.warn))
	end
	setStatus(p.segments_left, p.capsules_kept)
end

local function onOutcome(p: any)
	setScreen("outcome")
	local o = Mission.outcomeText(p)
	outcomeTitle.Text = o.title
	outcomeTitle.TextColor3 = rgb(o.rgb)
	outcomeSub.Text = o.subtitle
	setStatus(p.segments_left, p.capsules_kept)
	show(outcomeCard, true)
end

local function waveLine(w: any): string
	local info = Mission.waveInfo(w.wave)
	if w.survived then
		return string.format(
			"<font color='%s'><b>BLOCKED</b></font>  Wave %d, %s. Would take %s.",
			hex(COLORS.good),
			w.wave,
			info.name,
			Strength.formatDuration(w.ttc_seconds)
		)
	end
	return string.format(
		"<font color='%s'><b>CRACKED</b></font>  Wave %d, %s, in %s. %s",
		hex(COLORS.bad),
		w.wave,
		info.name,
		Strength.formatDuration(w.ttc_seconds),
		Mission.crackReason(w.wave, w.cracked_by)
	)
end

local function onDebrief(result: any)
	setScreen("debrief")
	releaseCamera()
	local o = Mission.outcomeText(result.vault)
	debriefTitle.Text = string.format("Debrief  ·  <font color='%s'>%s</font>", hex(rgb(o.rgb)), o.title)

	local lines = {}
	if result.timer_expired then
		table.insert(lines, "<i>Time ran out, so what you had typed was used.</i>")
	end
	table.insert(
		lines,
		string.format(
			"Passphrase <b>\"%s\"</b>  ·  Strength <b><font color='%s'>%s</font></b> (%.1f bits)  ·  %d of 10 capsules kept",
			result.passphrase,
			hex(LABEL_COLORS[result.strength_label] or COLORS.bad),
			result.strength_label,
			result.entropy_bits,
			result.vault.capsules_kept
		)
	)
	table.insert(lines, "")
	table.insert(lines, "<b>What happened</b>")
	for _, w in result.waves do
		table.insert(lines, waveLine(w))
	end
	local first = Mission.firstCrack(result.waves)
	if first then
		table.insert(lines, "")
		table.insert(lines, "<b>In real life</b>")
		table.insert(lines, Mission.waveInfo(first.wave).realWorld)
	end
	table.insert(lines, "")
	table.insert(lines, "<b>How to make it stronger</b>")
	for _, tip in Mission.tips(result) do
		table.insert(lines, "•  " .. tip)
	end
	debriefBody.Text = table.concat(lines, "\n")
	debriefScroll.CanvasPosition = Vector2.zero
	setHint(debriefHint, nil, "Try again to beat your score, or finish to save your results.")
	debriefRetry.Text = "Try again with a new passphrase"
	debriefFinish.Text = "Finish mission"
	show(debrief)
end

local function handleSubmitReply(reply: any)
	if not reply then
		return
	end
	if reply.status == "sealed" then
		-- The first wave may already have started if the reply was slow.
		if screen == "vault" or screen == "sending" or screen == "unreachable" then
			showSealed(reply.timerExpired == true)
		end
	elseif reply.status == "unreachable" then
		showUnreachable(reply.message)
	elseif reply.status ~= "busy" then
		setScreen("vault")
		passwordBox.TextEditable = true
		vaultGo.Text = "Confirm"
		setHint(vaultHint, reply.message or "Something went wrong.", "")
		show(vaultCard)
	end
end

---------------------------------------------------------------------------
-- Buttons and input
---------------------------------------------------------------------------

passwordBox:GetPropertyChangedSignal("Text"):Connect(function()
	if screen ~= "vault" then
		return
	end
	updateMeter() -- instant, local, no network
	draftDirty = true
end)

-- Send the current text to the server a few times a second (not to the API),
-- so timer zero can submit whatever was typed.
task.spawn(function()
	while true do
		task.wait(0.3)
		if draftDirty and screen == "vault" then
			draftDirty = false
			UpdateDraft:FireServer(passwordBox.Text)
		end
	end
end)

local function submit()
	if screen ~= "vault" then
		return
	end
	setScreen("sending")
	passwordBox.TextEditable = false
	vaultGo.Text = "Sealing the vault..."
	handleSubmitReply(SubmitPassword:InvokeServer(passwordBox.Text))
end

welcomeGo.Activated:Connect(function()
	if screen ~= "welcome" then
		return
	end
	local reply = StartSession:InvokeServer(codeBox.Text)
	if reply and reply.status == "ok" then
		setScreen("briefing")
		setHint(briefHint, nil, "Find all 10 capsules, then come back to the Vault.")
		show(briefing)
	else
		setHint(welcomeHint, reply and reply.message or "Something went wrong.", "")
	end
end)

briefGo.Activated:Connect(function()
	if screen ~= "briefing" then
		return
	end
	briefGo.Text = "Landing..."
	local reply = StartHunt:InvokeServer()
	briefGo.Text = "Start the hunt"
	if reply and reply.status == "ok" and reply.canLockNow then
		-- Testing mode (Config.REQUIRE_ALL_CAPSULES = false): skip straight to the lock.
		setScreen("ready")
		setHint(readyHint, "Testing mode: the hunt is skipped (REQUIRE_ALL_CAPSULES is off in Config).", "")
		show(ready)
	elseif reply and reply.status == "ok" then
		setScreen("hunt")
		show(nil)
	else
		setHint(briefHint, reply and reply.message or "Something went wrong. Press the button again.", "")
	end
end)

readyGo.Activated:Connect(function()
	if screen == "ready" then
		openVault(readyHint)
	end
end)

-- All 10 capsules are in the Vault: offer the lock.
HuntEvent.OnClientEvent:Connect(function(kind: string)
	if kind == "allHome" and screen == "hunt" then
		task.wait(1.5) -- let the last capsules fly into the Vault first
		if screen == "hunt" then
			setScreen("ready")
			setHint(readyHint, nil, "The 60-second timer starts when you press the button.")
			show(ready)
		end
	end
end)

vaultGo.Activated:Connect(submit)
passwordBox.FocusLost:Connect(function(enterPressed: boolean)
	if enterPressed then
		submit()
	end
end)

unreachableGo.Activated:Connect(function()
	if screen ~= "unreachable" then
		return
	end
	unreachableGo.Text = "Retrying..."
	handleSubmitReply(RetrySubmit:InvokeServer())
	if screen == "unreachable" then
		unreachableGo.Text = "Retry"
	end
end)

debriefRetry.Activated:Connect(function()
	if screen == "debrief" then
		openVault(debriefHint)
	end
end)

debriefFinish.Activated:Connect(function()
	if screen ~= "debrief" then
		return
	end
	debriefFinish.Text = "Saving..."
	local reply = FinishSession:InvokeServer()
	if reply and reply.status == "ok" then
		setScreen("done")
		show(done)
	else
		debriefFinish.Text = "Finish mission"
		setHint(debriefHint, reply and reply.message or "Couldn't save. Press Finish to try again.", "")
	end
end)

doneAgain.Activated:Connect(function()
	codeBox.Text = ""
	setScreen("welcome")
	setHint(welcomeHint, nil, "Each play is saved under the code you type.")
	show(welcome)
end)

VaultEvent.OnClientEvent:Connect(function(kind: string, payload: any)
	if kind == "tick" and (screen == "vault" or screen == "sending") then
		setTimer(payload)
	elseif kind == "timeUp" then
		passwordBox.TextEditable = false
		handleSubmitReply(payload)
	elseif kind == "waveStart" then
		onWaveStart(payload)
	elseif kind == "waveEnd" then
		onWaveEnd(payload)
	elseif kind == "outcome" then
		onOutcome(payload)
	elseif kind == "debrief" then
		onDebrief(payload)
	end
end)

setHint(welcomeHint, nil, "Codes use letters, digits, - or _.")
setScreen("welcome")
show(welcome)
gui.Parent = player:WaitForChild("PlayerGui")
