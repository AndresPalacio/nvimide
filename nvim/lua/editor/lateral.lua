-- Carpetas del proyecto, fijas a la izquierda mientras se edita.
local M = {}
local iconos = require("editor.iconos")
local ns = vim.api.nvim_create_namespace("lateral")
local ANCHO = 32
local e = { abiertas = {}, lineas = {}, cambios = {}, turno = 0 }
M.estado = e

local function ventana()
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if e.buf and vim.api.nvim_win_get_buf(w) == e.buf then
			return w
		end
	end
end
M.ventana = ventana

local function hijos(dir)
	local r = {}
	for nombre, tipo in vim.fs.dir(dir) do
		if nombre ~= ".git" then
			local ruta = vim.fs.joinpath(dir, nombre)
			if tipo == "link" then
				local st = vim.uv.fs_stat(ruta)
				tipo = st and st.type or tipo
			end
			r[#r + 1] = { nombre = nombre, ruta = ruta, dir = tipo == "directory" }
		end
	end
	table.sort(r, function(a, b)
		if a.dir ~= b.dir then
			return a.dir
		end
		return a.nombre:lower() < b.nombre:lower()
	end)
	return r
end

function M.dibujar(enfocar)
	if not e.buf or not vim.api.nvim_buf_is_valid(e.buf) then
		return
	end
	local textos, marcas = { " " .. vim.fs.basename(e.raiz):upper() }, {}
	e.lineas = { false }
	local function bajar(dir, nivel)
		for _, h in ipairs(hijos(dir)) do
			local abierta = e.abiertas[h.ruta]
			local cambio = e.cambios[h.ruta:lower()]
			local icono = h.dir and (abierta and "▾ " or "▸ ") .. iconos.carpeta or "  " .. iconos.de(h.nombre)
			textos[#textos + 1] = (" %s%s %s%s"):format(("  "):rep(nivel), icono, h.nombre, cambio and " ●" or "")
			e.lineas[#textos] = h
			marcas[#textos] = cambio and "Changed" or h.dir and "Directory" or nil
			if h.dir and abierta then
				bajar(h.ruta, nivel + 1)
			end
		end
	end
	bajar(e.raiz, 0)
	vim.bo[e.buf].modifiable = true
	vim.api.nvim_buf_set_lines(e.buf, 0, -1, false, textos)
	vim.bo[e.buf].modifiable = false
	vim.api.nvim_buf_clear_namespace(e.buf, ns, 0, -1)
	marcas[1] = "VisorTitulo"
	for i, g in pairs(marcas) do
		vim.api.nvim_buf_set_extmark(e.buf, ns, i - 1, 0, { end_col = #textos[i], hl_group = g })
	end
	local w = ventana()
	if enfocar and w then
		for i, h in ipairs(e.lineas) do
			if h and h.ruta:lower() == enfocar:lower() then
				vim.api.nvim_win_set_cursor(w, { i, 0 })
			end
		end
	end
end

--- Relee qué archivos tienen cambios en git.
function M.refrescar()
	if not e.raiz or not ventana() then
		return
	end
	e.turno = e.turno + 1
	local mio, raiz = e.turno, e.raiz
	local git = require("visor.git")
	git.async(function()
		local base = git.raiz(raiz)
		local est = base and require("visor.datos").cambios(base)
		if mio ~= e.turno then
			return
		end
		e.cambios = {}
		for _, g in ipairs({ "conflictos", "sin_preparar", "preparados" }) do
			for _, a in ipairs(est and est[g] or {}) do
				local ruta = base .. "/" .. a.ruta:gsub("/$", "")
				while #ruta > #base do -- también las carpetas que lo contienen
					e.cambios[ruta:lower()] = true
					ruta = vim.fs.dirname(ruta)
				end
			end
		end
		M.dibujar()
	end)
end

--- Abre las carpetas necesarias para que se vea `ruta`.
function M.revelar(ruta)
	if not ventana() or not vim.startswith(ruta:lower(), e.raiz:lower() .. "/") then
		return
	end
	local dir = vim.fs.dirname(ruta)
	while #dir > #e.raiz do
		e.abiertas[dir] = true
		dir = vim.fs.dirname(dir)
	end
	M.dibujar(ruta)
end

local function item()
	return e.lineas[vim.api.nvim_win_get_cursor(0)[1]] or nil
end

local function entrar(modo)
	local it = item()
	if not it then
		return
	elseif it.dir then
		e.abiertas[it.ruta] = not e.abiertas[it.ruta] or nil
		return M.dibujar()
	end
	require("editor.abrir")(it.ruta, modo)
end

local function carpeta_de(it)
	return not it and e.raiz or it.dir and it.ruta or vim.fs.dirname(it.ruta)
end
local function resultado(ok, err, enfocar)
	if not ok then
		return vim.notify(tostring(err), vim.log.levels.ERROR)
	end
	M.dibujar(enfocar)
	M.refrescar()
end

function M.nuevo()
	local dir = carpeta_de(vim.api.nvim_get_current_buf() == e.buf and item() or nil)
	local corta = dir == e.raiz and "" or dir:sub(#e.raiz + 2) .. "/"
	vim.ui.input({ prompt = "Nuevo en " .. corta .. " (termina en / para carpeta): " }, function(n)
		n = vim.trim(n or "")
		if n == "" then
			return
		end
		local ok, err = require("editor.explorador").crear(dir, n)
		local ruta = vim.fs.joinpath(dir, n)
		if ok and dir ~= e.raiz then
			e.abiertas[dir] = true
		end
		resultado(ok, err, ruta)
		if ok and not n:match("/$") then
			require("editor.abrir")(ruta)
		end
	end)
end
local function renombrar()
	local it = item()
	if it then
		vim.ui.input({ prompt = "Renombrar a: ", default = it.nombre }, function(n)
			if n and n ~= "" and n ~= it.nombre then
				local dir = vim.fs.dirname(it.ruta)
				local ok, err = require("editor.explorador").renombrar(dir, it.nombre, n)
				resultado(ok, err, vim.fs.joinpath(dir, n))
			end
		end)
	end
end
local function borrar()
	local it = item()
	if it then
		local ok, err = require("editor.explorador").borrar(it.ruta)
		if ok ~= nil then
			resultado(ok, err)
		end
	end
end

local function crear_buffer()
	e.buf = vim.api.nvim_create_buf(false, true)
	vim.bo[e.buf].bufhidden = "hide"
	vim.bo[e.buf].filetype = "lateral"
	local function map(tecla, fn)
		vim.keymap.set("n", tecla, fn, { buffer = e.buf, nowait = true, silent = true })
	end
	map("<CR>", entrar)
	map("l", entrar)
	map("h", function()
		local it = item()
		if not it then
			return
		end
		local dir = it.dir and e.abiertas[it.ruta] and it.ruta or vim.fs.dirname(it.ruta)
		e.abiertas[dir] = nil
		M.dibujar(dir)
	end)
	map("a", M.nuevo)
	map("r", renombrar)
	map("d", borrar)
	map("R", function() M.dibujar() M.refrescar() end)
	map("q", M.alternar)
	map("?", function() require("editor.ayuda").abrir("editor") end)
	-- Un clic abre; se usa al soltar para que el foco ya esté aquí.
	map("<LeftRelease>", function()
		local m = vim.fn.getmousepos()
		if m.winid == ventana() and m.line == vim.api.nvim_win_get_cursor(0)[1] and m.line > 1 then
			entrar()
		end
	end)
	for n = 2, 4 do
		map(("<%d-LeftMouse>"):format(n), function() end)
		map(("<%d-LeftRelease>"):format(n), function() end)
	end
	vim.keymap.set("x", "<LeftRelease>", "<Esc>", { buffer = e.buf, silent = true })
end

--- Mantiene las carpetas a la izquierda y a toda la altura.
function M.recolocar()
	local w = ventana()
	if w then
		vim.api.nvim_win_call(w, function()
			vim.cmd("wincmd H")
		end)
		vim.api.nvim_win_set_width(w, math.min(ANCHO, math.floor(vim.o.columns * 0.3)))
	end
end

function M.abrir(dir)
	e.raiz = vim.fs.normalize(dir or vim.fn.getcwd())
	if not e.buf or not vim.api.nvim_buf_is_valid(e.buf) then
		crear_buffer()
	end
	if not ventana() then
		local w = vim.api.nvim_open_win(e.buf, false, { split = "left", win = -1, width = ANCHO })
		vim.w[w].auxiliar = true
		for k, v in pairs({
			number = false, relativenumber = false, signcolumn = "no", cursorline = true, wrap = false,
			winfixwidth = true, winfixbuf = true, winbar = "", scrolloff = 3, statuscolumn = "",
		}) do
			vim.wo[w][0][k] = v
		end
		M.recolocar()
	end
	M.dibujar()
	M.refrescar()
	local ruta = require("editor.zona").archivo()
	if ruta then
		M.revelar(ruta)
	end
end

function M.alternar()
	local w = ventana()
	if w then
		if #vim.api.nvim_tabpage_list_wins(0) > 1 then
			vim.api.nvim_win_close(w, true)
		end
	elseif require("editor.zona").es_visor() then
		vim.notify("El visor ya muestra las carpetas: pulsa 5")
	else
		M.abrir()
	end
end

function M.setup()
	local grupo = vim.api.nvim_create_augroup("Lateral", {})
	local function auto(ev, cb, patron)
		vim.api.nvim_create_autocmd(ev, { group = grupo, callback = cb, pattern = patron })
	end
	auto("BufEnter", function(ev)
		if vim.bo[ev.buf].buftype == "" and ev.match ~= "" and ventana() then
			local ruta = vim.fs.normalize(vim.api.nvim_buf_get_name(ev.buf))
			vim.schedule(function() M.revelar(ruta) end)
		end
	end)
	auto({ "BufWritePost", "FocusGained" }, function() M.dibujar() M.refrescar() end)
	auto("User", function() M.refrescar() end, "VisorCambio")
	-- Cerrar la última ventana de edición no debe dejar solo las auxiliares.
	auto("QuitPre", function()
		local zona, actual = require("editor.zona"), vim.api.nvim_get_current_win()
		if not zona.es_edicion(actual) or zona.es_visor() then
			return
		end
		local auxiliares = {}
		for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
			if w ~= actual and vim.api.nvim_win_get_config(w).relative == "" then
				if not vim.w[w].auxiliar then
					return
				end
				auxiliares[#auxiliares + 1] = w
			end
		end
		if #auxiliares == 0 then
			return
		end
		-- Si hay cambios sin guardar, :q falla solo cuando es la última ventana:
		-- se cierran igual y, si nvim sigue abierto, vuelven las carpetas.
		if vim.bo.modified and ventana() then
			local raiz = e.raiz
			vim.schedule(function() M.abrir(raiz) end)
		end
		for _, w in ipairs(auxiliares) do
			pcall(vim.api.nvim_win_close, w, true)
		end
	end)
end

return M
