--!strict
--[[
	Movement (LocalScript, StarterPlayer > StarterPlayerScripts > SoSClient > Movement)

	The Sentinel's springy movement, on the player's device (Roblox lets each
	player's device move its own character). It sits on top of Roblox's own
	controls, so the keyboard, gamepad and mobile thumbstick all keep working,
	and changes how the character moves:

	  - Quick speed-up and stop, and a higher top speed.
	  - A higher jump when the button is held, a short hop when it is tapped.
	  - Coyote time: a jump still works a moment after walking off a ledge.
	  - Jump buffer: a jump pressed just before landing happens on landing.
	  - A snappier fall.
	  - Dash: Shift (or gamepad X, or the Dash button on mobile) for a quick burst
	    forward. Recharges in about 0.6 seconds.
	  - Jump-dash: dash in the air for a burst in the direction you face. One per
	    jump, refilled when you land (and in an updraft).
	  - Updrafts lift you up. Falling off the planet or into the pond puts you back
	    where you last stood, with a little poof: no death, only reset.
	  - Juice: a body dip on landing, a lift on jumping, a lean into the run, a dust
	    puff, a dash trail and a small camera kick.

	All the numbers are in ReplicatedStorage > SoSShared > Tuning.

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

---------------------------------------------------------------------------
-- Character state
---------------------------------------------------------------------------

local character: Model? = nil
local humanoid: Humanoid? = nil
local rootPart: BasePart? = nil
local rootJoint: Motor6D? = nil
local dashMover: LinearVelocity? = nil
local trail: Trail? = nil
local dust: ParticleEmitter? = nil

local speed = T.START_SPEED
local lastGroundedAt = 0
local jumped = false -- left the ground by jumping (so no coyote jump)
local jumpCut = false -- the short-hop cut already happened this jump
local lastJumpPress = -math.huge
local airDashUsed = false
local dashing = false
local lastDashAt = -math.huge
local lastSafe: CFrame? = nil
local lastSafeAt = 0
local resetting = false
local peakFallSpeed = 0

-- Juice springs: a vertical body offset (studs) and a forward lean (radians).
local dip, dipVel = 0, 0
local lean, leanVel = 0, 0

local function now(): number
	return os.clock()
end

local function screenAllowsMoving(): boolean
	local s = player:GetAttribute("SoSScreen")
	-- No mission screens loaded (e.g. VaultUI missing): let the player move.
	return s == nil or s == "hunt"
end

local function isAirborne(h: Humanoid): boolean
	local s = h:GetState()
	return s == Enum.HumanoidStateType.Freefall or s == Enum.HumanoidStateType.Jumping
end

---------------------------------------------------------------------------
-- Setting up a new character
---------------------------------------------------------------------------

local function findRootJoint(model: Model, root: BasePart): Motor6D?
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") and d.Part0 == root then
			return d
		end
	end
	return nil
end

local function onCharacter(model: Model)
	character = model
	local h = model:WaitForChild("Humanoid", 10)
	local r = model:WaitForChild("HumanoidRootPart", 10)
	if not (h and h:IsA("Humanoid") and r and r:IsA("BasePart")) then
		return
	end
	humanoid = h
	rootPart = r
	h.UseJumpPower = true
	h.JumpPower = T.JUMP_VELOCITY
	h.WalkSpeed = T.START_SPEED
	speed = T.START_SPEED
	jumped, jumpCut, airDashUsed, dashing = false, false, false, false
	lastSafe = r.CFrame
	resetting = false

	-- The dash: a velocity mover on the root, switched on for the burst only.
	local attach = Instance.new("Attachment")
	attach.Name = "SoSDash"
	attach.Parent = r
	local mover = Instance.new("LinearVelocity")
	mover.Name = "SoSDash"
	mover.Attachment0 = attach
	mover.RelativeTo = Enum.ActuatorRelativeTo.World
	mover.MaxForce = math.huge
	mover.Enabled = false
	mover.Parent = r
	dashMover = mover

	-- The dash trail, from shoulder height to the hips.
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
	tr.Transparency = NumberSequence.new(0.3, 1)
	tr.Lifetime = 0.25
	tr.LightEmission = 0.4
	tr.FaceCamera = true
	tr.Enabled = false
	tr.Parent = r
	trail = tr

	-- The dust puff at the feet.
	local feet = Instance.new("Attachment")
	feet.Position = Vector3.new(0, -(h.HipHeight + r.Size.Y / 2), 0)
	feet.Parent = r
	local p = Instance.new("ParticleEmitter")
	p.Color = ColorSequence.new(T.DUST_COLOR)
	p.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 1.8) })
	p.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	p.Lifetime = NumberRange.new(0.35, 0.6)
	p.Speed = NumberRange.new(6, 10)
	p.SpreadAngle = Vector2.new(80, 5)
	p.EmissionDirection = Enum.NormalId.Top
	p.Acceleration = Vector3.new(0, -8, 0)
	p.Drag = 5
	p.Rate = 0
	p.Parent = feet
	dust = p

	rootJoint = findRootJoint(model, r)

	h.StateChanged:Connect(function(_, new)
		if new == Enum.HumanoidStateType.Jumping then
			jumped = true
			jumpCut = false
			dip, dipVel = 0, 8 -- a little lift: the "stretch"
		elseif new == Enum.HumanoidStateType.Landed or new == Enum.HumanoidStateType.Running then
			if new == Enum.HumanoidStateType.Landed or jumped or peakFallSpeed > 0 then
				-- Landing juice, scaled by how hard the fall was.
				if peakFallSpeed >= T.HARD_LANDING_SPEED then
					local hard = math.clamp(peakFallSpeed / 120, 0.3, 1)
					dip, dipVel = -T.LAND_DIP * hard, 0
					if dust then
						dust:Emit(math.floor(8 + 10 * hard))
					end
				end
				peakFallSpeed = 0
			end
			jumped = false
			airDashUsed = false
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
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

---------------------------------------------------------------------------
-- Jumping: coyote time and jump buffer
---------------------------------------------------------------------------

UserInputService.JumpRequest:Connect(function()
	local h = humanoid
	if not h or not screenAllowsMoving() then
		return
	end
	local t = now()
	-- Count only a new press, not the repeats while the button is held.
	local fresh = t - lastJumpPress > 0.2
	lastJumpPress = t
	if not fresh then
		return
	end
	local r = rootPart
	if r and h:GetState() == Enum.HumanoidStateType.Freefall and not jumped and t - lastGroundedAt <= T.COYOTE_TIME then
		jumped = true
		jumpCut = false
		h:ChangeState(Enum.HumanoidStateType.Jumping)
		local v = r.AssemblyLinearVelocity
		r.AssemblyLinearVelocity = Vector3.new(v.X, T.JUMP_VELOCITY, v.Z)
	end
end)

local function jumpHeld(h: Humanoid): boolean
	return h.Jump
		or UserInputService:IsKeyDown(Enum.KeyCode.Space)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
end

---------------------------------------------------------------------------
-- Dash and jump-dash
---------------------------------------------------------------------------

local camera = workspace.CurrentCamera
local baseFov = camera.FieldOfView

local function cameraKick()
	camera = workspace.CurrentCamera
	if camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	local out = TweenService:Create(camera, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = baseFov + T.DASH_FOV_KICK })
	out:Play()
	out.Completed:Once(function()
		TweenService:Create(camera, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { FieldOfView = baseFov }):Play()
	end)
end

local function tryDash()
	local h, r, mover = humanoid, rootPart, dashMover
	if not (h and r and mover) or dashing or not screenAllowsMoving() or h.Health <= 0 then
		return
	end
	if now() - lastDashAt < T.DASH_COOLDOWN then
		return
	end
	local inAir = isAirborne(h)
	if inAir and airDashUsed then
		return
	end

	-- Dash where the stick points; standing still, dash the way you face.
	local d = h.MoveDirection
	if d.Magnitude < 0.1 then
		d = r.CFrame.LookVector
	end
	d = Vector3.new(d.X, 0, d.Z)
	if d.Magnitude < 0.01 then
		return
	end
	d = d.Unit

	dashing = true
	lastDashAt = now()
	if inAir then
		airDashUsed = true
		-- In the air the burst holds you level (plus a little lift), so it carries you across a gap.
		mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		mover.VectorVelocity = d * T.DASH_SPEED + Vector3.new(0, T.AIR_DASH_LIFT, 0)
	else
		-- On the ground only the forward speed is held, so slopes and gravity still work.
		mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Line
		mover.LineDirection = d
		mover.LineVelocity = T.DASH_SPEED
		if dust then
			dust:Emit(6)
		end
	end
	mover.Enabled = true
	if trail then
		trail.Enabled = true
	end
	r.CFrame = CFrame.lookAt(r.Position, r.Position + d)
	leanVel -= 6
	cameraKick()

	task.delay(T.DASH_TIME, function()
		mover.Enabled = false
		if rootPart == r then
			local v = r.AssemblyLinearVelocity
			local keep = d * T.DASH_EXIT_SPEED
			r.AssemblyLinearVelocity = Vector3.new(keep.X, math.min(v.Y, T.AIR_DASH_LIFT), keep.Z)
		end
		speed = T.WALK_SPEED
		dashing = false
		task.delay(0.12, function()
			if trail and not dashing then
				trail.Enabled = false
			end
		end)
	end)
end

ContextActionService:BindAction("SoSDash", function(_, state)
	if state == Enum.UserInputState.Begin then
		tryDash()
	end
	return Enum.ContextActionResult.Pass
end, true, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonX)
ContextActionService:SetTitle("SoSDash", "Dash")
ContextActionService:SetPosition("SoSDash", UDim2.new(1, -170, 1, -70))

---------------------------------------------------------------------------
-- Falling off, the pond, and updrafts
---------------------------------------------------------------------------

local poofColor = Color3.fromRGB(246, 238, 220)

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
	e.Color = ColorSequence.new(poofColor)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 3) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.4, 0.7)
	e.Speed = NumberRange.new(8, 14)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Drag = 4
	e.Rate = 0
	e.Parent = p
	e:Emit(20)
	task.delay(1.5, function()
		p:Destroy()
	end)
end

local function resetToSafe()
	local r, h = rootPart, humanoid
	if not (r and h) or resetting then
		return
	end
	resetting = true
	local target = lastSafe or r.CFrame
	if dashMover then
		dashMover.Enabled = false
	end
	dashing = false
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

local function inWater(pos: Vector3): boolean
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

-- Returns the upward speed an updraft wants at this point, or nil if not in one.
local function updraftAt(pos: Vector3): number?
	for _, u in CollectionService:GetTagged("SoSUpdraft") do
		if u:IsA("BasePart") then
			local radius = u:GetAttribute("Radius")
			local bottom = u:GetAttribute("Bottom")
			local top = u:GetAttribute("Top")
			if type(radius) == "number" and type(bottom) == "number" and type(top) == "number" then
				local flat = Vector3.new(pos.X - u.Position.X, 0, pos.Z - u.Position.Z)
				if flat.Magnitude < radius and pos.Y > bottom and pos.Y < top + 2 then
					-- Full lift low down, easing off near the top so you float there.
					return T.UPDRAFT_SPEED * math.clamp((top - pos.Y) / 12, 0, 1)
				end
			end
		end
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

local function step(dt: number)
	local h, r = humanoid, rootPart
	if not (h and r) or h.Health <= 0 then
		return
	end

	if not screenAllowsMoving() then
		h.WalkSpeed = 0
		h.JumpPower = 0
		speed = T.START_SPEED
		return
	end
	h.JumpPower = T.JUMP_VELOCITY

	local t = now()
	local airborne = isAirborne(h)
	local grounded = not airborne and h.FloorMaterial ~= Enum.Material.Air
	if grounded then
		lastGroundedAt = t
	end

	-- Running: a quick ramp up to full speed, and an instant stop.
	local moving = h.MoveDirection.Magnitude > 0.05
	if moving then
		speed = math.min(T.WALK_SPEED, speed + (T.WALK_SPEED - T.START_SPEED) / T.ACCEL_TIME * dt)
	else
		speed = T.START_SPEED
	end
	if not dashing then
		h.WalkSpeed = speed
	end

	local v = r.AssemblyLinearVelocity
	local vy = v.Y
	local changed = false

	-- Short hop: let go of jump while still rising and the jump is cut short.
	if jumped and not jumpCut and vy > 0 and not dashing and not jumpHeld(h) then
		vy *= T.JUMP_CUT
		jumpCut = true
		changed = true
	end

	-- Updrafts lift you, and give back the jump-dash.
	local lift = updraftAt(r.Position)
	if lift then
		airDashUsed = false
		if vy < lift then
			vy = math.min(lift, vy + 220 * dt)
			changed = true
		end
	elseif airborne and vy < 0 and not dashing then
		-- A snappier fall.
		vy = math.max(-T.MAX_FALL_SPEED, vy - T.FALL_EXTRA_GRAVITY * dt)
		changed = true
	end
	if airborne and vy < 0 then
		peakFallSpeed = math.max(peakFallSpeed, -vy)
	end
	if changed then
		r.AssemblyLinearVelocity = Vector3.new(v.X, vy, v.Z)
	end

	-- Where to put the player back if they fall: the last place they stood on solid ground.
	local pos = r.Position
	if grounded and not dashing and t - lastSafeAt > 0.25 and not inWater(pos) then
		lastSafe = r.CFrame
		lastSafeAt = t
	end
	if pos.Y < resetHeight() or (grounded and inWater(pos)) then
		resetToSafe()
	end

	-- Juice springs: settle the dip and lean back to zero.
	local target = if moving and grounded then -0.08 * (speed / T.WALK_SPEED) else 0
	dipVel += (-160 * dip - 14 * dipVel) * dt
	dip += dipVel * dt
	leanVel += (-140 * (lean - target) - 12 * leanVel) * dt
	lean += leanVel * dt
	dip = math.clamp(dip, -1.2, 0.8)
	lean = math.clamp(lean, -0.5, 0.3)
end

RunService:BindToRenderStep("SoSMovement", Enum.RenderPriority.Input.Value + 1, step)

-- Apply the dip and lean to the body after animations have played, so they add to them.
-- If no animation rewrote the joint since last frame, last frame's offset is taken off
-- first, so the offsets never pile up.
local lastWritten: CFrame? = nil
local lastUndo = CFrame.identity
RunService.PreSimulation:Connect(function()
	local j, r, h = rootJoint, rootPart, humanoid
	if not (j and r and h) or j.Parent == nil then
		lastWritten = nil
		return
	end
	local current = j.Transform
	if lastWritten and current:FuzzyEq(lastWritten, 1e-4) then
		current = lastUndo * current
	end
	if math.abs(dip) < 0.001 and math.abs(lean) < 0.001 then
		if lastWritten then
			j.Transform = current
			lastWritten = nil
		end
		return
	end
	-- Pivot at the feet, worked out in the root's own space, then turned into the joint's space.
	local feet = h.HipHeight + r.Size.Y / 2
	local offset = CFrame.new(0, -feet + dip, 0) * CFrame.Angles(lean, 0, 0) * CFrame.new(0, feet, 0)
	local c0 = j.C0
	local inJointSpace = c0:Inverse() * offset * c0
	local written = inJointSpace * current
	j.Transform = written
	lastWritten = written
	lastUndo = inJointSpace:Inverse()
end)
