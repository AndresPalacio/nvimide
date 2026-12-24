-- Buscar y reemplazar en todo el proyecto, viendo antes cada cambio.
local M = {}
local ns = vim.api.nvim_create_namespace("reemplazar")
local MAXIMO = 5000

--- Cambia todas las apariciones literales de `a` por `b`. Devuelve texto y cuántas.
function M.cambiar(linea, a, b)
	local r, n, pos = {}, 0, 1
	while true do
		local i, j = linea:find(a, pos, true)
		if not i then
			r[#r + 1] = linea:sub(pos)
			return table.concat(r), n
		end
		r[#r + 1] = linea:sub(pos, i - 1) .. b
		n, pos = n + 1, j + 1
	end
end

local function sin_guardar(raiz)
	local r = {}
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		local n = vim.fs.normalize(vim.api.nvim_buf_get_name(b))
		if vim.bo[b].modified and vim.bo[b].buftype == "" and vim.startswith(n:lower(), raiz:lower() .. "/") then
			r[#r + 1] = vim.fs.basename(n)
		end
	end
	return r
end

--- Aplica los cambios marcados. Cada archivo se puede deshacer con Ctrl+Z.
function M.aplicar(raiz, items, a, b)
	local por, orden = {}, {}
	for _, it in ipairs(items) do
		if it.si then
			if not por[it.ruta] then
				por[it.ruta] = {}
				orden[#orden + 1] = it.ruta
			end
			table.insert(por[it.ruta], it)
		end
	end
	local lineas, saltadas, archivos = 0, 0, 0
	for _, ruta in ipairs(orden) do
		local buf = vim.fn.bufadd(vim.fs.joinpath(raiz, ruta))
		vim.fn.bufload(buf)
		local hechas = 0
		for _, it in ipairs(por[ruta]) do
			local actual = vim.api.nvim_buf_get_lines(buf, it.linea - 1, it.linea, false)[1]
			if actual == it.texto and vim.bo[buf].modifiable and not vim.bo[buf].readonly then
				vim.api.nvim_buf_set_lines(buf, it.linea - 1, it.linea, false, { (M.cambiar(actual, a, b)) })
				hechas = hechas + 1
			else
				saltadas = saltadas + 1 -- cambió desde que se buscó
			end
		end
		if hechas > 0 then
			-- Sin formato automático: solo cambia lo que se ha visto.
			local antes = vim.g.sin_formato
			vim.g.sin_formato = true
			local ok, err = pcall(vim.api.nvim_buf_call, buf, function() vim.cmd("silent write") end)
			vim.g.sin_formato = antes
			if ok then
				lineas, archivos = lineas + hechas, archivos + 1
			else
				vim.notify("No se pudo guardar " .. ruta .. ": " .. tostring(err), vim.log.levels.ERROR)
			end
		end
	end
	local msg = ("Cambiadas %d líneas en %d archivos"):format(lineas, archivos)
	if saltadas > 0 then
		msg = msg .. (". %d se saltaron porque ya no estaban igual"):format(saltadas)
	end
	vim.notify(msg)
	return lineas, archivos
end

local function mostrar(raiz, items, a, b, recortado)
	require("editor.zona").enfocar()
	vim.cmd("tabnew")
	vim.cmd.tcd({ args = { raiz }, magic = { file = false } })
	vim.t.titulo_simple = "Reemplazar"
	local buf = vim.api.nvim_get_current_buf()
	vim.bo[buf].buftype, vim.bo[buf].bufhidden, vim.bo[buf].filetype = "nofile", "wipe", "reemplazar"
	vim.bo[buf].buflisted = false
	vim.wo[0][0].number, vim.wo[0][0].signcolumn, vim.wo[0][0].wrap = false, "no", false
	local filas

	local function dibujar()
		local t, g, cuantos = {}, {}, 0
		filas = {}
		for _, it in ipairs(items) do
			cuantos = cuantos + (it.si and 1 or 0)
		end
		t[1] = (" «%s» → «%s»   %d de %d líneas marcadas%s"):format(a, b, cuantos, #items, recortado and " (hay más: afina la búsqueda)" or "")
		t[2] = " a aplicar   Enter o clic marca o desmarca   t todas   q cancelar"
		g[1], g[2] = "VisorTitulo", "VisorTenue"
		local ruta
		for _, it in ipairs(items) do
			if it.ruta ~= ruta then
				ruta = it.ruta
				vim.list_extend(t, { "", " " .. ruta })
				g[#t] = "Directory"
				filas[#t] = { ruta = ruta }
			end
			t[#t + 1] = (" [%s] %5d - %s"):format(it.si and "x" or " ", it.linea, vim.trim(it.texto))
			g[#t], filas[#t] = it.si and "Removed" or "VisorTenue", it
			t[#t + 1] = ("           + %s"):format(vim.trim((M.cambiar(it.texto, a, b))))
			g[#t], filas[#t] = it.si and "Added" or "VisorTenue", it
		end
		vim.bo[buf].modifiable = true
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.tbl_map(function(l) return (l:gsub("[\r%z]", " ")) end, t))
		vim.bo[buf].modifiable = false
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
		for i, grupo in pairs(g) do
			vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_row = i, hl_group = grupo })
		end
	end
	local function marcar()
		local f = filas[vim.api.nvim_win_get_cursor(0)[1]]
		if not f then
			return
		elseif f.linea then
			f.si = not f.si
		else -- el nombre del archivo marca todas sus líneas
			local alguna = false
			for _, it in ipairs(items) do
				alguna = alguna or it.ruta == f.ruta and it.si
			end
			for _, it in ipairs(items) do
				if it.ruta == f.ruta then
					it.si = not alguna
				end
			end
		end
		dibujar()
	end
	local function map(tecla, fn)
		vim.keymap.set("n", tecla, fn, { buffer = buf, nowait = true, silent = true })
	end
	map("<CR>", marcar)
	map("<LeftRelease>", function()
		local m = vim.fn.getmousepos()
		if m.winid == vim.api.nvim_get_current_win() and m.line == vim.api.nvim_win_get_cursor(0)[1] then
			marcar()
		end
	end)
	map("t", function()
		local todas = true
		for _, it in ipairs(items) do
			todas = todas and it.si
		end
		for _, it in ipairs(items) do
			it.si = not todas
		end
		dibujar()
	end)
	map("q", "<Cmd>tabclose<CR>")
	map("<Esc>", "<Cmd>tabclose<CR>")
	map("a", function()
		local pendientes = sin_guardar(raiz)
		if #pendientes > 0 then
			return vim.notify("Guarda primero: " .. table.concat(pendientes, ", "), vim.log.levels.WARN)
		end
		vim.cmd("tabclose")
		M.aplicar(raiz, items, a, b)
	end)
	dibujar()
	vim.api.nvim_win_set_cursor(0, { math.min(5, vim.api.nvim_buf_line_count(buf)), 0 })
end

--- Busca texto literal, distinguiendo mayúsculas.
function M.buscar(a, b)
	local raiz = vim.fs.normalize(vim.fn.getcwd())
	local pendientes = sin_guardar(raiz)
	if #pendientes > 0 then
		return vim.notify("Guarda primero: " .. table.concat(pendientes, ", "), vim.log.levels.WARN)
	end
	vim.system({
		"rg", "--null", "--line-number", "--no-heading", "--color=never", "--fixed-strings", "--case-sensitive", "--hidden",
		"--glob", "!.git", "--sort", "path", "--", a, ".",
	}, { cwd = raiz }, vim.schedule_wrap(function(r)
		local items, recortado = {}, false
		for l in (r.stdout or ""):gmatch("[^\n]+") do
			local ruta, n, texto = l:match("^(%Z+)%z(%d+):(.*)$")
			if ruta then
				if #items >= MAXIMO then
					recortado = true
					break
				end
				items[#items + 1] = { ruta = ruta:gsub("\\", "/"):gsub("^%./", ""), linea = tonumber(n), texto = (texto:gsub("\r$", "")), si = true }
			end
		end
		if #items == 0 then
			return vim.notify(r.code > 1 and vim.trim(r.stderr) or "No aparece «" .. a .. "» en el proyecto")
		end
		mostrar(raiz, items, a, b, recortado)
	end))
end

function M.pedir(defecto)
	if vim.fn.executable("rg") == 0 then
		return vim.notify("Falta ripgrep: winget install BurntSushi.ripgrep.MSVC", vim.log.levels.ERROR)
	end
	vim.ui.input({ prompt = "Buscar (texto exacto): ", default = defecto }, function(a)
		if a and a ~= "" then
			vim.ui.input({ prompt = "Reemplazar por: " }, function(b)
				if b then
					M.buscar(a, b)
				end
			end)
		end
	end)
end

return M
