--!strict
--[[
	VaultUI (LocalScript, StarterPlayer > StarterPlayerScripts > SoSClient > VaultUI)

	A simple test screen for the vault, built in code so there is nothing to place by hand:
	  - Briefing: participant code and the "never type your real password" warning.
	  - Vault: passphrase, timer, password box and the LIVE STRENGTH METER.
	  - Result: the three waves, the vault outcome and time-to-crack.

	The meter runs entirely on the player's device using Strength.luau. It never calls
	the API. Only Confirm (or the timer reaching zero on the server) sends the password,
	once, through the server.

	Replace this with the designed UI later: keep the remote calls and Strength.estimate().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Strength = require(ReplicatedStorage:WaitForChild("SoSShared"):WaitForChild("Strength"))
local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local StartSession = remotes:WaitForChild("StartSession") :: RemoteFunction
local OpenVault = remotes:WaitForChild("OpenVault") :: RemoteFunction
local UpdateDraft = remotes:WaitForChild("UpdateDraft") :: RemoteEvent
local SubmitPassword = remotes:WaitForChild("SubmitPassword") :: RemoteFunction
local RetrySubmit = remotes:WaitForChild("RetrySubmit") :: RemoteFunction
local FinishSession = remotes:WaitForChild("FinishSession") :: RemoteFunction
local VaultEvent = remotes:WaitForChild("VaultEvent") :: RemoteEvent

local player = Players.LocalPlayer

local LABEL_COLORS = {
	["Very Weak"] = Color3.fromRGB(220, 60, 60),
	["Weak"] = Color3.fromRGB(235, 130, 50),
	["Fair"] = Color3.fromRGB(230, 200, 60),
	["Strong"] = Color3.fromRGB(120, 200, 90),
	["Very Strong"] = Color3.fromRGB(40, 170, 90),
}
local ATTACK_NAMES = { dictionary = "Dictionary attack", rules = "Rule-based attack", brute_force = "Brute-force attack" }
local CRACK_REASONS = {
	dictionary = "found in the top 1,000 passwords",
	rules = "found in the 50,000 list after simple tricks were undone",
	entropy = "too short or too simple",
}

---------------------------------------------------------------------------
-- Small UI helpers
---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "SoSVault"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(460, 420)
panel.BackgroundColor3 = Color3.fromRGB(22, 28, 40)
panel.Parent = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)
local padding = Instance.new("UIPadding", panel)
for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
	(padding :: any)[side] = UDim.new(0, 16)
end
local layout = Instance.new("UIListLayout", panel)
layout.Padding = UDim.new(0, 8)
layout.SortOrder = Enum.SortOrder.LayoutOrder

local order = 0
local function nextOrder(): number
	order += 1
	return order
end

local function text(height: number, size: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, 0, 0, height)
	t.BackgroundTransparency = 1
	t.TextColor3 = Color3.fromRGB(230, 235, 245)
	t.Font = Enum.Font.GothamMedium
	t.TextSize = size or 16
	t.TextWrapped = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.RichText = true
	t.LayoutOrder = nextOrder()
	t.Parent = panel
	return t
end

local function input(placeholder: string): TextBox
	local box = Instance.new("TextBox")
	box.Size = UDim2.new(1, 0, 0, 40)
	box.BackgroundColor3 = Color3.fromRGB(40, 48, 66)
	box.TextColor3 = Color3.new(1, 1, 1)
	box.PlaceholderText = placeholder
	box.Text = ""
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.Code
	box.TextSize = 18
	box.LayoutOrder = nextOrder()
	box.Parent = panel
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 8)
	return box
end

local function button(label: string, color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 40)
	b.BackgroundColor3 = color or Color3.fromRGB(50, 120, 220)
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 18
	b.Text = label
	b.LayoutOrder = nextOrder()
	b.Parent = panel
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
	return b
end

---------------------------------------------------------------------------
-- Widgets (shown or hidden per screen)
---------------------------------------------------------------------------

local title = text(30, 22)
local info = text(60)
local codeBox = input("Participant code, e.g. P001")
local passwordBox = input("Type a NEW vault code")

-- The live strength meter
local meter = Instance.new("Frame")
meter.Size = UDim2.new(1, 0, 0, 14)
meter.BackgroundColor3 = Color3.fromRGB(45, 52, 70)
meter.LayoutOrder = nextOrder()
meter.Parent = panel
Instance.new("UICorner", meter).CornerRadius = UDim.new(0, 7)
local meterFill = Instance.new("Frame")
meterFill.Size = UDim2.fromScale(0, 1)
meterFill.BackgroundColor3 = LABEL_COLORS["Very Weak"]
meterFill.Parent = meter
Instance.new("UICorner", meterFill).CornerRadius = UDim.new(0, 7)

local meterText = text(22)
local hint = text(40, 14)
local primary = button("Start")
local secondary = button("Finish", Color3.fromRGB(80, 90, 110))

local function show(widgets: { GuiObject })
	for _, child in panel:GetChildren() do
		if child:IsA("GuiObject") then
			child.Visible = table.find(widgets, child) ~= nil
		end
	end
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

type Screen = "briefing" | "vault" | "sending" | "unreachable" | "result"
local screen: Screen = "briefing"
local passphrase = ""
local draftDirty = false

local function updateMeter()
	local estimate = Strength.estimate(passwordBox.Text, passphrase)
	meterFill.Size = UDim2.fromScale(estimate.fraction, 1)
	meterFill.BackgroundColor3 = LABEL_COLORS[estimate.label]
	meterText.Text = string.format("<b>%s</b>  ·  %.1f bits (estimate)", estimate.label, estimate.bits)
	hint.Text = estimate.message or "Longer passwords with mixed characters are harder to crack."
	hint.TextColor3 = if estimate.message then Color3.fromRGB(255, 170, 120) else Color3.fromRGB(160, 170, 190)
end

local function showBriefing(message: string?)
	screen = "briefing"
	title.Text = "Sentinels of Security"
	info.Text = "Make up a <b>new</b> vault code in the next step. Never type your real Roblox password, or any password you use anywhere else."
	hint.Text = message or "Enter the participant code you were given."
	hint.TextColor3 = if message then Color3.fromRGB(255, 170, 120) else Color3.fromRGB(160, 170, 190)
	primary.Text = "Start"
	show({ title, info, codeBox, hint, primary })
end

local function showVault(reply: any)
	screen = "vault"
	passphrase = reply.passphrase
	title.Text = string.format("Lock the vault  ·  %d s", reply.secondsLeft)
	info.Text = string.format(
		'Your password must contain the word <b>"%s"</b>. Add more to make it strong. (Attempt %d)',
		passphrase,
		reply.attemptNo
	)
	passwordBox.Text = ""
	passwordBox.TextEditable = true
	primary.Text = "Confirm"
	updateMeter()
	show({ title, info, passwordBox, meter, meterText, hint, primary })
	passwordBox:CaptureFocus()
end

local function showUnreachable(message: string)
	screen = "unreachable"
	title.Text = "Can't reach the vault server"
	info.Text = message
	primary.Text = "Retry"
	show({ title, info, primary })
end

local function waveLine(w: any): string
	local name = ATTACK_NAMES[w.attack] or ("Wave " .. tostring(w.wave))
	if w.survived then
		return string.format("<font color='#5fd38a'><b>HELD</b>  Wave %d, %s</font> (would take %s)", w.wave, name, Strength.formatDuration(w.ttc_seconds))
	end
	return string.format(
		"<font color='#ff7a7a'><b>CRACKED</b>  Wave %d, %s, in %s</font>: %s",
		w.wave,
		name,
		Strength.formatDuration(w.ttc_seconds),
		CRACK_REASONS[w.cracked_by] or "cracked"
	)
end

local function showResult(result: any)
	screen = "result"
	local outcome = result.vault.outcome
	local heading = if outcome == "secured"
		then "Vault SECURED"
		elseif outcome == "damaged" then "Vault DAMAGED"
		else "Vault BREACHED"
	title.Text = string.format("%s  ·  %d of 10 capsules kept", heading, result.vault.capsules_kept)

	local lines = {}
	if result.timer_expired then
		table.insert(lines, "<i>Time ran out, so your current input was used.</i>")
	end
	table.insert(lines, string.format("Strength: <b>%s</b> (%.1f bits)", result.strength_label, result.entropy_bits))
	for _, w in result.waves do
		table.insert(lines, waveLine(w))
	end
	info.Text = table.concat(lines, "\n")
	info.Size = UDim2.new(1, 0, 0, 200)

	meterFill.Size = UDim2.fromScale(math.clamp(result.entropy_bits / 80, 0, 1), 1)
	meterFill.BackgroundColor3 = LABEL_COLORS[result.strength_label] or LABEL_COLORS["Very Weak"]
	primary.Text = "Try again with a new passphrase"
	secondary.Text = "Finish"
	show({ title, info, meter, primary, secondary })
end

local function handleReply(reply: any)
	if not reply then
		return
	end
	if reply.status == "result" then
		showResult(reply.result)
	elseif reply.status == "unreachable" then
		showUnreachable(reply.message)
	elseif reply.status == "invalid" then
		screen = "vault"
		passwordBox.TextEditable = true
		primary.Text = "Confirm"
		hint.Text = reply.message
		hint.TextColor3 = Color3.fromRGB(255, 170, 120)
	elseif reply.status ~= "busy" then
		screen = "vault"
		passwordBox.TextEditable = true
		primary.Text = "Confirm"
		hint.Text = reply.message or "Something went wrong."
	end
end

local function openVault()
	info.Size = UDim2.new(1, 0, 0, 60)
	local reply = OpenVault:InvokeServer()
	if reply.status == "ok" then
		showVault(reply)
	else
		hint.Text = reply.message
		show({ title, info, hint, primary })
	end
end

---------------------------------------------------------------------------
-- Events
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

primary.Activated:Connect(function()
	if screen == "briefing" then
		local reply = StartSession:InvokeServer(codeBox.Text)
		if reply.status == "ok" then
			openVault()
		else
			showBriefing(reply.message)
		end
	elseif screen == "vault" then
		screen = "sending"
		passwordBox.TextEditable = false
		primary.Text = "Checking..."
		handleReply(SubmitPassword:InvokeServer(passwordBox.Text))
	elseif screen == "unreachable" then
		primary.Text = "Retrying..."
		local reply = RetrySubmit:InvokeServer()
		if reply.status == "unreachable" then
			showUnreachable(reply.message)
		else
			handleReply(reply)
		end
	elseif screen == "result" then
		openVault()
	end
end)

secondary.Activated:Connect(function()
	if screen ~= "result" then
		return
	end
	secondary.Text = "Saving..."
	local reply = FinishSession:InvokeServer()
	if reply.status == "ok" then
		codeBox.Text = ""
		showBriefing("Thanks! Your results are saved. Enter a code to play again.")
	else
		secondary.Text = "Finish"
		info.Text ..= "\n<font color='#ff7a7a'>" .. tostring(reply.message) .. "</font>"
	end
end)

VaultEvent.OnClientEvent:Connect(function(kind: string, payload: any)
	if kind == "tick" and (screen == "vault" or screen == "sending") then
		title.Text = string.format("Lock the vault  ·  %d s", payload)
	elseif kind == "timeUp" then
		passwordBox.TextEditable = false
		handleReply(payload)
	end
end)

showBriefing()
gui.Parent = player:WaitForChild("PlayerGui")
