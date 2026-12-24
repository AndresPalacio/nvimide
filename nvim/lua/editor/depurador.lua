-- Depurador de Go. Habla con `dlv dap` por el protocolo DAP (JSON sobre TCP).
local M = {}
local ns_pausas = vim.api.nvim_create_namespace("depurador-pausas")
local ns_linea = vim.api.nvim_create_namespace("depurador-linea")
local ns_panel = vim.api.nvim_create_namespace("depurador-panel")

local ns_valores = vim.api.nvim_create_namespace("depurador-valores")

-- ruta en minúsculas -> { ruta, lineas = { [n] = true o condición }, ids = marca -> valor }
M.pausas = {}
local s -- sesión en curso
M.tiempo_inicio = 60000

function M.activo()
	return s ~= nil
end
function M.sesion()
	return s
end

local function aviso(msg, nivel)
	vim.notify(msg, nivel or vim.log.levels.WARN)
end

-- Pausas -------------------------------------------------------------------

local function ruta_de(buf)
	local n = vim.api.nvim_buf_get_name(buf)
	return n ~= "" and vim.fs.normalize(n) or nil
end

--- Las marcas se mueven al editar: se releen antes de usarlas.
local function sincronizar(buf)
	local ruta = ruta_de(buf)
	local p = ruta and M.pausas[ruta:lower()]
	if p and vim.api.nvim_buf_is_loaded(buf) then
		p.lineas = {}
		for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns_pausas, 0, -1, {})) do
			p.lineas[m[2] + 1] = p.ids and p.ids[m[1]] or true
		end
	end
	return p
end

local function pintar_pausas(buf)
	vim.api.nvim_buf_clear_namespace(buf, ns_pausas, 0, -1)
	local ruta = ruta_de(buf)
	local p = ruta and M.pausas[ruta:lower()]
	if p then
		p.ids = {}
	end
	for l, valor in pairs(p and p.lineas or {}) do
		if l <= vim.api.nvim_buf_line_count(buf) then
			local id = vim.api.nvim_buf_set_extmark(buf, ns_pausas, l - 1, 0, { sign_text = valor == true and "●" or "◆", sign_hl_group = "DiagnosticError", priority = 50 })
			p.ids[id] = valor
		end
	end
end

local pedir

local function enviar_pausas(p)
	local lista = {}
	for l, valor in pairs(p.lineas) do
		lista[#lista + 1] = { line = l, condition = valor ~= true and valor or nil }
	end
	table.sort(lista, function(a, b) return a.line < b.line end)
	pedir("setBreakpoints", {
		source = { path = vim.fn.has("win32") == 1 and p.ruta:gsub("/", "\\") or p.ruta },
		breakpoints = lista,
	}, function(r)
		for _, b in ipairs(r.breakpoints or {}) do
			if not b.verified then
				aviso("Pausa no válida: " .. (b.message or "esa línea no tiene código"))
			end
		end
	end)
end

--- Pone o quita una pausa. Con condición, la pone o la cambia.
function M.pausa(buf, linea, condicion)
	if not buf then
		require("editor.zona").enfocar()
		buf, linea = vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1]
	end
	local ruta = ruta_de(buf)
	if vim.bo[buf].filetype ~= "go" or not ruta then
		return aviso("Las pausas se ponen en archivos de Go")
	end
	local p = sincronizar(buf) or { ruta = ruta, lineas = {} }
	M.pausas[ruta:lower()] = p
	if condicion then
		p.lineas[linea] = condicion
	else
		p.lineas[linea] = not p.lineas[linea] or nil
	end
	pintar_pausas(buf)
	if s and s.listo then
		enviar_pausas(p)
	end
end

--- Pide una condición: la pausa solo se activa cuando se cumple.
function M.pausa_condicion()
	require("editor.zona").enfocar()
	local buf, linea = vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1]
	if vim.bo[buf].filetype ~= "go" then
		return aviso("Las pausas se ponen en archivos de Go")
	end
	local p = sincronizar(buf)
	local antes = p and p.lineas[linea]
	vim.ui.input({ prompt = "Parar solo si (por ejemplo i == 3): ", default = type(antes) == "string" and antes or "" }, function(c)
		c = vim.trim(c or "")
		if c ~= "" then
			M.pausa(buf, linea, c)
		end
	end)
end

-- Protocolo ----------------------------------------------------------------

--- Separa los mensajes completos de lo recibido. Devuelve mensajes y resto.
function M.separar(datos)
	local r = {}
	while true do
		local _, fin = datos:find("\r\n\r\n", 1, true)
		local largo = fin and tonumber(datos:sub(1, fin):match("Content%-Length: *(%d+)"))
		if not largo or #datos < fin + largo then
			return r, datos
		end
		r[#r + 1] = vim.json.decode(datos:sub(fin + 1, fin + largo), { luanil = { object = true, array = true } })
		datos = datos:sub(fin + largo + 1)
	end
end

function pedir(comando, args, cb)
	if not s or not s.tcp then
		return
	end
	s.seq = s.seq + 1
	s.esperan[s.seq] = { cb = cb, comando = comando }
	local cuerpo = vim.json.encode({ seq = s.seq, type = "request", command = comando, arguments = args or vim.empty_dict() })
	s.tcp:write(("Content-Length: %d\r\n\r\n%s"):format(#cuerpo, cuerpo))
end

-- Panel --------------------------------------------------------------------

local function escribir_salida(texto)
	if not s or not vim.api.nvim_buf_is_valid(s.buf_salida) then
		return
	end
	local buf = s.buf_salida
	local nuevas = vim.split(texto:gsub("\r", ""), "\n", { plain = true })
	local ultima = vim.api.nvim_buf_get_lines(buf, -2, -1, false)[1] or ""
	nuevas[1] = ultima .. nuevas[1]
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, -2, -1, false, nuevas)
	vim.bo[buf].modifiable = false
	for _, w in ipairs(vim.fn.win_findbuf(buf)) do
		vim.api.nvim_win_set_cursor(w, { vim.api.nvim_buf_line_count(buf), 0 })
	end
end

local function dibujar()
	if not s or not vim.api.nvim_buf_is_valid(s.buf_datos) then
		return
	end
	local textos, items, marcas = {}, {}, {}
	local function poner(t, item, grupo)
		textos[#textos + 1] = (t:gsub("[\r\n%z]", " "))
		items[#textos], marcas[#textos] = item, grupo
	end
	if not s.hilo then
		poner(" " .. s.fase, nil, "VisorTenue")
	else
		local function variables(lista, nivel, clave)
			for _, v in ipairs(lista or {}) do
				local k = clave .. "/" .. v.name
				local hijos = v.variablesReference > 0
				local flecha = hijos and (s.abiertas[k] and "▾ " or "▸ ") or "  "
				poner((" %s%s%s = %s"):format(("  "):rep(nivel), flecha, v.name, v.value), hijos and { ref = v.variablesReference, clave = k } or nil)
				if hijos and s.abiertas[k] then
					variables(s.hijos[v.variablesReference], nivel + 1, k)
				end
			end
		end
		for _, a in ipairs(s.ambitos or {}) do
			poner(" " .. (({ Locals = "VARIABLES", Arguments = "ARGUMENTOS" })[a.name] or a.name:upper()), nil, "VisorTitulo")
			variables(s.hijos[a.variablesReference], 0, a.name)
		end
		poner(" LLAMADAS", nil, "VisorTitulo")
		for i, m in ipairs(s.pila or {}) do
			local donde = m.source and ("  %s:%d"):format(vim.fs.basename(vim.fs.normalize(m.source.path or "?")), m.line) or ""
			poner((" %s%s%s"):format(m.id == s.marco and "▶ " or "  ", m.name, donde), { marco = i }, m.id == s.marco and "Function" or nil)
		end
		if #(s.hilos or {}) > 1 then
			poner(" GOROUTINES", nil, "VisorTitulo")
			for _, h in ipairs(s.hilos) do
				poner((" %s%s"):format(h.id == s.hilo and "▶ " or "  ", h.name:gsub("^%*%s*", "")), { hilo = h.id }, h.id == s.hilo and "Function" or nil)
			end
		end
	end
	s.items = items
	vim.bo[s.buf_datos].modifiable = true
	vim.api.nvim_buf_set_lines(s.buf_datos, 0, -1, false, textos)
	vim.bo[s.buf_datos].modifiable = false
	vim.api.nvim_buf_clear_namespace(s.buf_datos, ns_panel, 0, -1)
	for i, g in pairs(marcas) do
		vim.api.nvim_buf_set_extmark(s.buf_datos, ns_panel, i - 1, 0, { end_col = #textos[i], hl_group = g })
	end
	vim.cmd.redrawstatus()
end

local function limpiar_linea()
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		vim.api.nvim_buf_clear_namespace(b, ns_linea, 0, -1)
		vim.api.nvim_buf_clear_namespace(b, ns_valores, 0, -1)
	end
end

--- Escribe el valor de cada variable junto a la última línea que la menciona.
local function mostrar_valores()
	local d = s and s.donde
	if not d or not vim.api.nvim_buf_is_loaded(d.buf) then
		return
	end
	vim.api.nvim_buf_clear_namespace(d.buf, ns_valores, 0, -1)
	local lineas = vim.api.nvim_buf_get_lines(d.buf, 0, d.linea, false)
	local inicio = d.linea
	while inicio > 1 and not (lineas[inicio] or ""):match("^func") do
		inicio = inicio - 1
	end
	local por = {}
	for _, a in ipairs(s.ambitos or {}) do
		for _, v in ipairs(s.hijos[a.variablesReference] or {}) do
			if v.name:match("^[%a_][%w_]*$") then
				for l = #lineas, inicio, -1 do
					if lineas[l]:find("%f[%w_]" .. v.name .. "%f[^%w_]") then
						por[l] = por[l] or {}
						table.insert(por[l], v.name .. " = " .. vim.fn.strcharpart(v.value, 0, 60))
						break
					end
				end
			end
		end
	end
	for l, t in pairs(por) do
		vim.api.nvim_buf_set_extmark(d.buf, ns_valores, l - 1, 0, { virt_text = { { "  " .. table.concat(t, "   "), "DepuradorValor" } }, virt_text_pos = "eol" })
	end
end

local function pedir_hijos(ref, cb)
	pedir("variables", { variablesReference = ref }, function(r)
		s.hijos[ref] = r.variables or {}
		dibujar()
		mostrar_valores()
		if cb then
			cb()
		end
	end)
end

--- Muestra una llamada de la pila: su código y sus variables.
local function ver_marco(i)
	local m = s.pila[i]
	if not m then
		return dibujar()
	end
	s.marco, s.donde = m.id, nil
	limpiar_linea()
	if m.source and m.source.path and vim.uv.fs_stat(m.source.path) then
		local ruta = vim.fs.normalize(m.source.path)
		local w = require("editor.zona").enfocar()
		if (ruta_de(vim.api.nvim_win_get_buf(w)) or ""):lower() ~= ruta:lower() then
			require("editor.abrir")(ruta)
		end
		local buf = vim.api.nvim_get_current_buf()
		local l = math.min(m.line, vim.api.nvim_buf_line_count(buf))
		s.donde = { buf = buf, linea = l }
		vim.api.nvim_win_set_cursor(0, { l, 0 })
		vim.cmd("normal! zz^")
		vim.api.nvim_buf_set_extmark(buf, ns_linea, l - 1, 0, {
			sign_text = "▶", sign_hl_group = "DiagnosticWarn", line_hl_group = "DepuradorLinea", priority = 60,
		})
	end
	pedir("scopes", { frameId = m.id }, function(r)
		s.ambitos, s.hijos = r.scopes or {}, {}
		for _, a in ipairs(s.ambitos) do
			pedir_hijos(a.variablesReference)
		end
		dibujar()
	end)
end

local function cargar_pila()
	pedir("stackTrace", { threadId = s.hilo, startFrame = 0, levels = 30 }, function(r)
		s.pila = r.stackFrames or {}
		-- Tras un panic, los primeros marcos son del runtime de Go.
		local i = 1
		for j, m in ipairs(s.pila) do
			if not vim.startswith(m.name or "", "runtime.") then
				i = j
				break
			end
		end
		ver_marco(i)
	end)
end

local function activar_item()
	local it = s and s.items and s.items[vim.api.nvim_win_get_cursor(0)[1]]
	if not it then
		return
	elseif it.marco then
		return ver_marco(it.marco)
	elseif it.hilo then
		s.hilo = it.hilo
		return cargar_pila()
	end
	s.abiertas[it.clave] = not s.abiertas[it.clave] or nil
	if s.abiertas[it.clave] and not s.hijos[it.ref] then
		return pedir_hijos(it.ref)
	end
	dibujar()
end

local function abrir_panel()
	local function buffer(nombre)
		local b = vim.api.nvim_create_buf(false, true)
		vim.bo[b].bufhidden, vim.bo[b].modifiable, vim.bo[b].filetype = "wipe", false, nombre
		vim.keymap.set("n", "q", M.parar, { buffer = b, nowait = true })
		return b
	end
	s.buf_datos, s.buf_salida = buffer("depurador"), buffer("depurador-salida")
	local antes = vim.api.nvim_get_current_win()
	local a = vim.api.nvim_open_win(s.buf_datos, false, { split = "below", win = -1, height = 14 })
	local b = vim.api.nvim_open_win(s.buf_salida, false, { split = "right", win = a })
	s.ventanas = { a, b }
	for i, w in ipairs(s.ventanas) do
		vim.w[w].auxiliar = true
		for k, v in pairs({
			number = false, relativenumber = false, signcolumn = "no", wrap = i == 2, winfixheight = true, winfixbuf = true,
			statuscolumn = "", winbar = i == 1 and " Variables" or " Salida del programa",
		}) do
			vim.wo[w][0][k] = v
		end
	end
	for _, t in ipairs({ "<CR>", "<LeftRelease>" }) do
		vim.keymap.set("n", t, activar_item, { buffer = s.buf_datos, nowait = true, silent = true })
	end
	for n = 2, 4 do
		vim.keymap.set("n", ("<%d-LeftMouse>"):format(n), function() end, { buffer = s.buf_datos })
		vim.keymap.set("n", ("<%d-LeftRelease>"):format(n), function() end, { buffer = s.buf_datos })
	end
	require("editor.lateral").recolocar()
	vim.api.nvim_set_current_win(antes)
end

-- Sesión -------------------------------------------------------------------

--- Cierra la sesión. El panel queda abierto para leer la salida.
local function terminar(motivo)
	local v = s
	if not v then
		return
	end
	if motivo then
		s.hilo, s.fase = nil, motivo
		dibujar()
	end
	s = nil
	limpiar_linea()
	if v.tcp and not v.tcp:is_closing() then
		v.tcp:close()
	end
	if v.reloj and not v.reloj:is_closing() then
		v.reloj:close()
	end
	vim.defer_fn(function()
		if v.trabajo then
			pcall(vim.fn.jobstop, v.trabajo)
		end
		if v.exe then
			vim.defer_fn(function() os.remove(v.exe) end, 500)
		end
	end, 300)
	M.anterior = v
	vim.cmd.redrawstatus()
end

local function cerrar_panel(v)
	for _, w in ipairs(v and v.ventanas or {}) do
		if vim.api.nvim_win_is_valid(w) then
			pcall(vim.api.nvim_win_close, w, true)
		end
	end
end

local eventos = {
	initialized = function()
		for _, b in ipairs(vim.api.nvim_list_bufs()) do
			sincronizar(b)
		end
		for _, p in pairs(M.pausas) do
			if next(p.lineas) then
				enviar_pausas(p)
			end
		end
		s.listo = true
		s.fase = "Corriendo..."
		pedir("configurationDone")
		dibujar()
	end,
	stopped = function(c)
		s.hilo = c.threadId or s.hilo or 1
		if c.reason == "exception" then
			escribir_salida("\n" .. (c.text or c.description or "El programa falló") .. "\n")
		end
		s.hilos = nil
		cargar_pila()
		pedir("threads", nil, function(r)
			s.hilos = vim.tbl_filter(function(h) return not h.name:find("runtime.goexit", 1, true) end, r.threads or {})
			dibujar()
		end)
	end,
	continued = function()
		s.hilo, s.fase = nil, "Corriendo..."
		limpiar_linea()
		dibujar()
	end,
	output = function(c)
		escribir_salida(c.output or "")
	end,
	terminated = function()
		terminar("Terminado. F5 lo vuelve a iniciar, q cierra este panel")
	end,
}

local function recibir(m)
	if m.type == "event" then
		if eventos[m.event] then
			eventos[m.event](m.body or {})
		end
	elseif m.type == "response" then
		local espera = s.esperan[m.request_seq]
		s.esperan[m.request_seq] = nil
		if not espera then
			return
		elseif m.success then
			if espera.cb then
				espera.cb(m.body or {})
			end
			return
		end
		local err = m.body and m.body.error and m.body.error.format or m.message or "error"
		if espera.comando == "launch" then
			escribir_salida("\n" .. err .. "\n")
			terminar("No se pudo iniciar: mira la salida")
			aviso("No se pudo iniciar el programa. Mira la salida", vim.log.levels.ERROR)
		elseif espera.comando ~= "disconnect" then
			aviso(err)
		end
	end
end

local function conectar(puerto, lanzar)
	local mia = s
	s.tcp = assert(vim.uv.new_tcp())
	s.tcp:connect("127.0.0.1", puerto, vim.schedule_wrap(function(err)
		if s ~= mia then
			return
		elseif err then
			return terminar("No se pudo conectar con el depurador: " .. err)
		end
		local resto = ""
		s.tcp:read_start(vim.schedule_wrap(function(e, datos)
			if s ~= mia then
				return
			elseif e or not datos then
				return terminar("Terminado")
			end
			local mensajes
			mensajes, resto = M.separar(resto .. datos)
			for _, m in ipairs(mensajes) do
				if s == mia then
					recibir(m)
				end
			end
		end))
		pedir("initialize", { adapterID = "go", clientID = "nvim-go", linesStartAt1 = true, columnsStartAt1 = true, pathFormat = "path" }, function()
			pedir("launch", lanzar)
		end)
	end))
end

---@param modo "debug"|"test"
---@param args? string[]
function M.iniciar(dir, modo, args)
	if s then
		return aviso("Ya hay un programa depurándose: F6 lo termina")
	elseif vim.fn.executable("dlv") == 0 then
		return aviso("Falta el depurador: go install github.com/go-delve/delve/cmd/dlv@latest", vim.log.levels.ERROR)
	end
	args = args or modo == "debug" and require("editor.go").argumentos() or {}
	cerrar_panel(M.anterior)
	require("editor.terminal").cerrar_salida()
	local exe = vim.fs.normalize(vim.fn.tempname()) .. (vim.fn.has("win32") == 1 and ".exe" or "")
	s = { seq = 0, esperan = {}, hijos = {}, abiertas = {}, fase = "Compilando...", exe = exe }
	abrir_panel()
	dibujar()
	local mia, visto = s, ""
	local function salida(_, datos)
		if s ~= mia then
			return
		end
		visto = visto .. table.concat(datos, "\n")
		local puerto = not s.tcp and visto:match("listening at: [^\n]-:(%d+)%s")
		if puerto then
			conectar(tonumber(puerto), {
				mode = modo, program = dir, output = exe, cwd = dir, stopOnEntry = false, outputMode = "remote",
				args = args, hideSystemGoroutines = true,
			})
		end
	end
	s.trabajo = vim.fn.jobstart({ "dlv", "dap", "--listen=127.0.0.1:0" }, {
		cwd = dir, on_stdout = salida, on_stderr = salida,
		on_exit = function()
			if s == mia then
				terminar("El depurador se cerró")
			end
		end,
	})
	s.reloj = assert(vim.uv.new_timer())
	s.reloj:start(M.tiempo_inicio, 0, vim.schedule_wrap(function()
		if s == mia and not s.listo then
			terminar("El programa tardó demasiado en compilar")
		end
	end))
end

--- F5: empieza a depurar o, si está en pausa, sigue.
function M.seguir()
	if s then
		if s.hilo then
			pedir("continue", { threadId = s.hilo })
			eventos.continued()
		end
		return
	end
	require("editor.zona").enfocar()
	vim.cmd("silent! wall")
	local archivo = require("editor.zona").archivo()
	if archivo and archivo:match("_test%.go$") then
		return M.iniciar(vim.fs.dirname(archivo), "test")
	end
	require("editor.go").principal(function(dir) M.iniciar(dir, "debug") end)
end

---@param cual "next"|"stepIn"|"stepOut"
function M.paso(cual)
	if s and s.hilo then
		local hilo = s.hilo
		pedir(cual, { threadId = hilo })
	else
		aviso(s and "El programa no está en pausa" or "Pon una pausa con F9 y empieza con F5")
	end
end

function M.evaluar()
	if not s or not s.marco or not s.hilo then
		return aviso("El programa no está en pausa")
	end
	vim.ui.input({ prompt = "Ver valor de: ", default = vim.fn.expand("<cword>") }, function(x)
		if x and vim.trim(x) ~= "" then
			pedir("evaluate", { expression = vim.trim(x), frameId = s.marco, context = "repl" }, function(r)
				escribir_salida(("%s = %s\n"):format(vim.trim(x), r.result or ""))
			end)
		end
	end)
end

--- Termina el programa y cierra el panel.
function M.parar()
	local v = s
	if v then
		pedir("disconnect", { terminateDebuggee = true })
		s.fase = "Terminando..."
		vim.defer_fn(function()
			if s == v then
				terminar("Terminado")
			end
			cerrar_panel(v)
		end, 300)
	else
		cerrar_panel(M.anterior)
	end
end

function _G.EditorPausa(_, _, boton)
	local m = vim.fn.getmousepos()
	if boton == "l" and m.line > 0 then
		M.pausa(vim.api.nvim_win_get_buf(m.winid), m.line)
	end
end

function M.setup()
	vim.api.nvim_create_autocmd("BufWinEnter", {
		pattern = "*.go",
		callback = function(ev)
			if vim.bo[ev.buf].buftype == "" then
				pintar_pausas(ev.buf)
				-- Clic en el número de línea: poner o quitar pausa.
				vim.wo[0][0].statuscolumn = "%@v:lua.EditorMargen@%s%T%@v:lua.EditorPausa@%=%l %T"
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufUnload", { pattern = "*.go", callback = function(ev) sincronizar(ev.buf) end })
	vim.api.nvim_create_autocmd("VimLeavePre", {
		callback = function()
			if s and s.tcp then
				pedir("disconnect", { terminateDebuggee = true })
				vim.wait(300)
			end
			if s and s.trabajo then
				pcall(vim.fn.jobstop, s.trabajo)
			end
		end,
	})
end

return M
