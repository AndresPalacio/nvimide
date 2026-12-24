-- Marcas de cambios en el margen, saltos entre bloques, stage y blame.
local M = {}
local git = require("visor.git")
local ns = vim.api.nvim_create_namespace("marcas")
local datos = {} -- por buffer: { raiz, ruta, base, bloques, turno }
local relojes = {}

local diff = vim.text and vim.text.diff or vim.diff

local function pintar(buf)
	local d = datos[buf]
	if not d or not vim.api.nvim_buf_is_loaded(buf) then
		return
	end
	vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	d.bloques = {}
	vim.b[buf].git_cuenta = nil
	if not d.base then
		return
	end
	local lineas = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local nuevo = table.concat(lineas, "\n") .. "\n"
	d.bloques = diff(d.base, nuevo, { result_type = "indices", algorithm = "histogram" })
	local mas, menos = 0, 0
	for _, h in ipairs(d.bloques) do
		local quitadas, ini, puestas = h[2], h[3], h[4]
		mas, menos = mas + puestas, menos + quitadas
		if puestas == 0 then
			local l = math.max(ini, 1)
			vim.api.nvim_buf_set_extmark(buf, ns, l - 1, 0, { sign_text = "▁", sign_hl_group = "Removed" })
		else
			for l = ini, math.min(ini + puestas - 1, #lineas) do
				vim.api.nvim_buf_set_extmark(buf, ns, l - 1, 0, {
					sign_text = "▎", sign_hl_group = quitadas == 0 and "Added" or "Changed",
				})
			end
		end
	end
	vim.b[buf].git_cuenta = { mas, menos }
end

local function pronto(buf)
	relojes[buf] = relojes[buf] or assert(vim.uv.new_timer())
	relojes[buf]:start(200, 0, vim.schedule_wrap(function()
		pintar(buf)
	end))
end

--- Relee la versión del índice y repinta.
function M.actualizar(buf)
	if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
		return
	end
	local nombre = vim.api.nvim_buf_get_name(buf)
	if nombre == "" or vim.fn.isdirectory(vim.fs.dirname(nombre)) == 0 then
		return
	end
	datos[buf] = datos[buf] or { turno = 0, bloques = {} }
	local d = datos[buf]
	d.turno = d.turno + 1
	local mio = d.turno
	git.async(function()
		local raiz = git.raiz(nombre)
		if not raiz then
			return
		end
		local ruta = git.relativa(raiz, nombre)
		local rama = git.rama(raiz)
		local r = git.run(raiz, { "cat-file", "blob", ":0:" .. ruta })
		if datos[buf] ~= d or d.turno ~= mio or not vim.api.nvim_buf_is_valid(buf) then
			return
		end
		d.raiz, d.ruta = raiz, ruta
		d.base = r.code == 0 and not r.stdout:find("%z") and r.stdout:gsub("\r\n", "\n") or nil
		if d.base and d.base ~= "" and d.base:sub(-1) ~= "\n" then
			d.base = d.base .. "\n"
		end
		vim.b[buf].git_rama = rama
		pintar(buf)
		vim.cmd.redrawstatus()
	end)
end

function M.saltar(dir)
	if vim.wo.diff then
		vim.cmd("normal! " .. vim.v.count1 .. (dir > 0 and "]c" or "[c"))
		return
	end
	local d = datos[vim.api.nvim_get_current_buf()]
	local fila, destino = vim.api.nvim_win_get_cursor(0)[1], nil
	for _, h in ipairs(d and d.bloques or {}) do
		local l = math.max(h[3], 1)
		if dir > 0 and l > fila then
			destino = l
			break
		elseif dir < 0 and l < fila then
			destino = l
		end
	end
	if destino then
		vim.cmd("normal! m'")
		vim.api.nvim_win_set_cursor(0, { destino, 0 })
	end
end

local function en_repo()
	local d = datos[vim.api.nvim_get_current_buf()]
	if d and d.raiz then
		return d
	end
	vim.notify("Este archivo no está en un repo git", vim.log.levels.WARN)
end

function M.blame()
	local d, buf = en_repo(), vim.api.nvim_get_current_buf()
	if not d then
		return
	end
	local fila = vim.api.nvim_win_get_cursor(0)[1]
	local contenido = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
	git.async(function()
		local r = git.run(d.raiz, {
			"blame", "--porcelain", "-L", fila .. "," .. fila, "--contents", "-", "--", d.ruta,
		}, { stdin = contenido })
		if r.code ~= 0 then
			return git.error(r)
		end
		local sha = r.stdout:match("^(%x+)")
		if sha:match("^0+$") then
			return vim.notify("Línea sin commit todavía")
		end
		vim.lsp.util.open_floating_preview({
			sha:sub(1, 8) .. "  " .. (r.stdout:match("\nauthor ([^\n]*)") or ""),
			os.date("%d/%m/%Y %H:%M", tonumber(r.stdout:match("\nauthor%-time (%d+)"))),
			r.stdout:match("\nsummary ([^\n]*)") or "",
		}, "", { focus = false })
	end)
end

-- Ver y deshacer un cambio --------------------------------------------------

--- Índice del bloque que toca una línea, o nil.
local function bloque_en(d, fila)
	for i, h in ipairs(d.bloques) do
		local ini = math.max(h[3], 1)
		if fila >= ini and fila <= math.max(ini, h[3] + h[4] - 1) then
			return i
		end
	end
end

local function lineas_viejas(d, h)
	local base = vim.split(d.base, "\n", { plain = true })
	return h[2] > 0 and vim.list_slice(base, h[1], h[1] + h[2] - 1) or {}
end

--- Devuelve el bloque a como estaba. Solo toca el texto abierto: no guarda.
local function deshacer(buf, d, h)
	pintar(buf) -- por si el archivo cambió mientras se miraba
	local igual = false
	for _, x in ipairs(d.bloques) do
		igual = igual or vim.deep_equal(x, h)
	end
	if not igual then
		return vim.notify("El archivo cambió: vuelve a abrir el cambio", vim.log.levels.WARN)
	elseif not vim.bo[buf].modifiable then
		return vim.notify("Este archivo no se puede editar", vim.log.levels.WARN)
	end
	local desde = h[4] == 0 and h[3] or h[3] - 1
	vim.api.nvim_buf_set_lines(buf, desde, desde + h[4], false, lineas_viejas(d, h))
	pintar(buf)
	vim.notify("Cambio deshecho. Ctrl+S lo guarda, Ctrl+Z lo recupera")
end

--- Muestra lo viejo y lo nuevo del cambio de una línea, con botones.
function M.ver(fila)
	local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
	local d = datos[buf]
	if d and d.base then
		pintar(buf)
	end
	fila = fila or vim.api.nvim_win_get_cursor(win)[1]
	local i = d and d.base and bloque_en(d, fila)
	if not i then
		return vim.notify("Esta línea no tiene cambios")
	end
	local h = d.bloques[i]
	local ini = math.max(h[3], 1)
	vim.api.nvim_win_set_cursor(win, { math.min(ini, vim.api.nvim_buf_line_count(buf)), 0 })

	local p, zonas, cab = vim.api.nvim_create_buf(false, true), {}, " "
	local function cerrar()
		if vim.api.nvim_buf_is_valid(p) then
			vim.api.nvim_buf_delete(p, { force = true })
		end
	end
	local function boton(texto, tecla, fn)
		local a = #cab
		cab = cab .. " " .. texto .. " "
		local medio = #cab
		cab = cab .. tecla .. " "
		zonas[#zonas + 1] = { a, #cab, medio, function() cerrar() fn() end }
		vim.keymap.set("n", tecla, zonas[#zonas][4], { buffer = p, nowait = true, silent = true })
		cab = cab .. "  "
	end
	local function otro(paso)
		return function()
			local o = d.bloques[(i - 1 + paso) % #d.bloques + 1]
			M.ver(math.max(o[3], 1))
		end
	end
	boton("Deshacer", "d", function() deshacer(buf, d, h) end)
	boton("Preparar", "s", function() require("visor.acciones").bloque_suelto(d.raiz, d.ruta, ini) end)
	if #d.bloques > 1 then
		boton("Anterior", "p", otro(-1))
		boton("Siguiente", "n", otro(1))
	end
	boton("Cerrar", "q", function() end)

	local textos, grupos, ancho = { cab }, {}, vim.fn.strdisplaywidth(cab)
	local function poner(lista, signo, grupo)
		for _, l in ipairs(lista) do
			textos[#textos + 1] = signo .. " " .. l:gsub("[\r%z]", " ")
			grupos[#textos] = grupo
		end
	end
	poner(lineas_viejas(d, h), "-", "VisorViejo")
	poner(vim.api.nvim_buf_get_lines(buf, h[4] == 0 and h[3] or h[3] - 1, (h[4] == 0 and h[3] or h[3] - 1) + h[4], false), "+", "DiffAdd")
	vim.bo[p].tabstop = vim.bo[buf].tabstop
	vim.api.nvim_buf_set_lines(p, 0, -1, false, textos)
	vim.bo[p].modifiable, vim.bo[p].bufhidden = false, "wipe"
	for _, z in ipairs(zonas) do
		vim.api.nvim_buf_set_extmark(p, ns, 0, z[1], { end_col = z[3], hl_group = "BarraBoton" })
		vim.api.nvim_buf_set_extmark(p, ns, 0, z[3], { end_col = z[2], hl_group = "BarraTecla" })
	end
	for l, g in pairs(grupos) do
		vim.api.nvim_buf_set_extmark(p, ns, l - 1, 0, { line_hl_group = g })
	end
	ancho = math.min(math.max(ancho, 60), vim.api.nvim_win_get_width(win) - 8)
	local fin = math.max(ini, h[3] + h[4] - 1)
	local f = vim.api.nvim_open_win(p, true, {
		relative = "win", win = win, bufpos = { fin - 1, 0 }, row = 1, col = 0, width = math.max(20, ancho),
		height = math.min(#textos, math.max(4, math.floor(vim.o.lines * 0.4))), style = "minimal", border = "rounded",
		title = (" Cambio %d de %d "):format(i, #d.bloques),
	})
	vim.wo[f].wrap = false
	vim.keymap.set("n", "<Esc>", cerrar, { buffer = p, nowait = true })
	vim.keymap.set("n", "<LeftRelease>", function()
		local m = vim.fn.getmousepos()
		for _, z in ipairs(m.winid == f and m.line == 1 and zonas or {}) do
			if m.column > z[1] and m.column <= z[2] then
				return z[4]()
			end
		end
	end, { buffer = p, silent = true })
	vim.api.nvim_create_autocmd("WinLeave", { buffer = p, once = true, callback = function() vim.schedule(cerrar) end })
end

--- Clic junto al número: ver el cambio o, si no hay, poner una pausa (Go).
function _G.EditorMargen(_, _, tipo)
	local m = vim.fn.getmousepos()
	if tipo ~= "l" or m.line == 0 or m.winid == 0 then
		return
	end
	local buf = vim.api.nvim_win_get_buf(m.winid)
	local d = datos[buf]
	if d and d.base and bloque_en(d, m.line) then
		vim.cmd.stopinsert()
		vim.schedule(function()
			vim.api.nvim_set_current_win(m.winid)
			M.ver(m.line)
		end)
	elseif vim.bo[buf].filetype == "go" then
		require("editor.depurador").pausa(buf, m.line)
	end
end

function M.setup()
	local grupo = vim.api.nvim_create_augroup("Marcas", {})
	local function auto(eventos, cb, patron)
		vim.api.nvim_create_autocmd(eventos, { group = grupo, pattern = patron, callback = cb })
	end
	auto("BufWinEnter", function(ev)
		if vim.bo[ev.buf].buftype == "" and vim.bo[ev.buf].filetype ~= "go" then
			vim.wo[0][0].statuscolumn = "%@v:lua.EditorMargen@%s%T%=%l "
		end
	end)
	auto({ "BufReadPost", "BufNewFile", "BufWritePost" }, function(ev)
		M.actualizar(ev.buf)
	end)
	auto({ "TextChanged", "InsertLeave", "TextChangedI" }, function(ev)
		if datos[ev.buf] and datos[ev.buf].base then
			pronto(ev.buf)
		end
	end)
	local function todos()
		for buf in pairs(datos) do
			if vim.api.nvim_buf_is_valid(buf) then
				M.actualizar(buf)
			end
		end
	end
	auto("FocusGained", todos)
	auto("User", todos, "VisorCambio")
	auto("BufWipeout", function(ev)
		datos[ev.buf] = nil
		if relojes[ev.buf] then
			relojes[ev.buf]:close()
			relojes[ev.buf] = nil
		end
	end)

	local function map(tecla, fn, desc)
		vim.keymap.set("n", tecla, fn, { silent = true, desc = desc })
	end
	map("]c", function() M.saltar(1) end, "Cambio siguiente")
	map("[c", function() M.saltar(-1) end, "Cambio anterior")
	map("<leader>gd", function() M.ver() end, "Ver y deshacer el cambio")
	map("<leader>gb", M.blame, "Quién cambió esta línea")
	map("<leader>gh", function()
		local d = en_repo()
		if d then
			require("visor.acciones").bloque_suelto(d.raiz, d.ruta, vim.api.nvim_win_get_cursor(0)[1])
		end
	end, "Preparar bloque")
end

return M
