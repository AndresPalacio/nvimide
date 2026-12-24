-- Explorador de archivos: navegar, crear, renombrar y borrar.
local M = {}
local iconos = require("editor.iconos")
local ns = vim.api.nvim_create_namespace("explorador")
local e = {}

local function avisar(msg)
	vim.notify(msg, vim.log.levels.ERROR)
end

local function dibujar(enfocar)
	local items = {}
	for nombre, tipo in vim.fs.dir(e.dir) do
		if tipo == "link" then
			local st = vim.uv.fs_stat(vim.fs.joinpath(e.dir, nombre))
			items[#items + 1] = { nombre = nombre, dir = st ~= nil and st.type == "directory", enlace = true }
		else
			items[#items + 1] = { nombre = nombre, dir = tipo == "directory" }
		end
	end
	table.sort(items, function(a, b)
		if a.dir ~= b.dir then
			return a.dir
		end
		return a.nombre:lower() < b.nombre:lower()
	end)
	e.items = items
	local lineas, fila = {}, 1
	for i, it in ipairs(items) do
		lineas[i] = (" %s %s%s"):format(it.dir and iconos.carpeta or iconos.de(it.nombre), it.nombre, it.dir and "/" or "")
		if it.nombre == enfocar then
			fila = i
		end
	end
	vim.bo[e.buf].modifiable = true
	vim.api.nvim_buf_set_lines(e.buf, 0, -1, false, #lineas > 0 and lineas or { " (vacía)" })
	vim.bo[e.buf].modifiable = false
	vim.api.nvim_buf_clear_namespace(e.buf, ns, 0, -1)
	for i, it in ipairs(items) do
		if it.dir then
			vim.api.nvim_buf_set_extmark(e.buf, ns, i - 1, 0, { end_col = #lineas[i], hl_group = "Directory" })
		end
	end
	vim.api.nvim_win_set_cursor(e.win, { fila, 0 })
	vim.api.nvim_win_set_config(e.win, { title = " " .. vim.fn.fnamemodify(e.dir, ":~") .. " " })
end

local function actual()
	return e.items[vim.api.nvim_win_get_cursor(e.win)[1]]
end
local function cerrar()
	if e.win and vim.api.nvim_win_is_valid(e.win) then
		vim.api.nvim_win_close(e.win, true)
	end
end
local function ir(dir, enfocar)
	e.dir = vim.fs.normalize(dir)
	dibujar(enfocar)
end

local function entrar(modo)
	local it = actual()
	if not it then
		return
	end
	local ruta = vim.fs.joinpath(e.dir, it.nombre)
	if it.dir then
		return ir(ruta)
	end
	cerrar()
	require("editor.abrir")(ruta, modo)
end

--- Crea un archivo, o una carpeta si el nombre termina en "/".
function M.crear(dir, nombre)
	local ruta = vim.fs.joinpath(dir, nombre)
	if vim.uv.fs_lstat((ruta:gsub("/$", ""))) then
		return nil, "Ya existe: " .. nombre
	end
	if nombre:match("/$") then
		vim.fn.mkdir(ruta, "p")
		return true
	end
	vim.fn.mkdir(vim.fs.dirname(ruta), "p")
	local fd, err = vim.uv.fs_open(ruta, "wx", 420)
	if not fd then
		return nil, err
	end
	vim.uv.fs_close(fd)
	return true
end

function M.renombrar(dir, viejo, nuevo)
	local a, b = vim.fs.joinpath(dir, viejo), vim.fs.joinpath(dir, nuevo)
	-- En Windows, cambiar solo mayúsculas apunta al mismo archivo.
	if vim.uv.fs_lstat(b) and a:lower() ~= b:lower() then
		return nil, "Ya existe: " .. nuevo
	end
	local ok, err = vim.uv.fs_rename(a, b)
	if not ok then
		return nil, err
	end
	-- Los archivos abiertos siguen al nuevo nombre.
	a = vim.fs.normalize(a)
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		local n = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
		if n == a or vim.startswith(n, a .. "/") then
			vim.api.nvim_buf_set_name(buf, vim.fs.normalize(b) .. n:sub(#a + 1))
			if vim.bo[buf].buftype == "" and not vim.bo[buf].modified then
				vim.api.nvim_buf_call(buf, function()
					vim.cmd("silent! edit")
				end)
			end
		end
	end
	return true
end

--- Pide confirmación y borra. Devuelve nil si se cancela.
function M.borrar(ruta)
	local st = vim.uv.fs_lstat(ruta)
	local dir = st ~= nil and st.type == "directory"
	local que = dir and "la carpeta y TODO su contenido" or "el archivo"
	if vim.fn.confirm(("¿Borrar para siempre %s?\n%s"):format(que, vim.fs.basename(ruta)), "&Sí\n&No", 2) ~= 1 then
		return nil
	end
	return pcall(vim.fs.rm, ruta, { recursive = dir })
end

function M.abrir(dir)
	local nombre = vim.api.nvim_buf_get_name(0)
	local enfocar
	if not dir then
		if vim.bo.buftype == "" and nombre ~= "" and vim.uv.fs_stat(vim.fs.dirname(nombre)) then
			dir, enfocar = vim.fs.dirname(nombre), vim.fs.basename(nombre)
		else
			dir = vim.fn.getcwd()
		end
	end
	cerrar()
	e = { buf = vim.api.nvim_create_buf(false, true), items = {} }
	vim.bo[e.buf].bufhidden = "wipe"
	local ancho, alto = math.min(90, vim.o.columns - 6), math.max(5, math.floor(vim.o.lines * 0.7))
	e.win = vim.api.nvim_open_win(e.buf, true, {
		relative = "editor", width = ancho, height = alto, style = "minimal", border = "rounded", title = " ",
		row = math.floor((vim.o.lines - alto) / 2) - 1, col = math.floor((vim.o.columns - ancho) / 2),
		footer = " a crear  r renombrar  d borrar  h subir  q cerrar ",
	})
	vim.wo[e.win].cursorline = true

	local function map(tecla, fn)
		vim.keymap.set("n", tecla, fn, { buffer = e.buf, nowait = true, silent = true })
	end
	map("<CR>", entrar)
	map("l", entrar)
	map("<2-LeftMouse>", entrar)
	map("<C-v>", function() entrar("vsplit") end)
	map("<C-q>", function() entrar("vsplit") end)
	map("<C-s>", function() entrar("split") end)
	map("<C-t>", function() entrar("tabedit") end)
	map("h", function()
		ir(vim.fs.dirname(e.dir), vim.fs.basename(e.dir))
	end)
	map("q", cerrar)
	map("<Esc>", cerrar)
	map("a", function()
		vim.ui.input({ prompt = "Nuevo (termina en / para carpeta): " }, function(n)
			if n and vim.trim(n) ~= "" then
				local ok, err = M.crear(e.dir, vim.trim(n))
				if not ok then
					return avisar(err)
				end
				dibujar(vim.split(vim.trim(n), "/")[1])
			end
		end)
	end)
	map("r", function()
		local it = actual()
		if it then
			vim.ui.input({ prompt = "Renombrar a: ", default = it.nombre }, function(n)
				if n and n ~= "" and n ~= it.nombre then
					local ok, err = M.renombrar(e.dir, it.nombre, n)
					if not ok then
						return avisar(err)
					end
					dibujar(n)
				end
			end)
		end
	end)
	map("d", function()
		local it = actual()
		if not it then
			return
		end
		local ok, err = M.borrar(vim.fs.joinpath(e.dir, it.nombre))
		if ok == false then
			avisar(err)
		end
		dibujar()
	end)
	ir(dir, enfocar)
end

function M.setup()
	-- `nvim carpeta` abre esa carpeta como proyecto.
	vim.api.nvim_create_autocmd("VimEnter", {
		callback = function()
			local arg = vim.fn.argc() == 1 and vim.fn.argv(0) or ""
			if arg ~= "" and vim.fn.isdirectory(arg) == 1 then
				local dir = vim.fn.fnamemodify(arg, ":p")
				vim.api.nvim_set_current_dir(dir)
				vim.cmd("enew | silent! bwipeout #")
				require("editor.ide").abrir(dir)
			end
		end,
	})
end

return M
