local genv = (getgenv and getgenv()) or _G
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")
local Teams = game:GetService("Teams")
local Workspace = workspace
local LocalPlayer = Players.LocalPlayer

local HAS_DRAW = typeof(Drawing) == "table" and typeof(Drawing.new) == "function"
local MAX_OUTLINES = 24

-- prioridade numérica de verdade (Last = 2000), roda depois da câmera do jogo
local PRIORITY = (Enum.RenderPriority and Enum.RenderPriority.Last.Value) or 2000

--==================== UNLOAD ANTERIOR ====================--
local function nukePrevious()
	local prev = rawget(genv, "__RU_ARSENAL")
	if type(prev) == "table" and type(prev.Unload) == "function" then
		pcall(prev.Unload)
	end
	rawset(genv, "__RU_ARSENAL", nil)
	pcall(function()
		RunService:UnbindFromRenderStep("RU_Arsenal")
	end)
	local roots, seen = {}, {}
	local function add(r)
		if r and not seen[r] then
			seen[r] = true
			table.insert(roots, r)
		end
	end
	pcall(function()
		add(game:GetService("CoreGui"))
	end)
	pcall(function()
		add(LocalPlayer:FindFirstChild("PlayerGui"))
	end)
	if gethui then
		pcall(function()
			add(gethui())
		end)
	end
	for _, root in roots do
		for _, obj in root:GetDescendants() do
			if obj:IsA("ScreenGui") and (obj.Name == "RU_Arsenal" or obj.Name == "RU_ArsInfo") then
				pcall(function()
					obj:Destroy()
				end)
			end
		end
	end
	for _, obj in Workspace:GetChildren() do
		if obj:IsA("Highlight") and obj.Name == "RU_Outline" then
			pcall(function()
				obj:Destroy()
			end)
		end
	end
end

nukePrevious()

--==================== CONFIG ====================--
local S = {
	Enabled = true,
	MenuKey = Enum.KeyCode.RightShift,

	Aim = true,
	AimKey = Enum.UserInputType.MouseButton2,
	AimMode = "Hold",
	AimFOV = 150,
	AimSpeed = 0.35,
	AimPart = "Head",
	AimTeam = true,
	AimVisible = true,
	AimSpawn = false,
	AimNpc = true,
	Trigger = true,
	Damage = 1,

	Esp = false,
	EspKey = Enum.KeyCode.K,
	EspOutline = true,
	EspName = true,
	EspHealth = true,
	EspDist = true,
	EspTracer = false,
	EspTeam = true,
	EspNpc = true,

	Farm = false,
	FarmKey = Enum.KeyCode.P,
	FarmDist = 8,
	FarmGolden = true,
	Dodge = false,

	Speed = false,
	SpeedMul = 1.5,
	Trick = false,
	Fly = false,
	FlySpeed = 50,

	Neon = false,
	NeonIndex = 1,

	FovCircle = true,
	Notifs = true,
	Crosshair = false,
	Info = false,
	WallPen = true,
	ForceCam = false,
}

local NeonColors = {
	{ name = "CIANO", color = Color3.fromRGB(0, 255, 255) },
	{ name = "MAGENTA", color = Color3.fromRGB(255, 0, 255) },
	{ name = "VERDE", color = Color3.fromRGB(0, 255, 128) },
	{ name = "AMBAR", color = Color3.fromRGB(255, 200, 0) },
	{ name = "VERMELHO", color = Color3.fromRGB(255, 60, 60) },
}

local ACCENT = Color3.fromRGB(0, 220, 150)
local ACCENT_HI = Color3.fromRGB(0, 235, 160)
local BG = Color3.fromRGB(16, 18, 22)
local ROW = Color3.fromRGB(28, 32, 38)
local TXT = Color3.fromRGB(210, 215, 220)
local DIM = Color3.fromRGB(110, 115, 122)

--==================== ESTADO ====================--
local dead = false
local gui: any = nil
local panel: any = nil
local body: any = nil
local status: any = nil
local fovRing: any = nil
local cam = workspace.CurrentCamera
local conns = {}
local espData: any = {}
local npcs: any = {}
local crossLines: any = {}
local infoGui: any = nil
local infoLabels: any = {}
local spawnZones: any = {}
local startTime = os.clock()
local lastDodge, dodgeDir = 0, 1
local totalKills, totalDeaths, streak, lastKills = 0, 0, 0, 0
local baseWalk = 16
local DEFAULT_WALK = 16
local wallSaved, wallOn = {}, false
local lastFire, lastSweep, lastNpcScan = 0, 0, 0
local fpsAcc, fpsFrames = 0, 0
local ffaCache, ffaAt = true, 0
local origCamType: any = nil

local capturing, captureAt, captureCb = false, 0, nil

local function bind(signal, fn)
	local c = signal:Connect(fn)
	table.insert(conns, c)
	return c
end

bind(workspace:GetPropertyChangedSignal("CurrentCamera"), function()
	cam = workspace.CurrentCamera
end)

--==================== AUXILIARES ====================--
local function guiParent()
	local ok, h = pcall(gethui)
	if ok and h then
		return h
	end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local function draw(class: any): any
	if not HAS_DRAW then
		return nil
	end
	local ok, obj = pcall(function()
		return Drawing.new(class)
	end)
	if ok then
		return obj
	end
	return nil
end

local function isMouseBind(b: any): boolean
	return b == Enum.UserInputType.MouseButton1
		or b == Enum.UserInputType.MouseButton2
		or b == Enum.UserInputType.MouseButton3
end

local function isBindDown(b: any): boolean
	if not b then
		return false
	end
	if isMouseBind(b) then
		return UserInputService:IsMouseButtonPressed(b)
	end
	return UserInputService:IsKeyDown(b)
end

local function inputMatches(i: any, b: any): boolean
	if not b then
		return false
	end
	if isMouseBind(b) then
		return i.UserInputType == b
	end
	return i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode == b
end

local function bindName(b: any): string
	if typeof(b) == "EnumItem" then
		return b.Name
	end
	return "?"
end

local function startCapture(cb)
	capturing = true
	captureAt = os.clock()
	captureCb = cb
end

local function stopCapture()
	capturing = false
	captureCb = nil
end

local function notify(msg: string, kind: string?)
	if not S.Notifs or not gui then
		return
	end
	local colors = {
		ok = Color3.fromRGB(30, 120, 80),
		warn = Color3.fromRGB(140, 100, 20),
		bad = Color3.fromRGB(140, 45, 45),
	}
	local holder = gui:FindFirstChild("notif")
	if not holder then
		holder = Instance.new("Frame")
		holder.Name = "notif"
		holder.Size = UDim2.fromOffset(232, 10)
		holder.AnchorPoint = Vector2.new(0, 1)
		holder.Position = UDim2.new(0, 10, 1, -10)
		holder.BackgroundTransparency = 1
		holder.Parent = gui
		local lay = Instance.new("UIListLayout", holder)
		lay.Padding = UDim.new(0, 4)
		lay.VerticalAlignment = Enum.VerticalAlignment.Bottom
		lay.SortOrder = Enum.SortOrder.LayoutOrder
	end

	local box = Instance.new("Frame")
	box.Size = UDim2.new(1, 0, 0, 22)
	box.BackgroundColor3 = colors[kind] or ROW
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.LayoutOrder = -os.clock()
	box.Parent = holder
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 5)

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -14, 1, 0)
	label.Position = UDim2.fromOffset(8, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Gotham
	label.TextSize = 10
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = Color3.fromRGB(235, 240, 238)
	label.Text = msg
	label.Parent = box

	TweenService:Create(box, TweenInfo.new(0.2), { BackgroundTransparency = 0 }):Play()

	task.delay(3, function()
		if box and box.Parent then
			TweenService:Create(box, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
			task.delay(0.25, function()
				if box and box.Parent then
					box:Destroy()
				end
			end)
		end
	end)
end

--==================== DISPARO ====================--
local firing = false

local function sendMouse(down: boolean)
	local vim = game:GetService("VirtualInputManager")
	local p = UserInputService:GetMouseLocation()
	pcall(function()
		vim:SendMouseButtonEvent(p.X, p.Y, 1, down, game, Enum.UserInputType.MouseButton1)
	end)
end

local function fireDown()
	if firing then
		return
	end
	firing = true
	if mouse1press then
		if not pcall(mouse1press) then
			sendMouse(true)
		end
	else
		sendMouse(true)
	end
end

local function fireUp()
	if not firing then
		return
	end
	firing = false
	if mouse1release then
		if not pcall(mouse1release) then
			sendMouse(false)
		end
	else
		sendMouse(false)
	end
end

local function burst()
	local n = math.max(1, math.floor(S.Damage))
	task.spawn(function()
		for _ = 1, n do
			fireDown()
			task.wait(0.06)
			fireUp()
			task.wait(0.05)
		end
	end)
end

local function triggerFire()
	if not S.Trigger then
		fireUp()
		return
	end
	if S.Damage <= 1 then
		fireDown()
	elseif os.clock() - lastFire > math.max(0.12, S.Damage * 0.11) then
		lastFire = os.clock()
		burst()
	end
end

local function rebaseWalk()
	local c = LocalPlayer.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if h and h.WalkSpeed > 0 then
		baseWalk = h.WalkSpeed
	end
end

--==================== PERSONAGENS / NPC ====================--
local function isCharacterPart(part: any): boolean
	local node = part
	while node and node ~= Workspace do
		if node:IsA("Model") then
			if Players:GetPlayerFromCharacter(node) or node:FindFirstChildOfClass("Humanoid") then
				return true
			end
		end
		node = node.Parent
	end
	return false
end

local function npcValid(m: any): boolean
	if not m or not m.Parent then
		return false
	end
	if Players:GetPlayerFromCharacter(m) then
		return false
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	return hum ~= nil
		and hum.Health > 0
		and m:FindFirstChild("Head") ~= nil
		and m:FindFirstChild("HumanoidRootPart") ~= nil
end

-- valida na hora e, se o rig ainda não montou, tenta UMA vez depois (sem thread storm)
local function tryAddNpc(obj: any)
	local m = obj
	if obj:IsA("Humanoid") then
		m = obj.Parent
	end
	if not m or not m:IsA("Model") or npcs[m] then
		return
	end
	if Players:GetPlayerFromCharacter(m) then
		return
	end
	if npcValid(m) then
		npcs[m] = true
		return
	end
	task.delay(0.5, function()
		if not npcs[m] and npcValid(m) then
			npcs[m] = true
		end
	end)
end

local function pruneNpcs()
	for m in pairs(npcs) do
		if not npcValid(m) then
			npcs[m] = nil
		end
	end
end

local function scanNpcs()
	for _, obj in ipairs(Workspace:GetDescendants()) do
		if obj:IsA("Humanoid") then
			tryAddNpc(obj)
		end
	end
end

--==================== WALL PENETRATION ====================--
local function penApply(part: any)
	if not part:IsA("BasePart") then
		return
	end
	if wallSaved[part] ~= nil then
		return
	end
	if isCharacterPart(part) then
		return
	end
	wallSaved[part] = part.CanQuery
	part.CanQuery = false
end

local function penOn()
	if wallOn then
		return
	end
	wallOn = true
	wallSaved = {}
	for _, obj in ipairs(Workspace:GetDescendants()) do
		penApply(obj)
	end
end

local function penOff()
	wallOn = false
	for part, q in pairs(wallSaved) do
		if part and part.Parent then
			pcall(function()
				part.CanQuery = q
			end)
		end
	end
	wallSaved = {}
end

-- um único DescendantAdded para as duas coisas
bind(Workspace.DescendantAdded, function(obj)
	if obj:IsA("Humanoid") or obj:IsA("Model") then
		tryAddNpc(obj)
	end
	if wallOn then
		penApply(obj)
	end
end)

local isEnemy: (any) -> boolean

--==================== ESP ====================--
local function hpColor(pct: number): Color3
	if pct > 0.5 then
		return Color3.fromRGB(0, 220, 120)
	end
	if pct > 0.25 then
		return Color3.fromRGB(230, 200, 60)
	end
	return Color3.fromRGB(230, 60, 60)
end

local function newEsp(key: any, isPlayer: boolean)
	if espData[key] then
		return
	end
	if isPlayer and key == LocalPlayer then
		return
	end

	local d: any = { isPlayer = isPlayer }

	local hl = Instance.new("Highlight")
	hl.Name = "RU_Outline"
	hl.FillTransparency = 1
	hl.OutlineColor = ACCENT
	hl.OutlineTransparency = 0
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = isPlayer and key.Character or key
	hl.Enabled = false
	hl.Parent = Workspace
	d.hl = hl

	if HAS_DRAW then
		local name = draw("Text")
		local hp = draw("Square")
		local dist = draw("Text")
		local tracer = draw("Line")

		if name and hp and dist and tracer then
			name.Size = 12
			name.Color = Color3.new(1, 1, 1)
			name.Center = true
			name.Outline = true
			name.Visible = false

			hp.Thickness = 1
			hp.Color = Color3.fromRGB(0, 220, 120)
			hp.Filled = true
			hp.Visible = false

			dist.Size = 10
			dist.Color = DIM
			dist.Center = true
			dist.Outline = true
			dist.Visible = false

			tracer.Thickness = 1
			tracer.Color = ACCENT
			tracer.Transparency = 0.4
			tracer.Visible = false

			d.name, d.hp, d.dist, d.tracer = name, hp, dist, tracer
		end
	end

	espData[key] = d
end

local function dropEsp(key: any)
	local d = espData[key]
	if not d then
		return
	end
	if d.hl then
		pcall(function()
			d.hl:Destroy()
		end)
	end
	for _, k in ipairs({ "name", "hp", "dist", "tracer" }) do
		local obj = d[k]
		if obj then
			pcall(function()
				obj:Remove()
			end)
		end
	end
	espData[key] = nil
end

local function hideEsp(d: any)
	if d.hl then
		d.hl.Enabled = false
	end
	if d.name then
		d.name.Visible = false
	end
	if d.hp then
		d.hp.Visible = false
	end
	if d.dist then
		d.dist.Visible = false
	end
	if d.tracer then
		d.tracer.Visible = false
	end
end

local function espModel(key: any, d: any): any
	if d.isPlayer then
		return key.Character
	end
	return key
end

local function espActive(key: any, d: any): boolean
	local model = espModel(key, d)
	if not model then
		return false
	end
	if d.isPlayer then
		return not S.EspTeam or isEnemy(key)
	end
	return S.EspNpc
end

--==================== ALVO ====================--
local function spawnZonesScan()
	spawnZones = {}
	for _, obj in pairs(Workspace:GetDescendants()) do
		local n = obj.Name:lower()
		if obj:IsA("BasePart") and (n:find("spawn") or n:find("lobby") or n:find("waiting")) then
			table.insert(spawnZones, obj.Position)
		end
	end
end

local function inSpawn(model: any): boolean
	local hrp = model and model:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return true
	end
	if model:FindFirstChild("ForceField") then
		return true
	end
	for _, pos in ipairs(spawnZones) do
		if (hrp.Position - pos).Magnitude < 40 then
			return true
		end
	end
	return false
end

-- FFA: sem time, menos de 2 times no jogo, ou nenhum jogador em time adversário
local function isFFA(): boolean
	local now = os.clock()
	if now - ffaAt < 1 then
		return ffaCache
	end
	ffaAt = now

	local myTeam = LocalPlayer.Team
	if myTeam == nil then
		ffaCache = true
		return true
	end
	if #Teams:GetTeams() < 2 then
		ffaCache = true
		return true
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			if plr.Team == nil or plr.Team ~= myTeam then
				ffaCache = false
				return false
			end
		end
	end
	ffaCache = true
	return true
end

function isEnemy(plr: any): boolean
	if plr == LocalPlayer then
		return false
	end
	if isFFA() then
		return true
	end
	local myTeam = LocalPlayer.Team
	if myTeam == nil or plr.Team == nil then
		return true
	end
	return plr.Team ~= myTeam
end

local function visible(part: any): boolean
	if wallOn then
		return true
	end
	local origin = cam.CFrame.Position
	local dir = part.Position - origin
	if dir.Magnitude < 0.1 then
		return true
	end
	local ray = Ray.new(origin, dir.Unit * 1000)
	local ign = { cam }
	local ch = LocalPlayer.Character
	if ch then
		table.insert(ign, ch)
	end
	local hit = Workspace:FindPartOnRayWithIgnoreList(ray, ign)
	if hit == nil then
		return true
	end
	return hit:IsDescendantOf(part.Parent)
end

local function candidates(): any
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and (not S.AimTeam or isEnemy(plr)) then
			local c = plr.Character
			if c then
				list[#list + 1] = { model = c, name = plr.Name }
			end
		end
	end
	if S.AimNpc then
		for m in pairs(npcs) do
			list[#list + 1] = { model = m, name = m.Name }
		end
	end
	return list
end

local function nearestScreen(): any
	local m = UserInputService:GetMouseLocation()
	local best, bestD = nil, math.huge
	for _, t in ipairs(candidates()) do
		local model = t.model
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and (not S.AimSpawn or not inSpawn(model)) then
			local part = model:FindFirstChild(S.AimPart)
			if part and (not S.AimVisible or visible(part)) then
				local sp = cam:WorldToViewportPoint(part.Position)
				if sp.Z > 0 then
					local d = (Vector2.new(sp.X, sp.Y) - m).Magnitude
					if d < bestD and d <= S.AimFOV then
						best, bestD = part, d
					end
				end
			end
		end
	end
	return best
end

local function nearestWorld(): any
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, t in ipairs(candidates()) do
		local model = t.model
		local head = model:FindFirstChild("Head")
		local hum = model:FindFirstChildOfClass("Humanoid")
		if head and hum and hum.Health > 0 then
			local d = (hrp.Position - head.Position).Magnitude
			if d < bestD then
				best, bestD = model, d
			end
		end
	end
	return best
end

local function hasGolden(): boolean
	local function check(t: any): boolean
		if not t then
			return false
		end
		return t.Name:lower():find("gold") ~= nil
	end
	local char = LocalPlayer.Character
	if char and check(char:FindFirstChildOfClass("Tool")) then
		return true
	end
	local bp = LocalPlayer:FindFirstChild("Backpack")
	if bp then
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") and check(t) then
				return true
			end
		end
	end
	return false
end

local function equipGolden()
	local char = LocalPlayer.Character
	local bp = LocalPlayer:FindFirstChild("Backpack")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not bp or not hum then
		return
	end
	for _, t in ipairs(bp:GetChildren()) do
		if t:IsA("Tool") and t.Name:lower():find("gold") then
			hum:EquipTool(t)
			return
		end
	end
end

--==================== UI HELPERS ====================--
local order = 0

local function nextOrder(): number
	order += 1
	return order
end

local function row(text: string, ord: number): any
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 22)
	b.BackgroundColor3 = ROW
	b.BorderSizePixel = 0
	b.Font = Enum.Font.Gotham
	b.TextSize = 10
	b.TextColor3 = TXT
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.Text = text
	b.LayoutOrder = ord
	b.Parent = body
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
	local pad = Instance.new("UIPadding", b)
	pad.PaddingLeft = UDim.new(0, 8)
	return b
end

local function addToggle(label: string, get: () -> boolean, set: (boolean) -> (), after: ((boolean) -> ())?)
	local b = row("", nextOrder())
	local function repaint()
		local on = get()
		b.Text = label .. "  ·  " .. (on and "SIM" or "NAO")
		b.TextColor3 = on and ACCENT_HI or DIM
	end
	repaint()
	bind(b.MouseButton1Click, function()
		set(not get())
		repaint()
		if after then
			after(get())
		end
	end)
	return b
end

local function addSlider(
	label: string,
	step: number,
	min: number,
	max: number,
	get: () -> number,
	set: (number) -> (),
	fmt: (number) -> string
)
	local b = row("", nextOrder())
	local function repaint()
		b.Text = label .. "  ·  " .. fmt(get())
		b.TextColor3 = TXT
	end
	repaint()
	bind(b.MouseButton1Click, function()
		local v = get() + step
		if v > max + 0.0001 then
			v = min
		end
		set(v)
		repaint()
	end)
	return b
end

local function addCycle(label: string, list: any, get: () -> number, set: (number) -> ())
	local b = row("", nextOrder())
	local function repaint()
		b.Text = label .. "  ·  " .. list[get()].name
		b.TextColor3 = TXT
	end
	repaint()
	bind(b.MouseButton1Click, function()
		set(get() % #list + 1)
		repaint()
	end)
	return b
end

local function addKeybind(label: string, get: () -> any, set: (any) -> ())
	local b = row("", nextOrder())
	local function repaint()
		b.Text = label .. "  ·  " .. bindName(get())
		b.TextColor3 = TXT
	end
	repaint()
	bind(b.MouseButton1Click, function()
		b.Text = label .. "  ·  ..."
		b.TextColor3 = ACCENT_HI

		task.defer(function()
			startCapture(function(key)
				set(key)
				repaint()
			end)
		end)
	end)
	return b
end

local function addInfo(text: string)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, 0, 0, 16)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.Gotham
	l.TextSize = 9
	l.TextColor3 = DIM
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.LayoutOrder = nextOrder()
	l.Parent = body
	local pad = Instance.new("UIPadding", l)
	pad.PaddingLeft = UDim.new(0, 8)
	return l
end

local function addButton(label: string, color: Color3, fn: () -> ())
	local b = row(label, nextOrder())
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.fromRGB(235, 240, 238)
	bind(b.MouseButton1Click, fn)
	return b
end

--==================== BRASÃO ====================--
local function crest(parent: any)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.fromOffset(20, 20)
	holder.Position = UDim2.fromOffset(7, 4)
	holder.BackgroundTransparency = 1
	holder.Parent = parent

	local function piece(size: Vector2, pos: Vector2, rot: number, color: Color3, radius: number): any
		local f = Instance.new("Frame")
		f.Size = UDim2.fromOffset(size.X, size.Y)
		f.Position = UDim2.fromOffset(pos.X, pos.Y)
		f.Rotation = rot
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		f.Parent = holder
		Instance.new("UICorner", f).CornerRadius = UDim.new(0, radius)
		return f
	end

	piece(Vector2.new(4, 7), Vector2.new(2, 0), 16, ACCENT_HI, 1)
	piece(Vector2.new(4, 7), Vector2.new(14, 0), -16, ACCENT_HI, 1)
	local head = piece(Vector2.new(10, 10), Vector2.new(5, 5), 45, ACCENT, 1)
	piece(Vector2.new(5, 5), Vector2.new(8, 12), 45, ACCENT, 1)
	piece(Vector2.new(2, 2), Vector2.new(7, 9), 45, BG, 0)
	piece(Vector2.new(2, 2), Vector2.new(11, 9), 45, BG, 0)

	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(ACCENT_HI, Color3.fromRGB(0, 150, 110))
	g.Rotation = 90
	g.Parent = head
end

--==================== ABAS ====================--
local tabButtons: any = {}
local builders: any = {}
local refitFn: any = nil

local function clearBody()
	for _, c in ipairs(body:GetChildren()) do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
	order = 0
end

local function select(name: string)
	for n, b in pairs(tabButtons) do
		b.BackgroundColor3 = n == name and Color3.fromRGB(18, 45, 32) or Color3.fromRGB(24, 27, 32)
		b.TextColor3 = n == name and ACCENT_HI or DIM
	end
	clearBody()
	if builders[name] then
		builders[name]()
	end
	if refitFn then
		refitFn()
	end
end

builders.Main = function()
	addInfo("conta: " .. LocalPlayer.Name)
	addInfo("kills " .. totalKills .. " · mortes " .. totalDeaths .. " · seq " .. streak)
	addButton("PANIC · DESLIGAR TUDO", Color3.fromRGB(45, 20, 20), function()
		S.Aim = false
		S.Esp = false
		S.Farm = false
		S.Speed = false
		S.Fly = false
		S.Neon = false
		S.Dodge = false
		pcall(fireUp)
		for k in pairs(espData) do
			dropEsp(k)
		end
		select("Main")
		notify("panic ativado", "bad")
	end)
	addButton("ATUALIZAR PAINEL", Color3.fromRGB(24, 27, 32), function()
		select("Main")
	end)
	addButton("REJOIN", Color3.fromRGB(45, 40, 20), function()
		pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId)
		end)
	end)
	addInfo("se a mira nao grudar, ligue FORCAR CAMERA em MISC")
end

builders.Aim = function()
	addToggle("AIMBOT", function()
		return S.Aim
	end, function(v)
		S.Aim = v
	end, function(v)
		notify("aimbot " .. (v and "on" or "off"), v and "ok" or "warn")
	end)
	addKeybind("BOTÃO", function()
		return S.AimKey
	end, function(k)
		S.AimKey = k
		notify("botão · " .. bindName(k), "ok")
	end)
	addToggle("MODO SEGURAR", function()
		return S.AimMode == "Hold"
	end, function(v)
		S.AimMode = v and "Hold" or "Toggle"
		notify(v and "segurar" or "alternar", "ok")
	end)
	addSlider("FOV", 10, 20, 500, function()
		return S.AimFOV
	end, function(v)
		S.AimFOV = math.floor(v)
	end, function(v)
		return math.floor(v) .. "px"
	end)
	addSlider("SUAVIDADE", 0.05, 0.05, 1, function()
		return S.AimSpeed
	end, function(v)
		S.AimSpeed = v
	end, function(v)
		return string.format("%.2f", v)
	end)
	addToggle("OSSO CABEÇA", function()
		return S.AimPart == "Head"
	end, function(v)
		S.AimPart = v and "Head" or "HumanoidRootPart"
	end)
	addToggle("TIME CHECK", function()
		return S.AimTeam
	end, function(v)
		S.AimTeam = v
	end)
	addToggle("SÓ VISÍVEL", function()
		return S.AimVisible
	end, function(v)
		S.AimVisible = v
	end)
	addToggle("IGNORAR SPAWN", function()
		return S.AimSpawn
	end, function(v)
		S.AimSpawn = v
	end)
	addToggle("ALVO NPC/BOT", function()
		return S.AimNpc
	end, function(v)
		S.AimNpc = v
	end)
	addToggle("AUTO TIRO", function()
		return S.Trigger
	end, function(v)
		S.Trigger = v
		if not v then
			pcall(fireUp)
		end
	end)
	addSlider("TIROS POR ALVO", 1, 1, 8, function()
		return S.Damage
	end, function(v)
		S.Damage = math.floor(v)
	end, function(v)
		return math.floor(v) .. "x"
	end)
	addInfo("time check ignora times em FFA automaticamente")
	addInfo("1x = segura o gatilho (melhor p/ auto)")
	addInfo("2x+ = taps espaçados (p/ sniper e semi)")
	addInfo("ESC cancela a captura de botão")
end

builders.Esp = function()
	addToggle("ESP [" .. S.EspKey.Name .. "]", function()
		return S.Esp
	end, function(v)
		S.Esp = v
	end, function(v)
		if not v then
			for k in pairs(espData) do
				dropEsp(k)
			end
		end
		notify("esp " .. (v and "on" or "off"), v and "ok" or "warn")
	end)
	addToggle("CONTORNO", function()
		return S.EspOutline
	end, function(v)
		S.EspOutline = v
	end)
	addToggle("NOME", function()
		return S.EspName
	end, function(v)
		S.EspName = v
	end)
	addToggle("VIDA", function()
		return S.EspHealth
	end, function(v)
		S.EspHealth = v
	end)
	addToggle("DISTÂNCIA", function()
		return S.EspDist
	end, function(v)
		S.EspDist = v
	end)
	addToggle("TRACER", function()
		return S.EspTracer
	end, function(v)
		S.EspTracer = v
	end)
	addToggle("TIME CHECK", function()
		return S.EspTeam
	end, function(v)
		S.EspTeam = v
	end)
	addToggle("ESP NPC", function()
		return S.EspNpc
	end, function(v)
		S.EspNpc = v
		if not v then
			for k, d in pairs(espData) do
				if not d.isPlayer then
					dropEsp(k)
				end
			end
		end
	end)
	addInfo("contorno nativo · " .. MAX_OUTLINES .. " mais próximos")
end

builders.Farm = function()
	addToggle("AUTOFARM [" .. S.FarmKey.Name .. "]", function()
		return S.Farm
	end, function(v)
		S.Farm = v
	end, function(v)
		if not v then
			pcall(fireUp)
		end
		notify("farm " .. (v and "on" or "off"), v and "ok" or "warn")
	end)
	addSlider("DISTÂNCIA", 1, 4, 30, function()
		return S.FarmDist
	end, function(v)
		S.FarmDist = math.floor(v)
	end, function(v)
		return math.floor(v) .. "st"
	end)
	addToggle("FACA DOURADA", function()
		return S.FarmGolden
	end, function(v)
		S.FarmGolden = v
	end)
	addToggle("AUTO DODGE", function()
		return S.Dodge
	end, function(v)
		S.Dodge = v
	end)
	addToggle("WALL PENETRATION", function()
		return S.WallPen
	end, function(v)
		S.WallPen = v
	end, function(v)
		if v then
			penOn()
		else
			penOff()
		end
		notify("wall pen " .. (v and "on" or "off"), v and "ok" or "warn")
	end)
	addInfo("wall pen = mira através de parede, não bala")
	addInfo("desliga se quiser o filtro de visão funcionando")
end

builders.More = function()
	addToggle("VELOCIDADE", function()
		return S.Speed
	end, function(v)
		S.Speed = v
	end)
	addSlider("MULTIPLICADOR", 0.5, 1, 6, function()
		return S.SpeedMul
	end, function(v)
		S.SpeedMul = v
	end, function(v)
		return string.format("%.1f", v) .. "x"
	end)
	addToggle("FAKE TRICK [SPACE]", function()
		return S.Trick
	end, function(v)
		S.Trick = v
	end)
	addToggle("VOAR", function()
		return S.Fly
	end, function(v)
		S.Fly = v
	end)
	addSlider("VELOCIDADE DE VOO", 5, 10, 150, function()
		return S.FlySpeed
	end, function(v)
		S.FlySpeed = v
	end, function(v)
		return math.floor(v) .. " st"
	end)
end

builders.Skins = function()
	addToggle("ARMA NEON", function()
		return S.Neon
	end, function(v)
		S.Neon = v
	end)
	addCycle("COR", NeonColors, function()
		return S.NeonIndex
	end, function(v)
		S.NeonIndex = v
	end)
end

builders.Keys = function()
	addInfo("[" .. bindName(S.AimKey) .. "] aimbot (" .. S.AimMode:lower() .. ")")
	addInfo("[K] esp")
	addInfo("[P] autofarm")
	addInfo("[SPACE] fake trick")
	addInfo("[MOUSE1] atirar")
	addInfo("[RightShift] menu")
end

builders.Misc = function()
	addToggle("FORÇAR CÂMERA", function()
		return S.ForceCam
	end, function(v)
		S.ForceCam = v
		if not v and origCamType and cam then
			pcall(function()
				cam.CameraType = origCamType
			end)
			origCamType = nil
		end
		notify("camera forçada " .. (v and "on" or "off"), v and "ok" or "warn")
	end)
	addToggle("CÍRCULO DE FOV", function()
		return S.FovCircle
	end, function(v)
		S.FovCircle = v
	end)
	addToggle("NOTIFICAÇÕES", function()
		return S.Notifs
	end, function(v)
		S.Notifs = v
	end)
	addToggle("MIRA CUSTOM", function()
		return S.Crosshair
	end, function(v)
		S.Crosshair = v
		for _, l in ipairs(crossLines) do
			pcall(function()
				l:Remove()
			end)
		end
		crossLines = {}
		if v then
			local c = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
			for _, ax in ipairs({ Vector2.new(8, 0), Vector2.new(0, 8) }) do
				local line = draw("Line")
				if line then
					line.From = c - ax
					line.To = c + ax
					line.Color = ACCENT
					line.Thickness = 1
					line.Transparency = 1
					line.Visible = true
					table.insert(crossLines, line)
				end
			end
		end
	end)
	addToggle("INFO DISPLAY", function()
		return S.Info
	end, function(v)
		S.Info = v
		if infoGui then
			infoGui:Destroy()
			infoGui = nil
		end
		infoLabels = {}
		if not v then
			return
		end
		infoGui = Instance.new("ScreenGui")
		infoGui.Name = "RU_ArsInfo"
		infoGui.ResetOnSpawn = false
		infoGui.DisplayOrder = 2147483000
		infoGui.Parent = guiParent()
		local f = Instance.new("Frame")
		f.Size = UDim2.fromOffset(150, 66)
		f.Position = UDim2.fromOffset(10, 10)
		f.BackgroundColor3 = BG
		f.BorderSizePixel = 0
		f.Parent = infoGui
		Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)
		local st = Instance.new("UIStroke", f)
		st.Color = ACCENT
		st.Thickness = 1
		st.Transparency = 0.5
		for i = 1, 4 do
			local l = Instance.new("TextLabel")
			l.Size = UDim2.new(1, -14, 0, 14)
			l.Position = UDim2.fromOffset(8, 4 + (i - 1) * 15)
			l.BackgroundTransparency = 1
			l.Font = Enum.Font.Gotham
			l.TextSize = 9
			l.TextXAlignment = Enum.TextXAlignment.Left
			l.TextColor3 = i == 1 and ACCENT_HI or DIM
			l.Text = "-"
			l.Parent = f
			infoLabels[i] = l
		end
	end)
	addInfo("forçar câmera é o fallback pra jogo que sobrescreve a mira")
end

--==================== BUILD ====================--
local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "RU_Arsenal"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = guiParent()

	panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(260, 28)
	panel.Position = UDim2.fromOffset(40, 120)
	panel.BackgroundColor3 = BG
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Parent = gui
	Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 8)
	local edge = Instance.new("UIStroke", panel)
	edge.Color = ACCENT
	edge.Thickness = 1
	edge.Transparency = 0.4

	local top = Instance.new("Frame")
	top.Size = UDim2.new(1, 0, 0, 28)
	top.BackgroundTransparency = 1
	top.Parent = panel
	crest(top)

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -70, 1, 0)
	title.Position = UDim2.fromOffset(32, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 11
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = ACCENT_HI
	title.Text = "RU ARSENAL v2"
	title.Parent = top

	local close = Instance.new("TextButton")
	close.Size = UDim2.fromOffset(20, 20)
	close.Position = UDim2.new(1, -25, 0, 4)
	close.BackgroundColor3 = Color3.fromRGB(45, 20, 20)
	close.BorderSizePixel = 0
	close.Font = Enum.Font.GothamBold
	close.TextSize = 11
	close.TextColor3 = Color3.fromRGB(255, 130, 130)
	close.Text = "x"
	close.Parent = top
	Instance.new("UICorner", close).CornerRadius = UDim.new(0, 5)
	bind(close.MouseButton1Click, function()
		local self = rawget(genv, "__RU_ARSENAL")
		if self and self.Unload then
			pcall(self.Unload)
		end
	end)

	local tabsFrame = Instance.new("Frame")
	tabsFrame.Size = UDim2.new(1, -12, 0, 44)
	tabsFrame.Position = UDim2.fromOffset(6, 30)
	tabsFrame.BackgroundTransparency = 1
	tabsFrame.Parent = panel
	local grid = Instance.new("UIGridLayout", tabsFrame)
	grid.CellSize = UDim2.new(0, 59, 0, 20)
	grid.CellPadding = UDim2.fromOffset(2, 2)
	grid.SortOrder = Enum.SortOrder.LayoutOrder

	local names = { "Main", "Aim", "Esp", "Farm", "More", "Skins", "Keys", "Misc" }
	for i, name in ipairs(names) do
		local b = Instance.new("TextButton")
		b.BackgroundColor3 = Color3.fromRGB(24, 27, 32)
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamBold
		b.TextSize = 9
		b.TextColor3 = DIM
		b.Text = name:upper()
		b.LayoutOrder = i
		b.Parent = tabsFrame
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
		tabButtons[name] = b
		bind(b.MouseButton1Click, function()
			select(name)
		end)
	end

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, 0, 0, 80)
	scroll.Position = UDim2.fromOffset(0, 76)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 3
	scroll.ScrollBarImageColor3 = ACCENT
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	body = Instance.new("Frame")
	body.Size = UDim2.new(1, 0, 0, 0)
	body.BackgroundTransparency = 1
	body.Parent = scroll
	local lay = Instance.new("UIListLayout", body)
	lay.Padding = UDim.new(0, 4)
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	local pad = Instance.new("UIPadding", body)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 6)

	refitFn = function()
		local contentH = lay.AbsoluteContentSize.Y
		scroll.Size = UDim2.new(1, 0, 0, math.clamp(contentH + 12, 40, 320))
		panel.Size = UDim2.fromOffset(260, 76 + scroll.Size.Y.Offset + 20)
	end
	bind(lay:GetPropertyChangedSignal("AbsoluteContentSize"), refitFn)

	status = Instance.new("TextLabel")
	status.Size = UDim2.new(1, -12, 0, 14)
	status.AnchorPoint = Vector2.new(0, 1)
	status.Position = UDim2.new(0, 6, 1, -2)
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.Gotham
	status.TextSize = 9
	status.TextColor3 = DIM
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Text = "iniciando"
	status.Parent = panel

	local dragging, dragStart, startPos
	bind(top.InputBegan, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging, dragStart, startPos = true, i.Position, panel.Position
		end
	end)
	bind(UserInputService.InputEnded, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)
	bind(UserInputService.InputChanged, function(i)
		if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
			local d = i.Position - dragStart
			panel.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
		end
	end)

	fovRing = Instance.new("Frame")
	fovRing.AnchorPoint = Vector2.new(0.5, 0.5)
	fovRing.Position = UDim2.fromScale(0.5, 0.5)
	fovRing.BackgroundTransparency = 1
	fovRing.BorderSizePixel = 0
	fovRing.Parent = gui
	Instance.new("UICorner", fovRing).CornerRadius = UDim.new(1, 0)
	local ringStroke = Instance.new("UIStroke", fovRing)
	ringStroke.Color = ACCENT
	ringStroke.Thickness = 1.2
	ringStroke.Transparency = 0.5

	select("Main")
	status.Text = "loop ativo"
end

--==================== LOOP ====================--
local function step(dt: number)
	if dead then
		return
	end

	if os.clock() - lastSweep > 1 then
		lastSweep = os.clock()
		pruneNpcs()
		for k, d in pairs(espData) do
			if not d.isPlayer and not npcValid(k) then
				dropEsp(k)
			end
		end
		if wallOn then
			for part, q in pairs(wallSaved) do
				if not part.Parent then
					wallSaved[part] = nil
				elseif isCharacterPart(part) then
					pcall(function()
						part.CanQuery = q
					end)
					wallSaved[part] = nil
				end
			end
		end
	end

	if os.clock() - lastNpcScan > 5 then
		lastNpcScan = os.clock()
		if S.AimNpc or S.EspNpc then
			scanNpcs()
		end
	end

	local aiming = S.Aim and (S.AimMode == "Toggle" or isBindDown(S.AimKey))

	local ls = LocalPlayer:FindFirstChild("leaderstats")
	if ls then
		local k = ls:FindFirstChild("Kills") or ls:FindFirstChild("KOs")
		local d = ls:FindFirstChild("Deaths") or ls:FindFirstChild("Wipeouts")
		if k then
			totalKills = k.Value
			if k.Value > lastKills then
				streak += k.Value - lastKills
			end
			if k.Value < lastKills then
				streak = 0
			end
			lastKills = k.Value
		end
		if d then
			totalDeaths = d.Value
		end
	end

	fovRing.Visible = S.FovCircle and (aiming or S.Farm)
	fovRing.Size = UDim2.fromOffset(S.AimFOV * 2, S.AimFOV * 2)

	if #crossLines > 0 then
		local c = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
		for i, line in ipairs(crossLines) do
			local ax = i == 1 and Vector2.new(8, 0) or Vector2.new(0, 8)
			line.From = c - ax
			line.To = c + ax
			line.Visible = S.Crosshair
		end
	end

	if infoGui then
		fpsAcc += dt
		fpsFrames += 1
		local fps = 0
		if fpsAcc >= 0.5 then
			fps = math.floor(fpsFrames / fpsAcc)
			fpsAcc, fpsFrames = 0, 0
		end
		local el = os.clock() - startTime
		if fps > 0 then
			infoLabels[1].Text = "fps " .. fps
		end
		infoLabels[2].Text = "ping " .. math.floor((LocalPlayer:GetNetworkPing() or 0) * 1000)
		infoLabels[3].Text = "kills " .. totalKills .. " / " .. totalDeaths
		infoLabels[4].Text = string.format("tempo %02d:%02d", math.floor(el / 60), math.floor(el % 60))
	end

	if S.Esp then
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer and not espData[plr] then
				newEsp(plr, true)
			end
		end

		local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

		if S.EspNpc then
			for m in pairs(npcs) do
				if not espData[m] then
					local hrp = m:FindFirstChild("HumanoidRootPart")
					if hrp and (not myRoot or (hrp.Position - myRoot.Position).Magnitude < 350) then
						newEsp(m, false)
					end
				end
			end
		else
			for k, d in pairs(espData) do
				if not d.isPlayer then
					dropEsp(k)
				end
			end
		end

		local fila = {}

		for key, d in pairs(espData) do
			if espActive(key, d) then
				local model = espModel(key, d)
				local hrp = model:FindFirstChild("HumanoidRootPart")
				local hum = model:FindFirstChildOfClass("Humanoid")
				if hrp and hum and hum.Health > 0 then
					fila[#fila + 1] = {
						key = key,
						dist = myRoot and (hrp.Position - myRoot.Position).Magnitude or 0,
					}
				end
			end
		end

		table.sort(fila, function(a, b)
			return a.dist < b.dist
		end)

		local vagas = {}
		for i = 1, math.min(#fila, MAX_OUTLINES) do
			vagas[fila[i].key] = true
		end

		for key, d in pairs(espData) do
			local model = espModel(key, d)
			if not model then
				dropEsp(key)
			elseif espActive(key, d) then
				local hrp = model:FindFirstChild("HumanoidRootPart")
				local head = model:FindFirstChild("Head")
				local hum = model:FindFirstChildOfClass("Humanoid")
				if hrp and head and hum and hum.Health > 0 then
					if d.hl then
						if d.hl.Adornee ~= model then
							d.hl.Adornee = model
						end
						d.hl.Enabled = S.EspOutline and vagas[key] == true
					end

					local sp = cam:WorldToViewportPoint(hrp.Position)
					local hpPos = cam:WorldToViewportPoint(head.Position)

					if sp.Z > 0 then
						local h = math.clamp(1000 / sp.Z, 30, 90)
						local label = d.isPlayer and key.Name or model.Name

						if d.hl then
							d.hl.OutlineColor = hpColor(hum.Health / math.max(hum.MaxHealth, 1))
						end

						if d.name then
							d.name.Text = label
							d.name.Position = Vector2.new(sp.X, hpPos.Y - h - 6)
							d.name.Visible = S.EspName
						end

						if d.hp then
							if S.EspHealth then
								local pct = hum.Health / math.max(hum.MaxHealth, 1)
								d.hp.Size = Vector2.new(h * 0.8, 3)
								d.hp.Position = Vector2.new(sp.X - h * 0.4, sp.Y - h - 14)
								d.hp.Color = hpColor(pct)
								d.hp.Visible = true
							else
								d.hp.Visible = false
							end
						end

						if d.dist then
							if S.EspDist and myRoot then
								d.dist.Text = math.floor((hrp.Position - myRoot.Position).Magnitude) .. "st"
								d.dist.Position = Vector2.new(sp.X, sp.Y + h + 2)
								d.dist.Visible = true
							else
								d.dist.Visible = false
							end
						end

						if d.tracer then
							if S.EspTracer then
								d.tracer.From = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y)
								d.tracer.To = Vector2.new(sp.X, sp.Y + h)
								d.tracer.Visible = true
							else
								d.tracer.Visible = false
							end
						end
					else
						hideEsp(d)
					end
				else
					hideEsp(d)
				end
			else
				hideEsp(d)
			end
		end
	else
		for k in pairs(espData) do
			dropEsp(k)
		end
	end

	if S.Dodge then
		local now = os.clock()
		if now - lastDodge > 0.35 then
			local char = LocalPlayer.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				local enemy = nearestWorld()
				local ehrp = enemy and enemy:FindFirstChild("HumanoidRootPart")
				if ehrp and (hrp.Position - ehrp.Position).Magnitude < 100 then
					hrp.CFrame = CFrame.new(hrp.Position + cam.CFrame.RightVector * 8 * dodgeDir)
					dodgeDir = -dodgeDir
					lastDodge = now
				end
			end
		end
	end

	if S.Farm then
		local char = LocalPlayer.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp then
			if S.FarmGolden and hasGolden() then
				equipGolden()
			end
			local target = nearestWorld()
			local thead = target and target:FindFirstChild("Head")
			local thrp = target and target:FindFirstChild("HumanoidRootPart")
			if thead and thrp then
				local behind = thrp.Position - thrp.CFrame.LookVector * S.FarmDist
				behind = Vector3.new(behind.X, thrp.Position.Y + 3, behind.Z)
				hrp.CFrame = CFrame.new(behind)
				cam.CFrame = CFrame.lookAt(cam.CFrame.Position, thead.Position)
				triggerFire()
				status.Text = "farm · " .. target.Name
			else
				fireUp()
				status.Text = "farm · sem alvo"
			end
		end
	elseif aiming then
		local part = nearestScreen()
		if part then
			if S.ForceCam and cam.CameraType ~= Enum.CameraType.Scriptable then
				origCamType = origCamType or cam.CameraType
				cam.CameraType = Enum.CameraType.Scriptable
			end
			local a = 1 - (1 - math.clamp(S.AimSpeed, 0.01, 1)) ^ (dt * 60)
			cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, part.Position), a)
			status.Text = "mira · " .. part.Parent.Name
			triggerFire()
		else
			if origCamType then
				cam.CameraType = origCamType
				origCamType = nil
			end
			fireUp()
			status.Text = "mira · sem alvo"
		end
	else
		if origCamType then
			cam.CameraType = origCamType
			origCamType = nil
		end
		fireUp()
		status.Text = "ocioso"
	end

	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		local bw = baseWalk > 0 and baseWalk or DEFAULT_WALK
		local want = S.Speed and bw * S.SpeedMul or bw
		if hum.WalkSpeed ~= want then
			hum.WalkSpeed = want
		end
	end

	if S.Fly and hum and hum.RootPart then
		local hrp = hum.RootPart
		local dir = Vector3.zero
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then
			dir += cam.CFrame.LookVector
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then
			dir -= cam.CFrame.LookVector
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then
			dir -= cam.CFrame.RightVector
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then
			dir += cam.CFrame.RightVector
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
			dir += Vector3.new(0, 1, 0)
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
			dir -= Vector3.new(0, 1, 0)
		end
		if dir.Magnitude > 0 then
			hrp.CFrame = hrp.CFrame + dir.Unit * S.FlySpeed * dt
		end
		hrp.Velocity = Vector3.zero
	end

	if S.Neon and char then
		local col = NeonColors[S.NeonIndex].color
		local function paint(container: any)
			if not container then
				return
			end
			for _, d in ipairs(container:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Color = col
					d.Material = Enum.Material.Neon
				end
			end
		end
		paint(char)
		paint(LocalPlayer:FindFirstChild("Backpack"))
	end
end

local function onFrame(dt: number)
	local ok, err = pcall(step, dt)
	if not ok and status then
		status.Text = "erro: " .. tostring(err)
	end
end

--==================== INPUT ====================--
bind(UserInputService.InputBegan, function(i, gp)
	if capturing then
		if os.clock() - captureAt < 0.15 then
			return
		end

		if i.KeyCode == Enum.KeyCode.Escape then
			stopCapture()
			if panel and panel.Visible then
				select("Aim")
			end
			return
		end

		local novo = nil

		if isMouseBind(i.UserInputType) then
			novo = i.UserInputType
		elseif i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode.Name ~= "Unknown" then
			novo = i.KeyCode
		end

		if novo and captureCb then
			local cb = captureCb
			stopCapture()
			cb(novo)
		end

		return
	end

	if gp or GuiService.MenuIsOpen then
		return
	end

	if i.KeyCode == S.MenuKey then
		if panel then
			panel.Visible = not panel.Visible
		end
		return
	end

	if S.AimMode == "Toggle" and inputMatches(i, S.AimKey) then
		S.Aim = not S.Aim
		notify("aimbot " .. (S.Aim and "on" or "off"), S.Aim and "ok" or "warn")
		if panel and panel.Visible then
			select("Aim")
		end
	elseif i.KeyCode == S.EspKey then
		S.Esp = not S.Esp
		notify("esp " .. (S.Esp and "on" or "off"), S.Esp and "ok" or "warn")
		if panel and panel.Visible then
			select("Esp")
		end
	elseif i.KeyCode == S.FarmKey then
		S.Farm = not S.Farm
		if not S.Farm then
			pcall(fireUp)
		end
		notify("farm " .. (S.Farm and "on" or "off"), S.Farm and "ok" or "warn")
		if panel and panel.Visible then
			select("Farm")
		end
	elseif i.KeyCode == Enum.KeyCode.Space and S.Trick then
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			hrp.Velocity = Vector3.new(hrp.Velocity.X, 100, hrp.Velocity.Z)
		end
	end
end)

bind(Players.PlayerRemoving, function(plr)
	dropEsp(plr)
end)
bind(Players.PlayerAdded, function(plr)
	bind(plr.CharacterAdded, function()
		task.wait(1)
		if S.Esp then
			newEsp(plr, true)
		end
	end)
end)

--==================== START ====================--
-- Unload registrado ANTES do bind do loop, pra nunca sobrar zumbi
rawset(genv, "__RU_ARSENAL", {
	Settings = S,
	Unload = function()
		dead = true
		stopCapture()
		pcall(fireUp)
		pcall(function()
			RunService:UnbindFromRenderStep("RU_Arsenal")
		end)
		for _, c in conns do
			pcall(function()
				c:Disconnect()
			end)
		end
		table.clear(conns)
		for k in pairs(espData) do
			dropEsp(k)
		end
		for _, l in ipairs(crossLines) do
			pcall(function()
				l:Remove()
			end)
		end
		if infoGui then
			pcall(function()
				infoGui:Destroy()
			end)
		end
		penOff()
		if origCamType and cam then
			pcall(function()
				cam.CameraType = origCamType
			end)
			origCamType = nil
		end
		pcall(function()
			local c = LocalPlayer.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if h then
				h.WalkSpeed = baseWalk > 0 and baseWalk or DEFAULT_WALK
			end
		end)
		if gui then
			gui:Destroy()
		end
		rawset(genv, "__RU_ARSENAL", nil)
	end,
})

rebaseWalk()
bind(LocalPlayer.CharacterAdded, function()
	for _ = 1, 3 do
		task.wait(0.7)
		rebaseWalk()
	end
end)

build()
spawnZonesScan()
if S.WallPen then
	penOn()
end
scanNpcs()
for _, plr in ipairs(Players:GetPlayers()) do
	if plr ~= LocalPlayer then
		newEsp(plr, true)
	end
end

local boundRender = pcall(function()
	RunService:BindToRenderStep("RU_Arsenal", PRIORITY, onFrame)
end)
if not boundRender then
	bind(RunService.RenderStepped, onFrame)
	if status then
		status.Text = "fallback: RenderStepped"
	end
end

notify("RU Arsenal v2 carregado", "ok")