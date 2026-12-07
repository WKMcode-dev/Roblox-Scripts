-- SOD Teleport Module (Snap Seamless v6.2)
local MODULE_ID = "SOD_Teleport_SnapSeamless"

-- Utilitário: Ambiente compartilhado entre execuções
local function getSharedEnv()
    if typeof(getgenv) == "function" then
        local ok, env = pcall(getgenv)
        if ok and type(env) == "table" then
            return env
        end
    end
    return _G
end

local ENV = getSharedEnv()
local registry = ENV.__SOD_REGISTRY
if type(registry) ~= "table" then
    registry = {}
    ENV.__SOD_REGISTRY = registry
end

-- Encerra execução anterior do mesmo módulo
local previous = registry[MODULE_ID]
if previous ~= nil then
    local ok, err = pcall(function()
        if type(previous.Destroy) == "function" then
            previous.Destroy()
        elseif type(previous.Stop) == "function" then
            previous.Stop()
        end
    end)
    if ok then
        print("[SOD] Instância anterior encerrada.")
    else
        warn("[SOD] Falha ao encerrar instância anterior:", err)
    end
end

local SOD = {}
SOD.Version = "6.2"
registry[MODULE_ID] = SOD

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

-- Configuração Padrão
SOD.Config = {
    Key = Enum.KeyCode.X,
    HeightOffset = 3,
    MaxDistance = 500,
    FallbackDistance = 100,
    -- Configuração
    TargetMode = "Auto", -- "Auto" | "Center" | "Mouse"
    FirstPersonThreshold = 4, -- studs: câmera mais perto que isso = 1ª pessoa
    RespectPointerLock = true, -- ponteiro travado -> volta para o centro
    FilterCharacter = true,
    PreserveCameraOffset = true,
    Debug = false,

    -- Parâmetros de Anti-Rollback
    EnableAntiRollback = true, -- Ativa o monitor anti-rollback
    RollbackTolerance = 3, -- Distância (studs) que tolera
    NudgeStrength = 30, -- Velocidade alvo na direção do destino (studs/s)
    NudgeCooldown = 0.08, -- Intervalo mínimo entre nudges
    MonitorDuration = 0.5, -- Duração curta para não interferir
}

-- Utilitário: Log Debug
local function debugLog(...)
    if not SOD.Config.Debug then
        return
    end
    local args = table.pack(...)
    for i = 1, args.n do
        args[i] = tostring(args[i])
    end
    print("[SOD SEAMLESS] " .. table.concat(args, " ", 1, args.n))
end

-- Utilitário: Validação de EnumItem
local function isValidEnumItem(value, enumType)
    return typeof(value) == "EnumItem" and value.EnumType == enumType
end

-- Utilitário: Sanitiza Vetor
local function sanitizeVector(v)
    if not math.isfinite(v.X) or not math.isfinite(v.Y) or not math.isfinite(v.Z) then
        return Vector3.zero
    end
    return v
end

-- Utilitário: Obter a raiz da montagem (declarada ANTES de quem a chama)
local function getAssemblyRoot(character)
    if not character then
        return nil
    end
    local hrp = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("RootPart")
    if hrp and hrp:IsA("BasePart") then
        return hrp.AssemblyRootPart
    end
    if character.PrimaryPart then
        return character.PrimaryPart.AssemblyRootPart
    end
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("BasePart") then
            return descendant.AssemblyRootPart
        end
    end
    return nil
end

local function isFirstPersonCamera()
    local cam = workspace.CurrentCamera
    local character = player.Character
    if not cam or not character then return false end

    if player.CameraMode == Enum.CameraMode.LockFirstPerson then
        return true
    end

    local root = getAssemblyRoot(character)
    if not root then return false end

    -- Referência na cabeça: o pivô da câmera em 1ª pessoa fica a ~0.5 stud dela
    local head = character:FindFirstChild("Head")
    local reference = (head and head:IsA("BasePart")) and head.Position or root.Position

    return (cam.CFrame.Position - reference).Magnitude <= SOD.Config.FirstPersonThreshold
end

local function isPointerUsable()
    if not UserInputService.MouseEnabled then return false end
    if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then return false end
    return true
end

local function resolveAimMode()
    if SOD.Config.TargetMode ~= "Auto" then
        return SOD.Config.TargetMode
    end
    if isFirstPersonCamera() then return "Center" end
    if SOD.Config.RespectPointerLock and not isPointerUsable() then return "Center" end
    return "Mouse"
end

local inputConnection = nil
local antiRollbackConnection = nil
local isCorrecting = false
local correctionTarget = Vector3.zero
local correctionCharacter = nil

-- Utilitário: Obter Posição Alvo
local function getAimPoint()
    local cam = workspace.CurrentCamera
    if not cam then return nil end

    local viewport = cam.ViewportSize
    local x, y

    if resolveAimMode() == "Mouse" then
        -- GetMouseLocation já considera o inset do topbar, compatível com ViewportPointToRay
        local m = UserInputService:GetMouseLocation()
        x = math.clamp(m.X, 0, viewport.X - 1)
        y = math.clamp(m.Y, 0, viewport.Y - 1)
    else
        x, y = viewport.X * 0.5, viewport.Y * 0.5
    end

    local ray = cam:ViewportPointToRay(x, y)

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {}
    if SOD.Config.FilterCharacter and player.Character then
        params.FilterDescendantsInstances = {player.Character, cam}
    end

    local hit = workspace:Raycast(ray.Origin, ray.Direction * SOD.Config.MaxDistance, params)
    if hit then
        return hit.Position
    end
    return ray.Origin + ray.Direction * SOD.Config.FallbackDistance
end

local function getTargetPosition()
    local aimPoint = getAimPoint()
    if not aimPoint then
        return nil
    end

    return aimPoint + Vector3.new(0, SOD.Config.HeightOffset, 0)
end

-- Utilitário: Inicia o Monitor Anti-Rollback
local function startAntiRollback(targetPos, character)
    if not SOD.Config.EnableAntiRollback then
        return
    end

    if antiRollbackConnection then
        antiRollbackConnection:Disconnect()
    end

    isCorrecting = true
    correctionTarget = targetPos
    correctionCharacter = character
    local startTime = os.clock()
    local graceUntil = startTime + 0.06 -- deixa a física assentar antes de julgar
    local nextNudgeAt = 0

    antiRollbackConnection = RunService.Heartbeat:Connect(function()
        local now = os.clock()

        if not isCorrecting then
            antiRollbackConnection:Disconnect()
            antiRollbackConnection = nil
            return
        end

        -- Timeout curto
        if now - startTime > SOD.Config.MonitorDuration then
            isCorrecting = false
            antiRollbackConnection:Disconnect()
            antiRollbackConnection = nil
            return
        end

        local currentCharacter = player.Character
        if currentCharacter ~= correctionCharacter then
            isCorrecting = false
            antiRollbackConnection:Disconnect()
            antiRollbackConnection = nil
            return
        end

        local assemblyRoot = getAssemblyRoot(currentCharacter)
        if not assemblyRoot then
            isCorrecting = false
            antiRollbackConnection:Disconnect()
            antiRollbackConnection = nil
            return
        end

        if now < graceUntil then
            return
        end

        local currentPos = assemblyRoot.Position
        local toTarget = correctionTarget - currentPos
        local distToTarget = toTarget.Magnitude

        if distToTarget > SOD.Config.RollbackTolerance then
            if now >= nextNudgeAt then
                nextNudgeAt = now + SOD.Config.NudgeCooldown
                local direction = toTarget.Unit
                local currentVel = assemblyRoot.AssemblyLinearVelocity
                -- Completa a velocidade na direção do alvo em vez de empilhar
                local towardSpeed = currentVel:Dot(direction)
                if towardSpeed < SOD.Config.NudgeStrength then
                    local add = SOD.Config.NudgeStrength - towardSpeed
                    assemblyRoot.AssemblyLinearVelocity = currentVel + direction * add
                    debugLog("Anti-Rollback: nudge. Distância:", distToTarget)
                end
            end
        else
            isCorrecting = false
            antiRollbackConnection:Disconnect()
            antiRollbackConnection = nil
            debugLog("Anti-Rollback: posição estabilizada.")
        end
    end)
end

-- Lógica Principal: Teleporte Instantâneo (Seamless)
local function performInstantTeleport(destination)
    local character = player.Character
    if not character then
        return
    end

    local assemblyRoot = getAssemblyRoot(character)
    if not assemblyRoot or not assemblyRoot:IsA("BasePart") then
        return
    end

    local currentPos = assemblyRoot.Position
    local dist = (destination - currentPos).Magnitude

    if dist > SOD.Config.MaxDistance then
        destination = currentPos + (destination - currentPos).Unit * SOD.Config.MaxDistance
    end

    destination = sanitizeVector(destination)
    if destination == Vector3.zero and currentPos ~= Vector3.zero then
        warn("[SOD] Destino sanitizado para zero.")
        return
    end

    debugLog("Iniciando teleporte seamless. Distância:", dist)

    -- 1. CAPTURA DO ESTADO (inércia, rotação e offset de câmera)
    local storedVelocity = assemblyRoot.AssemblyLinearVelocity
    local storedRotation = assemblyRoot.CFrame.Rotation

    local cam = workspace.CurrentCamera
    local camOffset = nil
    if SOD.Config.PreserveCameraOffset and cam then
        camOffset = cam.CFrame.Position - currentPos
    end

    -- 2. SNAP INSTANTÂNEO
    assemblyRoot.CFrame = CFrame.new(destination) * storedRotation

    if camOffset then
        cam.CFrame = CFrame.new(destination + camOffset) * cam.CFrame.Rotation
    end

    -- 3. RESTAURAÇÃO IMEDIATA DA INÉRCIA
    assemblyRoot.AssemblyLinearVelocity = storedVelocity
    assemblyRoot.AssemblyAngularVelocity = Vector3.zero

    debugLog("Teleporte concluído. Velocidade:", storedVelocity)

    startAntiRollback(destination, character)
end

-- Lógica de Disparo
local function performTeleport()
    local destination = getTargetPosition()
    if not destination then
        warn("[SOD] Falha ao obter posição do alvo.")
        return
    end

    performInstantTeleport(destination)
end

-- API Pública
function SOD.Start()
    if inputConnection then
        SOD.Stop(true)
    end

    inputConnection = UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end
        if input.KeyCode ~= SOD.Config.Key then
            return
        end
        performTeleport()
    end)

    print(
        ("[SOD] Snap Seamless ATIVADO (v%s). Chave: %s | Anti-Rollback: %s"):format(
            SOD.Version,
            SOD.Config.Key.Name,
            tostring(SOD.Config.EnableAntiRollback)
        )
    )
end

function SOD.Stop(silent)
    if inputConnection then
        inputConnection:Disconnect()
        inputConnection = nil
    end

    if antiRollbackConnection then
        antiRollbackConnection:Disconnect()
        antiRollbackConnection = nil
    end

    isCorrecting = false
    correctionCharacter = nil
    correctionTarget = Vector3.zero

    if not silent then
        print("[SOD] Snap Seamless DESATIVADO.")
    end
end

-- Teardown completo: usado na substituição por nova execução
function SOD.Destroy()
    SOD.Stop(true)
    if registry[MODULE_ID] == SOD then
        registry[MODULE_ID] = nil
    end
end

function SOD.Toggle()
    if inputConnection then
        SOD.Stop()
    else
        SOD.Start()
    end
end

function SOD.TeleportTo(position)
    if typeof(position) ~= "Vector3" then
        warn("[SOD] SOD.TeleportTo espera um Vector3.")
        return
    end
    performInstantTeleport(position)
end

function SOD.SetConfig(newConfig)
    for key, value in pairs(newConfig) do
        if SOD.Config[key] ~= nil then
            if key == "Key" and not isValidEnumItem(value, Enum.KeyCode) then
                warn("[SOD] Configuração inválida para Key.")
                continue
            end
            if
                key == "MaxDistance"
                or key == "FallbackDistance"
                or key == "HeightOffset"
                or key == "RollbackTolerance"
                or key == "NudgeStrength"
                or key == "NudgeCooldown"
                or key == "MonitorDuration"
                or key == "FirstPersonThreshold"
            then
                if typeof(value) ~= "number" or value < 0 then
                    warn(("[SOD] Configuração inválida para %s."):format(key))
                    continue
                end
            end
            if key == "TargetMode" and (value ~= "Auto" and value ~= "Center" and value ~= "Mouse") then
                warn("[SOD] Configuração inválida para TargetMode.")
                continue
            end
            if
                key == "FilterCharacter"
                or key == "Debug"
                or key == "EnableAntiRollback"
                or key == "RespectPointerLock"
                or key == "PreserveCameraOffset"
            then
                if typeof(value) ~= "boolean" then
                    warn(("[SOD] Configuração inválida para %s."):format(key))
                    continue
                end
            end
            SOD.Config[key] = value
        end
    end
    print("[SOD] Configuração atualizada.")
end

SOD.Start()

return SOD