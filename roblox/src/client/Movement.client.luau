--!strict
--[[
	Movement (LocalScript, StarterPlayer > StarterPlayerScripts > SoSClient > Movement)

	The Sentinel's platformer movement and its springy, code-driven animation, on
	the player's device (Roblox lets each player's device move its own
	character). It works in the style of the Roblox Platformer template:

	  Run          quick to start, quick to stop, with a bouncy run cycle
	  Jump         hold for higher, tap for a short hop
	  Double jump  jump again in the air, with a front flip
	  Roll         Shift (gamepad X, or the Dash button) on the ground
	  Long jump    jump during a roll: a big forward dive
	  Air dash     Shift in the air: a level burst forward, one per jump
	  Coyote time and jump buffer, so jumps near edges feel fair
	  Bouncy mushrooms launch you; updrafts lift you
	  Falling off the planet, into the pond or into goo puts you back where you
	  last stood, with a poof: no death, only reset

	The game uses the Platformer template's movement on R15 avatars (see the
	README), so normally only the world rules below run. The built-in movement
	is a fallback. Its animation: with an R6 avatar,
	Roblox's own walking animation is switched off and every pose is drawn here
	by turning the six body joints each frame: run, idle breathing, jump, fall,
	flip, roll, dive, and a squash on landing. On an R15 avatar the moves still
	work, with Roblox's own animations.

	All the numbers are in ReplicatedStorage > SoSShared > Tuning.

	Using the Roblox Platformer template's movement instead: copy the template's
	scripts into this place (see the README). When ReplicatedStorage has the
	template's "Platformer" folder, this script leaves running, jumping, rolling,
	dashing and animation to the template, and only keeps the mission's own world
	rules: standing still while a screen is up, water and goo, falling off the
	planet, updrafts and bouncy mushrooms.

	The mission screens (VaultUI) set the player's "SoSScreen" attribute. While a
	screen is up (anything except "hunt"), the character stands still.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local T = require(Shared:WaitForChild("Tuning"))

local player = Players.LocalPlayer
local TAU = 2 * math.pi

-- The Platformer template's movement is in this place: leave the moves to it.
local useTemplate = ReplicatedStorage:WaitForChild("Platformer", 2) ~= nil

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

type Joints = {
	root: Motor6D?,
	rightArm: Motor6D?,
	leftArm: Motor6D?,
	rightLeg: Motor6D?,
	leftLeg: Motor6D?,
}

local character: Model? = nil
local humanoid: Humanoid? = nil
local rootPart: BasePart? = nil
local joints: Joints = {}
local isR6 = false
local mover: LinearVelocity? = nil
local trail: Trail? = nil
local dust: ParticleEmitter? = nil

-- What the body is doing right now. "ground" and "air" are normal movement.
type Action = "ground" | "air" | "roll" | "dash" | "long"
local action: Action = "ground"
local actionStart = 0
local actionDir = Vector3.new(0, 0, -1)

local speed = T.START_SPEED
local lastGroundedAt = 0
local jumped = false -- left the ground by jumping (so no coyote jump)
local jumpCut = false
local doubleJumpReady = true
local airDashReady = true
local lastJumpPress = -math.huge
local lastRollAt = -math.huge
local flipStart = -math.huge -- the double-jump flip
local peakFallSpeed = 0
local lastSafe: CFrame? = nil
local lastSafeAt = 0
local resetting = false
local frozen = false -- anchored while a mission screen is up (template mode)

local function now(): number
	return os.clock()
end

local function screenAllowsMoving(): boolean
	local s = player:GetAttribute("SoSScreen")
	return s == nil or s == "hunt"
end

local function isAirborne(h: Humanoid): boolean
	local s = h:GetState()
	return s == Enum.HumanoidStateType.Freefall or s == Enum.HumanoidStateType.Jumping
end

local function flatDir(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 0.05 then
		f = Vector3.new(fallback.X, 0, fallback.Z)
	end
	if f.Magnitude < 0.01 then
		return Vector3.new(0, 0, -1)
	end
	return f.Unit
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------

local camera = workspace.CurrentCamera
local baseFov = camera.FieldOfView

local function cameraKick(amount: number)
	camera = workspace.CurrentCamera
	if camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	local out = TweenService:Create(camera, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = baseFov + amount })
	out:Play()
	out.Completed:Once(function()
		TweenService:Create(camera, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { FieldOfView = baseFov }):Play()
	end)
end

local function puff(count: number)
	if dust then
		dust:Emit(count)
	end
end

local function setTrail(on: boolean)
	if trail then
		trail.Enabled = on
	end
end

local function poof(at: Vector3)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.one
	p.Position = at
	p.Parent = workspace
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(Color3.fromRGB(250, 240, 222))
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 3) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.4, 0.7)
	e.Speed = NumberRange.new(8, 14)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Drag = 4
	e.Rate = 0
	e.Parent = p
	e:Emit(22)
	task.delay(1.5, function()
		p:Destroy()
	end)
end

---------------------------------------------------------------------------
-- Pose springs: every joint angle chases its target with a little overshoot,
-- which is what makes the body feel springy.
---------------------------------------------------------------------------

type Spring = { x: number, v: number }
local function spring(): Spring
	return { x = 0, v = 0 }
end
local function stepSpring(s: Spring, target: number, dt: number, stiffness: number?, damping: number?)
	local k = stiffness or 320
	local c = damping or 20
	-- Small sub-steps keep the spring stable even when the frame rate drops.
	local n = math.max(1, math.ceil(dt / (1 / 120)))
	local h = dt / n
	for _ = 1, n do
		s.v += (k * (target - s.x) - c * s.v) * h
		s.x += s.v * h
	end
end

local pose = {
	rArm = spring(), -- forward swing, radians (+ = forward)
	lArm = spring(),
	rLeg = spring(),
	lLeg = spring(),
	armOut = spring(), -- arms raised out to the sides
	lean = spring(), -- body pitch (- = leaning forward)
	bob = spring(), -- body up/down offset, studs
	squash = spring(), -- landing dip, studs (springs back)
}
local runPhase = 0

---------------------------------------------------------------------------
-- Setting up a new character
---------------------------------------------------------------------------

local function motor(parent: Instance?, name: string): Motor6D?
	local m = parent and parent:FindFirstChild(name)
	return if m and m:IsA("Motor6D") then m else nil
end

local function onCharacter(model: Model)
	character = model
	local h = model:WaitForChild("Humanoid", 10)
	local r = model:WaitForChild("HumanoidRootPart", 10)
	if character ~= model or not (h and h:IsA("Humanoid") and r and r:IsA("BasePart")) then
		return -- gone already (for example swapped for an R6 avatar)
	end
	humanoid = h
	rootPart = r
	if useTemplate then
		lastSafe = r.CFrame
		resetting = false
		frozen = false
		joints = {}
		isR6 = false
		print("[SoS] Using the Platformer template's movement. The mission adds water, goo, updrafts, bouncy mushrooms and fall resets.")
		return
	end
	h.UseJumpPower = true
	h.JumpPower = T.JUMP_VELOCITY
	h.WalkSpeed = T.START_SPEED
	speed = T.START_SPEED
	action = "ground"
	jumped, jumpCut, doubleJumpReady, airDashReady = false, false, true, true
	lastSafe = r.CFrame
	resetting = false

	isR6 = h.RigType == Enum.HumanoidRigType.R6
	if isR6 then
		local torso = model:WaitForChild("Torso", 5)
		joints = {
			root = motor(r, "RootJoint"),
			rightArm = motor(torso, "Right Shoulder"),
			leftArm = motor(torso, "Left Shoulder"),
			rightLeg = motor(torso, "Right Hip"),
			leftLeg = motor(torso, "Left Hip"),
		}
		-- Switch off Roblox's walking animation: this script animates the body instead.
		local animate = model:FindFirstChild("Animate")
		if animate and animate:IsA("LocalScript") then
			animate.Disabled = true
		end
		for _, j in { joints.rightArm, joints.leftArm, joints.rightLeg, joints.leftLeg } do
			if j then
				j.DesiredAngle = 0
				j.CurrentAngle = 0
			end
		end
		local animator = h:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in animator:GetPlayingAnimationTracks() do
				track:Stop(0)
			end
		end
	else
		joints = {}
		print("[SoS] R15 avatar: the built-in moves use Roblox's own animations. For the full moves, add the Platformer template (see the README).")
	end

	-- The mover that drives rolls and dashes.
	local attach = Instance.new("Attachment")
	attach.Name = "SoSMove"
	attach.Parent = r
	local lv = Instance.new("LinearVelocity")
	lv.Name = "SoSMove"
	lv.Attachment0 = attach
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.MaxForce = math.huge
	lv.Enabled = false
	lv.Parent = r
	mover = lv

	-- A trail for dashes, rolls and long jumps.
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1, 0)
	a0.Parent = r
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1, 0)
	a1.Parent = r
	local tr = Instance.new("Trail")
	tr.Attachment0 = a0
	tr.Attachment1 = a1
	tr.Color = ColorSequence.new(T.TRAIL_COLOR)
	tr.Transparency = NumberSequence.new(0.25, 1)
	tr.Lifetime = 0.3
	tr.LightEmission = 0.5
	tr.FaceCamera = true
	tr.Enabled = false
	tr.Parent = r
	trail = tr

	-- Dust at the feet (an R6 root sits 3 studs above the ground).
	local feet = Instance.new("Attachment")
	feet.Position = Vector3.new(0, -(if isR6 then 3 else h.HipHeight + r.Size.Y / 2), 0)
	feet.Parent = r
	local p = Instance.new("ParticleEmitter")
	p.Color = ColorSequence.new(T.DUST_COLOR)
	p.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 2) })
	p.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	p.Lifetime = NumberRange.new(0.35, 0.65)
	p.Speed = NumberRange.new(6, 11)
	p.SpreadAngle = Vector2.new(85, 5)
	p.EmissionDirection = Enum.NormalId.Top
	p.Acceleration = Vector3.new(0, -8, 0)
	p.Drag = 5
	p.Rate = 0
	p.Parent = feet
	dust = p

	h.StateChanged:Connect(function(_, new)
		if new == Enum.HumanoidStateType.Jumping then
			jumped = true
			jumpCut = false
			pose.bob.v += 6 -- a little lift: the stretch
		elseif new == Enum.HumanoidStateType.Landed then
			if peakFallSpeed >= T.HARD_LANDING_SPEED then
				local hard = math.clamp(peakFallSpeed / 110, 0.35, 1)
				pose.squash.x = -T.LAND_SQUASH * hard
				pose.squash.v = 0
				puff(math.floor(8 + 12 * hard))
			else
				pose.squash.v -= 4
			end
			peakFallSpeed = 0
			-- Jump buffer: a jump pressed just before landing.
			if now() - lastJumpPress <= T.JUMP_BUFFER and screenAllowsMoving() then
				task.defer(function()
					if humanoid == h and not isAirborne(h) then
						h:ChangeState(Enum.HumanoidStateType.Jumping)
					end
				end)
			end
		end
	end)

	print(`[SoS] Movement ready ({if isR6 then "R6, springy animations on" else "R15, Roblox animations"}).`)
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------

local function endAction()
	if mover then
		mover.Enabled = false
	end
	setTrail(false)
	action = if humanoid and isAirborne(humanoid) then "air" else "ground"
end

local function doubleJump(r: BasePart)
	doubleJumpReady = false
	local v = r.AssemblyLinearVelocity
	r.AssemblyLinearVelocity = Vector3.new(v.X, T.DOUBLE_JUMP_VELOCITY, v.Z)
	flipStart = now()
	jumped = true
	jumpCut = true -- the double jump is always full height
	puff(6)
end

local function longJump(h: Humanoid, r: BasePart)
	local d = actionDir
	if mover then
		mover.Enabled = false
	end
	action = "long"
	actionStart = now()
	jumped = true
	jumpCut = true
	doubleJumpReady = false -- a long jump is already a big move (the air dash still works)
	h:ChangeState(Enum.HumanoidStateType.Jumping)
	r.AssemblyLinearVelocity = d * T.LONG_JUMP_FORWARD + Vector3.new(0, T.LONG_JUMP_UP, 0)
	r.CFrame = CFrame.lookAt(r.Position, r.Position + d)
	setTrail(true)
	cameraKick(T.DASH_FOV_KICK)
	puff(10)
end

UserInputService.JumpRequest:Connect(function()
	local h, r = humanoid, rootPart
	if useTemplate or not (h and r) or not screenAllowsMoving() or h.Health <= 0 then
		return
	end
	local t = now()
	-- Count only a new press, not the repeats while the button is held.
	local fresh = t - lastJumpPress > 0.2
	lastJumpPress = t
	if not fresh then
		return
	end
	if action == "roll" then
		longJump(h, r)
		return
	end
	if not isAirborne(h) then
		return -- an ordinary jump: Roblox does it
	end
	if not jumped and t - lastGroundedAt <= T.COYOTE_TIME then
		-- Coyote time: just walked off a ledge.
		jumped = true
		jumpCut = false
		h:ChangeState(Enum.HumanoidStateType.Jumping)
		local v = r.AssemblyLinearVelocity
		r.AssemblyLinearVelocity = Vector3.new(v.X, T.JUMP_VELOCITY, v.Z)
	elseif doubleJumpReady and action ~= "dash" then
		doubleJump(r)
	end
end)

local function jumpHeld(h: Humanoid): boolean
	return h.Jump
		or UserInputService:IsKeyDown(Enum.KeyCode.Space)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
end

local function tryShift()
	local h, r, m = humanoid, rootPart, mover
	if not (h and r and m) or not screenAllowsMoving() or h.Health <= 0 then
		return
	end
	if action == "roll" or action == "dash" then
		return
	end
	local d = flatDir(h.MoveDirection, r.CFrame.LookVector)

	if isAirborne(h) or action == "long" then
		-- Air dash: one per jump, held level so it carries you across a gap.
		if not airDashReady then
			return
		end
		airDashReady = false
		action = "dash"
		actionDir = d
		actionStart = now()
		r.CFrame = CFrame.lookAt(r.Position, r.Position + d)
		m.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		m.VectorVelocity = d * T.AIR_DASH_SPEED + Vector3.new(0, T.AIR_DASH_LIFT, 0)
		m.Enabled = true
		setTrail(true)
		cameraKick(T.DASH_FOV_KICK)
		task.delay(T.AIR_DASH_TIME, function()
			if action == "dash" and rootPart == r then
				endAction()
				local v = r.AssemblyLinearVelocity
				r.AssemblyLinearVelocity = Vector3.new(d.X * T.DASH_EXIT_SPEED, math.min(v.Y, 0), d.Z * T.DASH_EXIT_SPEED)
				speed = T.WALK_SPEED
			end
		end)
	else
		-- Roll: a quick ground dash. Jump during it for a long jump.
		if now() - lastRollAt < T.ROLL_COOLDOWN then
			return
		end
		lastRollAt = now()
		action = "roll"
		actionDir = d
		actionStart = now()
		r.CFrame = CFrame.lookAt(r.Position, r.Position + d)
		m.VelocityConstraintMode = Enum.VelocityConstraintMode.Line
		m.LineDirection = d
		m.LineVelocity = T.ROLL_SPEED
		m.Enabled = true
		setTrail(true)
		puff(8)
		cameraKick(T.DASH_FOV_KICK * 0.6)
		task.delay(T.ROLL_TIME, function()
			if action == "roll" and rootPart == r then
				endAction()
				local v = r.AssemblyLinearVelocity
				r.AssemblyLinearVelocity = Vector3.new(d.X * T.DASH_EXIT_SPEED, v.Y, d.Z * T.DASH_EXIT_SPEED)
				speed = T.WALK_SPEED
			end
		end)
	end
end

if not useTemplate then
	ContextActionService:BindAction("SoSDash", function(_, state)
		if state == Enum.UserInputState.Begin then
			tryShift()
		end
		return Enum.ContextActionResult.Pass
	end, true, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonX)
	pcall(function()
		ContextActionService:SetTitle("SoSDash", "Dash")
		ContextActionService:SetPosition("SoSDash", UDim2.new(1, -170, 1, -70))
	end)
end

---------------------------------------------------------------------------
-- The world: resets, liquids, updrafts, bouncy mushrooms
---------------------------------------------------------------------------

local function resetToSafe()
	local r = rootPart
	if not r or resetting then
		return
	end
	resetting = true
	local target = lastSafe or r.CFrame
	endAction()
	r.AssemblyLinearVelocity = Vector3.zero
	if character then
		character:PivotTo(target + Vector3.new(0, 2, 0))
	end
	poof(target.Position)
	peakFallSpeed = 0
	task.delay(0.3, function()
		resetting = false
	end)
end

-- Water and goo: round pools tagged "SoSWater" with Radius and Top attributes.
local function inLiquid(pos: Vector3): boolean
	for _, w in CollectionService:GetTagged("SoSWater") do
		if w:IsA("BasePart") then
			local radius = w:GetAttribute("Radius")
			local top = w:GetAttribute("Top")
			if type(radius) == "number" and type(top) == "number" then
				local flat = Vector3.new(pos.X - w.Position.X, 0, pos.Z - w.Position.Z)
				if flat.Magnitude < radius and pos.Y < top + 3.2 and pos.Y > top - 8 then
					return true
				end
			end
		end
	end
	return false
end

-- Glitch Goo: parts tagged "SoSGoo" with a Top attribute. A dip is the root
-- inside the part's footprint and lower than just above its surface.
local function inGoo(pos: Vector3): boolean
	local planet = workspace:FindFirstChild("SoSPlanet")
	if planet and planet:GetAttribute("GooDrained") then
		return false
	end
	for _, g in CollectionService:GetTagged("SoSGoo") do
		if g:IsA("BasePart") then
			local top = g:GetAttribute("Top")
			if type(top) == "number" and pos.Y < top + 3.2 and pos.Y > top - 30 then
				local q = g.CFrame:PointToObjectSpace(pos)
				if math.abs(q.X) <= g.Size.X / 2 and math.abs(q.Z) <= g.Size.Z / 2 then
					return true
				end
			end
		end
	end
	return false
end

-- The forest's rules live on the server (ForestService): tell it about goo
-- dips, and hear about doors and beams so a reset never sends you back through.
local forestEvent: RemoteEvent? = nil
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
	local ev = remotes:WaitForChild("ForestEvent", 30)
	if ev and ev:IsA("RemoteEvent") then
		forestEvent = ev
		ev.OnClientEvent:Connect(function(kind: string, payload: any)
			if (kind == "arrive" or kind == "beam") and type(payload) == "table" and typeof(payload.cframe) == "CFrame" then
				lastSafe = payload.cframe
				lastSafeAt = now()
				peakFallSpeed = 0
			end
		end)
	end
end)

local lastGooAt = 0
local function touchGoo()
	local t = now()
	if t - lastGooAt < 1 then
		return
	end
	lastGooAt = t
	resetToSafe()
	if forestEvent then
		forestEvent:FireServer("goo")
	end
end

-- The upward speed an updraft wants at this point, or nil if not in one.
local function updraftAt(pos: Vector3): number?
	for _, u in CollectionService:GetTagged("SoSUpdraft") do
		if u:IsA("BasePart") then
			local radius = u:GetAttribute("Radius")
			local bottom = u:GetAttribute("Bottom")
			local top = u:GetAttribute("Top")
			if type(radius) == "number" and type(bottom) == "number" and type(top) == "number" then
				local flat = Vector3.new(pos.X - u.Position.X, 0, pos.Z - u.Position.Z)
				if flat.Magnitude < radius and pos.Y > bottom and pos.Y < top + 2 then
					return T.UPDRAFT_SPEED * math.clamp((top - pos.Y) / 12, 0, 1)
				end
			end
		end
	end
	return nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- The part under the player's feet, if any.
local function floorPart(r: BasePart): BasePart?
	if character then
		rayParams.FilterDescendantsInstances = { character }
	end
	local hit = workspace:Raycast(r.Position, Vector3.new(0, -4.5, 0), rayParams)
	if hit and hit.Instance:IsA("BasePart") then
		return hit.Instance
	end
	return nil
end

local function resetHeight(): number
	local planet = workspace:FindFirstChild("SoSPlanet")
	local y = planet and planet:GetAttribute("ResetY")
	return if type(y) == "number" then y else -T.RESET_DEPTH
end

---------------------------------------------------------------------------
-- Every frame, right after Roblox reads the controls
---------------------------------------------------------------------------

local lastBounceAt = 0
local lastWallBounceAt = -math.huge

-- Wall bounce (template movement): press jump in the air while touching a
-- wall to kick off it, up and away. The template reads jump after this script
-- each frame, so the bounce is done here, the template's double jump is held
-- back for that press, and a short push keeps the air steering from cancelling
-- the kick. Two close walls make a chimney.
local wasJumpHeld = false

local function wallNormal(r: BasePart): Vector3?
	if character then
		rayParams.FilterDescendantsInstances = { character }
	end
	local best: RaycastResult? = nil
	for k = 0, 7 do
		local a = k / 8 * TAU
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		for _, y in { -0.5, 1 } do
			local hit = workspace:Raycast(r.Position + Vector3.new(0, y, 0), d * T.WALL_BOUNCE_REACH, rayParams)
			if hit and math.abs(hit.Normal.Y) < 0.4 and hit.Instance.CanCollide and (not best or hit.Distance < best.Distance) then
				best = hit
			end
		end
	end
	if best then
		local n = Vector3.new(best.Normal.X, 0, best.Normal.Z)
		if n.Magnitude > 0.1 then
			return n.Unit
		end
	end
	return nil
end

local function wallBounce(h: Humanoid, r: BasePart, n: Vector3)
	lastWallBounceAt = now()
	local model = character
	if model then
		-- Keep the template from spending this press on its double jump, then give
		-- the double jump back, so bounce, bounce, double jump all work.
		model:SetAttribute("canDoubleJump", false)
		task.delay(0.12, function()
			if model.Parent then
				model:SetAttribute("canDoubleJump", true)
			end
		end)
	end
	h:ChangeState(Enum.HumanoidStateType.Jumping)
	r.AssemblyLinearVelocity = n * T.WALL_BOUNCE_OUT + Vector3.new(0, T.WALL_BOUNCE_UP, 0)
	r.CFrame = CFrame.lookAt(r.Position, r.Position + n)
	local att = r:FindFirstChild("RootAttachment") :: Attachment?
	if att then
		local push = Instance.new("LinearVelocity")
		push.Name = "SoSWallPush"
		push.Attachment0 = att
		push.RelativeTo = Enum.ActuatorRelativeTo.World
		push.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		push.PrimaryTangentAxis = Vector3.xAxis
		push.SecondaryTangentAxis = Vector3.zAxis
		push.PlaneVelocity = Vector2.new(n.X, n.Z) * T.WALL_BOUNCE_OUT
		push.MaxForce = 1e6
		push.Parent = r
		task.delay(T.WALL_BOUNCE_PUSH_TIME, function()
			push:Destroy()
		end)
	end
	puff(6)
end

local function templateStep(h: Humanoid, r: BasePart)
	-- Stand still while a mission screen is up. Anchoring works whatever the
	-- movement scripts do with speed and jumping.
	local stop = not screenAllowsMoving()
	if stop ~= frozen then
		frozen = stop
		r.Anchored = stop
		if not stop then
			r.AssemblyLinearVelocity = Vector3.zero
		end
	end
	if stop then
		return
	end
	local t = now()
	local airborne = isAirborne(h)
	local grounded = not airborne and h.FloorMaterial ~= Enum.Material.Air
	local v = r.AssemblyLinearVelocity
	if grounded and t - lastBounceAt > 0.3 then
		local floor = floorPart(r)
		if floor and CollectionService:HasTag(floor, "SoSBouncy") then
			lastBounceAt = t
			h:ChangeState(Enum.HumanoidStateType.Jumping)
			r.AssemblyLinearVelocity = Vector3.new(v.X, T.BOUNCE_VELOCITY, v.Z)
		end
	end
	local lift = updraftAt(r.Position)
	if lift and v.Y < lift then
		r.AssemblyLinearVelocity = Vector3.new(v.X, lift, v.Z)
	end
	local pos = r.Position
	if grounded and t - lastSafeAt > 0.25 and not inLiquid(pos) and not inGoo(pos) then
		local floor = floorPart(r)
		if floor and floor.Anchored and not CollectionService:HasTag(floor, "SoSBouncy") and not CollectionService:HasTag(floor, "SoSSinker") then
			lastSafe = r.CFrame
			lastSafeAt = t
		end
	end
	if inGoo(pos) then
		touchGoo()
	elseif pos.Y < resetHeight() or (grounded and inLiquid(pos)) then
		resetToSafe()
	end
	-- Wall bounce: a new jump press in the air while touching a wall.
	local held = jumpHeld(h)
	if held and not wasJumpHeld and airborne and t - lastWallBounceAt > 0.2 then
		local n = wallNormal(r)
		if n then
			wallBounce(h, r, n)
		end
	end
	wasJumpHeld = held
	-- Slow fall: hold jump while falling to drift down gently.
	if airborne and v.Y < -T.SLOW_FALL_SPEED and jumpHeld(h) and t - lastWallBounceAt > 0.25 then
		local cur = r.AssemblyLinearVelocity
		r.AssemblyLinearVelocity = Vector3.new(cur.X, -T.SLOW_FALL_SPEED, cur.Z)
	end
end

local function step(dt: number)
	local h, r = humanoid, rootPart
	if not (h and r) or h.Health <= 0 then
		return
	end
	if useTemplate then
		templateStep(h, r)
		return
	end

	if not screenAllowsMoving() then
		h.WalkSpeed = 0
		h.JumpPower = 0
		speed = T.START_SPEED
		if action ~= "ground" and action ~= "air" then
			endAction()
		end
		return
	end
	h.JumpPower = T.JUMP_VELOCITY

	local t = now()
	local airborne = isAirborne(h)
	local grounded = not airborne and h.FloorMaterial ~= Enum.Material.Air
	if grounded then
		lastGroundedAt = t
		jumped = false
		doubleJumpReady = true
		airDashReady = true
		if action == "air" then
			action = "ground"
		elseif action == "long" and t - actionStart > 0.15 then
			action = "ground"
			setTrail(false)
		end
	elseif action == "ground" then
		action = "air"
	end

	-- Running: a quick ramp up to full speed, and an instant stop.
	local moving = h.MoveDirection.Magnitude > 0.05
	if moving then
		speed = math.min(T.WALK_SPEED, speed + (T.WALK_SPEED - T.START_SPEED) / T.ACCEL_TIME * dt)
	else
		speed = T.START_SPEED
	end
	if action == "long" then
		h.WalkSpeed = T.LONG_JUMP_FORWARD -- keep the dive's speed while steering
	elseif action ~= "roll" and action ~= "dash" then
		h.WalkSpeed = speed
	end

	local v = r.AssemblyLinearVelocity
	local vy = v.Y
	local changed = false

	-- Short hop: let go of jump while still rising.
	if jumped and not jumpCut and vy > 0 and action == "air" and not jumpHeld(h) then
		vy *= T.JUMP_CUT
		jumpCut = true
		changed = true
	end

	-- Bouncy mushrooms launch you high, with a flip.
	if grounded and t - lastBounceAt > 0.3 then
		local floor = floorPart(r)
		if floor and CollectionService:HasTag(floor, "SoSBouncy") then
			lastBounceAt = t
			h:ChangeState(Enum.HumanoidStateType.Jumping)
			vy = T.BOUNCE_VELOCITY
			changed = true
			jumpCut = true
			pose.squash.x = -0.8
			flipStart = t
		end
	end

	-- Updrafts lift you and give your moves back.
	local lift = updraftAt(r.Position)
	if lift then
		doubleJumpReady = true
		airDashReady = true
		if vy < lift then
			vy = math.min(lift, vy + 220 * dt)
			changed = true
		end
	elseif airborne and vy < 0 and action ~= "dash" then
		vy = math.max(-T.MAX_FALL_SPEED, vy - T.FALL_EXTRA_GRAVITY * dt)
		changed = true
	end
	if airborne and vy < 0 then
		peakFallSpeed = math.max(peakFallSpeed, -vy)
	end
	if changed then
		r.AssemblyLinearVelocity = Vector3.new(v.X, vy, v.Z)
	end

	-- Where to put the player back if they fall: the last solid place they stood.
	local pos = r.Position
	if grounded and action == "ground" and t - lastSafeAt > 0.25 and not inLiquid(pos) then
		local floor = floorPart(r)
		if floor and floor.Anchored and not CollectionService:HasTag(floor, "SoSBouncy") and not CollectionService:HasTag(floor, "SoSSinker") then
			lastSafe = r.CFrame
			lastSafeAt = t
		end
	end
	if pos.Y < resetHeight() or (grounded and inLiquid(pos)) then
		resetToSafe()
	end

	---------------------------------------------------------------------
	-- Pose targets (R6). Angles in radians; + swings a limb forward.
	---------------------------------------------------------------------
	local horizontal = Vector3.new(v.X, 0, v.Z).Magnitude
	local runAmount = if grounded and action == "ground" then math.clamp(horizontal / T.WALK_SPEED, 0, 1) else 0
	runPhase += dt * T.RUN_CYCLE * (0.4 + 0.6 * runAmount)
	local swing = math.sin(runPhase) * T.RUN_SWING * runAmount
	local breathe = math.sin(t * 2.2)

	local rArm, lArm, rLeg, lLeg, armOut, lean, bob = 0, 0, 0, 0, 0, 0, 0
	if action == "roll" then
		rArm, lArm, rLeg, lLeg = 2.4, 2.4, 1.7, 1.7
	elseif action == "dash" then
		rArm, lArm, rLeg, lLeg, armOut, lean = -1.3, -1.3, -0.5, -0.3, 0.3, -1.25
	elseif action == "long" then
		rArm, lArm, rLeg, lLeg, armOut, lean = 3, 3, -0.6, -0.4, 0.15, -1.2
	elseif airborne then
		if vy > 5 then
			-- Rising: arms up, one knee tucked.
			rArm, lArm, rLeg, lLeg, armOut, lean = 2.7, 2.2, 0.9, -0.3, 0.5, -0.1
		else
			-- Falling: arms out for balance, legs ready to land.
			rArm, lArm, rLeg, lLeg, armOut, lean = 0.5, 0.3, 0.4, 0.1, 1.3, 0.05
		end
	elseif runAmount > 0.05 then
		rArm, lArm = swing, -swing
		rLeg, lLeg = -swing, swing
		armOut = 0.15
		lean = -0.18 * runAmount
		bob = math.abs(math.sin(runPhase)) * T.RUN_BOUNCE * runAmount
	else
		-- Idle: a slow breathing bounce and a little sway.
		local sway = math.sin(t * 1.1)
		rArm, lArm = 0.1 * breathe + 0.05 * sway, 0.1 * breathe - 0.05 * sway
		armOut = 0.12 + 0.08 * breathe
		bob = 0.14 * breathe
		lean = 0.05 * sway
	end

	local k = if action == "ground" and runAmount > 0.05 then 520 else 300
	stepSpring(pose.rArm, rArm, dt, k)
	stepSpring(pose.lArm, lArm, dt, k)
	stepSpring(pose.rLeg, rLeg, dt, k)
	stepSpring(pose.lLeg, lLeg, dt, k)
	stepSpring(pose.armOut, armOut, dt)
	stepSpring(pose.lean, lean, dt, 260, 18)
	stepSpring(pose.bob, bob, dt, 400, 22)
	stepSpring(pose.squash, 0, dt, 180, 10)
end

RunService:BindToRenderStep("SoSMovement", Enum.RenderPriority.Input.Value + 1, step)

---------------------------------------------------------------------------
-- Drawing the pose: after Roblox's animation step, turn each joint.
---------------------------------------------------------------------------

local function setLimb(j: Motor6D?, forward: number, out: number, mirror: boolean)
	if not j then
		return
	end
	-- R6 limbs swing about their joint's Z axis; the left side is mirrored.
	local a = if mirror then -forward else forward
	j.Transform = CFrame.Angles(-out, 0, a)
end

RunService.PreSimulation:Connect(function()
	local h, r = humanoid, rootPart
	if not (isR6 and h and r) then
		return
	end
	local t = now()
	setLimb(joints.rightArm, pose.rArm.x, pose.armOut.x, false)
	setLimb(joints.leftArm, pose.lArm.x, pose.armOut.x, true)
	setLimb(joints.rightLeg, pose.rLeg.x, 0.05, false)
	setLimb(joints.leftLeg, pose.lLeg.x, 0.05, true)

	local root = joints.root
	if root then
		-- Body offset in the root's own space: bob, squash and lean...
		local offset = CFrame.new(0, pose.bob.x + pose.squash.x, 0) * CFrame.Angles(pose.lean.x, 0, 0)
		-- ...plus a whole-body spin for the double-jump flip...
		local flipT = (t - flipStart) / 0.42
		if flipT >= 0 and flipT < 1 then
			local e = 1 - (1 - flipT) ^ 2
			offset *= CFrame.Angles(-TAU * e, 0, 0)
		end
		-- ...or a tucked forward roll.
		if action == "roll" then
			local p = math.clamp((t - actionStart) / T.ROLL_TIME, 0, 1)
			offset = CFrame.new(0, -0.6 * math.sin(p * math.pi), 0) * CFrame.Angles(-TAU * p, 0, 0)
		end
		local c0 = root.C0
		root.Transform = c0:Inverse() * offset * c0
	end
end)
