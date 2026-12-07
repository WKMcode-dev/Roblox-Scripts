local genv = (getgenv and getgenv()) or _G

if genv.VX_LOADED or genv.VX_STATE == "STARTING" then
    pcall(function() if genv.VX_UNLOAD then genv.VX_UNLOAD() end end)
    pcall(function()
        local pg = game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")
        local old = pg and pg:FindFirstChild("VX")
        if old then old:Destroy() end
    end)
end
genv.VX_STATE = "STARTING"

--// ---------------------------------------------------------------- serviços
local Players              = game:GetService("Players")
local RunService           = game:GetService("RunService")
local UserInputService     = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService           = game:GetService("GuiService")
local ReplicatedStorage    = game:GetService("ReplicatedStorage")
local TweenService         = game:GetService("TweenService")
local Stats                = game:GetService("Stats")
local HttpService          = game:GetService("HttpService")

local LocalPlayer, PlayerGui
local Voxel, Game_, TurretsFolder, MenuLock, Viewmodel
local Ballistics, GunsmithModule

--// ---------------------------------------------------------------- util
local function round(n) return math.floor(n + 0.5) end
local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function roundToStep(v, step) if step <= 0 then return v end return round(v / step) * step end

--// ---------------------------------------------------------------- config
local CONFIG_FILE = "vx_config.json"

local Config = {
    MenuKey = Enum.KeyCode.RightShift,
    AimKey  = Enum.KeyCode.Q,
    UI = {
        Theme = "Dark", Scale = 100, Density = "comfortable", Animations = true,
        Tooltips = true, Sidebar = "expanded", Page = "overview",
    },
    Visuals = {
        Enabled = true, Players = true, Bots = true, Turrets = false, Vehicles = false,
        Box = true, Line = true, Name = true, Distance = true, Health = true,
        State = true, AimWarn = true, VehicleCrew = true, CenterDot = true,
        VisibleOnly = false, MaxDistance = 900,
    },
    Aim = {
        Enabled = true, FOV = 110, Smooth = 9, Prediction = 0,
        TeamCheck = true, VisibleOnly = true, Bone = "Head",
        MaxDistance = 900, VehicleMode = false,
        WarnAngle = 9, WaitReload = true, AdsBoost = 1.8,
        DirectShot = true, SnapHold = 60, PingComp = true,
        Ballistics = true, UseVelocity = true, WeaponProfile = "Auto",
        RecoilOff = false, RecoilModel = "Jogo", ZeroSpread = false, InstantShot = false,
        MuteAssist = true,
    },
}

local UI_DEFAULTS = {
    Theme = "Dark", Scale = 100, Density = "comfortable", Animations = true,
    Tooltips = true, Sidebar = "expanded",
}

--// ---------------------------------------------------------------- design tokens
local Themes = {
    Dark = {
        bg = Color3.fromRGB(25, 25, 25), sidebar = Color3.fromRGB(32, 32, 32),
        surface = Color3.fromRGB(37, 37, 37), hover = Color3.fromRGB(44, 44, 44),
        pressed = Color3.fromRGB(50, 50, 50), selected = Color3.fromRGB(53, 53, 53),
        border = Color3.fromRGB(56, 56, 56), divider = Color3.fromRGB(45, 45, 45),
        text = Color3.fromRGB(232, 232, 232), muted = Color3.fromRGB(155, 155, 155),
        disabled = Color3.fromRGB(108, 108, 108), accent = Color3.fromRGB(82, 156, 202),
        accentHover = Color3.fromRGB(100, 172, 216), focus = Color3.fromRGB(124, 184, 222),
        good = Color3.fromRGB(104, 166, 125), warn = Color3.fromRGB(201, 164, 92),
        danger = Color3.fromRGB(214, 107, 107), mate = Color3.fromRGB(70, 118, 196),
        overlay = Color3.fromRGB(0, 0, 0), scrollbar = Color3.fromRGB(56, 56, 56),
        tooltip = Color3.fromRGB(42, 42, 42), onKnob = Color3.fromRGB(255, 255, 255),
        track = Color3.fromRGB(62, 62, 62),
    },
    Light = {
        bg = Color3.fromRGB(255, 255, 255), sidebar = Color3.fromRGB(247, 247, 245),
        surface = Color3.fromRGB(241, 241, 239), hover = Color3.fromRGB(235, 235, 233),
        pressed = Color3.fromRGB(229, 229, 226), selected = Color3.fromRGB(227, 227, 224),
        border = Color3.fromRGB(229, 229, 227), divider = Color3.fromRGB(238, 238, 236),
        text = Color3.fromRGB(55, 53, 47), muted = Color3.fromRGB(120, 119, 116),
        disabled = Color3.fromRGB(178, 177, 173), accent = Color3.fromRGB(35, 131, 226),
        accentHover = Color3.fromRGB(52, 145, 236), focus = Color3.fromRGB(35, 131, 226),
        good = Color3.fromRGB(68, 131, 97), warn = Color3.fromRGB(203, 145, 47),
        danger = Color3.fromRGB(212, 76, 71), mate = Color3.fromRGB(70, 118, 196),
        overlay = Color3.fromRGB(15, 15, 15), scrollbar = Color3.fromRGB(219, 219, 217),
        tooltip = Color3.fromRGB(32, 32, 32), onKnob = Color3.fromRGB(255, 255, 255),
        track = Color3.fromRGB(206, 206, 204),
    },
}

local TYPE = { brand = 21, page = 20, section = 11, row = 13, sub = 12, value = 12, btn = 12 }
local MOTION = { hover = 0.1, press = 0.08, toggle = 0.18, popover = 0.15, tooltip = 0.12,
    sidebar = 0.2, modal = 0.2, open = 0.22, close = 0.15 }

local DENSITY = {
    compact = { row = 32, tall = 42, section = 22, gap = 2, pad = 12 },
    comfortable = { row = 40, tall = 52, section = 26, gap = 4, pad = 20 },
    spacious = { row = 48, tall = 62, section = 32, gap = 8, pad = 24 },
}

local Theme = Themes.Dark

--// ---------------------------------------------------------------- ThemeManager
local registry = setmetatable({}, { __mode = "k" })

local function resolveColor(value)
    if type(value) == "function" then value = value() end
    if type(value) == "string" then return Theme[value] end
    return value
end

local function paint(inst)
    local entries = registry[inst]
    if not entries or not inst.Parent then return end
    for _, entry in ipairs(entries) do
        local color = resolveColor(entry.value)
        if color then inst[entry.prop] = color end
    end
end

-- registra e aplica só a propriedade nova; repintura completa fica para applyTheme
local function themed(inst, prop, value)
    local entries = registry[inst]
    if not entries then
        entries = {}
        registry[inst] = entries
    end
    table.insert(entries, { prop = prop, value = value })

    local color = resolveColor(value)
    if color then inst[prop] = color end
    return inst
end

local function applyTheme()
    for inst in pairs(registry) do
        paint(inst)
    end
end

-- descarta propriedades já no destino antes de criar o tween
local function tween(inst, props, duration, style, direction)
    local changed
    for key, value in pairs(props) do
        if inst[key] ~= value then
            changed = changed or {}
            changed[key] = value
        end
    end
    if not changed then return nil end

    if not Config.UI.Animations then
        for key, value in pairs(changed) do inst[key] = value end
        return nil
    end

    local info = TweenInfo.new(duration or MOTION.hover,
        style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
    local t = TweenService:Create(inst, info, changed)
    t:Play()
    return t
end

--// ---------------------------------------------------------------- log
local function stamp() return os.date("%H:%M:%S") end

function Log_write(level, msg)
    local line = string.format("[%s] %-4s %s", stamp(), level, tostring(msg))
    if level == "ERRO" then warn(line) else print(line) end
end
local Log = { write = Log_write }

local function phase(name, fn)
    local ok, err = pcall(fn)
    if ok then Log.write("OK", name) else Log.write("ERRO", name .. " :: " .. tostring(err)) end
    return ok
end

--// ---------------------------------------------------------------- ambiente
local function getPing()
    local ok, value = pcall(function()
        return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
    end)
    if ok and type(value) == "number" then return value end
    return 0
end

-- forward: o probe é definido antes do bloco de prefs e lê estes dois locais
local Prefs, assistSaved
local ensurePrefs

local function probe()
    Log.write("INFO", "=== diagnóstico ===")
    Log.write("INFO", "mousemoverel=" .. tostring(mousemoverel ~= nil)
        .. " writefile=" .. tostring(writefile ~= nil))
    Log.write("INFO", "ping=" .. tostring(getPing()) .. "ms")
    local names = {}
    for i, child in ipairs(ReplicatedStorage:GetChildren()) do
        if i > 30 then break end
        table.insert(names, child.Name)
    end
    Log.write("INFO", "RS: " .. table.concat(names, ", "))
    for _, folder in ipairs({ "BotRigs", "VehicleHulls", "TurretHeads", "VoxelWorld" }) do
        Log.write("INFO", "workspace." .. folder .. "=" .. tostring(workspace:FindFirstChild(folder) ~= nil))
    end
    Log.write("INFO", "ballistics=" .. tostring(Ballistics ~= nil)
        .. " gunsmith=" .. tostring(GunsmithModule ~= nil))
    Log.write("INFO", "oldRecoil=" .. tostring(LocalPlayer and LocalPlayer:GetAttribute("OldRecoil")))
    Log.write("INFO", "voxelSend=" .. tostring(shared.VoxelSend ~= nil))
    Log.write("INFO", "perfil=" .. tostring(Config.Aim.WeaponProfile)
        .. " predição=" .. tostring(Config.Aim.Prediction)
        .. " recuoZero=" .. tostring(Config.Aim.RecoilOff))
    local prefs = ensurePrefs()
    local assistOk, assistValue = false, nil
    if prefs then assistOk, assistValue = pcall(function() return prefs.get("assist") end) end
    Log.write("INFO", "prefs=" .. tostring(prefs ~= nil)
        .. " assist=" .. tostring(assistOk and assistValue or "?")
        .. " silenciado=" .. tostring(Config.Aim.MuteAssist)
        .. " original=" .. tostring(assistSaved))
    Log.write("INFO", "mouse=" .. tostring(UserInputService.MouseBehavior))
    Log.write("INFO", "ordem da câmera: mira +1 · captura +2 · pontapé +3 · cancelamento +4 (visual)")
    Log.write("INFO", "=== fim ===")
end

local function waitFor(parent, name, timeout)
    if not parent then return nil end
    local found = parent:FindFirstChild(name)
    local elapsed = 0
    while not found and elapsed < (timeout or 5) do
        task.wait(0.1)
        elapsed += 0.1
        found = parent:FindFirstChild(name)
    end
    return found
end

local function safeRequire(parent, name, timeout)
    if not parent then return nil end
    local module = waitFor(parent, name, timeout)
    if not module then return nil end
    local ok, result = pcall(function() return require(module :: any) end)
    return ok and result or nil
end

--// ---------------------------------------------------------------- bind de config
local KeyCodes, InputTypes = {}, {}
for _, item in ipairs(Enum.KeyCode:GetEnumItems()) do KeyCodes[item.Name] = item end
for _, item in ipairs(Enum.UserInputType:GetEnumItems()) do InputTypes[item.Name] = item end

local function merge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then merge(dst[k], v)
        elseif dst[k] ~= nil then dst[k] = v end
    end
end

local function resolveBind(value, keycodeOnly)
    if typeof(value) == "EnumItem" then
        if value.EnumType == Enum.KeyCode then return value end
        if not keycodeOnly and value.EnumType == Enum.UserInputType then return value end
        return nil
    end
    if type(value) == "string" then
        local key = KeyCodes[value]
        if key then return key end
        if not keycodeOnly then return InputTypes[value] end
    end
    return nil
end

local BOOL_FIELDS = {
    Visuals = { "Enabled", "Players", "Bots", "Turrets", "Vehicles", "Box", "Line",
        "Name", "Distance", "Health", "State", "AimWarn", "VehicleCrew", "CenterDot",
        "VisibleOnly" },
    Aim = { "Enabled", "TeamCheck", "VisibleOnly", "VehicleMode", "WaitReload",
        "DirectShot", "PingComp", "Ballistics", "UseVelocity",
        "RecoilOff", "ZeroSpread", "InstantShot", "MuteAssist" },
}

local NUM_FIELDS = {
    Visuals = { MaxDistance = { 100, 2000 } },
    Aim = {
        FOV = { 20, 400 }, Smooth = { 1, 25 }, Prediction = { 0, 20 },
        WarnAngle = { 2, 30 }, MaxDistance = { 100, 2000 },
        AdsBoost = { 1, 4 }, SnapHold = { 20, 300 },
    },
}

local RECOIL_MODELS = { Jogo = true, New = true, Old = true }
local WEAPON_PROFILES = { Auto = true, Sniper = true, DMR = true, AR = true }

local function sanitize()
    for group, keys in pairs(BOOL_FIELDS) do
        for _, key in ipairs(keys) do Config[group][key] = Config[group][key] == true end
    end
    for group, keys in pairs(NUM_FIELDS) do
        for key, range in pairs(keys) do
            local value = tonumber(Config[group][key])
            Config[group][key] = value and clamp(value, range[1], range[2]) or Config[group][key]
        end
    end
    Config.UI.Scale = roundToStep(clamp(tonumber(Config.UI.Scale) or 100, 70, 130), 5)
    Config.UI.Theme = Themes[Config.UI.Theme] and Config.UI.Theme or "Dark"
    Config.UI.Density = DENSITY[Config.UI.Density] and Config.UI.Density or "comfortable"
    Config.UI.Sidebar = Config.UI.Sidebar == "collapsed" and "collapsed" or "expanded"
    Config.UI.Animations = Config.UI.Animations ~= false
    Config.UI.Tooltips = Config.UI.Tooltips ~= false
    if Config.Aim.Bone ~= "Head" and Config.Aim.Bone ~= "HumanoidRootPart" then
        Config.Aim.Bone = "Head"
    end
    if not WEAPON_PROFILES[Config.Aim.WeaponProfile] then Config.Aim.WeaponProfile = "Auto" end
    if not RECOIL_MODELS[Config.Aim.RecoilModel] then Config.Aim.RecoilModel = "Jogo" end
end

local savePending = false

local function flushConfig()
    savePending = false
    if not writefile then return end
    local copy = {}
    for k, v in pairs(Config) do copy[k] = v end
    copy.UI, copy.Visuals, copy.Aim = {}, {}, {}
    for k, v in pairs(Config.UI) do copy.UI[k] = v end
    for k, v in pairs(Config.Visuals) do copy.Visuals[k] = v end
    for k, v in pairs(Config.Aim) do copy.Aim[k] = v end
    copy.MenuKey, copy.AimKey = Config.MenuKey.Name, Config.AimKey.Name
    local ok, err = pcall(function() writefile(CONFIG_FILE, HttpService:JSONEncode(copy)) end)
    if not ok then Log.write("AVIS", "save falhou :: " .. tostring(err)) end
end

-- agrupa alterações próximas; a última versão pendente é a que grava
local function saveConfig()
    if savePending then return end
    savePending = true
    task.delay(0.35, flushConfig)
end

local function loadConfig()
    if not (writefile and readfile and isfile and isfile(CONFIG_FILE)) then return end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CONFIG_FILE)) end)
    if not (ok and type(data) == "table") then
        Log.write("AVIS", "config ilegível, usando padrões")
        return
    end
    merge(Config, data)
    Config.MenuKey = resolveBind(Config.MenuKey, true) or Enum.KeyCode.RightShift
    Config.AimKey  = resolveBind(Config.AimKey, false) or Enum.KeyCode.Q
    sanitize()
    Theme = Themes[Config.UI.Theme] or Themes.Dark
end

--// ---------------------------------------------------------------- estado
local State = {
    menuOpen = false, aiming = false, capturing = nil, snapUntil = 0, snapRequest = nil,
    connections = {}, targets = {}, frame = 0,
    gui = nil, overlay = nil, window = nil, fovCircle = nil, espFolder = nil,
    centerLayer = nil, centerDot = nil,
    rows = {}, sectionSeq = 0, page = Config.UI.Page or "overview", query = "",
    layout = "desktop", maximized = false, prevRect = nil, userSized = false,
    openPopover = nil, tipToken = 0, tipLabel = nil, toastCount = 0, locked = nil,
    filterQueued = false, layoutQueued = false, cameraConn = nil, minimized = false,
}

local function track(conn) table.insert(State.connections, conn) return conn end

local function new(class, props, parent)
    local inst = Instance.new(class)
    if parent then inst.Parent = parent end
    for k, v in pairs(props) do
        if k ~= "Parent" then
            local ok = pcall(function() inst[k] = v end)
            if not ok then Log.write("AVIS", "propriedade " .. k .. " inválida em " .. class) end
        end
    end
    return inst
end

local function inLobby()
    return LocalPlayer == nil or LocalPlayer.Team == nil
        or LocalPlayer:GetAttribute("PickingTeam") == true
end

local function isEnemyTeam(teamName)
    if Game_ and Game_:GetAttribute("GunGame") == true then return true end
    if not LocalPlayer then return true end
    local mine = LocalPlayer.Team and LocalPlayer.Team.Name
    if LocalPlayer.Neutral or mine == nil then return true end
    if teamName == nil or teamName == "" then return true end
    return teamName ~= mine
end

local function worldToScreen(pos)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local sp = cam:WorldToViewportPoint(pos)
    if sp.Z <= 0 then return nil end
    return Vector2.new(sp.X, sp.Y)
end

--// ---------------------------------------------------------------- prefs do jogo
-- o jogo tem assistência de mira própria (Prefs "assist") que puxa a câmera pelo
-- mesmo mousemoverel que nós usamos. com as duas ligadas a mira briga consigo
-- mesma e foge do alvo. aqui ela é zerada enquanto o VX está carregado, reaplicada
-- a cada respawn (a morte reaplica as prefs) e devolvida ao valor original no unload.
-- Prefs, assistSaved e ensurePrefs já foram declarados acima, antes do probe.
Prefs, assistSaved = nil, nil

function ensurePrefs()
    if Prefs then return Prefs end
    Prefs = safeRequire(Voxel, "Prefs", 1)
    return Prefs
end

local function muteAssist()
    if not Config.Aim.MuteAssist then return end
    local prefs = ensurePrefs()
    if not prefs then return end

    local ok, current = pcall(function() return prefs.get("assist") end)
    if not ok then return end

    local value = tonumber(current)
    if assistSaved == nil and value ~= nil then assistSaved = value end
    if value == 0 then return end

    pcall(function() prefs.set("assist", 0) end)
end

local function restoreAssist()
    local prefs = Prefs
    if not prefs or assistSaved == nil then return end
    pcall(function() prefs.set("assist", assistSaved) end)
    assistSaved = nil
end

--// ---------------------------------------------------------------- LOS
local EXCLUDE = {
    VoxelChips = true, VoxelFalling = true, DamageSmokeFX = true, VoxelFireFX = true,
    GroundFireFX = true, GroundMarks = true, VoxelImpactFX = true, VoxelAtmosphere = true,
    StrikeZones = true, LobbyGuide = true, SpawnRings = true, Airstrikes = true,
    Gunships = true, VoxelSoundVoices = true, BotGuns = true, VoxelLoose = true,
    VoxelBombs = true, VoxelGrenades = true, VoxelTracers = true, VehicleFX = true,
    AAOrdnance = true, SkyLobby = true, VoxelC4 = true, VoxelLandmines = true, VoxelFlames = true,
}

local losCache, losBuilt = {}, 0
local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Exclude
losParams.IgnoreWater = true

local function refreshLosFilter()
    if os.clock() - losBuilt < 0.5 then return end
    losBuilt = os.clock()
    table.clear(losCache)
    for _, child in ipairs(workspace:GetChildren()) do
        if EXCLUDE[child.Name] then table.insert(losCache, child) end
    end
    local char = LocalPlayer and LocalPlayer.Character
    if char then table.insert(losCache, char) end

    -- outro jogador ou bot na frente não é parede
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            table.insert(losCache, plr.Character)
        end
    end

    local bots = workspace:FindFirstChild("BotRigs")
    if bots then table.insert(losCache, bots) end

    if workspace.CurrentCamera then table.insert(losCache, workspace.CurrentCamera) end
    losParams.FilterDescendantsInstances = losCache
end

local function isVisible(part)
    local cam = workspace.CurrentCamera
    if not cam or not part then return true end
    refreshLosFilter()
    local origin, target = cam.CFrame.Position, part.Position
    local saved = losParams.FilterDescendantsInstances
    local withTarget = table.clone(saved)
    table.insert(withTarget, part.Parent)
    losParams.FilterDescendantsInstances = withTarget
    local res = workspace:Raycast(origin, target - origin, losParams)
    losParams.FilterDescendantsInstances = saved
    return res == nil
end

--// ---------------------------------------------------------------- velocidade do projétil
-- só serve para estimar o tempo de voo da predição; a mira em si é reta
local FALLBACK_SPEED = 2150

local PROFILES = {
    Sniper = "RIFLE_SPEED",
    DMR    = "DMR_SPEED",
    AR     = "AR_SPEED",
}

local function ensureBallistics()
    if Ballistics then return Ballistics end
    Ballistics = safeRequire(Voxel, "Ballistics", 1)
    return Ballistics
end

local function ensureGunsmith()
    if GunsmithModule then return GunsmithModule end
    local gs = ReplicatedStorage:FindFirstChild("Gunsmith")
    if gs then GunsmithModule = safeRequire(gs, "Gunsmith", 1) end
    return GunsmithModule
end

local function equippedTool()
    local char = LocalPlayer and LocalPlayer.Character
    if not char then return nil end
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("Tool") then return child end
    end
    return nil
end

local AR_HINTS = { "AR", "Rifle", "LMG", "SMG", "Carbine", "AK", "M4", "MP5", "Gun" }

local function profileOf(tool)
    local name = tool and tool.Name or ""
    if string.find(name, "Sniper") then return "Sniper" end
    if string.find(name, "DMR") then return "DMR" end
    for _, hint in ipairs(AR_HINTS) do
        if string.find(name, hint) then return "AR" end
    end
    return nil
end

local function computeSpeed()
    if not Config.Aim.Ballistics then return FALLBACK_SPEED end

    local profile = Config.Aim.WeaponProfile
    if profile == "Auto" then profile = profileOf(equippedTool()) or "Sniper" end

    local B = ensureBallistics()
    local base = (B and tonumber(B[PROFILES[profile] or PROFILES.Sniper])) or FALLBACK_SPEED
    local modifier = 1

    if Config.Aim.UseVelocity then
        local tool = equippedTool()
        local G = ensureGunsmith()
        if tool and G then
            local ok, value = pcall(function() return G.velocity(tool) end)
            if ok and type(value) == "number" and value > 0 then modifier = value end
        end
    end

    return base * modifier
end

local speedCache, speedStamp = nil, 0

local function currentSpeed()
    if speedCache and os.clock() - speedStamp < 0.25 then return speedCache end
    local speed = computeSpeed()
    speedCache = speed
    speedStamp = os.clock()
    return speed
end

local function flightTimeFor(distance)
    local speed = currentSpeed()
    if speed <= 0 then return 0 end
    return distance / speed
end

--// ---------------------------------------------------------------- estado do alvo
local FLAG_SPRINT, FLAG_RELOAD, FLAG_ADS = 1, 2, 4

local function stateTags(target)
    local char = target.model
    if not char then return "" end
    local tags = {}
    local flags = char:GetAttribute("AimFlags")
    if type(flags) == "number" then
        if bit32.btest(flags, FLAG_ADS) then table.insert(tags, "ADS") end
        if bit32.btest(flags, FLAG_RELOAD) then table.insert(tags, "REC") end
        if bit32.btest(flags, FLAG_SPRINT) then table.insert(tags, "SPR") end
    end
    if char:GetAttribute("Crouch") == true then table.insert(tags, "AGACH") end
    local lean = char:GetAttribute("Lean")
    if lean == 1 then table.insert(tags, "L>") elseif lean == -1 then table.insert(tags, "L<") end
    if target.humanoid then
        local st = target.humanoid:GetState()
        if st == Enum.HumanoidStateType.Jumping then table.insert(tags, "PULO")
        elseif st == Enum.HumanoidStateType.Freefall then table.insert(tags, "QUEDA") end
    end
    return table.concat(tags, " ")
end

local function aimDirOf(char)
    local head = char:FindFirstChild("Head")
    if not head then return nil end
    local pitch = char:GetAttribute("AimPitch")
    if type(pitch) ~= "number" then return nil end
    local flat = Vector3.new(head.CFrame.LookVector.X, 0, head.CFrame.LookVector.Z)
    if flat.Magnitude < 0.01 then flat = Vector3.new(0, 0, -1) end
    flat = flat.Unit
    local p = clamp(pitch, -1.35, 1.35)
    return Vector3.new(flat.X * math.cos(p), math.sin(p), flat.Z * math.cos(p))
end

local function isAimingAtMe(target)
    if not target.model or not Config.Visuals.AimWarn or not LocalPlayer then return false end
    local myChar = LocalPlayer.Character
    if not myChar then return false end
    local myHead = myChar:FindFirstChild("Head")
    local theirHead = target.model:FindFirstChild("Head")
    if not myHead or not theirHead then return false end
    local dir = aimDirOf(target.model)
    if not dir then return false end
    local toMe = myHead.Position - theirHead.Position
    if toMe.Magnitude > Config.Aim.MaxDistance then return false end
    if toMe.Magnitude < 1 then return true end
    return math.deg(math.acos(clamp(dir:Dot(toMe.Unit), -1, 1))) <= Config.Aim.WarnAngle
end

--// ---------------------------------------------------------------- coleta
-- aliados entram sempre que o alvo está ligado; o filtro de time fica no
-- findBestTarget, para o overlay poder pintar aliado de azul
local function addPlayerTargets(list)
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            local char = plr.Character
            local hrp = char:FindFirstChild("HumanoidRootPart")
            local head = char:FindFirstChild("Head")
            local hum = char:FindFirstChildOfClass("Humanoid")
            if hrp and head and hum and hum.Health > 0
                and char:GetAttribute("Invisible") ~= true
                and char:GetAttribute("Alive") ~= false
            then
                local teamName = plr.Team and plr.Team.Name
                table.insert(list, {
                    kind = "Player", model = char, key = char,
                    part = Config.Aim.Bone == "Head" and head or hrp,
                    name = plr.DisplayName, teamName = teamName,
                    enemy = isEnemyTeam(teamName), humanoid = hum,
                })
            end
        end
    end
end

local function addBotTargets(list)
    local folder = workspace:FindFirstChild("BotRigs")
    if not folder then return end
    for _, rig in ipairs(folder:GetChildren()) do
        if rig:IsA("Model") then
            local hrp = rig:FindFirstChild("HumanoidRootPart")
            local head = rig:FindFirstChild("Head")
            local teamName = rig:GetAttribute("Team")
            if hrp and head
                and rig:GetAttribute("Alive") ~= false
                and rig:GetAttribute("Protected") ~= true
            then
                table.insert(list, {
                    kind = "Bot", model = rig, key = rig,
                    part = Config.Aim.Bone == "Head" and head or hrp,
                    name = rig.Name, teamName = teamName,
                    enemy = isEnemyTeam(teamName),
                    humanoid = rig:FindFirstChildOfClass("Humanoid"),
                })
            end
        end
    end
end

local function addTurretTargets(list)
    if not TurretsFolder then return end
    for _, cfg in ipairs(TurretsFolder:GetChildren()) do
        if cfg:IsA("Configuration") then
            local pivot = cfg:GetAttribute("Pivot")
            if typeof(pivot) == "Vector3" then
                table.insert(list, {
                    kind = "Turret", key = cfg, anchor = pivot,
                    name = cfg.Name, teamName = cfg:GetAttribute("Team"),
                })
            end
        end
    end
end

local function addVehicleTargets(list)
    local folder = workspace:FindFirstChild("VehicleHulls")
    if not folder then return end
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and model.PrimaryPart then
            local anchor = model.PrimaryPart.Position
            local pivot = model:GetAttribute("TurretPivot")
            if typeof(pivot) == "Vector3" then
                anchor = (model.PrimaryPart.CFrame * CFrame.new(pivot)).Position
            end
            local crew = {}
            for i = 1, 8 do
                local uid = model:GetAttribute("S" .. i)
                if type(uid) == "number" and uid > 0 then
                    local plr = Players:GetPlayerByUserId(uid)
                    if plr and plr ~= LocalPlayer then
                        table.insert(crew, { name = plr.DisplayName, enemy = isEnemyTeam(plr.Team and plr.Team.Name) })
                    end
                end
            end
            local tags = {}
            if model:GetAttribute("Inbound") ~= nil then table.insert(tags, "MISSIL") end
            if model:GetAttribute("Painted") == true then table.insert(tags, "PAINT") end
            local lock = model:GetAttribute("AALock")
            if type(lock) == "number" and lock >= 1 then table.insert(tags, "LOCK") end
            table.insert(list, {
                kind = "Vehicle", model = model, key = model, part = model.PrimaryPart,
                anchor = anchor, name = model.Name, crew = crew, tags = table.concat(tags, " "),
            })
        end
    end
end

local function collectTargets()
    local list, v = {}, Config.Visuals
    if v.Players then addPlayerTargets(list) end
    if v.Bots then addBotTargets(list) end
    if v.Turrets then addTurretTargets(list) end
    if v.Vehicles then addVehicleTargets(list) end
    return list
end

local function teamColor(target)
    if target.kind == "Turret" or target.kind == "Vehicle" then
        if target.crew then
            for _, member in ipairs(target.crew) do
                if member.enemy then return Theme.danger end
            end
        end
        return Theme.muted
    end
    if not Config.Aim.TeamCheck or target.enemy ~= false then return Theme.danger end
    return Theme.mate
end

local function targetPosition(target)
    if target.anchor then return target.anchor end
    if target.part then return target.part.Position end
    return nil
end

--// ---------------------------------------------------------------- gui base + camadas
local Layer = { popover = nil, tooltip = nil, modal = nil, toast = nil, blocker = nil }

local function buildGui()
    State.gui = new("ScreenGui", {
        Name = "VX", ResetOnSpawn = false, IgnoreGuiInset = true,
        DisplayOrder = 900, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        ScreenInsets = Enum.ScreenInsets.None,
    }, PlayerGui)

    State.overlay = new("Frame", { Name = "Overlay", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, ZIndex = 1 }, State.gui)

    -- camada de escala: o layout resolve o centro do viewport, sem conta de origem
    State.centerLayer = new("Frame", { Name = "Center", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, ZIndex = 2 }, State.overlay)

    State.espFolder = new("Folder", { Name = "VXEsp" }, State.gui)

    State.fovCircle = new("Frame", {
        Name = "FOV", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(220, 220), BackgroundTransparency = 1, Visible = false, ZIndex = 3,
    }, State.centerLayer)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, State.fovCircle)
    themed(new("UIStroke", { Thickness = 1, Transparency = 0.5 }, State.fovCircle), "Color", "accent")

    -- marca o centro exato usado pelo FOV, para conferir contra a retícula
    State.centerDot = new("Frame", {
        Name = "Dot", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(3, 3), BorderSizePixel = 0, Visible = false, ZIndex = 4,
    }, State.centerLayer)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, State.centerDot)
    themed(State.centerDot, "BackgroundColor3", "accent")

    Layer.popover = new("Frame", { Name = "PopoverLayer", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, ZIndex = 50 }, State.gui)
    Layer.tooltip = new("Frame", { Name = "TooltipLayer", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, ZIndex = 60 }, State.gui)
    Layer.modal = new("Frame", { Name = "ModalLayer", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, ZIndex = 70 }, State.gui)
    Layer.toast = new("Frame", { Name = "ToastLayer", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, ZIndex = 80 }, State.gui)
end

--// ---------------------------------------------------------------- esp (Highlight + BillboardGui)
local MAX_ESP = 32
local espEntries = {}

local function setText(label, text)
    if label.Text ~= text then label.Text = text end
end

local function makeLabel(billboard, y, height, font, size, color)
    return new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, y),
        Size = UDim2.new(1, 0, 0, height),
        Font = font,
        TextSize = size,
        TextColor3 = color,
        TextStrokeTransparency = 0.4,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "",
    }, billboard)
end

local function ensureEntry(target)
    local key = target.key
    local entry = espEntries[key]
    if entry then return entry end

    entry = { key = key, model = target.model }

    if target.model then
        entry.highlight = new("Highlight", {
            Name = "VXEsp",
            Adornee = target.model,
            DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
            FillColor = Theme.danger,
            FillTransparency = 1,
            OutlineColor = Theme.danger,
            OutlineTransparency = 0.15,
            Enabled = Config.Visuals.Box,
        }, State.espFolder)
        entry.adornee = target.model:FindFirstChild("Head") or target.model.PrimaryPart or target.model
    else
        entry.part = new("Part", {
            Name = "VXAnchor", Anchored = true, CanCollide = false,
            CanQuery = false, CanTouch = false, CastShadow = false,
            Transparency = 1, Size = Vector3.new(1, 1, 1),
            Position = target.anchor or Vector3.zero,
        }, State.espFolder)
        entry.adornee = entry.part
    end

    entry.billboard = new("BillboardGui", {
        Name = "VXTag",
        Adornee = entry.adornee,
        AlwaysOnTop = true,
        LightInfluence = 0,
        MaxDistance = Config.Visuals.MaxDistance,
        Size = UDim2.fromOffset(220, 46),
        StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0),
    }, State.espFolder)

    entry.name = makeLabel(entry.billboard, 0, 16, Enum.Font.GothamMedium, 13, Theme.danger)
    entry.tag = makeLabel(entry.billboard, 16, 14, Enum.Font.Gotham, 11, Theme.warn)
    entry.dist = makeLabel(entry.billboard, 30, 14, Enum.Font.Gotham, 11, Theme.muted)

    entry.line = new("Frame", {
        BackgroundColor3 = Theme.danger, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(1, 1),
        Visible = false, ZIndex = 3,
    }, State.overlay)

    espEntries[key] = entry
    return entry
end

local function releaseEntry(key, entry)
    espEntries[key] = nil
    if entry.highlight then entry.highlight:Destroy() end
    if entry.part then entry.part:Destroy() end
    if entry.billboard then entry.billboard:Destroy() end
    if entry.line then entry.line:Destroy() end
end

local function clearEsp()
    for key, entry in pairs(espEntries) do releaseEntry(key, entry) end
end

local function drawEsp(target, position, distance)
    local entry = ensureEntry(target)
    local color = teamColor(target)
    local depth = Config.Visuals.VisibleOnly
        and Enum.HighlightDepthMode.Occluded or Enum.HighlightDepthMode.AlwaysOnTop

    if entry.highlight then
        if entry.highlight.OutlineColor ~= color then
            entry.highlight.OutlineColor = color
            entry.highlight.FillColor = color
        end
        if entry.highlight.DepthMode ~= depth then entry.highlight.DepthMode = depth end
        entry.highlight.Enabled = Config.Visuals.Box
    end

    if entry.part then entry.part.Position = position end

    entry.billboard.MaxDistance = Config.Visuals.MaxDistance
    entry.billboard.StudsOffsetWorldSpace = Vector3.new(0, target.kind == "Turret" and 1.4 or 2.6, 0)

    if entry.name.TextColor3 ~= color then entry.name.TextColor3 = color end
    setText(entry.name, Config.Visuals.Name and string.upper(target.name or "") or "")

    local tags = {}
    if Config.Visuals.State and target.humanoid then
        local stateText = stateTags(target)
        if stateText ~= "" then table.insert(tags, stateText) end
    end
    if Config.Visuals.Health and target.humanoid then
        table.insert(tags, round(target.humanoid.Health) .. " HP")
    end
    if target.tags and target.tags ~= "" then table.insert(tags, target.tags) end
    if Config.Visuals.VehicleCrew and target.crew and #target.crew > 0 then
        local names = {}
        for _, member in ipairs(target.crew) do table.insert(names, member.name) end
        table.insert(tags, table.concat(names, ", "))
    end
    if Config.Visuals.AimWarn and isAimingAtMe(target) then table.insert(tags, "MIRANDO") end
    setText(entry.tag, table.concat(tags, "  "))

    setText(entry.dist, Config.Visuals.Distance and (round(distance) .. "m") or "")

    if Config.Visuals.Line then
        local cam = workspace.CurrentCamera
        local sp = cam and worldToScreen(position)
        if sp then
            entry.line.Position = UDim2.fromOffset(round(sp.X), cam.ViewportSize.Y)
            entry.line.Size = UDim2.fromOffset(1, round(math.max(cam.ViewportSize.Y - sp.Y, 0)))
            entry.line.BackgroundColor3 = color
            entry.line.Visible = true
        else
            entry.line.Visible = false
        end
    else
        entry.line.Visible = false
    end
end

local function stepEsp()
    local ringVisible = Config.Aim.Enabled and State.aiming
    if State.fovCircle then
        State.fovCircle.Visible = ringVisible
        if ringVisible then
            State.fovCircle.Size = UDim2.fromOffset(Config.Aim.FOV * 2, Config.Aim.FOV * 2)
        end
    end
    if State.centerDot then
        State.centerDot.Visible = ringVisible and Config.Visuals.CenterDot
    end

    if not Config.Visuals.Enabled then
        if next(espEntries) then clearEsp() end
        return
    end

    local cam = workspace.CurrentCamera
    if not cam then return end
    local origin = cam.CFrame.Position

    local candidates = {}
    for _, target in ipairs(State.targets) do
        local position = targetPosition(target)
        if position then
            local distance = (position - origin).Magnitude
            if distance <= Config.Visuals.MaxDistance then
                table.insert(candidates, { target = target, position = position, distance = distance })
            end
        end
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)

    local limit = math.min(#candidates, MAX_ESP)
    local seen = {}
    for i = 1, limit do
        local item = candidates[i]
        seen[item.target.key] = true
        drawEsp(item.target, item.position, item.distance)
    end

    for key, entry in pairs(espEntries) do
        if not seen[key] then releaseEntry(key, entry) end
    end
end

--// ---------------------------------------------------------------- aimbot
-- simples: escolhe uma vez, gruda, e só troca quando o alvo fica inválido
local AIM_DEADZONE = 2 -- px: dentro disto a mira para de mexer

local function findBestTarget()
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local viewport = cam.ViewportSize
    local center = Vector2.new(viewport.X / 2, viewport.Y / 2)
    local origin = cam.CFrame.Position
    local best, bestScore = nil, math.huge

    for _, target in ipairs(State.targets) do
        -- aliado só é candidato quando a checagem de time está desligada
        if target.part and (target.kind == "Player" or target.kind == "Bot")
            and not (Config.Aim.TeamCheck and target.enemy == false)
        then
            local pos = target.part.Position
            local distance = (pos - origin).Magnitude
            if distance <= Config.Aim.MaxDistance then
                local sp = worldToScreen(pos)
                if sp then
                    local offset = (sp - center).Magnitude
                    if offset <= Config.Aim.FOV then
                        local visible = true
                        if Config.Aim.VisibleOnly then visible = isVisible(target.part) end
                        if visible then
                            local score = offset + distance * 0.02
                            if score < bestScore then best, bestScore = target, score end
                        end
                    end
                end
            end
        end
    end
    return best
end

-- mantém enquanto o alvo existe, está vivo, no alcance e na tela.
-- LOS só é exigido na escolha, para não soltar em qualquer flicker de parede.
local function lockedValid(target)
    if not target or not target.part or not target.part.Parent then return false end
    if target.humanoid and target.humanoid.Health <= 0 then return false end
    local cam = workspace.CurrentCamera
    if not cam then return false end
    if (target.part.Position - cam.CFrame.Position).Magnitude > Config.Aim.MaxDistance then return false end
    local sp = worldToScreen(target.part.Position)
    if not sp then return false end
    local center = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
    return (sp - center).Magnitude <= Config.Aim.FOV * 2
end

local function acquireTarget()
    if lockedValid(State.locked) then return State.locked end
    State.locked = findBestTarget()
    return State.locked
end

-- ponto de mira reto: só o osso, com lead opcional de predição
local function aimPointFor(target)
    local part = target and target.part
    if not part then return nil end
    local point = part.Position

    if Config.Aim.Prediction > 0 and part.AssemblyLinearVelocity then
        local cam = workspace.CurrentCamera
        local origin = cam and cam.CFrame.Position
        if origin then
            local speed = currentSpeed()
            if speed > 0 then
                point = point + part.AssemblyLinearVelocity * ((point - origin).Magnitude / speed) * Config.Aim.Prediction
            end
        end
    end

    return point
end

local function mousemove(dx, dy)
    if mousemoverel then
        pcall(mousemoverel, dx, dy)
        return true
    end
    return false
end

-- pixels por radiano no eixo vertical; mesma escala nos dois eixos
local function radToPixels(cam, rx, ry)
    local pxPerRad = (cam.ViewportSize.Y / 2) / math.tan(math.rad(cam.FieldOfView / 2))
    return -ry * pxPerRad, -rx * pxPerRad
end

local function snapTo(pos)
    local cam = workspace.CurrentCamera
    if not cam or not pos then return end
    local goal = CFrame.lookAt(cam.CFrame.Position, pos)
    local delta = cam.CFrame:ToObjectSpace(goal)
    local rx, ry = delta:ToEulerAnglesYXZ()
    local dx, dy = radToPixels(cam, rx, ry)
    mousemove(round(dx), round(dy))
    cam.CFrame = goal
end

-- passo por eixo: zero dentro da zona morta, no mínimo 1 px fora dela, nunca passa do alvo
local function axisStep(offset, factor)
    local magnitude = math.abs(offset)
    if magnitude <= AIM_DEADZONE then return 0 end
    local step = round(magnitude * factor)
    if step < 1 then step = 1 end
    if step > magnitude then step = magnitude end
    return offset > 0 and step or -step
end

local function stepAim(dt)
    if not Config.Aim.Enabled or not State.aiming then return end
    local cam = workspace.CurrentCamera
    if not cam then return end

    local myChar = LocalPlayer and LocalPlayer.Character
    local hum = myChar and myChar:FindFirstChildOfClass("Humanoid")

    if inLobby() then return end
    if LocalPlayer:GetAttribute("InVehicle") == true or (hum and hum.Sit) then
        if not Config.Aim.VehicleMode then return end
    end

    -- o respawn pode devolver o cursor solto; sem ele travado o delta não chega ao jogo
    if UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter
        and LocalPlayer:GetAttribute("InVehicle") ~= true
        and not (hum and hum.Sit)
    then
        UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
    end

    if Config.Aim.WaitReload and Viewmodel and Viewmodel.current then
        if Viewmodel.current.reloadProgress ~= nil then return end
    end

    local aimPos = aimPointFor(acquireTarget())
    if not aimPos then return end

    -- o pedido do gatilho é consumido aqui, dentro da janela de captura de recuo
    if State.snapRequest then
        snapTo(State.snapRequest)
        State.snapRequest = nil
        return
    end

    if os.clock() < State.snapUntil then
        cam.CFrame = CFrame.lookAt(cam.CFrame.Position, aimPos)
        return
    end

    local viewport = cam.ViewportSize
    local sp = cam:WorldToViewportPoint(aimPos)
    if sp.Z <= 0 then return end

    local ox, oy = sp.X - viewport.X / 2, sp.Y - viewport.Y / 2

    local factor = math.min(1 - math.exp(-Config.Aim.Smooth * dt), 1)
    if Viewmodel and Viewmodel.current and (Viewmodel.current.aimAlpha or 0) > 0.5 then
        factor = math.min(factor * Config.Aim.AdsBoost, 1)
    end

    local dx, dy = axisStep(ox, factor), axisStep(oy, factor)
    if dx == 0 and dy == 0 then return end

    if not mousemove(dx, dy) then
        cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, aimPos), factor)
    end
end

local function onFire()
    if not Config.Aim.DirectShot or not Config.Aim.Enabled or not State.aiming then return end
    if State.menuOpen or inLobby() then return end

    local aimPos = aimPointFor(acquireTarget())
    if not aimPos then return end

    local cam = workspace.CurrentCamera
    local distance = cam and (aimPos - cam.CFrame.Position).Magnitude or 0
    local travel = flightTimeFor(distance)

    local hold = math.max(Config.Aim.SnapHold / 1000, math.min(travel * 0.6, 0.2))
    if Config.Aim.PingComp then hold += math.min(getPing() / 1000, 0.15) end

    State.snapRequest = aimPos
    State.snapUntil = os.clock() + hold
end

--// ---------------------------------------------------------------- recuo
-- o cliente aplica o pontapé em Camera+3 e o próprio jogo devolve no quadro seguinte.
-- como o recuo é transitório, o cancelamento aqui é só visual: restaura o quadro
-- capturado em Camera+2 (que já contém a mira, porque ela roda em Camera+1) e
-- NÃO mexe no mouse. empurrar o delta no mouse somava uma correção permanente
-- sobre um recuo temporário, e a mira descia a cada tiro.
local recoilPre = nil

local function stepRecoilPre()
    if not Config.Aim.RecoilOff then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    recoilPre = cam.CFrame
end

local function stepRecoilPost()
    if not recoilPre then return end
    local cam = workspace.CurrentCamera
    local saved = recoilPre
    recoilPre = nil
    if not cam or not Config.Aim.RecoilOff then return end

    -- deslocamento grande: teleporte ou troca de câmera, o quadro antigo não serve
    local delta = cam.CFrame:ToObjectSpace(saved)
    local rx, ry = delta:ToEulerAnglesYXZ()
    if math.abs(rx) > 0.2 or math.abs(ry) > 0.45 then return end

    cam.CFrame = saved
end

-- OldRecoil é o mesmo atributo do comando adm "recoil"
local function applyRecoilModel(initial)
    if not LocalPlayer then return end
    local model = Config.Aim.RecoilModel
    if model == "Jogo" then
        if initial then return end
        LocalPlayer:SetAttribute("OldRecoil", nil)
    else
        LocalPlayer:SetAttribute("OldRecoil", model == "Old")
    end
end

--// ---------------------------------------------------------------- disparo
-- o jogo envia cada tiro por (shared.VoxelSend or FireX.FireServer), então
-- reescrevemos origem, direção e cone antes da validação do servidor
local previousSend, sendInstalled = nil, false

local function sendAimDir(origin)
    local target = acquireTarget()
    local part = target and target.part
    if not part or not part.Parent then return nil end

    local point = part.Position

    if Config.Aim.Prediction > 0 and part.AssemblyLinearVelocity then
        local speed = currentSpeed()
        if speed > 0 then
            point = point + part.AssemblyLinearVelocity * ((point - origin).Magnitude / speed) * Config.Aim.Prediction
        end
    end

    local flat = point - origin
    if flat.Magnitude < 1 then return nil end
    return flat.Unit
end

local function voxelSend(remote, origin, dir, serverTime, lookDir, cone, ...)
    local native = remote.FireServer
    if typeof(origin) ~= "Vector3" or typeof(dir) ~= "Vector3" then
        return native(remote, origin, dir, serverTime, lookDir, cone, ...)
    end

    if Config.Aim.ZeroSpread and type(cone) == "number" and cone > 0 then cone = 0 end

    if Config.Aim.InstantShot then
        local cam = workspace.CurrentCamera
        local from = cam and cam.CFrame.Position
        local perfect = from and sendAimDir(from)
        if perfect then
            origin = from
            dir = perfect
            if typeof(lookDir) == "Vector3" then lookDir = perfect end
        end
    end

    return native(remote, origin, dir, serverTime, lookDir, cone, ...)
end

local function installSend()
    if sendInstalled then return end
    sendInstalled = true
    previousSend = shared.VoxelSend
    shared.VoxelSend = voxelSend
end

local function uninstallSend()
    if not sendInstalled then return end
    sendInstalled = false
    shared.VoxelSend = previousSend
    previousSend = nil
end

--// ---------------------------------------------------------------- UI core
type WindowRefs = {
    main: Frame?,
    body: Frame?,
    divider: Frame?,
    grip: TextButton?,
    dragArea: TextButton?,
    maximize: TextButton?,
    collapse: TextButton?,
}

local windowRefs: WindowRefs = {}

local UI = {}
UI.pages = {}
UI.navButtons = {}
UI.content = nil
UI.contentPad = nil
UI.sidebar = nil
UI.titleBar = nil
UI.search = nil
UI.searchClear = nil
UI.emptyState = nil
UI.pageTitle = nil
UI.pageDesc = nil
UI.pageBreadcrumb = nil
UI.scale = nil
UI.nav = nil
UI.minimize = nil

local rowOrder = 0
local navOrder = 0
local activeSlider = nil

local function density() return DENSITY[Config.UI.Density] or DENSITY.comfortable end
local function pad() return density().pad end

local function registerRow(row, text, kind)
    row:SetAttribute("RowText", string.lower(text or ""))
    row:SetAttribute("Kind", kind or "row")
    table.insert(State.rows, row)
end

local function closePopover()
    local current = State.openPopover
    if not current then return end
    State.openPopover = nil

    if current.conns then
        for _, conn in ipairs(current.conns) do conn:Disconnect() end
        table.clear(current.conns)
    end
    current.frame:Destroy()

    if Layer.blocker then Layer.blocker.Visible = false end
end

local function placePopover()
    local current = State.openPopover
    if not current then return end
    local frame, button = current.frame, current.button
    local cam = workspace.CurrentCamera
    if not cam or not button.Parent then closePopover() return end

    local viewport = cam.ViewportSize
    local pos, size = button.AbsolutePosition, button.AbsoluteSize
    local w = math.max(button.AbsoluteSize.X, 132)
    local h = frame.AbsoluteSize.Y

    local x = clamp(pos.X + size.X - w, 8, math.max(viewport.X - w - 8, 8))
    local below = pos.Y + size.Y + 4
    local y = below
    if below + h > viewport.Y - 8 then
        y = math.max(pos.Y - h - 4, 8)
    end

    frame.Position = UDim2.fromOffset(round(x), round(y))
    frame.Size = UDim2.fromOffset(round(w), round(h))
end

-- visibilidade apenas
function UI.applyFilter()
    local q = State.query
    local searching = q ~= ""
    local visibleSection = {}
    local shown = 0

    for _, row in ipairs(State.rows) do
        local isSection = row:GetAttribute("Kind") == "section"
        local pageOk = searching or row:GetAttribute("Page") == State.page
        local match = not searching or string.find(row:GetAttribute("RowText") or "", q, 1, true) ~= nil
        local visible = pageOk and match and not isSection
        if row.Visible ~= visible then row.Visible = visible end
        if visible then
            shown += 1
            visibleSection[row:GetAttribute("Section")] = true
        end
    end

    for _, row in ipairs(State.rows) do
        if row:GetAttribute("Kind") == "section" then
            local pageOk = searching or row:GetAttribute("Page") == State.page
            local selfMatch = not searching or string.find(row:GetAttribute("RowText") or "", q, 1, true) ~= nil
            local visible = pageOk and (selfMatch or visibleSection[row:GetAttribute("Section")] == true)
            if row.Visible ~= visible then row.Visible = visible end
        end
    end

    if UI.emptyState then
        UI.emptyState.Visible = searching and shown == 0
    end
end

-- dimensões apenas
function UI.applySizes()
    local d = density()
    for _, row in ipairs(State.rows) do
        if row:IsA("Frame") then
            row.Size = UDim2.new(1, 0, 0, row:GetAttribute("Tall") and d.tall or d.row)
        elseif row:GetAttribute("Kind") == "section" then
            row.Size = UDim2.new(1, 0, 0, d.section)
        end
    end

    if UI.contentPad then
        UI.contentPad.PaddingLeft = UDim.new(0, pad())
        UI.contentPad.PaddingRight = UDim.new(0, pad())
    end
end

function UI.refresh()
    UI.applyFilter()
    UI.applySizes()
end

local function queueFilter()
    if State.filterQueued then return end
    State.filterQueued = true
    task.defer(function()
        State.filterQueued = false
        UI.applyFilter()
    end)
end

function UI.paint(inst) paint(inst) end

function UI.section(text)
    State.sectionSeq += 1
    local id = "s" .. State.sectionSeq

    local label = new("TextLabel", {
        Text = string.upper(text),
        Font = Enum.Font.GothamMedium,
        TextSize = TYPE.section,
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, density().section),
        LayoutOrder = rowOrder,
    }, UI.content)
    rowOrder += 1
    themed(label, "TextColor3", "muted")
    new("UIPadding", { PaddingTop = UDim.new(0, 6) }, label)
    registerRow(label, text, "section")
    label:SetAttribute("Page", State.page)
    label:SetAttribute("Section", id)
    return label
end

local function currentSection()
    return State.sectionSeq > 0 and ("s" .. State.sectionSeq) or "s0"
end

function UI.row(text, sub, opts)
    opts = opts or {}
    local tall = sub ~= nil
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, tall and density().tall or density().row),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowOrder,
    }, UI.content)
    rowOrder += 1
    row:SetAttribute("Page", State.page)
    row:SetAttribute("Section", currentSection())
    if tall then row:SetAttribute("Tall", true) end

    local stroke = themed(new("UIStroke", { Thickness = 1, Transparency = 1 }, row), "Color", "border")
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, row)

    local title = new("TextLabel", {
        Text = text,
        Font = Enum.Font.GothamMedium,
        TextSize = TYPE.row,
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(14, tall and 7 or 0),
        Size = UDim2.new(1, -110, tall and 0.5 or 1, 0),
    }, row)
    themed(title, "TextColor3", function() return opts.disabled and "disabled" or "text" end)

    if sub then
        local desc = new("TextLabel", {
            Text = sub,
            Font = Enum.Font.Gotham,
            TextSize = TYPE.sub,
            BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.new(0, 14, 0.52, 0),
            Size = UDim2.new(1, -110, 0.42, 0),
        }, row)
        themed(desc, "TextColor3", "muted")
    end

    if not opts.disabled then
        track(row.MouseEnter:Connect(function()
            tween(row, { BackgroundTransparency = 0, BackgroundColor3 = Theme.hover }, MOTION.hover)
            tween(stroke, { Transparency = 0.55 }, MOTION.hover)
        end))
        track(row.MouseLeave:Connect(function()
            tween(row, { BackgroundTransparency = 1 }, MOTION.hover)
            tween(stroke, { Transparency = 1 }, MOTION.hover)
        end))
    else
        row.BackgroundTransparency = 1
    end

    registerRow(row, sub and (text .. " " .. sub) or text, "row")
    return row
end

-- binding único por instância; chamadas seguintes só trocam o texto
function UI.tooltip(inst, text)
    inst:SetAttribute("Tip", text)
    if inst:GetAttribute("TipBound") then return end
    inst:SetAttribute("TipBound", true)
    track(inst.MouseEnter:Connect(function() UI.showTip(inst) end))
    track(inst.MouseLeave:Connect(function() UI.hideTip() end))
end

local function tipLabel()
    local label = State.tipLabel
    if label and label.Parent then return label end

    label = new("TextLabel", {
        Font = Enum.Font.Gotham, TextSize = 12,
        BackgroundColor3 = Theme.tooltip, TextColor3 = Color3.fromRGB(240, 240, 240),
        TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
        AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromOffset(190, 0),
        BackgroundTransparency = 1, Visible = false, ZIndex = 61,
    }, Layer.tooltip)
    new("UICorner", { CornerRadius = UDim.new(0, 5) }, label)
    new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7),
        PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, label)

    State.tipLabel = label
    return label
end

function UI.showTip(inst)
    if not Config.UI.Tooltips then return end
    local text = inst:GetAttribute("Tip")
    if not text then return end
    State.tipToken += 1
    local token = State.tipToken

    task.delay(0.35, function()
        if token ~= State.tipToken or not inst.Parent then return end
        local label = tipLabel()
        label.Text = text

        local cam = workspace.CurrentCamera
        local viewport = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local pos, size = inst.AbsolutePosition, inst.AbsoluteSize
        local x = clamp(pos.X + size.X / 2 - 95, 8, math.max(viewport.X - 198, 8))
        local y = pos.Y + size.Y + 6
        if y + label.AbsoluteSize.Y > viewport.Y - 8 then y = math.max(pos.Y - label.AbsoluteSize.Y - 6, 8) end
        label.Position = UDim2.fromOffset(round(x), round(y))
        label.Visible = true
        tween(label, { BackgroundTransparency = 0 }, MOTION.tooltip)
    end)
end

function UI.hideTip()
    State.tipToken += 1
    local label = State.tipLabel
    if not label or not label.Parent or not label.Visible then return end
    tween(label, { BackgroundTransparency = 1 }, MOTION.tooltip)
    task.delay(MOTION.tooltip + 0.02, function()
        if label.Parent and label.BackgroundTransparency >= 1 then label.Visible = false end
    end)
end

function UI.toggle(text, sub, get, set, opts)
    opts = opts or {}
    local row = UI.row(text, sub, opts)

    local switch = new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0),
        Size = UDim2.fromOffset(38, 22),
        BorderSizePixel = 0,
    }, row)
    themed(switch, "BackgroundColor3", function() return get() and "accent" or "track" end)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, switch)

    local knob = new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, get() and 19 or 3, 0.5, 0),
        Size = UDim2.fromOffset(16, 16),
        BorderSizePixel = 0,
    }, switch)
    themed(knob, "BackgroundColor3", function() return get() and "onKnob" or "muted" end)
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

    local function render()
        paint(switch)
        paint(knob)
        tween(knob, { Position = UDim2.new(0, get() and 19 or 3, 0.5, 0) }, MOTION.toggle)
    end

    if not opts.disabled then
        local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, row)
        track(hit.Activated:Connect(function()
            set(not get())
            render()
            saveConfig()
        end))
    end

    if opts.tip then UI.tooltip(row, opts.tip) end
    return row
end

function UI.slider(text, sub, spec, get, set, opts)
    opts = opts or {}
    local row = UI.row(text, sub, opts)
    local decimals = spec.decimals or 0

    local function format(value)
        return string.format("%." .. decimals .. "f", value) .. (spec.suffix or "")
    end

    local valueLabel = new("TextLabel", {
        Text = format(get()),
        Font = Enum.Font.GothamMedium,
        TextSize = TYPE.value,
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Right,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, spec.reset and -40 or -14, 0.5, 0),
        Size = UDim2.fromOffset(64, 16),
    }, row)
    themed(valueLabel, "TextColor3", "accent")

    if spec.reset then
        local resetButton = new("TextButton", {
            Text = "↺", Font = Enum.Font.Gotham, TextSize = 13,
            BackgroundTransparency = 1, AutoButtonColor = false,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
            Size = UDim2.fromOffset(20, 20),
        }, row)
        themed(resetButton, "TextColor3", "muted")
        UI.tooltip(resetButton, "Restaurar " .. tostring(spec.default))
        track(resetButton.Activated:Connect(function()
            set(spec.default)
            valueLabel.Text = format(get())
            UI.paint(row)
            saveConfig()
        end))
    end

    local hitHeight = State.layout == "mobile" and 44 or 32
    local hit = new("Frame", {
        Active = true,
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 14, 1, -2),
        Size = UDim2.new(1, spec.reset and -104 or -96, 0, hitHeight),
        BackgroundTransparency = 1,
    }, row)

    local bar = new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        Size = UDim2.new(1, 0, 0, 4),
        BorderSizePixel = 0,
    }, hit)
    themed(bar, "BackgroundColor3", "track")
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, bar)

    local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, bar)
    themed(fill, "BackgroundColor3", "accent")
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)

    local thumb = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0),
        Size = UDim2.fromOffset(12, 12), BorderSizePixel = 0,
    }, bar)
    themed(thumb, "BackgroundColor3", "onKnob")
    new("UICorner", { CornerRadius = UDim.new(1, 0) }, thumb)
    themed(new("UIStroke", { Thickness = 1 }, thumb), "Color", "accent")

    local function render()
        local rel = clamp((get() - spec.min) / (spec.max - spec.min), 0, 1)
        fill.Size = UDim2.fromScale(rel, 1)
        thumb.Position = UDim2.new(rel, 0, 0.5, 0)
        valueLabel.Text = format(get())
    end

    -- sai cedo quando o arredondamento não muda o valor
    local function commit(value)
        local snapped = clamp(roundToStep(value, spec.step or 0), spec.min, spec.max)
        if snapped == get() then return end
        set(snapped)
        render()
    end

    local function update(input)
        local rel = clamp((input.Position.X - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
        commit(spec.min + rel * (spec.max - spec.min))
    end

    track(hit.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
        activeSlider = {
            update = update,
            touch = input.UserInputType == Enum.UserInputType.Touch and input or nil,
        }
        update(input)
    end))

    if opts.tip then UI.tooltip(row, opts.tip) end
    render()
    return row
end

function UI.keybind(text, sub, get, set, keycodeOnly, opts)
    opts = opts or {}
    local row = UI.row(text, sub, opts)

    local button = new("TextButton", {
        Text = get().Name,
        Font = Enum.Font.GothamMedium,
        TextSize = TYPE.btn,
        AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0),
        Size = UDim2.fromOffset(88, 26),
        BorderSizePixel = 0,
    }, row)
    themed(button, "BackgroundColor3", "surface")
    themed(button, "TextColor3", "text")
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, button)
    themed(new("UIStroke", { Thickness = 1 }, button), "Color", "border")

    track(button.Activated:Connect(function()
        State.capturing = {
            keycodeOnly = keycodeOnly,
            apply = function(bind) set(bind) button.Text = bind.Name end,
        }
        button.Text = "aguardando"
    end))
    if opts.tip then UI.tooltip(row, opts.tip) end
    return row
end

function UI.dropdown(text, sub, options, get, set, opts)
    opts = opts or {}
    local row = UI.row(text, sub, opts)

    local button = new("TextButton", {
        Text = get() .. "  ▾",
        Font = Enum.Font.GothamMedium,
        TextSize = TYPE.btn,
        AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0),
        Size = UDim2.fromOffset(112, 26),
        BorderSizePixel = 0,
    }, row)
    themed(button, "BackgroundColor3", "surface")
    themed(button, "TextColor3", "text")
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, button)
    themed(new("UIStroke", { Thickness = 1 }, button), "Color", "border")

    track(button.Activated:Connect(function()
        if State.openPopover and State.openPopover.button == button then closePopover() return end
        closePopover()

        local conns = {}
        local function bind(conn) table.insert(conns, conn) return conn end

        local frame = new("Frame", {
            BackgroundColor3 = Theme.surface,
            BorderSizePixel = 0,
            Size = UDim2.fromOffset(132, 0),
            ZIndex = 52,
        }, Layer.popover)
        new("UICorner", { CornerRadius = UDim.new(0, 6) }, frame)
        themed(new("UIStroke", { Thickness = 1 }, frame), "Color", "border")

        local scroll = new("ScrollingFrame", {
            Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3, CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 53,
        }, frame)
        new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }, scroll)
        new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, scroll)

        local order = 0
        local function choose(option)
            set(option)
            button.Text = option .. "  ▾"
            closePopover()
            saveConfig()
        end

        for _, option in ipairs(options) do
            order += 1
            local item = new("TextButton", {
                Text = option, Font = Enum.Font.Gotham, TextSize = TYPE.btn,
                TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
                BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 26),
                LayoutOrder = order, ZIndex = 54,
            }, scroll)
            themed(item, "TextColor3", function() return option == get() and "accent" or "text" end)
            new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, item)

            bind(item.MouseEnter:Connect(function() item.BackgroundTransparency = 0.88 end))
            bind(item.MouseLeave:Connect(function() item.BackgroundTransparency = 1 end))
            bind(item.Activated:Connect(function() choose(option) end))
        end

        local height = math.min(#options * 27 + 8, 216)
        frame.Size = UDim2.fromOffset(132, height)

        State.openPopover = { frame = frame, button = button, conns = conns }
        if not Layer.blocker then
            Layer.blocker = new("TextButton", {
                Text = "", BackgroundTransparency = 1, AutoButtonColor = false,
                Size = UDim2.fromScale(1, 1), ZIndex = 51, Visible = false,
            }, Layer.popover)
            Layer.blocker.Activated:Connect(closePopover)
        end
        Layer.blocker.Visible = true
        placePopover()
    end))
    if opts.tip then UI.tooltip(row, opts.tip) end
    return row
end

function UI.button(text, callback, opts)
    opts = opts or {}
    local row = UI.row(text, nil, opts)
    local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, row)
    track(hit.Activated:Connect(callback))
    themed(row:FindFirstChildOfClass("TextLabel"), "TextColor3",
        opts.danger and "danger" or "accent")
    if opts.tip then UI.tooltip(row, opts.tip) end
    return row
end

function UI.note(text)
    local label = new("TextLabel", {
        Text = text, Font = Enum.Font.Gotham, TextSize = TYPE.sub,
        BackgroundTransparency = 1, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
        AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, -28, 0, 0),
        LayoutOrder = rowOrder,
    }, UI.content)
    rowOrder += 1
    themed(label, "TextColor3", "muted")
    new("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 6),
        PaddingLeft = UDim.new(0, 14) }, label)
    label:SetAttribute("Page", State.page)
    label:SetAttribute("Section", currentSection())
    label:SetAttribute("Kind", "note")
    registerRow(label, text, "note")
    return label
end

function UI.page(id, title, description, icon)
    UI.pages[id] = { title = title, description = description, icon = icon }

    local button = new("TextButton", {
        Text = icon,
        Font = Enum.Font.GothamBold,
        TextSize = 15,
        BackgroundColor3 = Theme.sidebar,
        BorderSizePixel = 0,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 34),
        LayoutOrder = navOrder,
        AutoButtonColor = false,
    }, UI.nav)
    navOrder += 1
    themed(button, "TextColor3", function() return State.page == id and "text" or "muted" end)
    themed(button, "BackgroundColor3", function() return State.page == id and "selected" or "sidebar" end)
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, button)
    new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, button)

    local label = new("TextLabel", {
        Text = title, Font = Enum.Font.GothamMedium, TextSize = 13,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -34, 1, 0),
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, button)
    themed(label, "TextColor3", function() return State.page == id and "text" or "muted" end)

    UI.navButtons[id] = { button = button, label = label }

    track(button.Activated:Connect(function()
        closePopover()
        State.page = id
        Config.UI.Page = id
        State.query = ""
        if UI.search then UI.search.Text = "" end
        for other in pairs(UI.navButtons) do
            paint(UI.navButtons[other].button)
            paint(UI.navButtons[other].label)
        end
        UI.pageTitle.Text = title
        UI.pageDesc.Text = description or ""
        UI.pageBreadcrumb.Text = "Configurações / " .. title
        UI.refresh()
        UI.content.CanvasPosition = Vector2.new(0, 0)
        saveConfig()
    end))
    return button
end

--// ---------------------------------------------------------------- modal / toast
function UI.modal(spec)
    local conns = {}
    local function bind(conn) table.insert(conns, conn) return conn end

    local scrim = new("TextButton", {
        Text = "", BackgroundColor3 = Theme.overlay, BackgroundTransparency = 0.5,
        BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), AutoButtonColor = false, ZIndex = 71,
    }, Layer.modal)

    local card = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(360, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.bg, BorderSizePixel = 0, ZIndex = 72,
    }, scrim)
    new("UICorner", { CornerRadius = UDim.new(0, 10) }, card)
    themed(new("UIStroke", { Thickness = 1 }, card), "Color", "border")
    new("UIPadding", { PaddingTop = UDim.new(0, 18), PaddingBottom = UDim.new(0, 16),
        PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 18) }, card)

    local title = new("TextLabel", {
        Text = spec.title, Font = Enum.Font.GothamBold, TextSize = 16,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
        Size = UDim2.new(1, 0, 0, 0), ZIndex = 73,
    }, card)
    themed(title, "TextColor3", "text")

    local desc = new("TextLabel", {
        Text = spec.description or "", Font = Enum.Font.Gotham, TextSize = 12,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
        Size = UDim2.new(1, 0, 0, 0), Position = UDim2.fromOffset(0, 4), ZIndex = 73,
    }, card)
    themed(desc, "TextColor3", "muted")

    local actions = new("Frame", {
        Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 8), ZIndex = 73,
    }, card)
    new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 8) }, actions)

    local function close()
        for _, conn in ipairs(conns) do conn:Disconnect() end
        table.clear(conns)
        scrim:Destroy()
        if spec.onClose then spec.onClose() end
    end

    local function addAction(label, primary, callback)
        local button = new("TextButton", {
            Text = label, Font = Enum.Font.GothamMedium, TextSize = 12,
            BackgroundColor3 = primary and Theme.accent or Theme.surface,
            BorderSizePixel = 0, AutoButtonColor = false,
            Size = UDim2.fromOffset(104, 32), ZIndex = 74,
        }, actions)
        new("UICorner", { CornerRadius = UDim.new(0, 6) }, button)
        if not primary then themed(new("UIStroke", { Thickness = 1 }, button), "Color", "border") end
        button.TextColor3 = primary and Color3.new(1, 1, 1) or Theme.text
        bind(button.Activated:Connect(function()
            close()
            if callback then callback() end
        end))
    end

    addAction(spec.cancel or "Cancelar", false, nil)
    addAction(spec.confirm or "Confirmar", true, spec.onConfirm)

    bind(scrim.Activated:Connect(close))
    return scrim
end

function UI.toast(kind, text)
    if State.toastCount >= 3 then
        local first = Layer.toast:FindFirstChildOfClass("Frame")
        if first then first:Destroy() end
    end

    local tone = kind == "erro" and "danger" or kind == "aviso" and "warn" or kind == "ok" and "good" or "accent"
    local card = new("Frame", {
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16 - State.toastCount * 48),
        Size = UDim2.fromOffset(260, 40), BackgroundColor3 = Theme.bg, BorderSizePixel = 0,
        BackgroundTransparency = 1, ZIndex = 81,
    }, Layer.toast)
    State.toastCount += 1
    new("UICorner", { CornerRadius = UDim.new(0, 8) }, card)
    themed(new("UIStroke", { Thickness = 1 }, card), "Color", tone)

    local label = new("TextLabel", {
        Text = text, Font = Enum.Font.Gotham, TextSize = 12,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), ZIndex = 82,
    }, card)
    themed(label, "TextColor3", "text")

    tween(card, { BackgroundTransparency = 0, Position = UDim2.new(1, -16, 1, -16 - (State.toastCount - 1) * 48) }, MOTION.popover)

    task.delay(3.5, function()
        if not card.Parent then return end
        tween(card, { BackgroundTransparency = 1 }, MOTION.close)
        task.delay(MOTION.close + 0.05, function()
            if card.Parent then card:Destroy() end
            State.toastCount = math.max(State.toastCount - 1, 0)
        end)
    end)
end

--// ---------------------------------------------------------------- LayoutManager
local function breakpoint(width)
    if width < 600 then return "mobile" end
    if width < 1024 then return "tablet" end
    return "desktop"
end

local function safeArea()
    local cam = workspace.CurrentCamera
    return cam and cam.ViewportSize or Vector2.new(1280, 720)
end

local function sidebarWidth()
    if State.layout == "desktop" then return 200 end
    if State.layout == "tablet" then return 52 end
    return 200
end

local function applySidebar()
    local main = windowRefs.main
    if not UI.sidebar or not main then return end

    local collapsed = Config.UI.Sidebar == "collapsed"
    local full = sidebarWidth()
    local width = collapsed and 0 or full

    for id, entry in pairs(UI.navButtons) do
        entry.label.Visible = not collapsed and State.layout ~= "tablet"
        entry.button.TextXAlignment = collapsed and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
        entry.button.Size = UDim2.new(1, 0, 0, 34)
        entry.button.UIPadding.PaddingLeft = UDim.new(0, collapsed and 0 or 10)
        entry.label.Position = UDim2.fromOffset(30, 0)

        -- tooltip já ligado: só atualiza o texto
        local tip = UI.pages[id] and UI.pages[id].title
        if collapsed and tip then UI.tooltip(entry.button, tip) end
    end

    UI.sidebar.Size = UDim2.new(0, width, 1, -49)
    main.Position = UDim2.fromOffset(width, 49)
    main.Size = UDim2.new(1, -width, 1, -49)
end

local function applyLayout(force)
    local viewport = safeArea()
    local nextLayout = breakpoint(viewport.X)
    local changed = nextLayout ~= State.layout or force
    State.layout = nextLayout

    if not State.window then return end
    local scaleFactor = Config.UI.Scale / 100

    if State.maximized or not State.userSized or changed then
        local width, height
        if nextLayout == "mobile" then
            width = viewport.X * 0.96
            height = viewport.Y * 0.9
        elseif nextLayout == "tablet" then
            width = viewport.X * 0.92
            height = viewport.Y * 0.88
        else
            width = clamp(viewport.X * 0.74, 700, 1100)
            height = clamp(viewport.Y * 0.76, 460, 800)
        end
        width = math.min(width / scaleFactor, (viewport.X - 16) / scaleFactor)
        height = math.min(height / scaleFactor, (viewport.Y - 16) / scaleFactor)

        if State.maximized then
            State.window.Position = UDim2.fromOffset(round(4 / scaleFactor), round(4 / scaleFactor))
            State.window.Size = UDim2.fromOffset(
                round((viewport.X - 8) / scaleFactor), round((viewport.Y - 8) / scaleFactor))
        else
            State.window.Size = UDim2.fromOffset(round(width), round(height))
        end
    end

    -- minimizado: só a barra de título fica de pé, mesmo depois de fechar e reabrir
    if State.minimized then
        State.window.Size = UDim2.fromOffset(State.window.Size.X.Offset, 49)
    end

    State.window.AnchorPoint = Vector2.new(0, 0)
    local current = State.window.AbsolutePosition
    State.window.Position = UDim2.fromOffset(
        clamp(current.X, 0, math.max(viewport.X - State.window.AbsoluteSize.X, 0)),
        clamp(current.Y, 0, math.max(viewport.Y - State.window.AbsoluteSize.Y, 0)))

    local grip = windowRefs.grip
    local dragArea = windowRefs.dragArea
    local maximize = windowRefs.maximize

    if grip then grip.Visible = nextLayout ~= "mobile" and not State.maximized end
    if dragArea then dragArea.Visible = true end
    if maximize then maximize.Text = State.maximized and "❐" or "▢" end

    -- a busca não cabe na barra de título do mobile e cobriria os botões da janela
    local showSearch = nextLayout ~= "mobile"
    if UI.search then
        UI.search.Visible = showSearch
        if UI.searchClear then UI.searchClear.Visible = showSearch and State.query ~= "" end
    end

    applySidebar()
    UI.refresh()
end

-- no máximo uma aplicação de layout por quadro
local function queueLayout(force)
    if State.layoutQueued then return end
    State.layoutQueued = true
    task.defer(function()
        State.layoutQueued = false
        applyLayout(force)
    end)
end

local function bindViewport()
    if State.cameraConn then State.cameraConn:Disconnect() end
    local cam = workspace.CurrentCamera
    if not cam then
        State.cameraConn = nil
        return
    end
    State.cameraConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
        queueLayout(false)
    end)
end

--// ---------------------------------------------------------------- janela
local function buildWindow()
    local window = new("Frame", {
        Name = "Window",
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(880, 560),
        BackgroundColor3 = Theme.bg,
        BorderSizePixel = 0,
        Visible = false,
        Active = true,
        ClipsDescendants = true,
        ZIndex = 10,
    }, State.gui)
    State.window = window

    new("UICorner", { CornerRadius = UDim.new(0, 10) }, window)
    themed(new("UIStroke", { Thickness = 1 }, window), "Color", "border")

    UI.scale = new("UIScale", { Scale = Config.UI.Scale / 100 }, window)

    -- barra de título
    UI.titleBar = new("Frame", {
        Name = "TitleBar", Size = UDim2.new(1, 0, 0, 49),
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, window)

    local dragArea = new("TextButton", {
        Text = "", BackgroundTransparency = 1, AutoButtonColor = false,
        Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, -142, 0, 49),
    }, UI.titleBar)
    windowRefs.dragArea = dragArea

    local brand = new("TextLabel", {
        Text = "VX", Font = Enum.Font.GothamBold, TextSize = TYPE.brand,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(16, 10), Size = UDim2.fromOffset(68, 26),
    }, UI.titleBar)
    themed(brand, "TextColor3", "text")

    local badge = new("TextLabel", {
        Text = "v2.1", Font = Enum.Font.Gotham, TextSize = 10,
        BackgroundColor3 = Theme.surface, TextXAlignment = Enum.TextXAlignment.Center,
        Position = UDim2.fromOffset(52, 18), Size = UDim2.fromOffset(30, 16),
    }, UI.titleBar)
    themed(badge, "BackgroundColor3", "surface")
    themed(badge, "TextColor3", "muted")
    new("UICorner", { CornerRadius = UDim.new(0, 4) }, badge)

    local collapse = new("TextButton", {
        Text = "«", Font = Enum.Font.GothamBold, TextSize = 14, AutoButtonColor = false,
        BackgroundTransparency = 1, Position = UDim2.fromOffset(90, 15), Size = UDim2.fromOffset(24, 22),
    }, UI.titleBar)
    windowRefs.collapse = collapse
    themed(collapse, "TextColor3", "muted")
    UI.tooltip(collapse, "Recolher barra lateral")
    track(collapse.Activated:Connect(function()
        Config.UI.Sidebar = Config.UI.Sidebar == "collapsed" and "expanded" or "collapsed"
        local current = windowRefs.collapse
        if current then
            current.Text = Config.UI.Sidebar == "collapsed" and "»" or "«"
        end
        applySidebar()
        saveConfig()
    end))

    local function iconButton(glyph, tip, callback)
        local button = new("TextButton", {
            Text = glyph, Font = Enum.Font.Gotham, TextSize = 14, AutoButtonColor = false,
            BackgroundTransparency = 1, Size = UDim2.fromOffset(28, 24),
        }, UI.titleBar)
        themed(button, "TextColor3", "muted")
        UI.tooltip(button, tip)
        track(button.Activated:Connect(callback))
        return button
    end

    local minimize = iconButton("–", "Minimizar", function()
        local body = windowRefs.body
        local divider = windowRefs.divider
        if not body or not divider then return end

        State.minimized = not State.minimized
        body.Visible = not State.minimized
        divider.Visible = not State.minimized

        if State.minimized then
            State.window.Size = UDim2.fromOffset(State.window.AbsoluteSize.X / (Config.UI.Scale / 100), 49)
        else
            queueLayout(true)
        end
    end)
    UI.minimize = minimize
    minimize.Position = UDim2.new(1, -106, 0, 13)

    local maximize = iconButton("▢", "Maximizar", function()
        State.maximized = not State.maximized
        State.userSized = false
        queueLayout(true)
    end)
    windowRefs.maximize = maximize
    maximize.Position = UDim2.new(1, -74, 0, 13)

    local close = iconButton("×", "Fechar", function() State.setMenu(false) end)
    close.Position = UDim2.new(1, -42, 0, 13)
    close.TextSize = 18

    local divider = new("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Theme.border,
        BorderSizePixel = 0, Position = UDim2.fromOffset(0, 49) }, window)
    themed(divider, "BackgroundColor3", "divider")
    windowRefs.divider = divider

    -- corpo
    local body = new("Frame", { Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 1, -50),
        BackgroundTransparency = 1, ClipsDescendants = true }, window)
    windowRefs.body = body

    UI.sidebar = new("Frame", {
        Position = UDim2.fromOffset(0, 0), Size = UDim2.new(0, 200, 1, -49),
        BackgroundColor3 = Theme.sidebar, BorderSizePixel = 0, ClipsDescendants = true,
    }, body)
    themed(UI.sidebar, "BackgroundColor3", "sidebar")

    UI.nav = new("Frame", {
        Position = UDim2.fromOffset(8, 10), Size = UDim2.new(1, -16, 1, -20), BackgroundTransparency = 1,
    }, UI.sidebar)
    new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, UI.nav)

    local main = new("Frame", {
        Position = UDim2.fromOffset(200, 0), Size = UDim2.new(1, -200, 1, -49),
        BackgroundTransparency = 1,
    }, body)
    windowRefs.main = main

    -- cabeçalho de página
    local pageHeader = new("Frame", { Size = UDim2.new(1, 0, 0, 68), BackgroundTransparency = 1 }, main)

    UI.pageBreadcrumb = new("TextLabel", {
        Text = "Configurações", Font = Enum.Font.Gotham, TextSize = 11,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(pad(), 10), Size = UDim2.new(1, -pad() * 2, 0, 14),
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, pageHeader)
    themed(UI.pageBreadcrumb, "TextColor3", "muted")

    UI.pageTitle = new("TextLabel", {
        Text = "", Font = Enum.Font.GothamBold, TextSize = TYPE.page,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(pad(), 24), Size = UDim2.new(1, -pad() * 2, 0, 24),
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, pageHeader)
    themed(UI.pageTitle, "TextColor3", "text")

    UI.pageDesc = new("TextLabel", {
        Text = "", Font = Enum.Font.Gotham, TextSize = TYPE.sub,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(pad(), 48), Size = UDim2.new(1, -pad() * 2, 0, 16),
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, pageHeader)
    themed(UI.pageDesc, "TextColor3", "muted")

    local headerDivider = new("Frame", { Size = UDim2.new(1, -pad() * 2, 0, 1),
        Position = UDim2.fromOffset(pad(), 68), BackgroundColor3 = Theme.border, BorderSizePixel = 0 }, main)
    themed(headerDivider, "BackgroundColor3", "divider")

    UI.content = new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 69), Size = UDim2.new(1, 0, 1, -69),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 4, CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, main)
    themed(UI.content, "ScrollBarImageColor3", "scrollbar")
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, UI.content)
    UI.contentPad = new("UIPadding", {
        PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 20),
        PaddingLeft = UDim.new(0, pad()), PaddingRight = UDim.new(0, pad()),
    }, UI.content)

    UI.emptyState = new("TextLabel", {
        Text = "Nenhuma preferência encontrada",
        Font = Enum.Font.Gotham, TextSize = 13, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Center,
        Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 20), Visible = false,
    }, main)
    themed(UI.emptyState, "TextColor3", "muted")

    -- redimensionamento
    local grip = new("TextButton", {
        Text = "", BackgroundTransparency = 1, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1),
        Size = UDim2.fromOffset(18, 18), ZIndex = 20,
    }, window)
    windowRefs.grip = grip

    local gripMark = new("Frame", {
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1),
        Size = UDim2.fromOffset(9, 9), BackgroundColor3 = Theme.border, BorderSizePixel = 0,
        Rotation = 45, ZIndex = 20,
    }, grip)
    themed(gripMark, "BackgroundColor3", "border")

    local resizing = false
    track(grip.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then resizing = true end
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if not resizing or input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        local factor = Config.UI.Scale / 100
        local viewport = safeArea()
        local left, top = window.AbsolutePosition.X, window.AbsolutePosition.Y
        local minW = State.layout == "mobile" and 300 or 560
        local minH = 320
        local w = clamp((input.Position.X - left) / factor, minW, (viewport.X - left) / factor)
        local h = clamp((input.Position.Y - top) / factor, minH, (viewport.Y - top) / factor)
        window.Size = UDim2.fromOffset(round(w), round(h))
        State.userSized = true
        placePopover()
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then resizing = false end
    end))

    -- arraste
    local dragging, dragStart, startOffset
    track(dragArea.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        dragging = true
        dragStart = input.Position
        startOffset = Vector2.new(window.AbsolutePosition.X, window.AbsolutePosition.Y)
        window.AnchorPoint = Vector2.new(0, 0)
        window.Position = UDim2.fromOffset(startOffset.X, startOffset.Y)
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging or input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        local factor = Config.UI.Scale / 100
        local viewport = safeArea()
        local delta = input.Position - dragStart
        window.Position = UDim2.fromOffset(
            clamp(startOffset.X + delta.X / factor, 0, math.max(viewport.X - window.AbsoluteSize.X, 0)),
            clamp(startOffset.Y + delta.Y / factor, 0, math.max(viewport.Y - window.AbsoluteSize.Y, 0)))
        placePopover()
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end))

    -- barra de pesquisa: termina em -150 para não cobrir os botões da janela
    UI.search = new("TextBox", {
        PlaceholderText = "Buscar preferência",
        Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false,
        BackgroundColor3 = Theme.surface, BorderSizePixel = 0,
        Position = UDim2.new(1, -300, 0, 12), Size = UDim2.fromOffset(150, 26),
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    }, UI.titleBar)
    themed(UI.search, "BackgroundColor3", "surface")
    themed(UI.search, "TextColor3", "text")
    themed(UI.search, "PlaceholderColor3", "muted")
    new("UICorner", { CornerRadius = UDim.new(0, 6) }, UI.search)
    themed(new("UIStroke", { Thickness = 1 }, UI.search), "Color", "border")
    new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, UI.search)

    UI.searchClear = new("TextButton", {
        Text = "×", Font = Enum.Font.Gotham, TextSize = 14, AutoButtonColor = false,
        BackgroundTransparency = 1, Position = UDim2.new(1, -172, 0, 16),
        Size = UDim2.fromOffset(18, 18), Visible = false,
    }, UI.titleBar)
    themed(UI.searchClear, "TextColor3", "muted")
    UI.tooltip(UI.searchClear, "Limpar busca")

    local function clearSearch()
        UI.search.Text = ""
        State.query = ""
        UI.searchClear.Visible = false
        queueFilter()
    end
    track(UI.searchClear.Activated:Connect(clearSearch))

    track(UI.search:GetPropertyChangedSignal("Text"):Connect(function()
        State.query = string.lower(UI.search.Text)
        UI.searchClear.Visible = State.query ~= "" and State.layout ~= "mobile"
        if State.query ~= "" then
            UI.pageTitle.Text = "Busca"
            UI.pageDesc.Text = "Resultados em todas as páginas"
            UI.pageBreadcrumb.Text = "Configurações / Busca"
        else
            local page = UI.pages[State.page]
            if page then
                UI.pageTitle.Text = page.title
                UI.pageDesc.Text = page.description or ""
                UI.pageBreadcrumb.Text = "Configurações / " .. page.title
            end
        end
        queueFilter()
    end))

    track(UI.content:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        if State.openPopover then placePopover() end
    end))
end

--// ---------------------------------------------------------------- páginas
local function buildPages()
    UI.page("overview", "Visão geral", "Estado da sessão e atalhos rápidos", "◈")
    UI.page("visuals", "Visuais", "Overlay e filtros de alvo", "◫")
    UI.page("aim", "Aimbot", "Mira reta no alvo, sem holdover", "◎")
    UI.page("appearance", "Aparência", "Tema, densidade, escala e animações", "◐")
    UI.page("keys", "Atalhos", "Teclas de menu e mira", "⌘")
    UI.page("system", "Sistema", "Diagnóstico e sessão", "⚙")

    if not UI.pages[State.page] then State.page = "overview" end

    -- visão geral
    State.page = "overview"
    UI.section("sessão")
    local status = UI.row("Instância", "estado do ciclo de vida")
    local statusLabel = new("TextLabel", {
        Text = "RUNNING", Font = Enum.Font.Code, TextSize = 11,
        BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0), Size = UDim2.fromOffset(80, 16),
        TextXAlignment = Enum.TextXAlignment.Right,
    }, status)
    themed(statusLabel, "TextColor3", "good")

    local pingRow = UI.row("Latência", "ping atual")
    local pingLabel = new("TextLabel", {
        Text = "0 ms", Font = Enum.Font.Code, TextSize = 11,
        BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0), Size = UDim2.fromOffset(80, 16),
        TextXAlignment = Enum.TextXAlignment.Right,
    }, pingRow)
    themed(pingLabel, "TextColor3", "muted")

    -- meio segundo, só com o indicador visível
    local pingAccum = 0
    track(RunService.Heartbeat:Connect(function(dt)
        if not State.menuOpen or State.page ~= "overview" then return end
        pingAccum += dt
        if pingAccum < 0.5 then return end
        pingAccum = 0
        if not pingLabel.Parent then return end
        local text = round(getPing()) .. " ms"
        if pingLabel.Text ~= text then pingLabel.Text = text end
    end))

    UI.section("rápido")
    UI.toggle("Overlay", "liga ou desliga o ESP",
        function() return Config.Visuals.Enabled end, function(v) Config.Visuals.Enabled = v end,
        { tip = "Atalho para o interruptor principal da página Visuais" })
    UI.toggle("Aimbot", "segure a tecla de mira",
        function() return Config.Aim.Enabled end, function(v) Config.Aim.Enabled = v end,
        { tip = "Atalho para o interruptor principal da página Aimbot" })
    UI.toggle("Silenciar assist do jogo", "Prefs.assist em 0",
        function() return Config.Aim.MuteAssist end,
        function(v)
            Config.Aim.MuteAssist = v
            if v then muteAssist() else restoreAssist() end
        end,
        { tip = "A assistência do jogo puxa a câmera pelo mesmo mouse. Zerada, só o VX escreve na mira" })

    UI.section("leitura")
    UI.note("Mira reta no osso do alvo, com zona morta de 2 px: dentro dela a mira para.")
    UI.note("O alvo fica travado até morrer, sair do alcance ou da tela. Nesse meio tempo não existe repontuação, então ele não troca sozinho.")
    UI.note("O valor original de Prefs.assist é guardado e devolvido quando o VX é descarregado.")

    -- visuais
    State.page = "visuals"
    UI.section("alvos")
    UI.toggle("Ativar overlay", "desenho geral na tela",
        function() return Config.Visuals.Enabled end, function(v) Config.Visuals.Enabled = v end,
        { tip = "Desligado, nada é desenhado, mas o aimbot continua funcionando" })
    UI.toggle("Jogadores", "inclui aliados",
        function() return Config.Visuals.Players end, function(v) Config.Visuals.Players = v end,
        { tip = "Aliados aparecem em azul quando a checagem de time está ligada" })
    UI.toggle("Bots", "workspace.BotRigs",
        function() return Config.Visuals.Bots end, function(v) Config.Visuals.Bots = v end,
        { tip = "Rigs controlados pela IA, com o time lido do atributo Team" })
    UI.toggle("Torres", "Game.Turrets",
        function() return Config.Visuals.Turrets end, function(v) Config.Visuals.Turrets = v end,
        { tip = "Torres fixas e automáticas do mapa" })
    UI.toggle("Veículos", "VehicleHulls",
        function() return Config.Visuals.Vehicles end, function(v) Config.Visuals.Vehicles = v end,
        { tip = "Hulls de veículo, com tripulação lida dos atributos S1..S8" })

    UI.section("desenho")
    UI.toggle("Contorno", "Highlight do jogo",
        function() return Config.Visuals.Box end, function(v) Config.Visuals.Box = v end,
        { tip = "Contorno renderizado pela engine, sem custo por frame" })
    UI.toggle("Linha", "snapline até o centro de baixo",
        function() return Config.Visuals.Line end, function(v) Config.Visuals.Line = v end,
        { tip = "Linha vertical ligando o alvo à base da tela" })
    UI.toggle("Ponto central", "marca o centro usado pelo FOV",
        function() return Config.Visuals.CenterDot end, function(v) Config.Visuals.CenterDot = v end,
        { tip = "Ajuda a conferir o anel de FOV contra a retícula do jogo" })
    UI.toggle("Nome", "nome acima do alvo",
        function() return Config.Visuals.Name end, function(v) Config.Visuals.Name = v end)
    UI.toggle("Distância", "metros abaixo do nome",
        function() return Config.Visuals.Distance end, function(v) Config.Visuals.Distance = v end)
    UI.toggle("Vida", "na linha de estado",
        function() return Config.Visuals.Health end, function(v) Config.Visuals.Health = v end,
        { tip = "HP restante arredondado, lido do Humanoid" })
    UI.toggle("Estado", "ADS, recarga, postura",
        function() return Config.Visuals.State end, function(v) Config.Visuals.State = v end,
        { tip = "Mostra mira, recarga, corrida, agachado, inclinação, pulo e queda" })
    UI.toggle("Alerta de mira", "quem aponta em você",
        function() return Config.Visuals.AimWarn end, function(v) Config.Visuals.AimWarn = v end,
        { tip = "Compara o AimPitch do alvo com a direção até você dentro de um cone" })
    UI.toggle("Tripulação", "nomes em veículos",
        function() return Config.Visuals.VehicleCrew end, function(v) Config.Visuals.VehicleCrew = v end)

    UI.section("filtros")
    UI.toggle("Somente visíveis", "oclusão pela engine",
        function() return Config.Visuals.VisibleOnly end, function(v) Config.Visuals.VisibleOnly = v end,
        { tip = "Usa DepthMode Occluded em vez de raycast: atrás de parede o contorno some" })
    UI.slider("Distância máxima", "alcance do overlay",
        { min = 100, max = 2000, step = 25, default = 900, suffix = "m" },
        function() return Config.Visuals.MaxDistance end, function(v) Config.Visuals.MaxDistance = v end,
        { tip = "Alvos além disso não são desenhados" })

    -- aimbot
    State.page = "aim"
    UI.section("geral")
    UI.toggle("Ativar aimbot", "segure a tecla de mira",
        function() return Config.Aim.Enabled end, function(v) Config.Aim.Enabled = v end,
        { tip = "Desligado, nenhuma mira automática acontece" })
    UI.keybind("Tecla de mira", "segure para mirar",
        function() return Config.AimKey end, function(v) Config.AimKey = v end, false,
        { tip = "Clique no campo e pressione a tecla. Aceita botão do mouse" })
    UI.toggle("Silenciar assist do jogo", "Prefs.assist em 0, reaplicado no respawn",
        function() return Config.Aim.MuteAssist end,
        function(v)
            Config.Aim.MuteAssist = v
            if v then muteAssist() else restoreAssist() end
        end,
        { tip = "O jogo tem assistência própria (Prefs 'assist') que puxa a câmera pelo mesmo mouse e briga com a nossa. Zerada, só o VX escreve na mira" })
    UI.toggle("Checagem de time", "Neutral e GunGame são FFA",
        function() return Config.Aim.TeamCheck end, function(v) Config.Aim.TeamCheck = v end,
        { tip = "Ligado, só considera inimigos. No GunGame e para neutros vale todo mundo" })
    UI.toggle("Somente visíveis", "escolhe só com LOS",
        function() return Config.Aim.VisibleOnly end, function(v) Config.Aim.VisibleOnly = v end,
        { tip = "O raycast só vale na escolha do alvo. Depois de travado ele não solta em flicker de parede" })
    UI.toggle("Modo veículo", "câmera Scriptable",
        function() return Config.Aim.VehicleMode end, function(v) Config.Aim.VehicleMode = v end,
        { tip = "Necessário para mirar sentado em veículo ou torre" })
    UI.toggle("Pausar na recarga", "espera reloadProgress",
        function() return Config.Aim.WaitReload end, function(v) Config.Aim.WaitReload = v end,
        { tip = "Solta a mira enquanto a arma recarrega" })

    UI.section("mira")
    UI.note("A mira vai reta no osso e para numa zona morta de 2 px. Alvo travado só é trocado quando fica inválido.")
    UI.dropdown("Osso", "ponto de mira",
        { "Head", "HumanoidRootPart" },
        function() return Config.Aim.Bone end, function(v) Config.Aim.Bone = v end,
        { tip = "Cabeça acerta mais, tronco é mais estável em alvo se mexendo" })
    UI.slider("FOV", "raio em pixels",
        { min = 20, max = 400, step = 5, default = 110 },
        function() return Config.Aim.FOV end, function(v) Config.Aim.FOV = v end,
        { tip = "Círculo em volta do centro. Alvos fora dele são ignorados na escolha" })
    UI.slider("Suavização", "maior = mais rápido",
        { min = 1, max = 25, step = 1, default = 9 },
        function() return Config.Aim.Smooth end, function(v) Config.Aim.Smooth = v end,
        { tip = "Velocidade com que a mira percorre a distância até o alvo" })
    UI.slider("Boost em ADS", "multiplicador ao mirar",
        { min = 1, max = 4, step = 0.1, decimals = 1, default = 1.8 },
        function() return Config.Aim.AdsBoost end, function(v) Config.Aim.AdsBoost = v end,
        { tip = "Multiplica a suavização enquanto você está com a mira levantada" })
    UI.slider("Alcance", "distância máxima de mira",
        { min = 100, max = 2000, step = 25, default = 900, suffix = "m" },
        function() return Config.Aim.MaxDistance end, function(v) Config.Aim.MaxDistance = v end,
        { tip = "Alvos além disso não são travados nem avisados" })

    UI.section("predição")
    UI.note("A predição avança o ponto de mira pelo movimento do alvo. É o único ajuste que sobe a mira, e só com alvo em movimento.")
    UI.slider("Predição", "antecipa movimento",
        { min = 0, max = 20, step = 0.5, decimals = 1, default = 0 },
        function() return Config.Aim.Prediction end, function(v) Config.Aim.Prediction = v end,
        { tip = "Avança o ponto pela velocidade do alvo e o tempo de voo. Comece em 1" })
    UI.dropdown("Perfil de arma", "define a velocidade do projétil",
        { "Auto", "Sniper", "DMR", "AR" },
        function() return Config.Aim.WeaponProfile end,
        function(v) Config.Aim.WeaponProfile = v end,
        { tip = "Auto lê o nome da arma equipada. Só serve para o tempo de voo da predição" })
    UI.toggle("Velocidade do Gunsmith", "aplica GsVelocity",
        function() return Config.Aim.UseVelocity end, function(v) Config.Aim.UseVelocity = v end,
        { tip = "Multiplica a velocidade pelo valor real da arma equipada" })
    UI.toggle("Balística real", "usa velocidades do módulo Ballistics",
        function() return Config.Aim.Ballistics end, function(v) Config.Aim.Ballistics = v end,
        { tip = "Desligado, usa uma velocidade fixa. A mira continua reta nos dois casos" })

    UI.section("disparo")
    UI.toggle("Disparo direto", "snap no frame do gatilho",
        function() return Config.Aim.DirectShot end, function(v) Config.Aim.DirectShot = v end,
        { tip = "Cola a câmera no ponto calculado no instante do clique, dentro da janela de captura" })
    UI.slider("Hold base", "ms mínimos de alinhamento",
        { min = 20, max = 300, step = 5, default = 60, suffix = "ms" },
        function() return Config.Aim.SnapHold end, function(v) Config.Aim.SnapHold = v end,
        { tip = "Quanto tempo a câmera fica presa após o tiro. Menos = menos arrasto na mira" })
    UI.toggle("Compensar ping", "soma o ping ao hold",
        function() return Config.Aim.PingComp end, function(v) Config.Aim.PingComp = v end,
        { tip = "Estende o hold pelo ping atual, útil em servidor distante" })

    UI.section("recuo e tiro (adm)")
    UI.note("O jogo devolve o pontapé no quadro seguinte. Por isso o recuo zero aqui é só visual: restaura o quadro capturado antes do pontapé e não manda delta no mouse. Mandar o delta virava correção permanente e descia a mira a cada tiro.")
    UI.toggle("Recuo zero", "cancela o pontapé sem mexer no mouse",
        function() return Config.Aim.RecoilOff end, function(v) Config.Aim.RecoilOff = v end,
        { tip = "Só apaga o pontapé do quadro. Não altera o estado da câmera, então não acumula descida" })
    UI.dropdown("Modelo de recuo", "mesmo atributo do comando 'recoil'",
        { "Jogo", "New", "Old" },
        function() return Config.Aim.RecoilModel end,
        function(v) Config.Aim.RecoilModel = v applyRecoilModel(false) end,
        { tip = "Jogo devolve o atributo ao servidor; New e Old travam o modelo no cliente" })
    UI.toggle("Dispersão zero", "cone 0 no envio do disparo",
        function() return Config.Aim.ZeroSpread end, function(v) Config.Aim.ZeroSpread = v end,
        { tip = "Sobrescreve o cone em shared.VoxelSend; o servidor valida sem espalhamento" })
    UI.toggle("Tiro instantâneo", "origem na câmera e direção no alvo",
        function() return Config.Aim.InstantShot end, function(v) Config.Aim.InstantShot = v end,
        { tip = "Reescreve origem e direção reta no osso, como um hitscan" })
    UI.note("Recuo zero e tiro instantâneo agem no envio do disparo, então valem para qualquer arma que passe por shared.VoxelSend.")

    -- aparência
    State.page = "appearance"
    UI.section("personalização")
    UI.dropdown("Tema", "esquema de cores", { "Dark", "Light" },
        function() return Config.UI.Theme end,
        function(v)
            Config.UI.Theme = v
            Theme = Themes[v] or Themes.Dark
            applyTheme()
            UI.refresh()
        end,
        { tip = "Dark para jogo noturno, Light para mapa claro" })
    UI.dropdown("Densidade", "espaçamento entre componentes",
        { "compact", "comfortable", "spacious" },
        function() return Config.UI.Density end,
        function(v)
            Config.UI.Density = v
            UI.refresh()
            UI.toast("ok", "Densidade: " .. v)
        end,
        { tip = "Compact cabe mais coisa na tela, Spacious dá mais área de clique" })
    UI.slider("Escala da interface", "incrementos de 5%",
        { min = 70, max = 130, step = 5, default = 100, suffix = "%" },
        function() return Config.UI.Scale end,
        function(v)
            Config.UI.Scale = v
            if UI.scale then tween(UI.scale, { Scale = v / 100 }, MOTION.hover) end
            queueLayout(true)
        end,
        { tip = "A escala recalcula os limites da janela, então nada sai da tela" })
    UI.toggle("Animações", "transições suaves",
        function() return Config.UI.Animations end, function(v) Config.UI.Animations = v end,
        { tip = "Desligado deixa tudo instantâneo e mais leve" })
    UI.toggle("Tooltips", "dicas ao passar o mouse",
        function() return Config.UI.Tooltips end,
        function(v)
            Config.UI.Tooltips = v
            if not v then UI.hideTip() end
        end,
        { tip = "Desligado, os placeholders das linhas continuam aparecendo" })

    UI.section("layout")
    UI.toggle("Barra lateral expandida", "desligado recolhe a navegação",
        function() return Config.UI.Sidebar ~= "collapsed" end,
        function(v)
            Config.UI.Sidebar = v and "expanded" or "collapsed"
            local collapse = windowRefs.collapse
            if collapse then collapse.Text = v and "«" or "»" end
            applySidebar()
        end,
        { tip = "Recolhida, os ícones mostram o nome da página no tooltip" })

    UI.section("restaurar")
    UI.button("Restaurar preferências visuais", function()
        UI.modal({
            title = "Restaurar aparência",
            description = "Tema, densidade, escala, animações, tooltips e barra lateral voltam ao padrão.",
            confirm = "Restaurar",
            onConfirm = function()
                for key, value in pairs(UI_DEFAULTS) do Config.UI[key] = value end
                Theme = Themes[Config.UI.Theme]
                applyTheme()
                if UI.scale then UI.scale.Scale = Config.UI.Scale / 100 end
                queueLayout(true)
                UI.refresh()
                UI.toast("ok", "Preferências restauradas")
            end,
        })
    end, { tip = "Não afeta ESP nem aimbot" })

    -- atalhos
    State.page = "keys"
    UI.section("teclas")
    UI.keybind("Abrir menu", "somente teclado",
        function() return Config.MenuKey end, function(v) Config.MenuKey = v end, true,
        { tip = "Tecla que abre e fecha esta janela" })
    UI.keybind("Tecla de mira", "aceita mouse e teclado",
        function() return Config.AimKey end, function(v) Config.AimKey = v end, false,
        { tip = "Tecla segurada para mirar. Mesma função do campo na página Aimbot" })
    UI.note("Clique no campo e pressione a tecla desejada. Escape cancela popovers abertos.")

    -- sistema
    State.page = "system"
    UI.section("diagnóstico")
    UI.button("Rodar diagnóstico", function() probe() end,
        { tip = "Imprime serviços, pastas, módulos, binds, Prefs.assist e ordem da câmera no console" })
    UI.note("Os logs saem no console do executor e aparecem no Lynx.")

    UI.section("sessão")
    UI.button("Descarregar VX", function()
        UI.modal({
            title = "Descarregar VX",
            description = "A interface, os loops e as conexões serão encerrados, e o assist do jogo volta ao valor original.",
            confirm = "Descarregar",
            onConfirm = function() genv.VX_UNLOAD() end,
        })
    end, { danger = true, tip = "Encerra tudo e devolve mouse, câmera e assist do jogo ao normal" })

    -- restaura a página inicial salva; buildPages deixa State.page na última construída
    local initial = Config.UI.Page
    if not (initial and UI.pages[initial]) then initial = "overview" end
    State.page = initial
    for _, entry in pairs(UI.navButtons) do
        paint(entry.button)
        paint(entry.label)
    end

    local page = UI.pages[State.page]
    UI.pageTitle.Text = page.title
    UI.pageDesc.Text = page.description
    UI.pageBreadcrumb.Text = "Configurações / " .. page.title
    UI.refresh()
end

--// ---------------------------------------------------------------- toggle de menu
local function forceMouseDefault()
    if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    end
    if not UserInputService.MouseIconEnabled then
        UserInputService.MouseIconEnabled = true
    end
end

function State.setMenu(open)
    State.menuOpen = open
    State.capturing = nil
    State.locked = nil
    State.snapRequest = nil
    closePopover()
    UI.hideTip()
    if not State.window then return end

    State.window.Visible = open
    if open then
        forceMouseDefault()
        applyLayout(true)
    elseif not inLobby() then
        local char = LocalPlayer and LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not (hum and hum.Sit) then
            UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
        end
    end
end

--// ---------------------------------------------------------------- input
local function inputBlocked()
    if UserInputService:GetFocusedTextBox() ~= nil then return true end
    if GuiService.MenuIsOpen then return true end
    if MenuLock and MenuLock.open then return true end
    return false
end

local function bindableFrom(input)
    if input.UserInputType == Enum.UserInputType.Keyboard then return input.KeyCode end
    if input.UserInputType == Enum.UserInputType.MouseButton2
        or input.UserInputType == Enum.UserInputType.MouseButton3 then
        return input.UserInputType
    end
    return nil
end

local function bindPressed(input, bind)
    return input.KeyCode == bind or input.UserInputType == bind
end

-- um único tratador para o slider ativo
local function sliderMove(input)
    local active = activeSlider
    if not active then return end
    local kind = input.UserInputType
    if kind == Enum.UserInputType.Touch then
        if input ~= active.touch then return end
    elseif kind ~= Enum.UserInputType.MouseMovement then
        return
    end
    active.update(input)
end

local function sliderEnd(input)
    local active = activeSlider
    if not active then return end
    local kind = input.UserInputType
    if kind == Enum.UserInputType.Touch then
        if input ~= active.touch then return end
    elseif kind ~= Enum.UserInputType.MouseButton1 then
        return
    end
    activeSlider = nil
    saveConfig()
end

local function onKey(_, state)
    if state == Enum.UserInputState.Begin then State.setMenu(not State.menuOpen) end
    return Enum.ContextActionResult.Sink
end

local function rebindToggle()
    local ok, err = pcall(function()
        ContextActionService:UnbindAction("VXToggle")
        ContextActionService:BindActionAtPriority("VXToggle", onKey, false,
            Enum.ContextActionPriority.High.Value, Config.MenuKey)
    end)
    if ok then
        Log.write("OK", "hotkey: " .. Config.MenuKey.Name)
    else
        Log.write("ERRO", "hotkey falhou :: " .. tostring(err))
    end
end

local function bindInput()
    rebindToggle()

    track(UserInputService:GetPropertyChangedSignal("MouseBehavior"):Connect(function()
        if State.menuOpen then forceMouseDefault() end
    end))

    track(UserInputService.InputChanged:Connect(sliderMove))
    track(UserInputService.InputEnded:Connect(sliderEnd))

    track(UserInputService.InputBegan:Connect(function(input, processed)
        if input.KeyCode == Enum.KeyCode.Escape and State.openPopover then
            closePopover()
            return
        end

        if State.capturing then
            local bind = bindableFrom(input)
            if bind then
                if State.capturing.keycodeOnly and bind.EnumType ~= Enum.KeyCode then return end
                State.capturing.apply(bind)
                State.capturing = nil
                rebindToggle()
                saveConfig()
                Log.write("OK", "bind: " .. bind.Name)
                return
            end
        end

        if processed or inputBlocked() then return end
        if bindPressed(input, Config.AimKey) then State.aiming = true end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then onFire() end
    end))

    track(UserInputService.InputEnded:Connect(function(input)
        if bindPressed(input, Config.AimKey) then
            State.aiming = false
            State.locked = nil
            State.snapRequest = nil
        end
    end))
end

--// ---------------------------------------------------------------- personagem
-- morte e respawn trocam o Character e reaplicam as prefs do jogo. aqui o estado
-- é limpo, os módulos são religados e o assist é silenciado de novo.
local function resetForCharacter()
    State.locked = nil
    State.snapRequest = nil
    State.snapUntil = 0
    speedCache, speedStamp = nil, 0
    MenuLock = safeRequire(Voxel, "MenuLock")
    Viewmodel = safeRequire(Voxel, "Viewmodel")
    ensureBallistics()
    ensureGunsmith()
    muteAssist()
    Log.write("OK", "personagem novo, estado limpo")
end

local function bindCharacter()
    track(LocalPlayer.CharacterAdded:Connect(function(char)
        task.defer(resetForCharacter)
        local hum = char:WaitForChild("Humanoid", 5)
        if hum then
            track(hum.Died:Connect(function()
                State.locked = nil
                State.snapRequest = nil
            end))
        end
    end))

    if LocalPlayer.Character then task.defer(resetForCharacter) end

    -- reforço barato: o jogo pode reaplicar Prefs em qualquer momento
    local assistAccum = 0
    track(RunService.Heartbeat:Connect(function(dt)
        if not Config.Aim.MuteAssist then return end
        assistAccum += dt
        if assistAccum < 1 then return end
        assistAccum = 0
        muteAssist()
    end))
end

--// ---------------------------------------------------------------- loops
local function startLoops()
    track(RunService.RenderStepped:Connect(function()
        if State.menuOpen then forceMouseDefault() end
        State.frame += 1
        if State.frame % 2 == 0 then State.targets = collectTargets() end
        pcall(stepEsp)
    end))

    -- +1: mira antes da captura de recuo, para o movimento dela ser preservado
    RunService:BindToRenderStep("VXAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
        pcall(stepAim, dt)
    end)

    RunService:BindToRenderStep("VXRecoilPre", Enum.RenderPriority.Camera.Value + 2, stepRecoilPre)
    RunService:BindToRenderStep("VXRecoilPost", Enum.RenderPriority.Camera.Value + 4, stepRecoilPost)

    Log.write("OK", "loops ativos")
end

--// ---------------------------------------------------------------- unload
function genv.VX_UNLOAD()
    if genv.VX_STATE == "STOPPING" or genv.VX_STATE == "STOPPED" then return true end
    genv.VX_STATE = "STOPPING"
    genv.VX_LOADED = false
    genv.VX_UNLOAD = nil

    pcall(function() RunService:UnbindFromRenderStep("VXAim") end)
    pcall(function() RunService:UnbindFromRenderStep("VXRecoilPre") end)
    pcall(function() RunService:UnbindFromRenderStep("VXRecoilPost") end)
    pcall(function() ContextActionService:UnbindAction("VXToggle") end)
    pcall(uninstallSend)
    if State.cameraConn then pcall(function() State.cameraConn:Disconnect() end) end
    for _, conn in ipairs(State.connections) do pcall(function() conn:Disconnect() end) end
    table.clear(State.connections)
    pcall(closePopover)
    pcall(clearEsp)
    pcall(function() if State.gui then State.gui:Destroy() end end)

    pcall(restoreAssist)
    pcall(flushConfig)

    State.gui, State.window, State.overlay, State.fovCircle, State.espFolder = nil, nil, nil, nil, nil
    State.centerLayer, State.centerDot = nil, nil
    State.tipLabel = nil
    UI.content, UI.contentPad, UI.nav, UI.sidebar = nil, nil, nil, nil
    UI.pageTitle, UI.pageDesc, UI.emptyState = nil, nil, nil
    table.clear(State.rows)
    table.clear(windowRefs)
    Layer.popover, Layer.tooltip, Layer.modal, Layer.toast, Layer.blocker = nil, nil, nil, nil, nil

    pcall(function()
        UserInputService.MouseIconEnabled = true
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    end)

    genv.VX_STATE = "STOPPED"
    print("[VX] descarregado")
    return true
end

--// ---------------------------------------------------------------- boot
Log.write("INFO", "VX v2.1.9 iniciando")

phase("localplayer", function()
    local elapsed = 0
    while not Players.LocalPlayer and elapsed < 10 do
        task.wait(0.1)
        elapsed += 0.1
    end
    LocalPlayer = Players.LocalPlayer
    if not LocalPlayer then error("LocalPlayer indisponível") end
    PlayerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
    if not PlayerGui then error("PlayerGui indisponível") end
end)

phase("config", loadConfig)

phase("gui", function()
    if not PlayerGui then error("PlayerGui ausente") end
    buildGui()
end)

phase("janela", function()
    if not State.gui then error("gui base ausente") end
    buildWindow()
end)

phase("páginas", function()
    if not UI.content then error("conteúdo ausente") end
    buildPages()
end)

phase("referências", function()
    Voxel = waitFor(ReplicatedStorage, "Voxel", 3)
    Game_ = waitFor(ReplicatedStorage, "Game", 3)
    if Game_ then TurretsFolder = waitFor(Game_, "Turrets", 2) end
    ensureBallistics()
    ensureGunsmith()
    MenuLock = safeRequire(Voxel, "MenuLock")
    Viewmodel = safeRequire(Voxel, "Viewmodel")
    ensurePrefs()
    Log.write(Ballistics and "OK" or "AVIS", "ballistics=" .. tostring(Ballistics ~= nil)
        .. " gunsmith=" .. tostring(GunsmithModule ~= nil))
end)

phase("prefs", function()
    muteAssist()
    Log.write(Prefs and "OK" or "AVIS", "prefs=" .. tostring(Prefs ~= nil)
        .. " assistOriginal=" .. tostring(assistSaved))
end)

phase("layout", function()
    if not State.window then error("janela ausente") end
    applyLayout(true)
end)

phase("câmera", function()
    bindViewport()
    track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        bindViewport()
        queueLayout(true)
    end))
end)

phase("disparo", function()
    installSend()
    applyRecoilModel(true)
    Log.write("OK", "voxelSend=" .. tostring(sendInstalled)
        .. " modelo=" .. Config.Aim.RecoilModel)
end)

phase("probe", probe)

if State.gui and State.window and UI.content then
    phase("input", bindInput)
    phase("personagem", bindCharacter)
    phase("loops", startLoops)
    genv.VX_LOADED = true
    genv.VX_STATE = "RUNNING"
    State.setMenu(true)
    Log.write("OK", "pronto — menu aberto")
else
    genv.VX_STATE = "FAILED"
    Log.write("ERRO", "interface incompleta")
end