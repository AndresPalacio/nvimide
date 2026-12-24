-- Dos ventanas en modo diff: viejo a la izquierda, nuevo a la derecha.
local M = {}
local git = require("visor.git")
local MAXIMO = 2 * 1024 * 1024
M.LADO_VIEJO = "DiffAdd:VisorViejo,DiffText:VisorViejoTexto,DiffTextAdd:VisorViejoTexto"

--- Qué se lee de cada lado para un archivo del panel.
---@return {rev?:string, ruta?:string, disco?:boolean, nombre:string} viejo, table nuevo
function M.lados(a)
	local vieja = a.ruta_vieja or a.ruta
	local nada = { nombre = "no existe" }
	if a.grupo == "arbol" then
		return nada, { disco = true, ruta = a.ruta, nombre = "" }
	elseif a.grupo == "sin_preparar" then
		local sin_viejo = a.estado == "?" or a.estado == "A"
		return sin_viejo and nada or { rev = ":0", ruta = vieja, nombre = "índice" },
			a.estado == "D" and nada or { disco = true, ruta = a.ruta, nombre = "en disco" }
	elseif a.grupo == "preparados" then
		return a.estado == "A" and nada or { rev = "HEAD", ruta = vieja, nombre = "HEAD" },
			a.estado == "D" and nada or { rev = ":0", ruta = a.ruta, nombre = "preparado" }
	elseif a.grupo == "conflictos" then
		return { rev = ":2", ruta = a.ruta, nombre = "tu versión", opcional = true },
			{ disco = true, ruta = a.ruta, nombre = "en disco" }
	end
	return (a.estado == "A" or a.estado == "?") and nada or { rev = a.a, ruta = vieja, nombre = a.a:sub(1, 8) },
		a.estado == "D" and nada or { rev = a.b, ruta = a.ruta, nombre = a.etiqueta or a.b:sub(1, 8) }
end

--- Contenido de un lado: lineas, o nil y un aviso.
function M.leer(raiz, lado)
	if not lado.ruta then
		return {}
	end
	local texto
	if lado.disco then
		local st = vim.uv.fs_stat(raiz .. "/" .. lado.ruta)
		if not st then
			return {}
		elseif st.type ~= "file" then
			return nil, "Es una carpeta u otro repo. Ábrelo con ;p"
		elseif st.size > MAXIMO then
			return nil, "Archivo demasiado grande para compararlo"
		end
		local f = io.open(raiz .. "/" .. lado.ruta, "rb")
		texto = f and f:read("*a") or ""
		if f then
			f:close()
		end
	else
		local r = git.run(raiz, { "cat-file", "blob", lado.rev .. ":" .. lado.ruta })
		if r.code ~= 0 then
			if lado.opcional then
				return {}
			end
			return nil, vim.trim(r.stderr)
		end
		texto = r.stdout
	end
	if #texto > MAXIMO then
		return nil, "Archivo demasiado grande para compararlo"
	elseif texto:sub(1, 8000):find("%z") then
		return nil, "Archivo binario"
	end
	if texto == "" then
		return {}
	end
	texto = texto:gsub("\r\n", "\n"):gsub("%z", " ")
	return vim.split((texto:gsub("\n$", "")), "\n", { plain = true })
end

local function temporal(lineas, ruta)
	local b = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(b, 0, -1, false, lineas)
	vim.bo[b].bufhidden = "wipe"
	vim.bo[b].modifiable = false
	if ruta then
		-- Solo la sintaxis: sin filetype no arrancan LSP ni otros autocomandos.
		local ft = vim.filetype.match({ filename = ruta, contents = lineas })
		vim.bo[b].syntax = ft or ""
	end
	return b
end

local function buffer_disco(ruta)
	local b = vim.fn.bufadd(ruta)
	vim.fn.bufload(b)
	return b
end

local function esc(s)
	return (s:gsub("%%", "%%%%"))
end

local function apagar(win)
	if vim.api.nvim_win_is_valid(win) then
		vim.api.nvim_win_call(win, function()
			vim.cmd("diffoff")
		end)
	end
end

--- Asegura las ventanas junto al panel. Con `solo`, únicamente la derecha.
local function ventanas(e, solo)
	for _, lado in ipairs(solo and { "nuevo" } or { "viejo", "nuevo" }) do
		if not (e.win[lado] and vim.api.nvim_win_is_valid(e.win[lado])) then
			local vecino = lado == "nuevo" and e.win.viejo or e.win.panel
			vecino = vim.api.nvim_win_is_valid(vecino) and vecino or e.win.panel
			e.win[lado] = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, { split = "right", win = vecino })
			vim.bo[vim.api.nvim_win_get_buf(e.win[lado])].bufhidden = "wipe"
			vim.api.nvim_win_set_width(e.win.panel, e.ancho)
		end
	end
	if solo then
		if e.win.viejo and vim.api.nvim_win_is_valid(e.win.viejo) then
			if vim.api.nvim_get_current_win() == e.win.viejo then
				vim.api.nvim_set_current_win(e.win.nuevo)
			end
			vim.api.nvim_win_close(e.win.viejo, true)
		end
		e.win.viejo = nil
		vim.api.nvim_win_set_width(e.win.panel, e.ancho)
		return
	end
	local libre = vim.o.columns - e.ancho - 2
	vim.api.nvim_win_set_width(e.win.viejo, math.max(10, math.floor(libre / 2)))
end

--- Muestra un archivo del panel. `turno` descarta cargas que llegan tarde.
function M.mostrar(e, a)
	e.turno_diff = (e.turno_diff or 0) + 1
	local mio = e.turno_diff
	git.async(function()
		local viejo, nuevo, tv, tn, aviso_v, aviso_n
		if a then
			viejo, nuevo = M.lados(a)
			if a.submodulo then
				aviso_v = "Submódulo: cambia el commit al que apunta. Ábrelo con ;p"
				aviso_n = aviso_v
			else
				tv, aviso_v = M.leer(e.raiz, viejo)
				tn, aviso_n = M.leer(e.raiz, nuevo)
			end
		else
			viejo, nuevo, tv, tn = { nombre = "" }, { nombre = "" }, {}, {}
		end
		if e.turno_diff ~= mio or not vim.api.nvim_tabpage_is_valid(e.tab) then
			return
		end
		-- Sin cambios que comparar se ve el archivo a todo el ancho.
		local solo = a and a.grupo == "arbol" or not a and e.vista == 5
		local antes, vista = e.archivo, nil
		if a and antes and antes.ruta == a.ruta and antes.grupo == a.grupo and antes.b == a.b
			and e.win.nuevo and vim.api.nvim_win_is_valid(e.win.nuevo) then
			vista = vim.api.nvim_win_call(e.win.nuevo, vim.fn.winsaveview)
		end
		if e.win.viejo then
			apagar(e.win.viejo)
		end
		ventanas(e, solo)
		apagar(e.win.nuevo)

		local aviso = aviso_v or aviso_n
		local bv = temporal(aviso and { "", "  " .. aviso } or tv, not aviso and viejo.ruta or nil)
		local bn
		if not aviso and nuevo.disco and vim.uv.fs_stat(e.raiz .. "/" .. nuevo.ruta) then
			bn = buffer_disco(e.raiz .. "/" .. nuevo.ruta)
		else
			bn = temporal(aviso and { "", "  " .. aviso } or tn, not aviso and nuevo.ruta or nil)
		end
		if solo then
			vim.api.nvim_buf_delete(bv, { force = true })
		else
			vim.api.nvim_win_set_buf(e.win.viejo, bv)
		end
		vim.api.nvim_win_set_buf(e.win.nuevo, bn)
		e.archivo = a
		for _, b in ipairs({ bv, bn }) do
			if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buftype == "nofile" then
				require("visor").teclas_lectura(e, b)
			end
		end

		for lado, d in pairs({ viejo = not solo and viejo or nil, nuevo = nuevo }) do
			local w = e.win[lado]
			vim.wo[w][0].number = true
			vim.wo[w][0].relativenumber = false
			vim.wo[w][0].wrap = false
			vim.wo[w][0].winbar = not a and " " or d.nombre == "" and " " .. esc(a.ruta) or (" %s  %s  %%#VisorTenue#%s"):format(
				lado:upper(), esc(d.nombre), esc(d.ruta or a.ruta))
		end
		if solo and vista then
			vim.api.nvim_win_call(e.win.nuevo, function()
				vim.fn.winrestview(vista)
			end)
		elseif not aviso and a and not solo then
			for _, w in ipairs({ e.win.viejo, e.win.nuevo }) do
				vim.api.nvim_win_call(w, function()
					vim.cmd("diffthis")
				end)
			end
			vim.wo[e.win.viejo][0].winhighlight = M.LADO_VIEJO
			vim.api.nvim_win_call(e.win.nuevo, function()
				if vista then -- mismo archivo: no mover el cursor
					return vim.fn.winrestview(vista)
				end
				vim.cmd("normal! gg")
				-- Al primer cambio, salvo que ya empiece en la línea 1.
				if vim.fn.diff_hlID(1, 1) == 0 and vim.fn.diff_filler(1) == 0 then
					vim.cmd("silent! normal! ]c")
				end
				vim.cmd("normal! zz")
			end)
			vim.cmd("syncbind")
		end
		vim.api.nvim_exec_autocmds("User", { pattern = "VisorDiff" })
	end)
end

function M.cerrar(e)
	for _, lado in ipairs({ "viejo", "nuevo" }) do
		if e.win[lado] then
			apagar(e.win[lado])
		end
	end
end

--- Lado del diff en el que está una ventana.
function M.lado_de(e, win)
	return win == e.win.viejo and "viejo" or win == e.win.nuevo and "nuevo" or nil
end

return M
