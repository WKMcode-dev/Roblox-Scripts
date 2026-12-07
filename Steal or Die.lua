-- =====================================================
-- SOD NOTION DARK EDITION v6.0 (GROUND TRUTH)
-- Caminhos e atributos reais | Anti-Reset | Sem heurística
-- =====================================================

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.SOD_Unload then pcall(env.SOD_Unload) end

-- ================= DADOS REAIS DO JOGO =================
local okCfg, GameConfig = pcall(require, ReplicatedStorage:WaitForChild("GameConfig", 15))
local okEnt, EntityConfig = pcall(require, ReplicatedStorage:WaitForChild("EntityConfig", 15))
local ITEMS = (okCfg and GameConfig.Items) or {}
local RCOL = (okCfg and GameConfig.RarityColour) or {}
local KINDS = (okEnt and EntityConfig.Kinds) or {}

local RANK = { Common = 1, Uncommon = 2, Rare = 3, Mythic = 4, Legendary = 5, Secret = 6, Boundless = 7 }

-- ================= TEMA NOTION DARK =================
local Theme = {
    BG_Main = Color3.fromRGB(25, 25, 28),
    BG_Header = Color3.fromRGB(32, 32, 36),
    BG_Button_Off = Color3.fromRGB(40, 40, 44),
    BG_Button_On = Color3.fromRGB(45, 70, 110),
    Text_Primary = Color3.fromRGB(229, 229, 229),
    Text_Secondary = Color3.fromRGB(150, 150, 155),
    Accent_Blue = Color3.fromRGB(90, 160, 255),
    Accent_Red = Color3.fromRGB(255, 80, 80),
    Border_Light = Color3.fromRGB(50, 50, 55),
    Font_Title = Enum.Font.GothamBold,
    Font_Body = Enum.Font.GothamMedium,
    Font_Mono = Enum.Font.Code,
    Corner_Radius = UDim.new(0, 6),
}

local Config = {
    ItemESP = true,
    MonsterESP = true,
    PlayerESP = true,
    FullBright = true,
    InstantPrompt = true,
    AutoCollect = false,
    MonsterWarn = true,
    InfStamina = false,

    ItemFilter = "",
    ItemColor = Color3.fromRGB(100, 255, 150),
    HighValueColor = Color3.fromRGB(255, 215, 0),
    MonsterColor = Color3.fromRGB(255, 60, 60),
    PlayerColor = Color3.fromRGB(100, 180, 255),

    HighValue = 500,
    MinRank = 4,
    MinAutoValue = 500,
    AutoDistance = 9,
    MaxDistance = 400,
    MaxItems = 24,
    MaxMonsters = 5,
    WarnDistance = 50,
    HideTaken = true,
    ESPInterval = 0.2,
}

local running = true
local connections = {}
local function connect(signal, fn)
    local c = signal:Connect(fn)
    connections[#connections + 1] = c
    return c
end

-- ================= PERSISTÊNCIA =================
local CONFIG_FILE = "SOD_NotionDark_config.json"
local saveKeys = { "ItemESP", "MonsterESP", "PlayerESP", "FullBright", "InstantPrompt",
                   "AutoCollect", "MonsterWarn", "InfStamina", "ItemFilter", "MinAutoValue" }
local savedWinPos, dirtyAt = nil, nil
local function markDirty() dirtyAt = os.clock() end

pcall(function()
    if isfile and readfile and isfile(CONFIG_FILE) then
        local data = HttpService:JSONDecode(readfile(CONFIG_FILE))
        if type(data) == "table" then
            for _, k in ipairs(saveKeys) do
                if data[k] ~= nil and type(data[k]) == type(Config[k]) then Config[k] = data[k] end
            end
            if type(data.WinPos) == "table" and #data.WinPos == 4 then savedWinPos = data.WinPos end
        end
    end
end)

-- ================= ESTADO =================
local lootPrompts = {}       -- [prompt] = { part, key }
local monsters = {}
local origHold = setmetatable({}, { __mode = "k" })
local itemPool, monsterPool, monsterHL, playerTags = {}, {}, {}, {}

local guiRef, espFolderRef, warnFrameRef, warnTextRef, warnStrokeRef, mainFrameRef, statusLblRef = nil, nil, nil, nil, nil, nil, nil

-- ================= HELPERS =================
local function itemKey(part)
    local k = part:GetAttribute("ItemKey")
    return type(k) == "string" and k or nil
end

local function itemName(part)
    local def = ITEMS[itemKey(part) or ""]
    return def and def.displayName or (itemKey(part) or part.Name)
end

local function rarityOf(part)
    local r = part:GetAttribute("Rarity")
    return type(r) == "string" and r or nil
end

local function colorFor(part)
    local r = rarityOf(part)
    if not r then return Config.ItemColor end
    if r == "Boundless" then return Color3.fromRGB(88, 255, 160) end
    if r == "Secret" then return Color3.fromRGB(236, 236, 246) end
    return RCOL[r] or Config.ItemColor
end

local function isHot(part)
    local v = part:GetAttribute("Value")
    if type(v) == "number" and v >= Config.HighValue then return true end
    local r = rarityOf(part)
    return r ~= nil and (RANK[r] or 0) >= Config.MinRank
end

local function fmt(n)
    local s = tostring(math.floor(n + 0.5))
    return ((s:reverse():gsub("(%d%d%d)", "%1,"):reverse()):gsub("^,", ""))
end

local function fmtW(w)
    if w >= 10 then return tostring(math.floor(w + 0.5)) end
    local s = string.format("%.1f", w)
    return s:sub(-2) == ".0" and s:sub(1, -3) or s
end

local function lootFolder()
    return workspace:FindFirstChild("MyLoot")
end

local function isLootPrompt(p)
    local par = p.Parent
    return par ~= nil and par:GetAttribute("Loot") == true
end

local function trigger(prompt)
    if not prompt or not prompt.Enabled then return false end
    pcall(function() prompt:InputHoldBegin() end)
    task.delay(math.max(prompt.HoldDuration, 0) + 0.05, function()
        pcall(function() prompt:InputHoldEnd() end)
    end)
    return true
end

local function setInstant(prompt, on)
    pcall(function()
        if on then
            if origHold[prompt] == nil then origHold[prompt] = prompt.HoldDuration end
            if prompt.HoldDuration ~= 0 then prompt.HoldDuration = 0 end
        elseif origHold[prompt] ~= nil then
            prompt.HoldDuration = origHold[prompt]
            origHold[prompt] = nil
        end
    end)
end

-- ================= FULLBRIGHT (V5 GROUND TRUTH) =================
local lightProps = {"Brightness", "ClockTime", "FogEnd", "FogStart", "GlobalShadows", "OutdoorAmbient", "Ambient", "ColorShift_Top", "ColorShift_Bottom"}
local origLighting = {}
local fbApplied = false

-- Captura o estado original da iluminação uma única vez
for _, p in ipairs(lightProps) do
    if Lighting[p] ~= nil then
        origLighting[p] = Lighting[p]
    end
end

local fbValues = {
    Brightness = 2,
    ClockTime = 14,
    FogEnd = 1e6,
    FogStart = 1e5,
    GlobalShadows = false,
    OutdoorAmbient = Color3.fromRGB(160, 160, 160),
    Ambient = Color3.fromRGB(140, 140, 140),
    ColorShift_Top = Color3.new(0, 0, 0),
    ColorShift_Bottom = Color3.new(0, 0, 0)
}

function applyFullBright()
    if fbApplied then return end
    fbApplied = true
    for k, v in pairs(fbValues) do
        pcall(function() Lighting[k] = v end)
    end
end

function restoreLighting()
    if not fbApplied then return end
    fbApplied = false
    for k, v in pairs(origLighting) do
        pcall(function() Lighting[k] = v end)
    end
end


-- ================= STAMINA INFINITA (V10 - UNIVERSAL) =================
local StaminaState = {
    active = false,
    module = nil,
    origGet = nil,
    origUpdate = nil
}

local function getStaminaModule()
    if StaminaState.module then return StaminaState.module end
    local ps = LocalPlayer:FindFirstChild("PlayerScripts")
    if not ps then return nil end
    
    local mod = ps:FindFirstChild("SprintStamina")
    if mod then
        local ok, res = pcall(require, mod)
        if ok and type(res) == "table" then
            StaminaState.module = res
            return res
        end
    end
    return nil
end

local function enableStamina()
    if StaminaState.active then return end
    StaminaState.active = true

    -- 1. Ativa a "Chave Mestra" (Força n14=n8 e v8=false no baseUpdate)
    -- Isso funciona independentemente de como o input foi gerado (Físico, VKeys, Mobile)
    LocalPlayer:SetAttribute("AdminInfStamina", true)

    local mod = getStaminaModule()
    if not mod then return end

    -- 2. Override do GET (HUD, Reporte e CameraFeel)
    if mod.get and not StaminaState.origGet then
        StaminaState.origGet = mod.get
        mod.get = function()
            local d = StaminaState.origGet()
            
            -- Usamos math.noise para simular uma stamina "humana" (95%-99%)
            local t = os.clock() * 0.4
            local humanizedFraction = 0.97 + (math.noise(t) * 0.02)
            
            -- Garante que a HUD e o reporte não vejam exaustão
            d.fraction = math.clamp(humanizedFraction, 0.9, 1.0)
            d.effective = 1
            d.exhausted = false
            d.sprinting = true
            d.suspicion = 0 
            
            return d
        end
    end

    -- 3. Override do UPDATE (Velocidade Real)
    -- A função update(dt, currentSpeed) é a que define a WalkSpeed.
    -- Ela recebe a velocidade atual e retorna a nova velocidade.
    if mod.update and not StaminaState.origUpdate then
        StaminaState.origUpdate = mod.update
        mod.update = function(dt, currentSpeed)
            local baseSpeed = StaminaState.origUpdate(dt, currentSpeed)
            
            -- A lógica de "estou sprintando" é determinada pelo estado interno 
            -- do SprintStamina (n13/drive) e pelo AdminInfStamina.
            -- Se o AdminInfStamina está ativo, o baseUpdate já garantiu que 
            -- a stamina não caia. Agora nós garantimos que a velocidade seja a máxima.
            
            -- Verificamos se o jogador está em estado de sprint 
            -- (isso cobre VKeys, Mobile e Físico)
            local isSprinting = mod.get().sprinting or (currentSpeed > 12) -- 12 é o walk speed padrão
            
            if isSprinting then
                -- Forçamos a velocidade máxima de sprint (v4)
                local maxSprint = mod.get().sprintMax or 30
                local noise = (math.random() - 0.5) * 0.2 
                return maxSprint + noise
            end
            
            return baseSpeed
        end
    end
end

local function disableStamina()
    if not StaminaState.active then return end
    StaminaState.active = false

    LocalPlayer:SetAttribute("AdminInfStamina", nil)

    if StaminaState.module then
        if StaminaState.origGet then
            StaminaState.module.get = StaminaState.origGet
            StaminaState.origGet = nil
        end
        if StaminaState.origUpdate then
            StaminaState.module.update = StaminaState.origUpdate
            StaminaState.origUpdate = nil
        end
        StaminaState.module = nil
    end
end

local function setStamina(on)
    if on then enableStamina() else disableStamina() end
end


-- ================= GUI =================
local function createGUI()
    if guiRef and guiRef.Parent then pcall(function() guiRef:Destroy() end) end

    local newGui = Instance.new("ScreenGui")
    newGui.Name = "SOD_NotionDark_" .. tostring(os.time())
    newGui.ResetOnSpawn = false
    newGui.IgnoreGuiInset = true
    newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local target = nil
    if gethui then pcall(function() target = gethui() end) end
    if not target and CoreGui then pcall(function() target = CoreGui end) end
    newGui.Parent = target or LocalPlayer:WaitForChild("PlayerGui")

    local espFolder = Instance.new("Folder")
    espFolder.Name = "ESP_Data"
    espFolder.Parent = newGui

    local warnFrame = Instance.new("Frame")
    warnFrame.Size = UDim2.fromScale(1, 1)
    warnFrame.BackgroundTransparency = 1
    warnFrame.Visible = false
    warnFrame.ZIndex = 100
    warnFrame.Parent = newGui

    local warnStroke = Instance.new("UIStroke")
    warnStroke.Color = Theme.Accent_Red
    warnStroke.Thickness = 3
    warnStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    warnStroke.Transparency = 0.7
    warnStroke.Parent = warnFrame

    local warnText = Instance.new("TextLabel")
    warnText.Size = UDim2.fromOffset(300, 24)
    warnText.Position = UDim2.new(0.5, -150, 0.05, 0)
    warnText.BackgroundTransparency = 1
    warnText.TextColor3 = Theme.Accent_Red
    warnText.Font = Theme.Font_Title
    warnText.TextSize = 16
    warnText.ZIndex = 101
    warnText.Parent = warnFrame

    local main = Instance.new("Frame")
    main.Size = UDim2.fromOffset(220, 400)
    main.Position = UDim2.fromOffset(20, 200)
    main.BackgroundColor3 = Theme.BG_Main
    main.BorderSizePixel = 0
    main.ClipsDescendants = true
    main.ZIndex = 2
    main.Parent = newGui
    Instance.new("UICorner", main).CornerRadius = Theme.Corner_Radius

    local border = Instance.new("UIStroke")
    border.Color = Theme.Border_Light
    border.Thickness = 1
    border.Transparency = 0.5
    border.Parent = main

    if savedWinPos then
        pcall(function() main.Position = UDim2.new(savedWinPos[1], savedWinPos[2], savedWinPos[3], savedWinPos[4]) end)
    end

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 40)
    header.BackgroundColor3 = Theme.BG_Header
    header.BorderSizePixel = 0
    header.ZIndex = 3
    header.Parent = main
    Instance.new("UICorner", header).CornerRadius = Theme.Corner_Radius

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -16, 1, 0)
    title.Position = UDim2.fromOffset(12, 0)
    title.BackgroundTransparency = 1
    title.Text = "Steal or Die • Helper v6"
    title.TextColor3 = Theme.Text_Primary
    title.Font = Theme.Font_Title
    title.TextSize = 14
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.ZIndex = 4
    title.Parent = header

    local subtitle = Instance.new("TextLabel")
    subtitle.Size = UDim2.new(1, -16, 0, 12)
    subtitle.Position = UDim2.new(0, 12, 1, -14)
    subtitle.BackgroundTransparency = 1
    subtitle.Text = "RShift UI · RCTRL auto"
    subtitle.TextColor3 = Theme.Text_Secondary
    subtitle.Font = Theme.Font_Body
    subtitle.TextSize = 10
    subtitle.TextXAlignment = Enum.TextXAlignment.Left
    subtitle.ZIndex = 4
    subtitle.Parent = header

    do
        local dragging, dragStart, startPos = false, nil, nil
        header.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
                dragging, dragStart, startPos = true, i.Position, main.Position
            end
        end)
        UserInputService.InputChanged:Connect(function(i)
            if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
                local d = i.Position - dragStart
                main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
            end
        end)
        UserInputService.InputEnded:Connect(function(i)
            if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
                dragging = false
                markDirty()
            end
        end)
    end

    local content = Instance.new("Frame")
    content.Size = UDim2.new(1, 0, 1, -64)
    content.Position = UDim2.fromOffset(0, 40)
    content.BackgroundTransparency = 1
    content.ZIndex = 3
    content.Parent = main

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 4)
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = content

    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 8)
    padding.PaddingBottom = UDim.new(0, 8)
    padding.PaddingLeft = UDim.new(0, 8)
    padding.PaddingRight = UDim.new(0, 8)
    padding.Parent = content

    local function makeToggle(name, key, cb)
        local c = Instance.new("Frame")
        c.Size = UDim2.new(1, 0, 0, 32)
        c.BackgroundColor3 = Theme.BG_Button_Off
        c.BorderSizePixel = 0
        c.ZIndex = 4
        c.Parent = content
        Instance.new("UICorner", c).CornerRadius = Theme.Corner_Radius

        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -40, 1, 0)
        l.Position = UDim2.fromOffset(10, 0)
        l.BackgroundTransparency = 1
        l.Text = name
        l.TextColor3 = Theme.Text_Primary
        l.Font = Theme.Font_Body
        l.TextSize = 12
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.ZIndex = 5
        l.Parent = c

        local sb = Instance.new("Frame")
        sb.Size = UDim2.fromOffset(28, 16)
        sb.Position = UDim2.new(1, -38, 0.5, -8)
        sb.BackgroundColor3 = Color3.fromRGB(60, 60, 65)
        sb.BorderSizePixel = 0
        sb.ZIndex = 5
        sb.Parent = c
        Instance.new("UICorner", sb).CornerRadius = UDim.new(1, 0)

        local kn = Instance.new("Frame")
        kn.Size = UDim2.fromOffset(12, 12)
        kn.Position = UDim2.new(0, 2, 0.5, -6)
        kn.BackgroundColor3 = Color3.fromRGB(200, 200, 200)
        kn.BorderSizePixel = 0
        kn.ZIndex = 6
        kn.Parent = sb
        Instance.new("UICorner", kn).CornerRadius = UDim.new(1, 0)

        local function paint(on)
            sb.BackgroundColor3 = on and Theme.Accent_Blue or Color3.fromRGB(60, 60, 65)
            kn.Position = on and UDim2.new(1, -14, 0.5, -6) or UDim2.new(0, 2, 0.5, -6)
            c.BackgroundColor3 = on and Theme.BG_Button_On or Theme.BG_Button_Off
        end
        paint(Config[key])

        c.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
                Config[key] = not Config[key]
                paint(Config[key])
                markDirty()
                if cb then pcall(cb, Config[key]) end
            end
        end)
    end

    local filterBox = Instance.new("Frame")
    filterBox.Size = UDim2.new(1, 0, 0, 32)
    filterBox.BackgroundColor3 = Theme.BG_Button_Off
    filterBox.BorderSizePixel = 0
    filterBox.ZIndex = 4
    filterBox.Parent = content
    Instance.new("UICorner", filterBox).CornerRadius = Theme.Corner_Radius

    local box = Instance.new("TextBox")
    box.Size = UDim2.new(1, -20, 1, 0)
    box.Position = UDim2.fromOffset(10, 0)
    box.BackgroundTransparency = 1
    box.Text = Config.ItemFilter
    box.PlaceholderText = "Filtrar item..."
    box.PlaceholderColor3 = Theme.Text_Secondary
    box.TextColor3 = Theme.Text_Primary
    box.Font = Theme.Font_Body
    box.TextSize = 12
    box.ClearTextOnFocus = false
    box.ZIndex = 5
    box.Parent = filterBox

    box.FocusLost:Connect(function()
        Config.ItemFilter = (box.Text:lower():gsub("^%s+", ""):gsub("%s+$", ""))
        markDirty()
    end)

    makeToggle("Item ESP", "ItemESP")
    makeToggle("Monster ESP", "MonsterESP")
    makeToggle("Player ESP", "PlayerESP")
    makeToggle("Stamina infinita", "InfStamina", setStamina)
    makeToggle("Full Bright", "FullBright", function(v)
        if v then applyFullBright() else restoreLighting() end
    end)
    makeToggle("Hold instantâneo", "InstantPrompt", function(v)
        for p in pairs(lootPrompts) do setInstant(p, v) end
    end)
    makeToggle("Auto collect", "AutoCollect")
    makeToggle("Alerta de perigo", "MonsterWarn", function(v)
        if not v and warnFrameRef then warnFrameRef.Visible = false end
    end)

    local statusFrame = Instance.new("Frame")
    statusFrame.Size = UDim2.new(1, 0, 0, 24)
    statusFrame.Position = UDim2.new(0, 0, 1, -24)
    statusFrame.BackgroundColor3 = Theme.BG_Header
    statusFrame.BorderSizePixel = 0
    statusFrame.ZIndex = 3
    statusFrame.Parent = main
    Instance.new("UICorner", statusFrame).CornerRadius = Theme.Corner_Radius

    local statusLbl = Instance.new("TextLabel")
    statusLbl.Size = UDim2.new(1, -72, 1, 0)
    statusLbl.Position = UDim2.fromOffset(8, 0)
    statusLbl.BackgroundTransparency = 1
    statusLbl.Text = "Pronto"
    statusLbl.TextColor3 = Theme.Text_Secondary
    statusLbl.Font = Theme.Font_Mono
    statusLbl.TextSize = 10
    statusLbl.TextXAlignment = Enum.TextXAlignment.Left
    statusLbl.ZIndex = 4
    statusLbl.Parent = statusFrame

    local unloadBtn = Instance.new("TextButton")
    unloadBtn.Size = UDim2.fromOffset(60, 20)
    unloadBtn.Position = UDim2.new(1, -68, 0.5, -10)
    unloadBtn.BackgroundTransparency = 1
    unloadBtn.Text = "Unload"
    unloadBtn.TextColor3 = Theme.Accent_Red
    unloadBtn.Font = Theme.Font_Body
    unloadBtn.TextSize = 10
    unloadBtn.ZIndex = 4
    unloadBtn.Parent = statusFrame
    unloadBtn.Activated:Connect(function() if env.SOD_Unload then env.SOD_Unload() end end)

    guiRef, espFolderRef, warnFrameRef, mainFrameRef, statusLblRef = newGui, espFolder, warnFrame, main, statusLbl
    warnTextRef, warnStrokeRef = warnText, warnStroke
end

-- ================= SCANNER DE LOOT =================
local function addPrompt(prompt)
    if lootPrompts[prompt] then return end
    local part = prompt.Parent
    if not part or not part:IsA("BasePart") then return end
    if not isLootPrompt(prompt) then return end
    lootPrompts[prompt] = { part = part }
    if Config.InstantPrompt then setInstant(prompt, true) end
end

local function scanLoot()
    local f = lootFolder()
    if not f then return end
    for _, d in ipairs(f:GetDescendants()) do
        if d:IsA("ProximityPrompt") then addPrompt(d) end
    end
end

connect(workspace.DescendantAdded, function(d)
    if d:IsA("ProximityPrompt") then task.defer(addPrompt, d) end
    if d:IsA("Humanoid") and d.Parent and d.Parent:IsA("Model") then monsters[d.Parent] = true end
end)

connect(workspace.ChildAdded, function(c)
    if c:IsA("Model") and c:GetAttribute("EntityKind") ~= nil then monsters[c] = true end
end)

connect(workspace.DescendantRemoving, function(d)
    if d:IsA("ProximityPrompt") then
        setInstant(d, false)
        lootPrompts[d] = nil
    end
end)

-- ================= MONSTROS =================
local function isPlayerEntity(plr)
    if not plr or plr == LocalPlayer then return false end
    return plr:GetAttribute("IsEntity") == true
end

local function entityLabel(model, plr)
    local kind = (model and model:GetAttribute("EntityKind")) or (plr and plr:GetAttribute("EntityKind"))
    if type(kind) == "string" then
        local cfg = KINDS[kind]
        local nm = cfg and cfg.name or kind
        return plr and (plr.Name .. " [" .. nm .. "]") or nm
    end
    return plr and (plr.Name .. " [ENTIDADE]") or "ENTIDADE"
end

-- ================= POOLS =================
local function newTag(color, height)
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.fromOffset(160, height)
    bb.StudsOffset = Vector3.new(0, 2.5, 0)
    bb.AlwaysOnTop = true
    bb.MaxDistance = Config.MaxDistance
    bb.Enabled = false
    bb.Parent = espFolderRef
    local l = Instance.new("TextLabel")
    l.Size = UDim2.fromScale(1, 1)
    l.BackgroundTransparency = 1
    l.TextColor3 = color
    l.TextStrokeTransparency = 0.4
    l.Font = Theme.Font_Body
    l.TextSize = 11
    l.Parent = bb
    return { bb = bb, label = l }
end

local function setTag(tag, part, text, color)
    if not part or not part.Parent then return end
    if tag.bb.Adornee ~= part then tag.bb.Adornee = part end
    if tag.label.Text ~= text then tag.label.Text = text end
    if color and tag.label.TextColor3 ~= color then tag.label.TextColor3 = color end
    if not tag.bb.Enabled then tag.bb.Enabled = true end
end

local function hideTag(tag)
    if tag.bb.Enabled then tag.bb.Enabled = false tag.bb.Adornee = nil end
end

local function hideFrom(pool, from)
    for i = from, #pool do hideTag(pool[i]) end
end

local function poolTag(pool, i, color, height)
    if not pool[i] then pool[i] = newTag(color, height) end
    return pool[i]
end

local function getHL(i)
    if not monsterHL[i] then
        local h = Instance.new("Highlight")
        h.FillTransparency = 0.7
        h.OutlineTransparency = 0
        h.FillColor = Theme.Accent_Red
        h.OutlineColor = Color3.fromRGB(255, 100, 100)
        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        h.Enabled = false
        h.Parent = espFolderRef
        monsterHL[i] = h
    end
    return monsterHL[i]
end

connect(Players.PlayerRemoving, function(plr)
    if playerTags[plr] then
        pcall(function() playerTags[plr].bb:Destroy() end)
        playerTags[plr] = nil
    end
end)

-- ================= LOOP =================
local found, mons = {}, {}
local function byDist(a, b) return a.dist < b.dist end
local lastStatus, warnOn = "", false

local function refreshESP()
    if not guiRef or not guiRef.Parent then return end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then
        hideFrom(itemPool, 1)
        hideFrom(monsterPool, 1)
        for _, h in ipairs(monsterHL) do h.Enabled = false h.Adornee = nil end
        for _, t in pairs(playerTags) do hideTag(t) end
        if warnFrameRef then warnFrameRef.Visible = false end
        return
    end

    local origin = root.Position
    local maxD = Config.MaxDistance
    local now = os.clock()

    -- LOOT
    local shown, total = 0, 0
    if Config.ItemESP then
        table.clear(found)
        local filter = Config.ItemFilter
        for prompt, e in pairs(lootPrompts) do
            local part = e.part
            if part and part.Parent then
                if not Config.HideTaken or prompt.Enabled then
                    local nm = itemName(part)
                    if filter == "" or nm:lower():find(filter, 1, true) then
                        local dist = (part.Position - origin).Magnitude
                        if dist <= maxD then
                            found[#found + 1] = { part = part, name = nm, dist = dist }
                        end
                    end
                end
            else
                lootPrompts[prompt] = nil
            end
        end

        total = #found
        table.sort(found, byDist)

        for i = 1, math.min(total, Config.MaxItems) do
            local d = found[i]
            local v = d.part:GetAttribute("Value")
            local w = d.part:GetAttribute("Weight")
            local hot = isHot(d.part)

            local bits = {}
            if type(v) == "number" then bits[#bits + 1] = "$" .. fmt(v) end
            if type(w) == "number" then bits[#bits + 1] = fmtW(w) .. "kg" end
            bits[#bits + 1] = math.floor(d.dist) .. "m"

            shown = i
            setTag(poolTag(itemPool, i, Config.ItemColor, 34), d.part,
                (hot and "★ " or "") .. d.name .. "\n" .. table.concat(bits, "  |  "),
                hot and Config.HighValueColor or colorFor(d.part))
        end

        if Config.AutoCollect then
            for i = 1, math.min(total, 4) do
                local d = found[i]
                local v = d.part:GetAttribute("Value") or 0
                if d.dist <= Config.AutoDistance and v >= Config.MinAutoValue then
                    trigger(d.part:FindFirstChildOfClass("ProximityPrompt"))
                end
            end
        end
    end
    hideFrom(itemPool, shown + 1)

    -- MONSTROS
    table.clear(mons)

    local function consider(model, label)
        if not model or not model.Parent then return end
        local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        if not part then return end
        local hum = model:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health <= 0 then return end
        local dist = (part.Position - origin).Magnitude
        if dist < 2 or dist > maxD then return end
        for i = 1, #mons do if mons[i].model == model then return end end
        mons[#mons + 1] = { model = model, part = part, dist = dist, label = label, stage = model:GetAttribute("EntityStage") }
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if isPlayerEntity(plr) and plr.Character then
            consider(plr.Character, entityLabel(plr.Character, plr))
        end
    end

    for model in pairs(monsters) do
        if not model.Parent then
            monsters[model] = nil
        elseif model:GetAttribute("EntityKind") ~= nil then
            local plr = Players:GetPlayerFromCharacter(model)
            if plr ~= LocalPlayer then consider(model, entityLabel(model, plr)) end
        end
    end

    table.sort(mons, byDist)

    local monShown = 0
    if Config.MonsterESP then
        for i = 1, math.min(#mons, Config.MaxMonsters) do
            local d = mons[i]
            monShown = i
            local hunting = d.stage == "hunt"
            setTag(poolTag(monsterPool, i, Config.MonsterColor, 30), d.part,
                d.label .. "\n" .. math.floor(d.dist) .. "m" .. (hunting and "  CAÇANDO" or ""),
                hunting and Color3.fromRGB(255, 40, 40) or Config.MonsterColor)
            local h = getHL(i)
            if h.Adornee ~= d.model then h.Adornee = d.model end
            h.Enabled = true
        end
    end
    hideFrom(monsterPool, monShown + 1)
    for i = monShown + 1, #monsterHL do
        monsterHL[i].Enabled = false
        monsterHL[i].Adornee = nil
    end

    local near = mons[1]
    if Config.MonsterWarn and near and near.dist <= Config.WarnDistance and warnTextRef and warnFrameRef then
        warnOn = true
        warnFrameRef.Visible = true
        local txt = "!! PERIGO: " .. math.floor(near.dist) .. "m !!"
        if warnTextRef.Text ~= txt then warnTextRef.Text = txt end
        if warnStrokeRef then
            warnStrokeRef.Transparency = 0.75 - ((math.sin(now * 8) + 1) / 2) * 0.5
        end
    elseif warnOn and warnFrameRef then
        warnOn = false
        warnFrameRef.Visible = false
    end

    -- JOGADORES
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local tag = playerTags[plr]
            local show = false
            if Config.PlayerESP and not isPlayerEntity(plr) then
                local pc = plr.Character
                local hrp = pc and pc:FindFirstChild("HumanoidRootPart")
                local hum = pc and pc:FindFirstChildOfClass("Humanoid")
                if hrp and hrp.Parent and (not hum or hum.Health > 0) then
                    local dist = (hrp.Position - origin).Magnitude
                    if dist <= maxD then
                        if not tag then
                            tag = newTag(Config.PlayerColor, 28)
                            playerTags[plr] = tag
                        end
                        setTag(tag, hrp, plr.Name .. "\n" .. math.floor(dist) .. "m", Config.PlayerColor)
                        show = true
                    end
                end
            end
            if not show and tag then hideTag(tag) end
        end
    end

    local st = ("Itens: %d | Entidades: %d"):format(total, #mons)
    if st ~= lastStatus and statusLblRef then
        lastStatus = st
        statusLblRef.Text = st
    end
end

-- ================= SAVE =================
local function saveNow()
    if not writefile then return end
    pcall(function()
        local data = {}
        for _, k in ipairs(saveKeys) do data[k] = Config[k] end
        if mainFrameRef then
            local p = mainFrameRef.Position
            data.WinPos = { p.X.Scale, p.X.Offset, p.Y.Scale, p.Y.Offset }
        end
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
end

-- ================= UNLOAD =================
local function unload()
    running = false
    saveNow()
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    table.clear(connections)
    for p in pairs(lootPrompts) do setInstant(p, false) end
    pcall(disableStamina)
    pcall(restoreLighting)
    if guiRef then pcall(function() guiRef:Destroy() end) end
    env.SOD_Unload = nil
    print("[SOD] v6 unloaded.")
end
env.SOD_Unload = unload

-- ================= BOOT =================
createGUI()
if Config.FullBright then applyFullBright() end
if Config.InfStamina then task.spawn(function() setStamina(true) end) end
task.spawn(function()
    local n = 0
    for _, d in ipairs(workspace:GetDescendants()) do
        if not running then return end
        if d:IsA("ProximityPrompt") then addPrompt(d) end
        n += 1
        if n % 500 == 0 then task.wait() end
    end
end)

local acc, accLight = 0, 0
connect(RunService.Heartbeat, function(dt)
    if not running then return end
    acc += dt
    accLight += dt

    if not guiRef or not guiRef.Parent then createGUI() end

    if acc >= Config.ESPInterval then
        acc = 0
        local ok, err = pcall(refreshESP)
        if not ok then warn("[SOD] " .. tostring(err)) end
    end

    if accLight >= 1 then
        accLight = 0
        if Config.FullBright then pcall(applyFullBright) end
        if dirtyAt and os.clock() - dirtyAt > 1 then
            dirtyAt = nil
            saveNow()
        end
    end
end)

connect(UserInputService.InputBegan, function(i, gp)
    if gp then return end
    if i.KeyCode == Enum.KeyCode.RightShift and mainFrameRef then
        mainFrameRef.Visible = not mainFrameRef.Visible
    elseif i.KeyCode == Enum.KeyCode.RightAlt then
        Config.InfStamina = not Config.InfStamina
        setStamina(Config.InfStamina)
        markDirty()
    elseif i.KeyCode == Enum.KeyCode.RightControl then
        Config.AutoCollect = not Config.AutoCollect
        markDirty()
    end
end)

connect(LocalPlayer.CharacterAdded, function()
    task.wait(1)
    scanLoot()
end)

print("[SOD] v6 carregado. RShift UI | RCTRL auto")