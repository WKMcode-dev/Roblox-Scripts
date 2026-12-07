--[[
	AIMBOT GLOBAL — Venice
	Sem HttpGet, sem loadstring, sem dependência de jogo.

	DESIGN:
	- Dono único do input. Mouse = só delta. Cursor = pin absoluto. Camera = CFrame.
	- Drive em espaço ANGULAR (yaw/pitch). Passo exponencial: nunca ultrapassa o erro.
	- Camera é o modo padrão: aplica CFrame depois do controlador, sem brigar com o mouse.
	- Grude parametrizado: controla constante de tempo, histerese, delay e tolerância de fuga.
	- Trava de troca: alvo sob o cursor só é trocado com vantagem grande.
	- Ponto de mira em espaço local do HumanoidRootPart + feed-forward de velocidade suavizado.
	- Alvos = jogadores + modelos com Humanoid (NPC/bot), de qualquer jogo.
	- TeamCheck com modos Auto/Team/Color/Attr/Whitelist e detecção de FFA.
	- UI arrastável, minimizável, com botão de colapso. RightShift esconde.
]]

local genv = (getgenv and getgenv()) or _G
local cloneref = cloneref or function(x) return x end

local Players = cloneref(game:GetService("Players"))
local RunService = cloneref(game:GetService("RunService"))
local UserInputService = cloneref(game:GetService("UserInputService"))
local Stats = cloneref(game:GetService("Stats"))
local LocalPlayer = Players.LocalPlayer

local mousemoverel = mousemoverel or (Input and Input.MouseMove)
local mousemoveabs = mousemoveabs

local clamp, rad, deg = math.clamp, math.rad, math.deg
local atan2, asin, abs, sqrt, exp = math.atan2, math.asin, math.abs, math.sqrt, math.exp
local tick = tick

if not Drawing then
	error("[AIMBOT] Executor sem Drawing.new. Sem overlay não dá pra rodar.")
end

local Config

local State = {
	Running = false,
	Target = nil,
	PointLocal = nil,
	Vel = nil,
	CursorPoint = nil,
	LockTime = 0,
	PrevErrorSign = 0,
	OriginalSens = UserInputService.MouseDeltaSensitivity or 1,
	SensZeroed = false,
	DegPerCount = clamp(0.0448 * (UserInputService.MouseDeltaSensitivity or 1), 0.004, 0.6),
	PrevYaw = 0,
	LastCountsX = 0,
	Typing = false,
	Connections = {},
}

local losCache = {}
local descCache = {}
local npcs = {}

--// ---------------------------------------------------------------------------
--// DRAWING BASE
--// ---------------------------------------------------------------------------

local function newDrawing(class)
	local ok, obj = pcall(function()
		return Drawing.new(class)
	end)
	if ok then return obj end
end

local function setZ(obj, z)
	if obj then pcall(function() obj.ZIndex = z end) end
end

local FovCircle = newDrawing("Circle")
local FovOutline = newDrawing("Circle")
local Tracer = newDrawing("Line")
local Hud = newDrawing("Text")

if FovCircle then
	FovCircle.Thickness = 1
	FovCircle.NumSides = 72
	FovCircle.Transparency = 1
	FovCircle.Filled = false
	FovCircle.Color = Color3.fromRGB(255, 255, 255)
	FovCircle.Visible = false
	setZ(FovCircle, 1)
end

if FovOutline then
	FovOutline.Thickness = 2
	FovOutline.NumSides = 72
	FovOutline.Transparency = 1
	FovOutline.Filled = false
	FovOutline.Color = Color3.fromRGB(0, 0, 0)
	FovOutline.Visible = false
	setZ(FovOutline, 1)
end

if Tracer then
	Tracer.Thickness = 1
	Tracer.Transparency = 0.5
	Tracer.Color = Color3.fromRGB(160, 200, 255)
	Tracer.Visible = false
	setZ(Tracer, 2)
end

if Hud then
	Hud.Size = 13
	Hud.Center = false
	Hud.Outline = true
	Hud.Color = Color3.fromRGB(200, 200, 205)
	Hud.Visible = false
	setZ(Hud, 3)
end

--// ---------------------------------------------------------------------------
--// UTIL
--// ---------------------------------------------------------------------------

local CHAINS = {
	Head = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" },
	Chest = { "UpperTorso", "Torso", "Head", "HumanoidRootPart" },
	Root = { "HumanoidRootPart" },
}

local descendants

local function getAimPart(model)
	local chain = CHAINS[Config.Bone] or CHAINS.Head
	for _, name in ipairs(chain) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	for _, d in ipairs(descendants(model)) do
		if d:IsA("BasePart") then
			return d
		end
	end
	return nil
end

local function getRoot(model)
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

function descendants(inst)
	if not inst then return {} end
	local rec = descCache[inst]
	if rec and tick() - rec.t < 0.5 then
		return rec.list
	end
	local ok, list = pcall(function()
		return inst:GetDescendants()
	end)
	list = (ok and list) or {}
	descCache[inst] = { t = tick(), list = list }
	return list
end

local function isVisible(model, part)
	local rec = losCache[model]
	if rec and tick() - rec.t < Config.LOSCache then
		return rec.v
	end

	local cam = workspace.CurrentCamera
	local visible = false

	if cam then
		local ignore = { cam }
		for _, d in ipairs(descendants(LocalPlayer.Character)) do
			ignore[#ignore + 1] = d
		end
		for _, d in ipairs(descendants(model)) do
			ignore[#ignore + 1] = d
		end
		local ok, blockers = pcall(function()
			return cam:GetPartsObscuringTarget({ part.Position }, ignore)
		end)
		visible = ok and #blockers == 0
	end

	losCache[model] = { t = tick(), v = visible }
	return visible
end

local function worldToScreen(cam, pos)
	local v, onScreen = cam:WorldToViewportPoint(pos)
	if not onScreen or v.Z <= 0 then return nil end
	return Vector2.new(v.X, v.Y)
end

local function serverPing()
	local ok, value = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	if ok and value then
		return value / 1000
	end
	return 0
end

local function normalizeAngle(a)
	while a > 180 do a = a - 360 end
	while a < -180 do a = a + 360 end
	return a
end

local function lookAngles(dir)
	local unit = dir.Unit
	return deg(atan2(-unit.X, -unit.Z)), deg(asin(clamp(unit.Y, -1, 1)))
end

--// ---------------------------------------------------------------------------
--// NPC / BOT
--// ---------------------------------------------------------------------------

local function npcOk(model)
	if not model or not model.Parent then return false end
	if model == LocalPlayer.Character then return false end
	if Players:GetPlayerFromCharacter(model) then return false end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return false end
	return true
end

local function tryAddNpc(obj)
	local model = obj
	if obj:IsA("Humanoid") then
		model = obj.Parent
	end
	if not model or not model:IsA("Model") or npcs[model] then return end
	if Players:GetPlayerFromCharacter(model) then return end
	task.spawn(function()
		for _ = 1, 8 do
			if npcOk(model) then
				npcs[model] = true
				return
			end
			if not model.Parent then return end
			task.wait(0.35)
		end
	end)
end

local function scanNpcs()
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Humanoid") then
			tryAddNpc(obj)
		end
	end
end

local function pruneNpcs()
	for model in pairs(npcs) do
		if not npcOk(model) then
			npcs[model] = nil
			losCache[model] = nil
			descCache[model] = nil
		end
	end
end

--// ---------------------------------------------------------------------------
--// TIME / ALIADO
--// ---------------------------------------------------------------------------

local ATTR_KEYS = { "Team", "TeamId", "TeamName", "Faction", "Side", "Group" }

local function teamId(player)
	if not player then return nil end
	if Config.TeamMode == "Team" then
		return player.Team and tostring(player.Team)
	end
	if Config.TeamMode == "Color" then
		return player.TeamColor and player.TeamColor.Name
	end
	if Config.TeamMode == "Attr" then
		local v = player:GetAttribute(Config.TeamKey)
		return v ~= nil and tostring(v) or nil
	end

	local t = player.Team and tostring(player.Team)
	if t then return t end

	local c = player.TeamColor and player.TeamColor.Name
	if c and c ~= "White" and c ~= "Medium stone grey" then
		return c
	end

	for _, key in ipairs(ATTR_KEYS) do
		local a = player:GetAttribute(key)
		if a ~= nil then return tostring(a) end
	end

	return nil
end

-- devolve true quando há separação real de times na partida
local function teamsActive()
	if not Config.TeamCheck then return false end
	if Config.TeamMode ~= "Auto" then return true end

	local mine = teamId(LocalPlayer)
	local ids = {}
	local distinct = 0

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer then
			local id = teamId(player)
			if id and not ids[id] then
				ids[id] = true
				distinct += 1
			end
		end
	end

	if mine == nil then
		return distinct >= 2
	end
	return distinct >= 2 or (distinct == 1 and not ids[mine])
end

local function inAllies(player)
	if not player then return false end
	local name = player.Name:lower()
	for _, ally in ipairs(Config.Allies) do
		if ally:lower() == name then return true end
	end
	return false
end

local function isEnemy(entry, teams)
	if not Config.TeamCheck then return true end
	if entry.plr then
		if inAllies(entry.plr) then return false end
		if not teams then return true end
		local mine = teamId(LocalPlayer)
		local theirs = teamId(entry.plr)
		if mine == nil or theirs == nil then return true end
		return mine ~= theirs
	end
	return Config.NPCEnemy
end

--// ---------------------------------------------------------------------------
--// MORTE
--// ---------------------------------------------------------------------------

local function isDead(entry)
	local model = entry.model
	if not model or not model.Parent then return true end
	if entry.plr then
		if entry.plr.Character ~= model then return true end
		if Players:GetPlayerFromCharacter(model) ~= entry.plr then return true end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return true end
	local ok, st = pcall(function()
		return hum:GetState()
	end)
	if ok and (st == Enum.HumanoidStateType.Dead or st == Enum.HumanoidStateType.Physics) then
		return true
	end
	return false
end

--// ---------------------------------------------------------------------------
--// PARÂMETROS DERIVADOS DO GRUDE
--// ---------------------------------------------------------------------------

local function strength()
	return clamp(Config.Strength, 0, 1)
end

local function filterTau()
	local s = strength()
	return 0.10 - s * 0.085
end

local function switchFactor()
	return 1 - 0.5 * strength()
end

local function switchDelay()
	return Config.SwitchDelay + 0.35 * strength()
end

local function releaseFov()
	return Config.FOV * (1 + 0.6 * strength())
end

--// ---------------------------------------------------------------------------
--// PONTO DE MIRA
--// ---------------------------------------------------------------------------

local function aimPoint(part, dt)
	local model = part.Parent
	local root = model and getRoot(model)

	if not root then
		State.PointLocal = nil
		return part.Position, nil
	end

	local base = part.Position
	local tau = filterTau()

	if Config.Prediction > 0 then
		local ok, vel = pcall(function()
			return root.AssemblyLinearVelocity
		end)
		if ok and vel then
			State.Vel = State.Vel and State.Vel:Lerp(vel, 0.35) or vel
			local smooth = State.Vel
			if smooth.Magnitude > 90 then
				smooth = smooth.Unit * 90
			end
			local lead = Config.Prediction * (0.0167 + serverPing() * 0.5 + tau * 0.5)
			base = base + Vector3.new(smooth.X, smooth.Y * Config.VerticalLead, smooth.Z) * lead
		end
	end

	local raw = root.CFrame:PointToObjectSpace(base)

	if not State.PointLocal then
		State.PointLocal = raw
	else
		local alpha = clamp(1 - exp(-dt / math.max(tau, 0.001)), 0, 1)
		State.PointLocal = State.PointLocal:Lerp(raw, alpha)
	end

	return root.CFrame:PointToWorldSpace(State.PointLocal), raw
end

--// ---------------------------------------------------------------------------
--// SELEÇÃO DE ALVO
--// ---------------------------------------------------------------------------

local function gather()
	local list = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and player.Character then
			list[#list + 1] = { key = player, plr = player, model = player.Character }
		end
	end
	if Config.NPCs then
		for model in pairs(npcs) do
			list[#list + 1] = { key = model, model = model }
		end
	end
	return list
end

local function evaluate(entry, cam, fovLimit, cursor, teams)
	if not entry.model or not entry.model.Parent then return nil end
	if Config.Alive and isDead(entry) then return nil end
	if not isEnemy(entry, teams) then return nil end

	local part = getAimPart(entry.model)
	if not part then return nil end

	local screen = worldToScreen(cam, part.Position)
	if not screen then return nil end

	local dist = (screen - cursor).Magnitude
	if dist > fovLimit then return nil end

	if Config.WallCheck and not isVisible(entry.model, part) then return nil end

	return { entry = entry, part = part, screen = screen, score = dist }
end

local function clearTarget()
	State.Target = nil
	State.PointLocal = nil
	State.Vel = nil
	State.CursorPoint = nil
	State.LockTime = 0
end

local function pick(cam)
	local cursor = UserInputService:GetMouseLocation()
	local teams = teamsActive()
	local current = nil

	if State.Target then
		current = evaluate(State.Target, cam, releaseFov(), cursor, teams)
		if not current then
			clearTarget()
		end
	end

	local best = nil
	for _, entry in ipairs(gather()) do
		local ev = evaluate(entry, cam, Config.FOV, cursor, teams)
		if ev and (not best or ev.score < best.score) then
			best = ev
		end
	end

	if not current then return best end
	if not best then return current end
	if best.entry.key == current.entry.key then return best end
	if (tick() - State.LockTime) < switchDelay() then return current end

	-- alvo já grudado sob o cursor só perde com vantagem grande
	local tight = current.score < Config.FOV * 0.15
	local need = tight and 0.55 or switchFactor()

	if best.score < current.score * need then return best end
	return current
end

--// ---------------------------------------------------------------------------
--// SENSIBILIDADE
--// ---------------------------------------------------------------------------

local function zeroSens()
	if State.SensZeroed then return end
	State.SensZeroed = true
	pcall(function()
		UserInputService.MouseDeltaSensitivity = 0
	end)
end

local function restoreSens()
	if not State.SensZeroed then return end
	State.SensZeroed = false
	pcall(function()
		UserInputService.MouseDeltaSensitivity = State.OriginalSens
	end)
end

local function release()
	clearTarget()
	restoreSens()
	if FovCircle then FovCircle.Color = Color3.fromRGB(255, 255, 255) end
	if Tracer then Tracer.Visible = false end
end

local function applyCursor(screen, dt)
	if not mousemoveabs then return end

	local alpha = clamp(1 - exp(-dt / math.max(filterTau(), 0.001)), 0, 1)
	State.CursorPoint = State.CursorPoint or screen
	State.CursorPoint = State.CursorPoint:Lerp(screen, alpha)
	mousemoveabs(State.CursorPoint.X, State.CursorPoint.Y)
end

--// ---------------------------------------------------------------------------
--// CALIBRAÇÃO
--// ---------------------------------------------------------------------------

local function calibrate(cam)
	local yaw = lookAngles(cam.CFrame.LookVector)

	if abs(State.LastCountsX) >= 0.4 then
		local delta = abs(normalizeAngle(yaw - State.PrevYaw))
		if delta > 0.0005 then
			local sample = delta / abs(State.LastCountsX)
			local lo = State.DegPerCount * 0.35
			local hi = State.DegPerCount * 2.6

			if sample > lo and sample < hi then
				State.DegPerCount = clamp(State.DegPerCount + (sample - State.DegPerCount) * 0.10, 0.004, 0.6)
			end
		end
	end

	State.PrevYaw = yaw
end

--// ---------------------------------------------------------------------------
--// UI
--// ---------------------------------------------------------------------------

local UI = {
	Visible = true,
	Collapsed = false,
	X = 14,
	Y = 44,
	W = 244,
	HeaderH = 22,
	SliderH = 34,
	ToggleH = 21,
	Drag = nil,
	Dragging = false,
	DragFrom = nil,
	PosFrom = nil,
	Moved = false,
	Rows = {},
	Panel = newDrawing("Square"),
	Title = newDrawing("Text"),
	Hint = newDrawing("Text"),
	Fold = newDrawing("Text"),
}

if UI.Panel then
	UI.Panel.Filled = true
	UI.Panel.Thickness = 1
	UI.Panel.Color = Color3.fromRGB(18, 18, 20)
	UI.Panel.Transparency = 0.18
	setZ(UI.Panel, 1000)
end

if UI.Title then
	UI.Title.Size = 13
	UI.Title.Center = false
	UI.Title.Outline = true
	UI.Title.Color = Color3.fromRGB(240, 240, 245)
	setZ(UI.Title, 1001)
end

if UI.Hint then
	UI.Hint.Size = 11
	UI.Hint.Center = false
	UI.Hint.Outline = true
	UI.Hint.Color = Color3.fromRGB(130, 130, 140)
	setZ(UI.Hint, 1001)
end

if UI.Fold then
	UI.Fold.Size = 14
	UI.Fold.Center = true
	UI.Fold.Outline = true
	UI.Fold.Color = Color3.fromRGB(190, 190, 200)
	setZ(UI.Fold, 1002)
end

local function clampPos()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	UI.X = clamp(UI.X, 0, math.max(0, vp.X - UI.W - 16))
	UI.Y = clamp(UI.Y, 0, math.max(0, vp.Y - 48))
end

local function addSlider(label, min, max, get, set, decimals)
	local row = {
		kind = "slider", label = label, min = min, max = max,
		get = get, set = set, decimals = decimals or 2,
	}

	row.Label = newDrawing("Text")
	row.Value = newDrawing("Text")
	row.Track = newDrawing("Square")
	row.Fill = newDrawing("Square")
	row.Knob = newDrawing("Circle")

	if row.Label then
		row.Label.Size = 12
		row.Label.Outline = true
		row.Label.Color = Color3.fromRGB(215, 215, 222)
	end
	if row.Value then
		row.Value.Size = 12
		row.Value.Outline = true
		row.Value.Center = true
		row.Value.Color = Color3.fromRGB(255, 255, 255)
	end
	if row.Track then
		row.Track.Filled = true
		row.Track.Thickness = 1
		row.Track.Color = Color3.fromRGB(60, 60, 68)
		row.Track.Transparency = 0.25
	end
	if row.Fill then
		row.Fill.Filled = true
		row.Fill.Color = Color3.fromRGB(110, 160, 255)
		row.Fill.Transparency = 0.15
	end
	if row.Knob then
		row.Knob.Filled = true
		row.Knob.NumSides = 24
		row.Knob.Radius = 5
		row.Knob.Color = Color3.fromRGB(255, 255, 255)
	end

	setZ(row.Label, 1001)
	setZ(row.Value, 1001)
	setZ(row.Track, 1000)
	setZ(row.Fill, 1000)
	setZ(row.Knob, 1002)

	UI.Rows[#UI.Rows + 1] = row
	return row
end

local function addToggle(label, get, set)
	local row = { kind = "toggle", label = label, get = get, set = set }
	row.Label = newDrawing("Text")
	if row.Label then
		row.Label.Size = 12
		row.Label.Outline = true
		row.Label.Color = Color3.fromRGB(215, 215, 222)
		setZ(row.Label, 1001)
	end
	UI.Rows[#UI.Rows + 1] = row
	return row
end

local function addChoice(label, options, get, set)
	local row = { kind = "choice", label = label, options = options, get = get, set = set }
	row.Label = newDrawing("Text")
	if row.Label then
		row.Label.Size = 12
		row.Label.Outline = true
		row.Label.Color = Color3.fromRGB(215, 215, 222)
		setZ(row.Label, 1001)
	end
	UI.Rows[#UI.Rows + 1] = row
	return row
end

local function layout()
	local y = UI.Y + UI.HeaderH + 6
	for _, row in ipairs(UI.Rows) do
		row.y = y
		y = y + (row.kind == "slider" and UI.SliderH or UI.ToggleH)
	end
	return y
end

local function applySlider(row, mouseX)
	local trackX = UI.X + 10
	local trackW = UI.W - 20
	local t = clamp((mouseX - trackX) / trackW, 0, 1)
	row.set(row.min + (row.max - row.min) * t)
end

local function rowAt(mouse)
	if UI.Collapsed then return nil end
	for _, row in ipairs(UI.Rows) do
		local height = row.kind == "slider" and UI.SliderH or UI.ToggleH
		if mouse.X >= UI.X and mouse.X <= UI.X + UI.W
			and mouse.Y >= row.y and mouse.Y <= row.y + height then
			return row
		end
	end
end

local function inHeader(mouse)
	return mouse.X >= UI.X - 8 and mouse.X <= UI.X + UI.W + 8
		and mouse.Y >= UI.Y - 4 and mouse.Y <= UI.Y + UI.HeaderH
end

local function hideRows()
	for _, row in ipairs(UI.Rows) do
		if row.Label then row.Label.Visible = false end
		if row.Value then row.Value.Visible = false end
		if row.Track then row.Track.Visible = false end
		if row.Fill then row.Fill.Visible = false end
		if row.Knob then row.Knob.Visible = false end
	end
end

local function drawUI(mouse)
	if not UI.Visible then
		hideRows()
		if UI.Panel then UI.Panel.Visible = false end
		if UI.Title then UI.Title.Visible = false end
		if UI.Hint then UI.Hint.Visible = false end
		if UI.Fold then UI.Fold.Visible = false end
		return
	end

	if UI.Collapsed then
		hideRows()
		if UI.Panel then
			UI.Panel.Visible = true
			UI.Panel.Position = Vector2.new(UI.X - 8, UI.Y - 4)
			UI.Panel.Size = Vector2.new(UI.W + 16, UI.HeaderH + 4)
		end
		if UI.Title then
			UI.Title.Visible = true
			UI.Title.Text = "VENICE AIMBOT"
			UI.Title.Position = Vector2.new(UI.X, UI.Y)
		end
		if UI.Fold then
			UI.Fold.Visible = true
			UI.Fold.Text = "+"
			UI.Fold.Position = Vector2.new(UI.X + UI.W - 6, UI.Y + 4)
		end
		if UI.Hint then UI.Hint.Visible = false end
		return
	end

	local bottom = layout()

	if UI.Panel then
		UI.Panel.Visible = true
		UI.Panel.Position = Vector2.new(UI.X - 8, UI.Y - 4)
		UI.Panel.Size = Vector2.new(UI.W + 16, bottom - UI.Y + 12)
	end

	if UI.Title then
		UI.Title.Visible = true
		UI.Title.Text = "VENICE AIMBOT"
		UI.Title.Position = Vector2.new(UI.X, UI.Y)
	end

	if UI.Fold then
		UI.Fold.Visible = true
		UI.Fold.Text = "-"
		UI.Fold.Position = Vector2.new(UI.X + UI.W - 6, UI.Y + 4)
	end

	if UI.Hint then
		UI.Hint.Visible = true
		UI.Hint.Text = "RightShift: ocultar"
		UI.Hint.Position = Vector2.new(UI.X, bottom + 2)
	end

	for _, row in ipairs(UI.Rows) do
		if row.Label then
			row.Label.Visible = true
			row.Label.Position = Vector2.new(UI.X + 2, row.y)
		end

		if row.kind == "slider" then
			local value = row.get()
			local t = (value - row.min) / (row.max - row.min)
			local trackX = UI.X + 10
			local trackW = UI.W - 20

			if row.Label then
				row.Label.Text = row.label
			end
			if row.Value then
				row.Value.Visible = true
				row.Value.Text = string.format("%." .. row.decimals .. "f", value)
				row.Value.Position = Vector2.new(UI.X + UI.W - 34, row.y)
			end
			if row.Track then
				row.Track.Visible = true
				row.Track.Position = Vector2.new(trackX, row.y + 18)
				row.Track.Size = Vector2.new(trackW, 4)
			end
			if row.Fill then
				row.Fill.Visible = true
				row.Fill.Position = Vector2.new(trackX, row.y + 18)
				row.Fill.Size = Vector2.new(trackW * clamp(t, 0, 1), 4)
			end
			if row.Knob then
				row.Knob.Visible = true
				row.Knob.Position = Vector2.new(trackX + trackW * clamp(t, 0, 1), row.y + 20)
			end
		elseif row.kind == "choice" then
			if row.Label then
				row.Label.Text = row.label .. ": " .. row.options[row.get() + 1]
				row.Label.Color = Color3.fromRGB(160, 190, 255)
			end
		else
			local on = row.get()
			if row.Label then
				row.Label.Text = (on and "[x] " or "[  ] ") .. row.label
				row.Label.Color = on
					and Color3.fromRGB(140, 220, 150)
					or Color3.fromRGB(200, 200, 208)
			end
		end
	end
end

--// ---------------------------------------------------------------------------
--// SLIDERS
--// ---------------------------------------------------------------------------

addSlider("Grude", 0, 100, function()
	return Config.Strength * 100
end, function(v)
	Config.Strength = v / 100
end, 0)

addSlider("Suavidade (ms)", 5, 200, function()
	return Config.Smooth * 1000
end, function(v)
	Config.Smooth = v / 1000
end, 0)

addSlider("Vel. max (deg/s)", 60, 3600, function()
	return Config.MaxSpeed
end, function(v)
	Config.MaxSpeed = v
end, 0)

addSlider("FOV", 20, 400, function()
	return Config.FOV
end, function(v)
	Config.FOV = v
end, 0)

addSlider("Lead", 0, 200, function()
	return Config.Prediction * 100
end, function(v)
	Config.Prediction = v / 100
end, 0)

addSlider("Lead vertical", 0, 100, function()
	return Config.VerticalLead * 100
end, function(v)
	Config.VerticalLead = v / 100
end, 0)

addSlider("Deadzone (deg)", 0, 1.5, function()
	return Config.Deadzone
end, function(v)
	Config.Deadzone = v
end, 2)

addChoice("Ponto", { "Cabeça", "Peito", "Raiz" }, function()
	return Config.BoneIndex
end, function(i)
	Config.BoneIndex = i
	Config.Bone = ({ "Head", "Chest", "Root" })[i + 1]
end)

addChoice("Drive", { "Câmera", "Mouse", "Cursor" }, function()
	return Config.DriveIndex
end, function(i)
	Config.DriveIndex = i
	Config.DriveMode = ({ "Camera", "Mouse", "Cursor" })[i + 1]
end)

addToggle("Travar mouse", function()
	return Config.Freeze
end, function()
	Config.Freeze = not Config.Freeze
end)

addToggle("TeamCheck", function()
	return Config.TeamCheck
end, function()
	Config.TeamCheck = not Config.TeamCheck
end)

addChoice("Modo time", { "Auto", "Time", "Cor", "Atributo", "Whitelist" }, function()
	return Config.TeamIndex
end, function(i)
	Config.TeamIndex = i
	Config.TeamMode = ({ "Auto", "Team", "Color", "Attr", "Whitelist" })[i + 1]
end)

addToggle("NPC/Bots", function()
	return Config.NPCs
end, function()
	Config.NPCs = not Config.NPCs
end)

addToggle("NPC = inimigo", function()
	return Config.NPCEnemy
end, function()
	Config.NPCEnemy = not Config.NPCEnemy
end)

addToggle("Tracer", function()
	return Config.Tracer
end, function()
	Config.Tracer = not Config.Tracer
end)

addToggle("HUD", function()
	return Config.HUD
end, function()
	Config.HUD = not Config.HUD
end)

addToggle("Modo toggle", function()
	return Config.Toggle
end, function()
	Config.Toggle = not Config.Toggle
end)

--// ---------------------------------------------------------------------------
--// LOOP
--// ---------------------------------------------------------------------------

local function render(dt)
	local cam = workspace.CurrentCamera
	if not cam then return end

	local cursor = UserInputService:GetMouseLocation()

	if UI.Drag then
		applySlider(UI.Drag, cursor.X)
	end

	drawUI(cursor)

	if FovCircle and FovOutline then
		if Config.FOVVisible then
			FovCircle.Radius = Config.FOV
			FovOutline.Radius = Config.FOV
			FovCircle.Position = cursor
			FovOutline.Position = cursor
			FovCircle.Visible = true
			FovOutline.Visible = true
		else
			FovCircle.Visible = false
			FovOutline.Visible = false
		end
	end

	if not State.Running then
		if Hud then
			Hud.Visible = Config.HUD
			if Config.HUD then
				Hud.Text = "AIMBOT: off"
				Hud.Position = Vector2.new(UI.X, UI.Y + 460)
			end
		end
		if Tracer then Tracer.Visible = false end
		return
	end

	local target = pick(cam)

	if not target then
		clearTarget()
		restoreSens()
		if Tracer then Tracer.Visible = false end
		if FovCircle then FovCircle.Color = Color3.fromRGB(255, 255, 255) end
		if Hud then
			Hud.Visible = Config.HUD
			if Config.HUD then
				Hud.Text = "AIMBOT: on — sem alvo"
				Hud.Position = Vector2.new(UI.X, UI.Y + 460)
			end
		end
		return
	end

	if State.Target ~= target.entry then
		State.Target = target.entry
		State.PointLocal = nil
		State.Vel = nil
		State.CursorPoint = nil
		State.LockTime = tick()
		State.PrevErrorSign = 0
	end

	local part = target.part
	if not part or not part.Parent then return end

	local point, raw = aimPoint(part, dt)
	local camCF = cam.CFrame
	local dir = point - camCF.Position

	if dir.Magnitude < 0.01 then return end

	local targetYaw, targetPitch = lookAngles(dir)
	local camYaw, camPitch = lookAngles(camCF.LookVector)

	local errYaw = normalizeAngle(targetYaw - camYaw)
	local errPitch = targetPitch - camPitch
	local error = sqrt(errYaw * errYaw + errPitch * errPitch)

	if raw and error > 25 then
		State.PointLocal = raw
	end

	if error >= Config.Deadzone then
		local k = clamp(1 - exp(-dt / math.max(Config.Smooth, 0.001)), 0, 1)
		local stepYaw = errYaw * k
		local stepPitch = errPitch * k

		local maxStep = Config.MaxSpeed * dt
		local stepLen = sqrt(stepYaw * stepYaw + stepPitch * stepPitch)
		if stepLen > maxStep and stepLen > 0 then
			local s = maxStep / stepLen
			stepYaw *= s
			stepPitch *= s
		end

		if Config.DriveMode == "Camera" then
			if Config.Freeze then zeroSens() else restoreSens() end
			local newPitch = clamp(camPitch + stepPitch, -88, 88)
			cam.CFrame = CFrame.new(camCF.Position)
				* CFrame.fromEulerAnglesYXZ(rad(newPitch), rad(camYaw + stepYaw), 0)
		elseif Config.DriveMode == "Cursor" and mousemoveabs then
			restoreSens()
			local screen = worldToScreen(cam, point)
			if screen then applyCursor(screen, dt) end
		else
			restoreSens()
			local perDegree = 1 / clamp(State.DegPerCount, 0.004, 0.6)
			local cx = -stepYaw * perDegree * Config.Sens
			local cy = -stepPitch * perDegree * Config.Sens

			mousemoverel(cx, cy)
			State.LastCountsX = cx
			calibrate(cam)
		end
	end

	local sign = error >= Config.Deadzone and (errYaw >= 0 and 1 or -1) or 0
	if State.PrevErrorSign ~= 0 and sign ~= 0 and sign ~= State.PrevErrorSign and error > 2.5 then
		State.DegPerCount = clamp(State.DegPerCount * 1.08, 0.004, 0.6)
	end
	State.PrevErrorSign = sign

	if FovCircle then FovCircle.Color = Color3.fromRGB(255, 130, 130) end

	local screen = worldToScreen(cam, point)
	if Tracer and screen then
		Tracer.From = cursor
		Tracer.To = screen
		Tracer.Visible = Config.Tracer
	end

	if Hud then
		Hud.Visible = Config.HUD
		if Config.HUD then
			local label = target.entry.plr and target.entry.plr.Name or target.entry.model.Name
			Hud.Text = string.format("%s | erro %.2f | dpc %.4f", label, error, State.DegPerCount)
			Hud.Position = Vector2.new(UI.X, UI.Y + 460)
		end
	end
end

--// ---------------------------------------------------------------------------
--// CICLO DE VIDA
--// ---------------------------------------------------------------------------

local function bind()
	if not RunService:IsClient() then return end
	RunService:BindToRenderStep("VeniceAimbot", Enum.RenderPriority.Last.Value + 5, render)
end

local function unbind()
	pcall(function()
		RunService:UnbindFromRenderStep("VeniceAimbot")
	end)
end

local function destroy()
	State.Running = false
	unbind()
	release()

	for _, conn in ipairs(State.Connections) do
		pcall(function() conn:Disconnect() end)
	end
	State.Connections = {}

	local all = { FovCircle, FovOutline, Tracer, Hud, UI.Panel, UI.Title, UI.Hint, UI.Fold }
	for _, row in ipairs(UI.Rows) do
		all[#all + 1] = row.Label
		all[#all + 1] = row.Value
		all[#all + 1] = row.Track
		all[#all + 1] = row.Fill
		all[#all + 1] = row.Knob
	end
	for _, obj in ipairs(all) do
		if obj then pcall(function() obj:Remove() end) end
	end

	genv.VeniceAimbot = nil
end

local function start()
	if not mousemoverel and not mousemoveabs then
		Config.DriveIndex = 0
		Config.DriveMode = "Camera"
	end
	if Config.DriveMode == "Cursor" and not mousemoveabs then
		Config.DriveIndex = 1
		Config.DriveMode = "Mouse"
	end
	bind()
end

Config = {
	DriveMode = "Camera",
	DriveIndex = 0,
	Freeze = false,
	Bone = "Head",
	BoneIndex = 0,
	Strength = 0.65,
	Smooth = 0.045,
	FOV = 140,
	FOVVisible = true,
	Alive = true,
	TeamCheck = false,
	TeamMode = "Auto",
	TeamIndex = 0,
	TeamKey = "Team",
	Allies = {},
	NPCs = true,
	NPCEnemy = true,
	WallCheck = false,
	Prediction = 0.35,
	VerticalLead = 0.35,
	MaxSpeed = 900,
	Deadzone = 0.12,
	LOSCache = 0.15,
	SwitchDelay = 0.06,
	Sens = 1,
	Tracer = true,
	HUD = true,
	Toggle = false,
	Key = Enum.UserInputType.MouseButton2,
}

--// ---------------------------------------------------------------------------
--// ENTRADA
--// ---------------------------------------------------------------------------

local function isTrigger(input)
	if input.UserInputType == Config.Key then return true end
	if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Config.Key then return true end
	return false
end

State.Connections[#State.Connections + 1] = UserInputService.InputBegan:Connect(function(input)
	local mouse = UserInputService:GetMouseLocation()

	if input.UserInputType == Enum.UserInputType.MouseButton1 and UI.Visible then
		if inHeader(mouse) then
			UI.Dragging = true
			UI.DragFrom = mouse
			UI.PosFrom = Vector2.new(UI.X, UI.Y)
			UI.Moved = false
			return
		end

		local row = rowAt(mouse)
		if row then
			if row.kind == "slider" then
				UI.Drag = row
				applySlider(row, mouse.X)
			elseif row.kind == "choice" then
				row.set((row.get() + 1) % #row.options)
			else
				row.set()
			end
			return
		end
	end

	if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.RightShift then
		UI.Visible = not UI.Visible
		return
	end

	if State.Typing then return end
	if not isTrigger(input) then return end

	if Config.Toggle then
		State.Running = not State.Running
		if not State.Running then release() end
	else
		State.Running = true
	end
end)

State.Connections[#State.Connections + 1] = UserInputService.InputChanged:Connect(function(input)
	if not UI.Dragging then return end
	if input.UserInputType ~= Enum.UserInputType.MouseMovement then return end

	local mouse = UserInputService:GetMouseLocation()
	local delta = mouse - UI.DragFrom
	if delta.Magnitude > 3 then
		UI.Moved = true
	end
	UI.X = UI.PosFrom.X + delta.X
	UI.Y = UI.PosFrom.Y + delta.Y
	clampPos()
end)

State.Connections[#State.Connections + 1] = UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		UI.Drag = nil
		if UI.Dragging then
			UI.Dragging = false
			if not UI.Moved then
				UI.Collapsed = not UI.Collapsed
				clampPos()
			end
		end
	end

	if State.Typing then return end
	if Config.Toggle then return end
	if not isTrigger(input) then return end

	State.Running = false
	release()
end)

State.Connections[#State.Connections + 1] = UserInputService.TextBoxFocused:Connect(function()
	State.Typing = true
end)

State.Connections[#State.Connections + 1] = UserInputService.TextBoxFocusReleased:Connect(function()
	State.Typing = false
end)

State.Connections[#State.Connections + 1] = LocalPlayer.CharacterAdded:Connect(function()
	release()
end)

State.Connections[#State.Connections + 1] = workspace.DescendantAdded:Connect(function(obj)
	if obj:IsA("Humanoid") or obj:IsA("Model") then
		tryAddNpc(obj)
	end
end)

task.spawn(function()
	scanNpcs()
	while State.Running ~= nil do
		task.wait(1)
		pruneNpcs()
	end
end)

--// ---------------------------------------------------------------------------
--// API
--// ---------------------------------------------------------------------------

local API = {
	Config = Config,
	State = State,
	UI = UI,
	Start = start,
	Stop = function()
		State.Running = false
		release()
	end,
	Destroy = destroy,
}

genv.VeniceAimbot = API

start()
print("[AIMBOT] carregado. Botao direito = mirar. RightShift = ocultar. Header = minimizar/arrastar.")