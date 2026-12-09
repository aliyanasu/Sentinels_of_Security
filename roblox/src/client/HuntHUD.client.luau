--!strict
--[[
	HuntHUD (LocalScript, StarterPlayer > StarterPlayerScripts > SoSClient > HuntHUD)

	What the player sees during the Hunt, drawn on their device:
	  - The Sentinel device in the bottom-left corner: the capsule counter (always
	    visible while hunting) and a line saying what to do next. Stage 3 grows
	    this into the full device with the minimap.
	  - Short device messages at the top ("Capsule found! 3 / 10 ...").
	  - The capsules bobbing and spinning in place.
	  - Picked-up capsules following the player as little glowing orbs, and flying
	    into the Vault when they slot in.

	This script only draws. The server (HuntService) decides what was picked up.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local PlanetInfo = require(Shared:WaitForChild("PlanetInfo"))
local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local HuntEvent = remotes:WaitForChild("HuntEvent") :: RemoteEvent

local player = Players.LocalPlayer
local TOTAL = PlanetInfo.CAPSULES_TOTAL

local CREAM = Color3.fromRGB(246, 238, 220)
local NAVY = Color3.fromRGB(62, 74, 112)
local GOLD = Color3.fromRGB(240, 206, 120)
local MUTED = Color3.fromRGB(196, 200, 222)

---------------------------------------------------------------------------
-- The device panel and messages
---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "SoSHunt"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function corner(parent: Instance, radius: number)
	Instance.new("UICorner", parent).CornerRadius = UDim.new(0, radius)
end

local device = Instance.new("Frame")
device.Name = "Device"
device.AnchorPoint = Vector2.new(0, 1)
device.Position = UDim2.new(0, 20, 1, -20)
device.Size = UDim2.fromOffset(250, 96)
device.BackgroundColor3 = NAVY
device.BackgroundTransparency = 0.08
device.Visible = false
device.Parent = gui
corner(device, 18)
local stroke = Instance.new("UIStroke")
stroke.Color = CREAM
stroke.Transparency = 0.6
stroke.Thickness = 2
stroke.Parent = device

local deviceTitle = Instance.new("TextLabel")
deviceTitle.BackgroundTransparency = 1
deviceTitle.Position = UDim2.fromOffset(16, 10)
deviceTitle.Size = UDim2.new(1, -32, 0, 14)
deviceTitle.Font = Enum.Font.GothamBold
deviceTitle.TextSize = 11
deviceTitle.TextColor3 = MUTED
deviceTitle.TextXAlignment = Enum.TextXAlignment.Left
deviceTitle.Text = "SENTINEL DEVICE"
deviceTitle.Parent = device

local counter = Instance.new("TextLabel")
counter.BackgroundTransparency = 1
counter.Position = UDim2.fromOffset(16, 26)
counter.Size = UDim2.new(1, -32, 0, 34)
counter.Font = Enum.Font.GothamBlack
counter.TextSize = 28
counter.TextColor3 = CREAM
counter.TextXAlignment = Enum.TextXAlignment.Left
counter.RichText = true
counter.Parent = device

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Position = UDim2.fromOffset(16, 62)
status.Size = UDim2.new(1, -32, 0, 24)
status.Font = Enum.Font.GothamMedium
status.TextSize = 13
status.TextColor3 = MUTED
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextWrapped = true
status.Parent = device

local toast = Instance.new("TextLabel")
toast.Name = "Message"
toast.AnchorPoint = Vector2.new(0.5, 0)
toast.Position = UDim2.new(0.5, 0, 0, 70)
toast.Size = UDim2.fromOffset(520, 0)
toast.AutomaticSize = Enum.AutomaticSize.Y
toast.BackgroundColor3 = NAVY
toast.BackgroundTransparency = 1
toast.TextTransparency = 1
toast.Font = Enum.Font.GothamBold
toast.TextSize = 18
toast.TextColor3 = CREAM
toast.TextWrapped = true
toast.RichText = true
toast.Text = ""
toast.Parent = gui
corner(toast, 14)
local toastPad = Instance.new("UIPadding")
toastPad.PaddingTop = UDim.new(0, 12)
toastPad.PaddingBottom = UDim.new(0, 12)
toastPad.PaddingLeft = UDim.new(0, 18)
toastPad.PaddingRight = UDim.new(0, 18)
toastPad.Parent = toast

local toastToken = 0
local function say(text: string, seconds: number?)
	toastToken += 1
	local token = toastToken
	toast.Text = text
	TweenService:Create(toast, TweenInfo.new(0.2), { BackgroundTransparency = 0.12, TextTransparency = 0 }):Play()
	task.delay(seconds or 3.5, function()
		if toastToken == token then
			TweenService:Create(toast, TweenInfo.new(0.4), { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
		end
	end)
end

local function num(name: string): number
	local v = player:GetAttribute(name)
	return if type(v) == "number" then v else 0
end

local function refresh()
	local found = num("CapsulesFound")
	local carried = num("CapsulesCarried")
	local home = num("CapsulesCollected")
	counter.Text = string.format("Capsules  <font color='#%s'>%d</font> / %d", GOLD:ToHex(), found, TOTAL)
	if home >= TOTAL then
		status.Text = "All home. The Vault is ready."
	elseif carried > 0 then
		status.Text = string.format("%d carried. Bring them to the Vault.", carried)
	elseif home > 0 then
		status.Text = string.format("%d in the Vault. Keep looking!", home)
	else
		status.Text = "Look for the glowing lights."
	end
end

local function screenShowsDevice(): boolean
	local s = player:GetAttribute("SoSScreen")
	return s == nil or s == "hunt" or s == "ready"
end

for _, name in { "CapsulesFound", "CapsulesCarried", "CapsulesCollected" } do
	player:GetAttributeChangedSignal(name):Connect(refresh)
end
player:GetAttributeChangedSignal("SoSScreen"):Connect(function()
	device.Visible = screenShowsDevice() and player:GetAttribute("SoSScreen") ~= nil
end)
refresh()

---------------------------------------------------------------------------
-- Capsules: bob and spin in place (only on this device; the server never moves them)
---------------------------------------------------------------------------

local capsuleFolder = workspace:WaitForChild("SoSCapsules")

---------------------------------------------------------------------------
-- Follow orbs
---------------------------------------------------------------------------

local orbs: { BasePart } = {}

local function makeOrb(at: Vector3): BasePart
	local orb = Instance.new("Part")
	orb.Name = "SoSCarriedCapsule"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.one * 1.3
	orb.Color = GOLD
	orb.Material = Enum.Material.Neon
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.CastShadow = false
	orb.Position = at
	local glow = Instance.new("PointLight")
	glow.Color = GOLD
	glow.Range = 8
	glow.Brightness = 1
	glow.Parent = orb
	orb.Parent = workspace
	return orb
end

local function rootPosition(): Vector3?
	local character = player.Character
	local r = character and character:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r.Position
	end
	return nil
end

local function vaultPosition(): Vector3?
	local vault = workspace:FindFirstChild("SoSVault")
	if vault and vault:IsA("Model") then
		return vault:GetPivot().Position
	end
	return nil
end

local function flyOrbsIntoVault()
	local target = vaultPosition()
	local flying = orbs
	orbs = {}
	for i, orb in flying do
		local goal = (target or orb.Position) + Vector3.new(0, 3, 0)
		task.delay((i - 1) * 0.08, function()
			local t = TweenService:Create(orb, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = goal, Size = Vector3.one * 0.4 })
			t:Play()
			t.Completed:Once(function()
				orb:Destroy()
			end)
		end)
	end
end

local function clearOrbs()
	for _, orb in orbs do
		orb:Destroy()
	end
	orbs = {}
end

---------------------------------------------------------------------------
-- Every frame: capsules bob and spin, orbs trail behind the player
---------------------------------------------------------------------------

RunService.RenderStepped:Connect(function(dt)
	local t = os.clock()

	for _, m in capsuleFolder:GetChildren() do
		if m:IsA("Model") then
			local home = m:GetAttribute("Home")
			local index = m:GetAttribute("Index")
			if typeof(home) == "CFrame" and type(index) == "number" then
				local bob = math.sin(t * 2 + index) * 0.5
				m:PivotTo(home * CFrame.new(0, bob, 0) * CFrame.Angles(0, t * 1.4 + index, 0))
			end
		end
	end

	-- Keep the number of orbs in step with what the server says is carried.
	local carried = num("CapsulesCarried")
	local here = rootPosition()
	while #orbs < carried and here do
		table.insert(orbs, makeOrb(here + Vector3.new(0, 3, 0)))
	end
	while #orbs > carried do
		local orb = table.remove(orbs)
		if orb then
			orb:Destroy()
		end
	end

	if here then
		local n = #orbs
		local alpha = 1 - math.exp(-7 * dt)
		for i, orb in orbs do
			local a = t * 1.8 + (i / math.max(1, n)) * 2 * math.pi
			local goal = here + Vector3.new(math.cos(a) * 3.2, 2.6 + math.sin(t * 3 + i) * 0.4, math.sin(a) * 3.2)
			orb.Position = orb.Position:Lerp(goal, alpha)
		end
	end
end)

---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

HuntEvent.OnClientEvent:Connect(function(kind: string, p: any)
	if kind == "started" then
		clearOrbs()
		refresh()
		say(PlanetInfo.MESSAGES.start, 5)
		task.delay(5.5, function()
			if player:GetAttribute("SoSScreen") == "hunt" and num("CapsulesFound") == 0 then
				say(PlanetInfo.MESSAGES.controls, 6)
			end
		end)
	elseif kind == "picked" then
		-- The new orb starts at the capsule and swoops to the player.
		if typeof(p.position) == "Vector3" then
			table.insert(orbs, makeOrb(p.position))
		end
		say(string.format(PlanetInfo.MESSAGES.found, p.found) .. "\n<font size='14'>" .. PlanetInfo.describe(p.index) .. "</font>")
	elseif kind == "slotted" then
		flyOrbsIntoVault()
		say(string.format(PlanetInfo.MESSAGES.slotted, p.count, if p.count == 1 then "" else "s", p.placed))
	elseif kind == "waiting" then
		say(PlanetInfo.MESSAGES.waiting)
	elseif kind == "allHome" then
		say(PlanetInfo.MESSAGES.allHome, 3)
	end
end)

gui.Parent = player:WaitForChild("PlayerGui")
