-- Visor Git: un estado por pestaña, sus teclas y los comandos.
local M = {}
local git = require("visor.git")
local panel = require("visor.panel")
local diff = require("visor.diff")
local acciones = require("visor.acciones")
local repos = require("visor.repos")

M.estados = {} -- pestaña -> estado

function M.actual()
	return M.estados[vim.api.nvim_get_current_tabpage()]
end

--- Ejecuta una acción sin solaparla con otra y refresca al terminar.
local function hacer(e, fn)
	if e.ocupado then
		return vim.notify("Espera, git está trabajando")
	end
	e.ocupado = true
	git.async(function()
		local ok, cambio = pcall(fn)
		e.ocupado = false
		if not ok then
			vim.notify(tostring(cambio), vim.log.levels.ERROR)
		end
		if cambio then
			vim.cmd("silent! checktime")
			vim.api.nvim_exec_autocmds("User", { pattern = "VisorCambio" })
			panel.refrescar(e)
		end
	end)
end
M.hacer = hacer

--- Push, pull o fetch, desde el visor o desde el editor.
---@param cual "subir"|"bajar"|"consultar"
function M.remoto(cual)
	local e = M.actual()
	if e then
		return hacer(e, function() return acciones[cual](e.raiz) end)
	end
	if M.remoto_ocupado then
		return vim.notify("Espera, git está trabajando")
	end
	M.remoto_ocupado = true
	local archivo = require("editor.zona").archivo()
	git.async(function()
		local ok, r = pcall(function()
			local raiz = git.raiz(archivo or vim.fn.getcwd())
			if not raiz then
				return vim.notify("No es un repo git", vim.log.levels.WARN)
			end
			return acciones[cual](raiz)
		end)
		M.remoto_ocupado = false
		if not ok then
			vim.notify(tostring(r), vim.log.levels.ERROR)
		elseif r then
			vim.cmd("silent! checktime")
			vim.api.nvim_exec_autocmds("User", { pattern = "VisorCambio" })
		end
	end)
end

local function enfocar_diff(e)
	local w = e.win.nuevo
	if w and vim.api.nvim_win_is_valid(w) then
		local b = vim.api.nvim_win_get_buf(w)
		if vim.bo[b].buftype == "" then
			vim.bo[b].buflisted = true
		end
		vim.api.nvim_set_current_win(w)
	end
end

--- Vuelve del diff al panel.
local function al_panel(e)
	if vim.api.nvim_win_is_valid(e.win.panel) then
		vim.api.nvim_set_current_win(e.win.panel)
	end
end

--- Teclas de los lados que no se editan: actúan como en el panel.
function M.teclas_lectura(e, buf)
	local function map(tecla, fn)
		vim.keymap.set("n", tecla, fn, { buffer = buf, nowait = true, silent = true })
	end
	for _, t in ipairs({ "q", "<Esc>" }) do
		map(t, function() al_panel(e) end)
	end
	for i in ipairs(panel.VISTAS) do
		map(tostring(i), function()
			al_panel(e)
			M.ver(e, i)
		end)
	end
end

function M.ver(e, vista)
	e.vista = vista
	e.datos, e.archivo = nil, nil
	panel.refrescar(e)
end

-- Commit -------------------------------------------------------------------

local function abrir_commit(e)
	git.async(function()
		local fusion = git.run(e.raiz, { "rev-parse", "-q", "--verify", "MERGE_HEAD" }).code == 0
		if #e.estado.conflictos > 0 then
			return vim.notify("Resuelve los conflictos antes del commit", vim.log.levels.WARN)
		elseif #e.estado.preparados == 0 and not fusion then
			return vim.notify("No hay nada preparado. Usa s sobre un archivo", vim.log.levels.WARN)
		end
		local texto = e.borrador
		if not texto and fusion then
			local r = git.run(e.raiz, { "rev-parse", "--git-path", "MERGE_MSG" })
			local ruta = vim.trim(r.stdout)
			if not ruta:match("^%a:") and ruta:sub(1, 1) ~= "/" then
				ruta = e.raiz .. "/" .. ruta
			end
			local ok, l = pcall(vim.fn.readfile, ruta)
			texto = ok and table.concat(l, "\n") or nil
		end
		local lineas = vim.split(texto or "", "\n", { plain = true })
		vim.list_extend(lineas, { "", "# :w guarda el commit, :q! lo cancela.", "# Las líneas con # se ignoran. Rama " .. e.estado.rama .. ":" })
		for _, a in ipairs(e.estado.preparados) do
			lineas[#lineas + 1] = "#   " .. a.estado .. " " .. a.ruta
		end

		local buf = vim.api.nvim_create_buf(false, false)
		vim.api.nvim_buf_set_name(buf, "visor://commit/" .. buf)
		vim.bo[buf].buftype, vim.bo[buf].bufhidden = "acwrite", "wipe"
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lineas)
		vim.bo[buf].filetype = "gitcommit"
		vim.bo[buf].modified = false
		local win = vim.api.nvim_open_win(buf, true, { split = "below", win = -1, height = 12 })
		vim.api.nvim_create_autocmd("BufWriteCmd", {
			buffer = buf,
			callback = function()
				local mensaje, limpio = vim.api.nvim_buf_get_lines(buf, 0, -1, false), {}
				for _, l in ipairs(mensaje) do
					if l:sub(1, 1) ~= "#" then
						limpio[#limpio + 1] = l
					end
				end
				local final = vim.trim(table.concat(limpio, "\n"))
				if final == "" then
					return vim.notify("Escribe un mensaje para el commit", vim.log.levels.WARN)
				end
				e.borrador = final -- si un hook falla, el mensaje no se pierde
				vim.bo[buf].modified = false
				hacer(e, function()
					if not acciones.commit(e.raiz, final .. "\n") then
						return false
					end
					e.borrador = nil
					if vim.api.nvim_win_is_valid(win) then
						vim.api.nvim_win_close(win, true)
					end
					return true
				end)
			end,
		})
	end)
end

-- Teclas del panel ---------------------------------------------------------

local function teclas(e)
	local function map(tecla, fn)
		vim.keymap.set("n", tecla, function()
			fn(panel.item(e) or { tipo = "nada" })
		end, { buffer = e.buf, nowait = true, silent = true })
	end
	for i in ipairs(panel.VISTAS) do
		map(tostring(i), function() M.ver(e, i) end)
	end
	map("<Tab>", function() M.ver(e, e.vista % #panel.VISTAS + 1) end)
	map("R", function() panel.refrescar(e) end)
	map("q", function() M.cerrar(e) end)
	map("?", function() require("editor.ayuda").abrir("visor") end)

	map("<CR>", function(it)
		if it.tipo == "archivo" then
			enfocar_diff(e)
		elseif it.tipo == "commit" or it.tipo == "stash" then
			panel.desplegar(e, it)
		elseif it.tipo == "carpeta" then
			e.abiertos[it.clave] = not e.abiertos[it.clave] or nil
			panel.dibujar(e)
		elseif it.tipo == "mas" then
			e.cuantos = e.cuantos + 200
			panel.refrescar(e)
		elseif it.tipo == "rama" then
			hacer(e, function() return acciones.cambiar_rama(e.raiz, it.dato) end)
		end
	end)
	-- Árbol: Enter o l abren; h cierra la carpeta o sube a la que la contiene.
	map("l", function(it)
		if it.tipo == "carpeta" and not e.abiertos[it.clave] then
			e.abiertos[it.clave] = true
			panel.dibujar(e)
		elseif it.tipo == "archivo" then
			enfocar_diff(e)
		end
	end)
	map("h", function(it)
		if e.vista ~= panel.ARBOL or not it.clave then
			return
		elseif it.tipo == "carpeta" and e.abiertos[it.clave] then
			e.abiertos[it.clave] = nil
			return panel.dibujar(e)
		end
		local madre = it.clave:match("^(.*)/[^/]*$")
		for i, l in ipairs(e.lineas) do
			if madre and l.item and l.item.clave == madre then
				vim.api.nvim_win_set_cursor(e.win.panel, { i, 0 })
			end
		end
	end)
	map("s", function(it)
		local a = it.archivo
		local grupo = it.tipo == "grupo" and it.grupo or a and a.grupo
		if e.vista ~= 1 or not grupo then
			return
		end
		local lista = a and { a } or e.estado[grupo]
		hacer(e, function()
			return (grupo == "preparados" and acciones.quitar or acciones.preparar)(e.raiz, lista)
		end)
	end)
	map("x", function(it)
		if e.vista ~= 1 or it.tipo ~= "archivo" then
			return
		elseif it.archivo.grupo == "preparados" then
			return vim.notify("Está preparado: quítalo con s antes de descartarlo", vim.log.levels.WARN)
		end
		hacer(e, function() return acciones.descartar(e.raiz, it.archivo) end)
	end)
	map("m", function(it)
		if e.vista == 1 and it.tipo == "archivo" then
			local ruta = it.archivo.ruta
			e.marcas[ruta] = not e.marcas[ruta] or nil
			panel.dibujar(e)
			vim.cmd("normal! j")
		end
	end)
	map("c", function(it)
		if e.vista == 1 then
			abrir_commit(e)
		elseif it.tipo == "rama" then
			panel.desplegar(e, it)
		end
	end)
	map("S", function()
		if e.vista ~= 1 then
			return
		end
		local marcados, vistos = {}, {}
		for _, g in ipairs({ "sin_preparar", "preparados" }) do
			for _, a in ipairs(e.estado[g]) do
				if e.marcas[a.ruta] and (not vistos[a.ruta] or a.ruta_vieja) then
					vistos[a.ruta] = true
					marcados[#marcados + 1] = a
				end
			end
		end
		hacer(e, function() return acciones.stash_crear(e.raiz, marcados, e.estado) end)
	end)

	local function en_stash(tecla, fn)
		map(tecla, function(it)
			if it.tipo == "stash" then
				hacer(e, function() return fn(it.dato) end)
			end
		end)
	end
	en_stash("a", function(s) return acciones.stash_aplicar(e.raiz, s, false) end)
	map("p", function(it)
		if it.tipo == "stash" then
			hacer(e, function() return acciones.stash_aplicar(e.raiz, it.dato, true) end)
		elseif e.vista == 1 then
			M.remoto("bajar")
		end
	end)
	map("P", function() M.remoto("subir") end)
	map("F", function() M.remoto("consultar") end)
	en_stash("d", function(s) return acciones.stash_borrar(e.raiz, s) end)
	en_stash("b", function(s) return acciones.stash_a_rama(e.raiz, s) end)
	map("u", function()
		if e.vista == 2 then
			hacer(e, function() return acciones.stash_recuperar(e.raiz) end)
		end
	end)

	map("f", function(it)
		if e.solo then
			e.solo = nil
		elseif it.tipo == "archivo" then
			e.solo = it.archivo.ruta
		else
			return
		end
		e.cuantos = 200
		M.ver(e, 3)
	end)
	map("+", function()
		if e.vista == 3 then
			e.cuantos = e.cuantos + 200
			panel.refrescar(e)
		end
	end)
	map("n", function(it)
		if e.vista == 4 then
			hacer(e, function() return acciones.crear_rama(e.raiz, it.dato) end)
		end
	end)
end

-- Ratón --------------------------------------------------------------------

local function raton(e)
	local function map(tecla, fn)
		vim.keymap.set("n", tecla, fn, { buffer = e.buf, nowait = true, silent = true })
	end
	-- Se usa al soltar: al pulsar, el foco aún puede estar en otra ventana.
	map("<LeftRelease>", function()
		local m = vim.fn.getmousepos()
		if m.winid ~= e.win.panel then
			return
		end
		if m.line == 2 then
			for i, z in ipairs(e.zonas or {}) do
				if m.wincol >= z[1] and m.wincol <= z[2] then
					return M.ver(e, i)
				end
			end
		end
		local it = m.line == vim.api.nvim_win_get_cursor(e.win.panel)[1] and panel.item(e)
		if not it then
			return
		elseif it.tipo == "carpeta" then
			e.abiertos[it.clave] = not e.abiertos[it.clave] or nil
			panel.dibujar(e)
		elseif it.tipo == "commit" or it.tipo == "stash" or it.tipo == "rama" then
			panel.desplegar(e, it)
		elseif it.tipo == "mas" then
			e.cuantos = e.cuantos + 200
			panel.refrescar(e)
		end
	end)
	-- Doble clic. Se entra al soltar: si se entra antes, nvim lo toma por una
	-- selección de texto en la otra ventana.
	for n = 2, 4 do
		map(("<%d-LeftMouse>"):format(n), function() end)
		map(("<%d-LeftRelease>"):format(n), function()
			local it = panel.item(e)
			if it and it.tipo == "archivo" then
				enfocar_diff(e)
			end
		end)
	end
	-- Arrastrar dentro del panel no debe dejarlo en modo visual.
	vim.keymap.set("x", "<LeftRelease>", "<Esc>", { buffer = e.buf, silent = true })
end

--- Acciones del clic derecho: { texto, tecla del panel }.
function M.menu(e, it)
	local r = {}
	local function mas(texto, tecla)
		r[#r + 1] = { texto, tecla }
	end
	if e.vista == 1 then
		local grupo = it.tipo == "grupo" and it.grupo or it.archivo and it.archivo.grupo
		if grupo then
			mas(grupo == "preparados" and "Quitar de preparados" or "Preparar", "s")
		end
		if it.archivo then
			if it.archivo.grupo == "sin_preparar" then
				mas("Descartar...", "x")
			end
			mas("Marcar para stash", "m")
		end
		mas("Commit...", "c")
		mas("Guardar stash...", "S")
		mas("Traer cambios (pull)", "p")
		mas("Subir commits (push)...", "P")
	elseif it.tipo == "stash" then
		mas("Aplicar", "a")
		mas("Aplicar y quitar", "p")
		mas("Crear rama...", "b")
		mas("Borrar...", "d")
	elseif it.tipo == "rama" then
		mas("Cambiar a esta rama", "<CR>")
		mas("Comparar con la actual", "c")
		mas("Rama nueva desde aquí...", "n")
	end
	if e.vista == 2 and acciones.ultimo_borrado[e.raiz] then
		mas("Recuperar el último borrado", "u")
	end
	if it.archivo then
		mas(e.solo and "Historial completo" or "Historial del archivo", "f")
	end
	mas("Refrescar", "R")
	mas("Ayuda", "?")
	return r
end

local function clic_derecho()
	local m = vim.fn.getmousepos()
	local e = M.actual()
	if not e or m.winid ~= e.win.panel or m.line == 0 then
		if require("editor.lsp").menu_raton() then
			return
		end
		return vim.api.nvim_feedkeys(vim.keycode("<RightMouse>"), "n", false)
	end
	vim.api.nvim_set_current_win(e.win.panel)
	vim.api.nvim_win_set_cursor(e.win.panel, { m.line, 0 })
	vim.cmd("silent! aunmenu VisorMenu")
	for i, x in ipairs(M.menu(e, panel.item(e) or { tipo = "nada" })) do
		-- nmenu (con remapeo) para usar las mismas teclas del panel
		vim.cmd(("nmenu <silent> 1.%d VisorMenu.%s %s"):format(i, vim.fn.escape(x[1], " .\\|"), x[2]))
	end
	vim.cmd("popup! VisorMenu")
end

--- Prepara/quita o descarta el bloque bajo el cursor, desde el diff.
function M.bloque(descartar)
	local e = M.actual()
	local lado = e and diff.lado_de(e, vim.api.nvim_get_current_win())
	local a = lado and e.archivo
	if not a or a.grupo ~= "sin_preparar" and a.grupo ~= "preparados" then
		return vim.notify("Colócate sobre un cambio de la vista Cambios", vim.log.levels.WARN)
	elseif a.estado == "?" or a.ruta_vieja then
		return vim.notify("Archivo nuevo o renombrado: usa s o x en el panel", vim.log.levels.WARN)
	elseif descartar and a.grupo == "preparados" then
		return vim.notify("Está preparado: quítalo antes de descartarlo", vim.log.levels.WARN)
	end
	local que = descartar and "descartar" or a.grupo == "preparados" and "quitar" or "preparar"
	local fila = vim.api.nvim_win_get_cursor(0)[1]
	hacer(e, function() return acciones.bloque(e.raiz, a.ruta, que, lado, fila) end)
end

-- Abrir y cerrar -----------------------------------------------------------

function M.cerrar(e)
	diff.cerrar(e)
	M.estados[e.tab] = nil
	if vim.api.nvim_tabpage_is_valid(e.tab) then
		if #vim.api.nvim_list_tabpages() == 1 then
			vim.cmd("tabnew")
			require("editor.ide").abrir(e.raiz)
		end
		vim.cmd("tabclose " .. vim.api.nvim_tabpage_get_number(e.tab))
	end
end

--- Abre el visor en el repo que contiene `ruta`.
function M.abrir(ruta)
	git.async(function()
		local raiz = git.raiz(ruta)
		if not raiz then
			return vim.notify("No es un repo git: " .. ruta, vim.log.levels.WARN)
		end
		for tab, e in pairs(M.estados) do
			if e.raiz == raiz and vim.api.nvim_tabpage_is_valid(tab) then
				vim.api.nvim_set_current_tabpage(tab)
				return panel.refrescar(e)
			end
		end
		vim.cmd("tabnew")
		local e = {
			raiz = raiz, tab = vim.api.nvim_get_current_tabpage(), vista = panel.ARBOL, ancho = math.min(52, math.floor(vim.o.columns * 0.35)),
			win = { panel = vim.api.nvim_get_current_win() }, buf = vim.api.nvim_create_buf(false, true),
			lineas = {}, marcas = {}, abiertos = {}, archivos = {}, cuantos = 200,
			estado = { rama = "", delante = 0, detras = 0, conflictos = {}, sin_preparar = {}, preparados = {} },
		}
		M.estados[e.tab] = e
		vim.t.titulo = vim.fs.basename(raiz)
		vim.cmd.tcd({ args = { raiz }, magic = { file = false } })

		local vacio = vim.api.nvim_get_current_buf()
		vim.api.nvim_win_set_buf(e.win.panel, e.buf)
		pcall(vim.api.nvim_buf_delete, vacio, {})
		vim.bo[e.buf].bufhidden = "wipe"
		vim.bo[e.buf].filetype = "visor"
		vim.b[e.buf].git_rama = git.rama(raiz)
		for k, v in pairs({
			number = false, relativenumber = false, signcolumn = "no", cursorline = true,
			wrap = false, winfixwidth = true, winbar = "", scrolloff = 3,
		}) do
			vim.wo[e.win.panel][0][k] = v
		end
		teclas(e)
		raton(e)

		local reloj = assert(vim.uv.new_timer())
		local anterior
		vim.api.nvim_create_autocmd("CursorMoved", {
			buffer = e.buf,
			callback = function()
				local it = panel.item(e)
				if it and it.clave ~= anterior then
					anterior = it.clave
					reloj:start(60, 0, vim.schedule_wrap(function()
						if M.estados[e.tab] == e then
							panel.previsualizar(e)
						end
					end))
				end
			end,
		})
		vim.api.nvim_create_autocmd("BufWipeout", {
			buffer = e.buf, once = true,
			callback = function()
				reloj:close()
				M.estados[e.tab] = nil
			end,
		})
		diff.mostrar(e, nil)
		panel.refrescar(e)
	end)
end

function M.setup(opts)
	repos.raices = opts.raices or repos.raices
	repos.profundidad = opts.profundidad or repos.profundidad

	local function elegir()
		repos.elegir(M.abrir)
	end
	local function aqui()
		local n = vim.api.nvim_buf_get_name(0)
		M.abrir(vim.bo.buftype == "" and n ~= "" and n or vim.fn.getcwd())
	end
	vim.api.nvim_create_user_command("Repos", elegir, { desc = "Elegir un repo y ver sus cambios" })
	vim.api.nvim_create_user_command("Visor", function(o)
		if o.args ~= "" then
			M.abrir(vim.fn.fnamemodify(o.args, ":p"))
		else
			aqui()
		end
	end, { nargs = "?", complete = "dir", desc = "Ver los cambios del repo actual" })

	local function map(tecla, fn, desc)
		vim.keymap.set("n", tecla, fn, { silent = true, desc = desc })
	end
	map(";p", elegir, "Elegir repo")
	map(";g", aqui, "Visor Git")
	map("<RightMouse>", clic_derecho, "Menú")
	map("<leader>s", function() M.bloque(false) end, "Visor: preparar o quitar bloque")
	map("<leader>x", function() M.bloque(true) end, "Visor: descartar bloque")
	map("<BS>", function()
		local e = M.actual()
		if e and diff.lado_de(e, vim.api.nvim_get_current_win()) then
			al_panel(e)
		else
			vim.cmd("normal! h")
		end
	end, "Visor: volver al panel")
	map("<leader>q", function()
		local e = M.actual()
		if e then
			M.cerrar(e)
		end
	end, "Visor: cerrar")

	-- Al guardar o volver a nvim, el panel se pone al día.
	vim.api.nvim_create_autocmd({ "BufWritePost", "FocusGained" }, {
		group = vim.api.nvim_create_augroup("Visor", {}),
		callback = function()
			local e = M.actual()
			if e and not e.ocupado then
				panel.refrescar(e)
			end
		end,
	})
end

return M
