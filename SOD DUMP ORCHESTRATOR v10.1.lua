-- =====================================================
-- SOD DUMP ORCHESTRATOR v12
-- F2 = aborta | F3 = encerra os hooks e finaliza
-- =====================================================
local OUT = "SOD/"
local STAMP = os.date("%Y%m%d_%H%M%S")
local PLACE = tostring(game.PlaceId)
local RBXL = OUT .. "SOD_" .. PLACE .. "_" .. STAMP .. ".rbxl"
local REMOTES = OUT .. "_remotes.txt"
local CALLS = OUT .. "_remote_calls.txt"
local ENVFILE = OUT .. "_env.txt"
local HOOK_SECONDS = 120

local HAS_FS = type(writefile) == "function"
	and type(appendfile) == "function"
	and type(makefolder) == "function"
	and type(isfile) == "function"

if HAS_FS then pcall(makefolder, OUT) end

getgenv().SOD_ABORT = false
getgenv().SOD_HOOKS = true

local uis = game:GetService("UserInputService")
local stopConn = uis.InputBegan:Connect(function(i, gp)
	if gp then return end
	if i.KeyCode == Enum.KeyCode.F2 then
		getgenv().SOD_ABORT = true
		print("[V12] aborto pedido")
	elseif i.KeyCode == Enum.KeyCode.F3 then
		getgenv().SOD_HOOKS = false
		print("[V12] hooks encerrados")
	end
end)

do
	local caps = {
		"saveinstance", "decompile", "getscriptbytecode", "getscripthash",
		"getscripts", "getloadedmodules", "getrunningscripts", "getnilinstances",
		"getinstances", "hookmetamethod", "getrawmetatable", "setreadonly",
		"newcclosure", "getnamecallmethod", "getgenv", "gethui", "readfile",
		"writefile", "appendfile", "makefolder", "isfile",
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

	print(("[V12] ambiente: %s"):format(table.concat(linhas, " ")))

	if HAS_FS then
		pcall(writefile, ENVFILE, ("place\t%s\ntime\t%s\n"):format(PLACE, STAMP) .. table.concat(linhas, "\n") .. "\n")
	end
end

-- ================= FASE 0: inventario =================
local function listar(fn: any, ...): any
	if type(fn) ~= "function" then return nil end
	local ok, list = pcall(fn, ...)
	if ok and type(list) == "table" then return list end
	local ok2, list2 = pcall(fn)
	if ok2 and type(list2) == "table" then return list2 end
	return nil
end

local function inventarioRemotos()
	if not HAS_FS then return end
	pcall(writefile, REMOTES, "# classe\tfullname\n")

	local vistos, n = {}, 0

	local function grava(inst: any)
		if typeof(inst) ~= "Instance" then return end
		if vistos[inst] then return end
		vistos[inst] = true

		if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")
			or inst:IsA("UnreliableRemoteEvent") or inst:IsA("BindableEvent")
			or inst:IsA("BindableFunction") then
			pcall(appendfile, REMOTES, ("%s\t%s\n"):format(inst.ClassName, inst:GetFullName()))
			n += 1
		end
	end

	local processados = 0
	for _, inst in ipairs(game:GetDescendants()) do
		if getgenv().SOD_ABORT then break end
		grava(inst)
		processados += 1
		if processados % 500 == 0 then task.wait() end
	end

	-- remotos criados em runtime e depois soltos da árvore
	for _, inst in ipairs(listar(getnilinstances) or {}) do
		grava(inst)
	end

	-- GUI de outros jogadores e hui protegida
	for _, plr in ipairs(game:GetService("Players"):GetPlayers()) do
		local pg = plr:FindFirstChildOfClass("PlayerGui")
		if pg then
			for _, inst in ipairs(pg:GetDescendants()) do grava(inst) end
		end
	end

	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then
			for _, inst in ipairs(hui:GetDescendants()) do grava(inst) end
		end
	end

	print(("[V12] remotos inventariados: %d"):format(n))
end

-- ================= FASE 0b: hook de chamadas =================
local function hookRemotes()
	if not HAS_FS then return end

	if type(getrawmetatable) ~= "function" then
		warn("[V12] sem getrawmetatable; sem captura de argumentos")
		return
	end

	local mt: any = getrawmetatable(game)

	if not mt then
		warn("[V12] metatable indisponivel; sem captura")
		return
	end

	local original = mt.__namecall

	if type(original) ~= "function" then
		warn("[V12] __namecall ausente; sem captura")
		return
	end

	if type(setreadonly) == "function" then
		pcall(setreadonly, mt, false)
	end

	pcall(writefile, CALLS, "# metodo\talvo\targs\ttipos\n")

	local function tipoDe(v: any): string
		local t = typeof(v)

		if t == "table" then
			local campos = 0

			for _ in pairs(v) do
				campos += 1
				if campos > 32 then break end
			end

			return "table(" .. campos .. ")"
		end

		if t == "Instance" then
			return "Instance:" .. v.ClassName
		end

		return t
	end

	local function registrar(self: any, ...)
		if not getgenv().SOD_HOOKS then return end
		if typeof(self) ~= "Instance" then return end

		local metodo = "?"

		if type(getnamecallmethod) == "function" then
			local ok, m = pcall(getnamecallmethod)
			if ok and type(m) == "string" then metodo = m end
		end

		if metodo ~= "FireServer" and metodo ~= "InvokeServer" and metodo ~= "Fire" then
			return
		end

		local total = select("#", ...)
		local lista = {}

		for i = 1, total do
			lista[i] = tipoDe(select(i, ...))
		end

		pcall(appendfile, CALLS, ("%s\t%s\t%d\t%s\n"):format(
			metodo, self:GetFullName(), total, table.concat(lista, ",")
		))
	end

	local substituto = function(...)
		registrar(select(1, ...), select(2, ...))
		return original(...)
	end

	if type(newcclosure) == "function" then
		mt.__namecall = newcclosure(substituto)
	else
		mt.__namecall = substituto
	end

	if type(setreadonly) == "function" then
		pcall(setreadonly, mt, true)
	end

	print(("[V12] hooks ativos por %ds (F3 encerra)"):format(HOOK_SECONDS))

	task.delay(HOOK_SECONDS, function()
		getgenv().SOD_HOOKS = false
	end)
end

-- ================= FASE 1: lugar =================
local function salvarLugar()
	if type(saveinstance) ~= "function" then
		warn("[V12] saveinstance ausente; pulando .rbxl")
		return nil
	end
	if not HAS_FS then return nil end

	local tentativas = {
		{
			Binary = true, CompressionMode = "zstd", ScriptTimeout = 8,
			DecompileWorkers = 4, MaxThreads = 4, CpuUsagePercent = 70,
			ScriptCache = true, SaveNilInstances = true,
			SavePlayerCharacters = true, SavePlayers = false,
			AvoidFileOverwrite = true, FilePath = RBXL,
		},
		{
			Binary = true, CompressionMode = "zstd", ScriptTimeout = 8,
			SaveNilInstances = true, SaveNonCreatable = true,
			IgnoreNotArchivable = true, FilePath = RBXL,
		},
		{ Binary = true, FilePath = RBXL },
	}

	if type(decompile) ~= "function" then
		for _, t in ipairs(tentativas) do
			t.Decompile = true
			t.DecompileTimeout = 90
		end
	end

	for i, base in ipairs(tentativas) do
		print(("[V12] tentativa %d de saveinstance"):format(i))
		local ok, res = pcall(saveinstance :: any, game, base, RBXL)

		if ok then
			local alvo = (type(res) == "string" and res) or RBXL
			if isfile(alvo) then
				print("[V12] lugar salvo: " .. alvo)
				return alvo
			end
		else
			warn(("[V12] tentativa %d falhou: %s"):format(i, tostring(res):sub(1, 160)))
		end

		if getgenv().SOD_ABORT then break end
	end

	return nil
end

-- ================= FASE 2: fontes =================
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
	MIN_BYTES = 64,
	DEDUPE = true,
}

local function hashdeConteudo(s: string): string
	local h = 2166136261
	for i = 1, #s do
		h = bit32.bxor(h, s:byte(i))
		h = bit32.band(h * 33, 0xFFFFFFFF)
	end
	return ("%08x"):format(h)
end

-- alguns executores devolvem tabela de bytes em vez de string
local function normalizarBytecode(raw: any): string?
	if type(raw) == "string" and #raw > 0 then return raw end
	if type(raw) ~= "table" then return nil end
	local buf = {}
	for i = 1, #raw do buf[i] = string.char(raw[i] % 256) end
	local s = table.concat(buf)
	if #s > 0 then return s end
	return nil
end

local function harvester()
	if not HAS_FS then return end

	pcall(makefolder, CFG.DIR)
	if not isfile(CFG.INDEX) then pcall(writefile, CFG.INDEX, "-- path\tfile\tbytes\torigem\n") end
	if not isfile(CFG.FAILS) then pcall(writefile, CFG.FAILS, "") end
	if not isfile(CFG.HASHES) then pcall(writefile, CFG.HASHES, "") end

	local appendOk = true
	local function append(path: string, data: string)
		local ok = pcall(appendfile, path, data)
		if not ok and appendOk then
			appendOk = false
			warn("[V12] appendfile falhou — indice incompleto")
		end
		return ok
	end

	local hashes, dono = {}, {}
	do
		local ok, txt = pcall(readfile, CFG.HASHES)
		if ok and type(txt) == "string" then
			for l in txt:gmatch("[^\n]+") do
				local h, f = l:match("^(%S+)\t(.+)$")
				if h then hashes[h] = true dono[h] = f end
			end
		end
	end

	local seen, cands, nomes = {}, {}, {}
	local function add(inst: any)
		if typeof(inst) ~= "Instance" then return end
		if not inst:IsA("LuaSourceContainer") then return end
		if seen[inst] then return end
		seen[inst] = true
		cands[#cands + 1] = inst
	end

	for _, list in ipairs({
		listar(getrunningscripts),
		listar(getloadedmodules, CFG.SKIP_CORE),
		listar(getscripts, CFG.SKIP_CORE),
		listar(getnilinstances),
	}) do
		if list then
			for _, v in ipairs(list) do add(v) end
		end
	end

	if #cands == 0 then
		local list = listar(getinstances)
		if list then
			local n = 0
			for _, v in ipairs(list) do
				add(v)
				n += 1
				if n % 500 == 0 then task.wait() end
			end
		end
	end

	if #cands == 0 then
		warn("[V12] nenhum script encontrado — executor sem getscripts/getinstances?")
		return
	end

	local function sanitize(inst: any, i: number, hash: string): string
		local full = inst:GetFullName():gsub("[^%w_%.%-]", "_")
		local cabeca = full:sub(1, 70)
		if #full > 70 then cabeca ..= "~" .. full:sub(-20) end
		return ("%04d_%s_%s.lua"):format(i, hash:sub(1, 8), cabeca)
	end

	local function fail(inst: any, msg: any)
		append(CFG.FAILS, ("%s\t%s\n"):format(inst:GetFullName(), tostring(msg):sub(1, 200)))
	end

	local function process(inst: any, i: number): string
		local full = inst:GetFullName()

		if nomes[full] then return "dup" end
		nomes[full] = true

		local hash
		if type(getscripthash) == "function" then
			local ok, h = pcall(getscripthash, inst)
			if ok and type(h) == "string" and #h > 0 then hash = h end
		end

		if CFG.DEDUPE and hash and hashes[hash] then
			append(CFG.INDEX, ("%s\tdup\t0\tdup-of:%s\n"):format(full, dono[hash] or "?"))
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

			if not bc then
				fail(inst, "sem source e sem bytecode")
				return "fail"
			end

			local okD, res
			if type(decompile) == "function" then
				okD, res = pcall(decompile, bc)
				if not okD or type(res) ~= "string" then
					okD, res = pcall(decompile, inst)
				end
			end

			if not okD or type(res) ~= "string" or #res < CFG.MIN_BYTES then
				fail(inst, res or "decompile ausente")
				return "fail"
			end

			src, origem = res, "decompile"
		end

		if not hash then hash = hashdeConteudo(src) end

		if CFG.DEDUPE and hashes[hash] then
			append(CFG.INDEX, ("%s\tdup\t0\tdup-of:%s\n"):format(full, dono[hash] or "?"))
			return "dup"
		end

		local file = CFG.DIR .. sanitize(inst, i, hash)
		if not pcall(writefile, file, "-- " .. full .. " [" .. origem .. "]\n" .. src) then
			fail(inst, "writefile falhou")
			return "fail"
		end

		hashes[hash] = true
		dono[hash] = file
		append(CFG.HASHES, hash .. "\t" .. file .. "\n")
		append(CFG.INDEX, ("%s\t%s\t%d\t%s\n"):format(full, file, #src, origem))
		return "ok"
	end

	local conhecidos = 0
	for _ in pairs(dono) do conhecidos += 1 end
	print(("[V12] %d candidatos | %d hashes ja conhecidos"):format(#cands, conhecidos))

	local saved, fails, dupes = 0, 0, 0
	for i, inst in ipairs(cands) do
		if getgenv().SOD_ABORT then break end
		if saved >= CFG.MAX then break end

		local st = process(inst, i)
		if st == "ok" then saved += 1
		elseif st == "dup" then dupes += 1
		else fails += 1 end

		if i % 20 == 0 then
			print(("[V12] %d/%d · %d salvos · %d dupes · %d falhas"):format(i, #cands, saved, dupes, fails))
		end

		task.wait(CFG.PAUSE)
		if i % CFG.BATCH_EVERY == 0 then task.wait(CFG.BATCH_PAUSE) end
	end

	print(("[V12] fontes: %d salvos, %d dupes, %d falhas"):format(saved, dupes, fails))
end

-- ================= EXECUCAO =================
inventarioRemotos()
hookRemotes()
local rbxl = salvarLugar()

if not getgenv().SOD_ABORT then
	print("[V12] colhendo fontes...")
	local ok, err = pcall(harvester)
	if not ok then warn("[V12] harvester estourou: " .. tostring(err)) end
end

if stopConn then pcall(function() stopConn:Disconnect() end) end

print("")
print("[V12] ============ RESULTADO ============")
print("[V12] lugar: " .. tostring(rbxl))
print("[V12] fontes: " .. CFG.DIR)
print("[V12] indice: " .. CFG.INDEX)
print("[V12] remotos: " .. REMOTES)
print("[V12] chamadas: " .. CALLS)
print("[V12] ambiente: " .. ENVFILE)
print("[V12] ====================================")