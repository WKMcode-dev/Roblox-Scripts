-- =====================================================
-- SOD DUMP ORCHESTRATOR v14
-- F2 = aborta | F3 = desinstala hooks e finaliza
-- requer: getrawmetatable, setreadonly, newcclosure
-- opcional: hookfunction (Instance.new + Connect)
-- =====================================================
local OUT = "SOD/"
local STAMP = os.date("%Y%m%d_%H%M%S")
local PLACE = tostring(game.PlaceId)
local RBXL = OUT .. "SOD_" .. PLACE .. "_" .. STAMP .. ".rbxl"
local REMOTES = OUT .. "_remotes_" .. STAMP .. ".txt"
local CALLS = OUT .. "_remote_calls_" .. STAMP .. ".txt"
local NOVOS = OUT .. "_runtime_" .. STAMP .. ".txt"
local ARVORE = OUT .. "_tree_" .. STAMP .. ".txt"
local ENVFILE = OUT .. "_env_" .. STAMP .. ".txt"
local REPLAY = OUT .. "_replay_" .. STAMP .. ".lua"
local HOOK_SECONDS = 120

-- true = apenas namecall: sem __index, sem Instance.new, sem sinais
local FURTIVO = false
local LIMITE_SEG = 40
local FLUSH_EVERY = 40

local HAS_FS = type(writefile) == "function" and type(appendfile) == "function"
	and type(makefolder) == "function" and type(isfile) == "function"

if HAS_FS then pcall(makefolder, OUT) end

if type(getgenv().SOD_UNHOOK) == "function" then pcall(getgenv().SOD_UNHOOK) end

getgenv().SOD_ABORT = false
getgenv().SOD_HOOKS = true
getgenv().SOD_SEQ = 0
getgenv().SOD_V14 = true

local typeof, pack, unpack = typeof, table.pack, table.unpack
local band, bxor = bit32.band, bit32.bxor

local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local uis = game:GetService("UserInputService")

-- ================= ambiente =================
do
	local caps = {
		"saveinstance", "decompile", "getscriptbytecode", "getscripthash",
		"getscripts", "getloadedmodules", "getrunningscripts", "getnilinstances",
		"getinstances", "hookmetamethod", "hookfunction", "getrawmetatable",
		"setreadonly", "newcclosure", "getnamecallmethod", "getcallingscript",
		"getgenv", "gethui", "readfile", "writefile", "appendfile", "makefolder", "isfile",
	}
	local env = nil
	if type(getfenv) == "function" then
		local ok, e = pcall(getfenv)
		if ok then env = e end
	end
	local linhas = {}
	for _, nome in ipairs(caps) do
		local tem = type(_G[nome]) == "function"
		if not tem and env then
			local ok, v = pcall(rawget, env, nome)
			tem = ok and type(v) == "function"
		end
		linhas[#linhas + 1] = ("%s\t%s"):format(nome, tostring(tem))
	end
	print(("[V14] ambiente: %s"):format(table.concat(linhas, " ")))
	print(("[V14] modo: %s"):format(FURTIVO and "furtivo" or "completo"))
	if HAS_FS then
		pcall(writefile, ENVFILE, ("place\t%s\ntime\t%s\nmodo\t%s\n"):format(
			PLACE, STAMP, FURTIVO and "furtivo" or "completo"
		) .. table.concat(linhas, "\n") .. "\n")
	end
end

local stopConn = uis.InputBegan:Connect(function(i, gp)
	if gp then return end
	if i.KeyCode == Enum.KeyCode.F2 then
		getgenv().SOD_ABORT = true
		print("[V14] aborto pedido")
	elseif i.KeyCode == Enum.KeyCode.F3 then
		getgenv().SOD_HOOKS = false
		print("[V14] desinstalando hooks")
		if type(getgenv().SOD_UNHOOK) == "function" then pcall(getgenv().SOD_UNHOOK) end
	end
end)

-- ================= utilitarios =================
local function nome(inst)
	if typeof(inst) ~= "Instance" then return tostring(inst) end
	local ok, n = pcall(function() return inst:GetFullName() end)
	return ok and n or "?"
end

local function chamador()
	if type(getcallingscript) ~= "function" then return "-" end
	local ok, s = pcall(getcallingscript)
	if ok and s then
		local ok2, n = pcall(function() return s:GetFullName() end)
		if ok2 then return n end
	end
	return "-"
end

-- serializa como literal Lua reexecutavel
local function lit(v, prof, vistos)
	prof = prof or 0
	if prof > 3 then return "nil" end
	local t = typeof(v)
	if t == "string" then
		if #v > 400 then return ("%q"):format(v:sub(1, 400)) end
		return ("%q"):format(v)
	elseif t == "number" or t == "boolean" then
		return tostring(v)
	elseif t == "nil" then
		return "nil"
	elseif t == "Vector3" then
		return ("Vector3.new(%s,%s,%s)"):format(v.X, v.Y, v.Z)
	elseif t == "Vector2" then
		return ("Vector2.new(%s,%s)"):format(v.X, v.Y)
	elseif t == "Color3" then
		return ("Color3.new(%s,%s,%s)"):format(v.R, v.G, v.B)
	elseif t == "CFrame" then
		return ("CFrame.new(%s)"):format(table.concat({ v:GetComponents() }, ","))
	elseif t == "UDim2" then
		return ("UDim2.new(%s,%s,%s,%s)"):format(v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset)
	elseif t == "EnumItem" then
		return tostring(v)
	elseif t == "Instance" then
		return ("game:FindFirstChild(%q, true)"):format(v.Name)
	elseif t == "table" then
		vistos = vistos or {}
		if vistos[v] then return "{}" end
		vistos[v] = true
		local p, n = {}, 0
		for k, val in next, v do
			n += 1
			if n > 24 then p[#p + 1] = "..."; break end
			p[#p + 1] = ("[%s]=%s"):format(lit(k, prof + 1, vistos), lit(val, prof + 1, vistos))
		end
		vistos[v] = nil
		return "{" .. table.concat(p, ",") .. "}"
	end
	return "nil"
end

-- ================= buffers =================
local bufCall, bufNovo = {}, {}
local nCall, nNovo = 0, 0
local ultimaChave, rep = nil, 0
local janela, contador, descartados = 0, {}, 0
local contagem = {}
local ultimaNova, repNova = nil, 0

local function fecharRun()
	if rep > 0 and nCall > 0 then
		bufCall[nCall] = bufCall[nCall] .. ("  (x%d)"):format(rep + 1)
	end
	rep, ultimaChave = 0, nil
end

local function flush()
	if not HAS_FS then return end
	fecharRun()
	if nCall > 0 then
		local p = table.concat(bufCall, "\n") .. "\n"
		bufCall, nCall = {}, 0
		pcall(appendfile, CALLS, p)
	end
	if repNova > 0 and nNovo > 0 then
		bufNovo[nNovo] = bufNovo[nNovo] .. ("  (x%d)"):format(repNova + 1)
		repNova = 0
	end
	if nNovo > 0 then
		local p = table.concat(bufNovo, "\n") .. "\n"
		bufNovo, nNovo = {}, 0
		pcall(appendfile, NOVOS, p)
	end
end

local function estourou(alvo)
	local s = math.floor(os.clock())
	if s ~= janela then janela, contador = s, {} end
	contador[alvo] = (contador[alvo] or 0) + 1
	if contador[alvo] > LIMITE_SEG then
		descartados += 1
		return true
	end
	return false
end

local function logar(dir, metodo, classe, alvo, quem, args)
	if not HAS_FS then return end
	contagem[alvo] = (contagem[alvo] or 0) + 1

	if dir == "S2C" then
		fecharRun()
	else
		local chave = metodo .. "\0" .. alvo .. "\0" .. (args or "")
		if chave == ultimaChave then
			rep += 1
			if rep >= 500 then flush() end
			return
		end
		fecharRun()
		ultimaChave = chave
		if dir == "C2S" and estourou(alvo) then return end
	end

	getgenv().SOD_SEQ += 1
	nCall += 1
	bufCall[nCall] = ("%06d\t%.3f\t%s\t%s\t%s\t%s\t%s\t%s"):format(
		getgenv().SOD_SEQ, os.clock(), dir, metodo, classe, alvo, quem, args or ""
	)
	if nCall >= FLUSH_EVERY then flush() end
end

local function logarNovo(linha)
	if not HAS_FS then return end
	if linha == ultimaNova then
		repNova += 1
		if repNova >= 200 then flush() end
		return
	end
	if repNova > 0 and nNovo > 0 then
		bufNovo[nNovo] = bufNovo[nNovo] .. ("  (x%d)"):format(repNova + 1)
		repNova = 0
	end
	ultimaNova = linha
	nNovo += 1
	bufNovo[nNovo] = ("%.3f\t%s\t%s"):format(os.clock(), chamador(), linha)
	if nNovo >= FLUSH_EVERY then flush() end
end

local flushLoop = task.spawn(function()
	while getgenv().SOD_HOOKS do
		task.wait(2)
		flush()
	end
	flush()
end)

-- ================= hooks =================
local EST = {
	mtGame = nil, origNamecall = nil,
	mtSinal = nil, origSinal = nil,
	origIndex = nil, origNew = nil,
	ativo = false,
}
local sigMap = setmetatable({}, { __mode = "k" })
local OUTBOUND = {
	RemoteEvent = true, UnreliableRemoteEvent = true, BindableEvent = true,
	RemoteFunction = true, BindableFunction = true,
}
local INTERESSE = {
	RemoteEvent = true, UnreliableRemoteEvent = true, BindableEvent = true,
	RemoteFunction = true, BindableFunction = true,
	LocalScript = true, ModuleScript = true, Script = true,
}

local function montarArgs(a, n)
	local p = {}
	for i = 2, n do p[#p + 1] = lit(a[i]) end
	return table.concat(p, ", ")
end

local function analisar(escopo, self, metodo, a, n)
	if escopo == "sinal" then
		local info = sigMap[self]
		if not info then return nil end
		if metodo ~= "Connect" and metodo ~= "Once" and metodo ~= "Wait" then return nil end
		return "S2C", metodo, "Signal", info.tipo .. " " .. nome(info.alvo), lit(a[2])
	end

	if self == HttpService then
		if metodo ~= "GetAsync" and metodo ~= "PostAsync" and metodo ~= "RequestAsync" then return nil end
		return "HTTP", metodo, "HttpService", "HttpService", montarArgs(a, n)
	end
	if self == TeleportService then
		if metodo ~= "Teleport" and metodo ~= "TeleportAsync"
			and metodo ~= "TeleportToPlaceInstance" then return nil end
		return "TELEPORT", metodo, "TeleportService", "TeleportService", montarArgs(a, n)
	end
	if self == MarketplaceService then
		if metodo ~= "PromptGamePassPurchase" and metodo ~= "PromptProductPurchase"
			and metodo ~= "PromptPurchase" then return nil end
		return "SHOP", metodo, "MarketplaceService", "MarketplaceService", montarArgs(a, n)
	end

	local cn = self.ClassName
	if not OUTBOUND[cn] then return nil end
	if metodo ~= "FireServer" and metodo ~= "InvokeServer"
		and metodo ~= "Fire" and metodo ~= "Invoke" then return nil end
	return "C2S", metodo, cn, nome(self), montarArgs(a, n)
end

local function despachar(original, escopo, ...)
	local a = pack(...)
	local n = a.n

	if not getgenv().SOD_HOOKS then return original(unpack(a, 1, n)) end

	local metodo = getnamecallmethod()
	if type(metodo) ~= "string" then return original(unpack(a, 1, n)) end

	local self = a[1]
	pcall(function()
		local dir, m, classe, alvo, args = analisar(escopo, self, metodo, a, n)
		if dir then logar(dir, m, classe, alvo, chamador(), args) end
	end)

	if metodo == "InvokeServer" or metodo == "Invoke" then
		local r = pack(original(unpack(a, 1, n)))
		pcall(function()
			local p = {}
			for i = 1, r.n do p[i] = lit(r[i]) end
			logar("RET", metodo, self.ClassName, nome(self), chamador(), table.concat(p, ", "))
		end)
		return unpack(r, 1, r.n)
	end

	return original(unpack(a, 1, n))
end

local function novoNamecall(original, escopo)
	local f = function(...) return despachar(original, escopo, ...) end
	if type(newcclosure) == "function" then
		local ok, c = pcall(newcclosure, f)
		if ok then return c end
	end
	return f
end

local function liberar(mt)
	if type(setreadonly) == "function" then pcall(setreadonly, mt, false) end
end
local function trancar(mt)
	if type(setreadonly) == "function" then pcall(setreadonly, mt, true) end
end

local connDesc = nil

local function instalar()
	if type(getrawmetatable) ~= "function" then
		warn("[V14] sem getrawmetatable; captura desligada")
		return
	end
	if EST.ativo then return end

	local mt = getrawmetatable(game)
	if not mt or type(mt.__namecall) ~= "function" then
		warn("[V14] metatable/__namecall indisponivel")
		return
	end

	liberar(mt)
	EST.mtGame = mt
	EST.origNamecall = mt.__namecall
	mt.__namecall = novoNamecall(EST.origNamecall, "instancia")

	if not FURTIVO and type(mt.__index) == "function" then
		EST.origIndex = mt.__index
		local oi = EST.origIndex
		local f = function(self, key)
			if type(key) ~= "string" or (key ~= "OnClientEvent" and key ~= "OnClientInvoke") then
				return oi(self, key)
			end
			local v = oi(self, key)
			local cn = self.ClassName
			if cn == "RemoteEvent" or cn == "RemoteFunction" then
				sigMap[v] = { alvo = self, tipo = key }
			end
			return v
		end
		if type(newcclosure) == "function" then
			local ok, c = pcall(newcclosure, f)
			mt.__index = ok and c or f
		else
			mt.__index = f
		end
	end
	trancar(mt)

	if not FURTIVO then
		local okS, sinal = pcall(function() return RunService.Heartbeat end)
		if okS and sinal then
			local okM, smt = pcall(getrawmetatable, sinal)
			if okM and smt and type(smt.__namecall) == "function" and smt ~= mt then
				liberar(smt)
				EST.mtSinal = smt
				EST.origSinal = smt.__namecall
				smt.__namecall = novoNamecall(EST.origSinal, "sinal")
				trancar(smt)
			end
		end

		if type(hookfunction) == "function" then
			local origNew
			local okN, o = pcall(hookfunction, Instance.new, function(classe, pai)
				local inst = origNew(classe, pai)
				pcall(function()
					local cn = tostring(classe)
					if INTERESSE[cn] then
						logarNovo(("NEW\t%s\t%s"):format(cn, nome(inst)))
					end
				end)
				return inst
			end)
			if okN then
				origNew = o
				EST.origNew = o
			end
		end
	end

	connDesc = game.DescendantAdded:Connect(function(inst)
		if not getgenv().SOD_HOOKS then return end
		local cn = inst.ClassName
		if INTERESSE[cn] then
			logarNovo(("ADD\t%s\t%s"):format(cn, nome(inst)))
		end
	end)

	EST.ativo = true
	print(("[V14] hooks ativos por %ds (F3 desinstala)"):format(HOOK_SECONDS))
	task.delay(HOOK_SECONDS, function()
		getgenv().SOD_HOOKS = false
		if type(getgenv().SOD_UNHOOK) == "function" then pcall(getgenv().SOD_UNHOOK) end
	end)
end

local function desinstalar()
	if not EST.ativo then
		getgenv().SOD_HOOKS = false
		return
	end
	EST.ativo = false
	getgenv().SOD_HOOKS = false

	if EST.mtGame then
		liberar(EST.mtGame)
		if EST.origNamecall then EST.mtGame.__namecall = EST.origNamecall end
		if EST.origIndex then EST.mtGame.__index = EST.origIndex end
		trancar(EST.mtGame)
	end
	if EST.mtSinal and EST.origSinal then
		liberar(EST.mtSinal)
		EST.mtSinal.__namecall = EST.origSinal
		trancar(EST.mtSinal)
	end
	if EST.origNew and type(hookfunction) == "function" then
		pcall(hookfunction, Instance.new, EST.origNew)
	end
	if connDesc then pcall(function() connDesc:Disconnect() end) end
	flush()
	print("[V14] hooks desinstalados")
end
getgenv().SOD_UNHOOK = desinstalar

-- ================= inventario =================
local function inventarioRemotos()
	if not HAS_FS then return end
	local linhas = { "# classe\tfullname" }
	local vistos, vistosNome, n = {}, {}, 0

	local function grava(inst)
		if typeof(inst) ~= "Instance" or vistos[inst] then return end
		vistos[inst] = true
		local cn = inst.ClassName
		if not OUTBOUND[cn] then return end
		local fn = nome(inst)
		if vistosNome[fn] then return end
		vistosNome[fn] = true
		n += 1
		linhas[#linhas + 1] = ("%s\t%s"):format(cn, fn)
	end

	local proc = 0
	for _, inst in ipairs(game:GetDescendants()) do
		if getgenv().SOD_ABORT then break end
		grava(inst)
		proc += 1
		if proc % 500 == 0 then task.wait() end
	end

	if type(getnilinstances) == "function" then
		local ok, l = pcall(getnilinstances)
		if ok and type(l) == "table" then
			for _, inst in ipairs(l) do grava(inst) end
		end
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		local pg = plr:FindFirstChildOfClass("PlayerGui")
		if pg then for _, inst in ipairs(pg:GetDescendants()) do grava(inst) end end
	end

	local okc, core = pcall(function() return game:GetService("CoreGui") end)
	if okc and core then
		for _, inst in ipairs(core:GetDescendants()) do grava(inst) end
	end

	pcall(writefile, REMOTES, table.concat(linhas, "\n") .. "\n")
	print(("[V14] remotos inventariados: %d"):format(n))
end

-- ================= arvore =================
local function arvore(raiz, prof, maxProf, out)
	if prof > maxProf or getgenv().SOD_ABORT then return end
	local ok, filhos = pcall(function() return raiz:GetChildren() end)
	if not ok then return end
	for _, f in ipairs(filhos) do
		if #out > 20000 then return end
		out[#out + 1] = ("%s%s [%s]"):format(string.rep("  ", prof), f.Name, f.ClassName)
		arvore(f, prof + 1, maxProf, out)
	end
end

local function despejarArvore()
	if not HAS_FS then return end
	local out = { ("# %s @ %s"):format(PLACE, STAMP) }
	for _, svc in ipairs({ game:GetService("ReplicatedStorage"), game:GetService("ReplicatedFirst") }) do
		out[#out + 1] = "== " .. svc.ClassName
		arvore(svc, 1, 4, out)
	end
	pcall(writefile, ARVORE, table.concat(out, "\n") .. "\n")
	print(("[V14] arvore: %d nos"):format(#out))
end

-- ================= lugar =================
local function salvarLugar()
	if type(saveinstance) ~= "function" then
		warn("[V14] saveinstance ausente")
		return nil
	end
	if not HAS_FS then return nil end

	local opts = {
		{
			Binary = true, CompressionMode = "zstd", ScriptTimeout = 25,
			DecompileWorkers = 4, MaxThreads = 4, CpuUsagePercent = 70,
			ScriptCache = true, SaveNilInstances = true, SaveNonCreatable = true,
			SavePlayerCharacters = true, SavePlayers = false,
			AvoidFileOverwrite = true, IgnoreNotArchivable = true, FilePath = RBXL,
		},
		{
			Binary = true, CompressionMode = "zstd", ScriptTimeout = 25,
			SaveNilInstances = true, SaveNonCreatable = true,
			IgnoreNotArchivable = true, FilePath = RBXL,
		},
		{ Binary = true, FilePath = RBXL },
	}

	if type(decompile) == "function" then
		for _, t in ipairs(opts) do
			t.Decompile = true
			t.DecompileTimeout = 120
		end
	end

	local formas = {
		function(base) return saveinstance(base) end,
		function(base, cam) return saveinstance(game, base, cam) end,
		function(base, cam) return saveinstance(cam, base) end,
		function(base, cam) return saveinstance(base, cam) end,
	}

	for i, base in ipairs(opts) do
		if getgenv().SOD_ABORT then break end
		if isfile(RBXL) then break end
		print(("[V14] tentativa %d"):format(i))

		for _, forma in ipairs(formas) do
			local ok, res = pcall(forma, base, RBXL)
			if ok then
				local alvo = (type(res) == "string" and isfile(res)) and res or RBXL
				if isfile(alvo) then
					print("[V14] lugar salvo: " .. alvo)
					return alvo
				end
			end
			if isfile(RBXL) then
				print("[V14] lugar salvo: " .. RBXL)
				return RBXL
			end
		end
		task.wait(0.5)
	end
	return nil
end

-- ================= fontes =================
local CFG = {
	DIR = "SOD/src/",
	INDEX = "SOD/src/_index.txt",
	FAILS = "SOD/src/_failures.txt",
	HASHES = "SOD/src/_hashes.txt",
	MAX = 4000,
	PAUSE = 0.02,
	BATCH_EVERY = 25,
	BATCH_PAUSE = 0.2,
	SKIP_CORE = true,
	MIN_BYTES = 160,
	DEDUPE = true,
}

local function hashde(s)
	local h = 2166136261
	for i = 1, #s do
		h = band(bxor(h, s:byte(i)), 0xFFFFFFFF)
		h = band(h * 33, 0xFFFFFFFF)
	end
	return ("%08x"):format(h)
end

local function normalizarBytecode(raw)
	if type(raw) == "string" and #raw > 0 then return raw end
	if type(raw) ~= "table" then return nil end
	local b = {}
	for i = 1, #raw do b[i] = string.char(raw[i] % 256) end
	local s = table.concat(b)
	if #s > 0 then return s end
	return nil
end

local function listar(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, l = pcall(fn, ...)
	if ok and type(l) == "table" then return l end
	local ok2, l2 = pcall(fn)
	if ok2 and type(l2) == "table" then return l2 end
	return nil
end

local function harvester()
	if not HAS_FS then return end

	pcall(makefolder, CFG.DIR)
	if not isfile(CFG.INDEX) then pcall(writefile, CFG.INDEX, "-- path\tfile\tbytes\torigem\n") end
	if not isfile(CFG.FAILS) then pcall(writefile, CFG.FAILS, "") end
	if not isfile(CFG.HASHES) then pcall(writefile, CFG.HASHES, "") end

	local hashes, dono = {}, {}
	local okH, txt = pcall(readfile, CFG.HASHES)
	if okH and type(txt) == "string" then
		for l in txt:gmatch("[^\n]+") do
			local h, f = l:match("^(%S+)\t(.+)$")
			if h then hashes[h] = true; dono[h] = f end
		end
	end

	local seen, cands, nomes = {}, {}, {}

	local function add(inst)
		if typeof(inst) ~= "Instance" then return end
		if not inst:IsA("LuaSourceContainer") then return end
		if seen[inst] then return end
		seen[inst] = true
		cands[#cands + 1] = inst
	end

	local lp = Players.LocalPlayer
	if lp then
		local ps = lp:FindFirstChild("PlayerScripts")
		if ps then for _, v in ipairs(ps:GetDescendants()) do add(v) end end
	end

	for _, l in ipairs({
		listar(getrunningscripts),
		listar(getloadedmodules, CFG.SKIP_CORE),
		listar(getscripts, CFG.SKIP_CORE),
		listar(getnilinstances),
	}) do
		if l then for _, v in ipairs(l) do add(v) end end
	end

	if #cands == 0 then
		local l = listar(getinstances)
		if l then
			local n = 0
			for _, v in ipairs(l) do
				add(v)
				n += 1
				if n % 500 == 0 then task.wait() end
			end
		end
	end

	if #cands == 0 then
		warn("[V14] nenhum script encontrado")
		return
	end

	local function sanitize(inst, i, hash)
		local full = inst:GetFullName():gsub("[^%w_%.%-]", "_")
		local cabeca = full:sub(1, 70)
		if #full > 70 then cabeca ..= "~" .. full:sub(-20) end
		return ("%04d_%s_%s.lua"):format(i, hash:sub(1, 8), cabeca)
	end

	local function fail(inst, msg)
		pcall(appendfile, CFG.FAILS, ("%s\t%s\n"):format(inst:GetFullName(), tostring(msg):sub(1, 200)))
	end

	local function process(inst, i)
		local full = inst:GetFullName()
		if nomes[full] then return "dup" end
		nomes[full] = true

		local hash
		if type(getscripthash) == "function" then
			local ok, h = pcall(getscripthash, inst)
			if ok and type(h) == "string" and #h > 0 then hash = h end
		end
		if CFG.DEDUPE and hash and hashes[hash] then
			pcall(appendfile, CFG.INDEX, ("%s\tdup\t0\tdup-of:%s\n"):format(full, dono[hash] or "?"))
			return "dup"
		end

		local src, origem
		local okS, s = pcall(function() return inst.Source end)
		if okS and type(s) == "string" and #s >= CFG.MIN_BYTES then
			src, origem = s, "source"
		end

		if not src then
			local bc
			if type(getscriptbytecode) == "function" then
				local okB, raw = pcall(getscriptbytecode, inst)
				if okB then bc = normalizarBytecode(raw) end
			end
			if not bc then fail(inst, "sem source e sem bytecode"); return "fail" end

			local okD, res
			if type(decompile) == "function" then
				okD, res = pcall(decompile, bc)
				if not okD or type(res) ~= "string" then okD, res = pcall(decompile, inst) end
			end
			if not okD or type(res) ~= "string" or #res < CFG.MIN_BYTES then
				fail(inst, res or "decompile ausente")
				return "fail"
			end
			src, origem = res, "decompile"
		end

		if not hash then hash = hashde(src) end
		if CFG.DEDUPE and hashes[hash] then
			pcall(appendfile, CFG.INDEX, ("%s\tdup\t0\tdup-of:%s\n"):format(full, dono[hash] or "?"))
			return "dup"
		end

		local file = CFG.DIR .. sanitize(inst, i, hash)
		if not pcall(writefile, file, "-- " .. full .. " [" .. origem .. "]\n" .. src) then
			fail(inst, "writefile falhou")
			return "fail"
		end

		hashes[hash] = true
		dono[hash] = file
		pcall(appendfile, CFG.HASHES, hash .. "\t" .. file .. "\n")
		pcall(appendfile, CFG.INDEX, ("%s\t%s\t%d\t%s\n"):format(full, file, #src, origem))
		return "ok"
	end

	local conhecidos = 0
	for _ in pairs(dono) do conhecidos += 1 end
	print(("[V14] %d candidatos | %d hashes conhecidos"):format(#cands, conhecidos))

	local salvos, falhas, dupes = 0, 0, 0
	for i, inst in ipairs(cands) do
		if getgenv().SOD_ABORT then break end
		if salvos >= CFG.MAX then
			pcall(appendfile, CFG.INDEX, ("# TRUNCADO em %d de %d candidatos\n"):format(i, #cands))
			print(("[V14] truncado em %d/%d"):format(i, #cands))
			break
		end
		local st = process(inst, i)
		if st == "ok" then salvos += 1
		elseif st == "dup" then dupes += 1
		else falhas += 1 end
		if i % 20 == 0 then
			print(("[V14] %d/%d · %d salvos · %d dupes · %d falhas"):format(i, #cands, salvos, dupes, falhas))
		end
		task.wait(CFG.PAUSE)
		if i % CFG.BATCH_EVERY == 0 then task.wait(CFG.BATCH_PAUSE) end
	end

	print(("[V14] fontes: %d salvos, %d dupes, %d falhas"):format(salvos, dupes, falhas))
end

-- ================= replay =================
local function gerarReplay()
	if not HAS_FS or not isfile(CALLS) then return end
	local ok, txt = pcall(readfile, CALLS)
	if not ok or type(txt) ~= "string" then return end

	local linhas = {
		"-- replay de " .. CALLS,
		"-- DELAY e ordem sao os originais; alvos ausentes sao pulados",
		"local DELAY = 0.15",
		"local function resolver(caminho)",
		"\tlocal atual = game",
		"\tfor seg in caminho:gmatch('[^%.]+') do",
		"\t\tatual = atual:FindFirstChild(seg)",
		"\t\tif not atual then return nil end",
		"\tend",
		"\treturn atual",
		"end",
		"",
	}

	local n = 0
	for linha in txt:gmatch("[^\n]+") do
		linha = linha:gsub("%s+%(x%d+%)$", "")
		local metodo, classe, alvo, args = linha:match(
			"^%d+\t[%d%.]+\tC2S\t(%a+)\t(%a+)\t([^\t]+)\t[^\t]*\t(.*)$"
		)
		if metodo and (classe == "RemoteEvent" or classe == "RemoteFunction") then
			local chamada = (classe == "RemoteEvent") and "FireServer" or "InvokeServer"
			n += 1
			linhas[#linhas + 1] = ("local t%d = resolver(%q)"):format(n, alvo)
			linhas[#linhas + 1] = ("if t%d then t%d:%s(%s) end"):format(n, n, chamada, args)
			linhas[#linhas + 1] = "task.wait(DELAY)"
		end
	end

	pcall(writefile, REPLAY, table.concat(linhas, "\n") .. "\n")
	print(("[V14] replay: %d chamadas"):format(n))
end

-- ================= execucao =================
instalar()
inventarioRemotos()
despejarArvore()

local rbxl = nil
if not getgenv().SOD_ABORT then rbxl = salvarLugar() end

if not getgenv().SOD_ABORT then
	print("[V14] colhendo fontes...")
	local ok, err = pcall(harvester)
	if not ok then warn("[V14] harvester estourou: " .. tostring(err)) end
end

desinstalar()
if stopConn then pcall(function() stopConn:Disconnect() end) end
if flushLoop then pcall(task.cancel, flushLoop) end
flush()

if not getgenv().SOD_ABORT then
	local ok, err = pcall(gerarReplay)
	if not ok then warn("[V14] replay falhou: " .. tostring(err)) end
end

local top = {}
for alvo, qtd in pairs(contagem) do top[#top + 1] = { alvo, qtd } end
table.sort(top, function(x, y) return x[2] > y[2] end)

print("")
print("[V14] ============ RESULTADO ============")
print("[V14] lugar: " .. tostring(rbxl))
print("[V14] fontes: " .. CFG.DIR)
print("[V14] remotos: " .. REMOTES)
print("[V14] chamadas: " .. CALLS)
print("[V14] replay: " .. REPLAY)
print("[V14] runtime: " .. NOVOS)
print("[V14] arvore: " .. ARVORE)
print("[V14] ambiente: " .. ENVFILE)
print(("[V14] descartados por limite: %d"):format(descartados))
print("[V14] top remotes:")
for i = 1, math.min(15, #top) do
	print(("[V14]   %5d  %s"):format(top[i][2], top[i][1]))
end
print("[V14] ====================================")