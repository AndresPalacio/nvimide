-- Botones "Ejecutar" y "Depurar" junto a cada prueba y a main, y cobertura.
local M = {}
local ns = vim.api.nvim_create_namespace("pruebas")
local ns_cob = vim.api.nvim_create_namespace("cobertura")
local EJECUTAR, DEPURAR = "  ▶ Ejecutar ", " ● Depurar "

--- Qué se puede correr en una línea: { nombre } de prueba o { main = true }.
function M.en_linea(texto, es_prueba)
	if es_prueba then
		local n = texto:match("^func%s+(Test[%w_]*)%s*%(") or texto:match("^func%s+(Example[%w_]*)%s*%(") or texto:match("^func%s+(Fuzz[%w_]*)%s*%(")
		return n and n ~= "TestMain" and { nombre = n } or nil
	end
	return texto:match("^func%s+main%s*%(%s*%)") and { main = true } or nil
end

local function es_prueba(buf)
	return vim.api.nvim_buf_get_name(buf):match("_test%.go$") ~= nil
end

local function pintar(buf)
	if not vim.api.nvim_buf_is_loaded(buf) then
		return
	end
	vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	local prueba = es_prueba(buf)
	for i, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
		if l:sub(1, 5) == "func " and M.en_linea(l, prueba) then
			vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, {
				virt_text = { { EJECUTAR, "BotonEjecutar" }, { DEPURAR, "BotonDepurar" } }, virt_text_pos = "eol", hl_mode = "combine",
			})
		end
	end
end

local function correr(buf, que, depurar)
	vim.cmd("silent! wall")
	local dir = vim.fs.dirname(vim.fs.normalize(vim.api.nvim_buf_get_name(buf)))
	if que.main then
		return depurar and require("editor.depurador").iniciar(dir, "debug") or not depurar and require("editor.go").en(dir)
	end
	local patron = "^" .. que.nombre .. "$"
	if depurar then
		require("editor.depurador").iniciar(dir, "test", { "-test.run", patron })
	else
		require("editor.terminal").correr({ "go", "test", "-v", "-count=1", "-run", patron, "." }, dir, true)
	end
end

--- Corre la prueba que contiene el cursor.
function M.esta(depurar)
	require("editor.zona").enfocar()
	local buf = vim.api.nvim_get_current_buf()
	if vim.bo[buf].filetype ~= "go" then
		return vim.notify("Abre un archivo de Go", vim.log.levels.WARN)
	end
	local lineas = vim.api.nvim_buf_get_lines(buf, 0, vim.api.nvim_win_get_cursor(0)[1], false)
	for i = #lineas, 1, -1 do
		if lineas[i]:match("^func%s") then
			local que = M.en_linea(lineas[i], es_prueba(buf))
			if que then
				return correr(buf, que, depurar)
			end
			break
		end
	end
	vim.notify("Pon el cursor dentro de una prueba (func TestAlgo)", vim.log.levels.WARN)
end

--- Clic en los botones, que están tras el final de la línea.
local function clic()
	local m, buf = vim.fn.getmousepos(), vim.api.nvim_get_current_buf()
	if m.winid ~= vim.api.nvim_get_current_win() or m.line == 0 then
		return
	end
	local l = vim.api.nvim_buf_get_lines(buf, m.line - 1, m.line, false)[1] or ""
	local que = M.en_linea(l, es_prueba(buf))
	local fin = que and vim.fn.screenpos(m.winid, m.line, math.max(1, #l))
	if not fin or fin.endcol == 0 or m.screenrow ~= fin.row then
		return
	end
	local x = m.screencol - fin.endcol - 1 -- hay un espacio antes del texto virtual
	local a, b = vim.fn.strdisplaywidth(EJECUTAR), vim.fn.strdisplaywidth(DEPURAR)
	if x > 0 and x <= a then
		correr(buf, que, false)
	elseif x > a and x <= a + b then
		correr(buf, que, true)
	end
end

-- Cobertura ----------------------------------------------------------------

--- Lee un perfil de `go test -coverprofile`: archivo -> { {desde, hasta, veces} }.
function M.leer_perfil(texto)
	local r = {}
	for l in texto:gmatch("[^\r\n]+") do
		local ruta, a, b, col, veces = l:match("^(.+):(%d+)%.%d+,(%d+)%.(%d+) %d+ (%d+)$")
		if ruta then
			local n = ruta:match("[^/]+$")
			r[n] = r[n] or {}
			-- Un bloque que acaba en la columna 1 o 2 solo incluye la llave final.
			local hasta = tonumber(b) - (tonumber(col) <= 2 and tonumber(b) > tonumber(a) and 1 or 0)
			table.insert(r[n], { tonumber(a), hasta, tonumber(veces) })
		end
	end
	return r
end

local function quitar()
	M.perfil = nil
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		vim.api.nvim_buf_clear_namespace(b, ns_cob, 0, -1)
	end
end

local function pintar_cobertura(buf)
	local p = M.perfil
	local ruta = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
	vim.api.nvim_buf_clear_namespace(buf, ns_cob, 0, -1)
	local bloques = p and vim.fs.dirname(ruta):lower() == p.dir:lower() and p.datos[vim.fs.basename(ruta)]
	local total, estado = vim.api.nvim_buf_line_count(buf), {}
	for _, x in ipairs(bloques or {}) do
		for l = x[1], math.min(x[2], total) do
			-- Si una línea tiene partes sin cubrir, se marca como no cubierta.
			estado[l] = estado[l] ~= false and x[3] > 0
		end
	end
	for l, si in pairs(estado) do
		vim.api.nvim_buf_set_extmark(buf, ns_cob, l - 1, 0, { line_hl_group = si and "CoberturaSi" or "CoberturaNo", priority = 5 })
	end
end

--- Corre las pruebas del paquete y colorea qué líneas ejecutan; otra vez, lo quita.
function M.cobertura()
	if M.perfil then
		quitar()
		return vim.notify("Cobertura oculta")
	end
	local archivo = require("editor.zona").archivo()
	if not archivo or not archivo:match("%.go$") then
		return vim.notify("Abre un archivo de Go", vim.log.levels.WARN)
	end
	vim.cmd("silent! wall")
	local dir, salida = vim.fs.dirname(archivo), vim.fs.normalize(vim.fn.tempname())
	vim.notify("Midiendo cobertura...")
	vim.system({ "go", "test", "-coverprofile=" .. salida, "." }, { cwd = dir, text = true }, vim.schedule_wrap(function(r)
		local f = io.open(salida, "rb")
		local texto = f and f:read("*a") or ""
		if f then
			f:close()
			os.remove(salida)
		end
		local datos = M.leer_perfil(texto)
		if not next(datos) then
			local err = vim.trim((r.stdout or "") .. (r.stderr or ""))
			return vim.notify(err ~= "" and err or "Este paquete no tiene pruebas", vim.log.levels.WARN)
		end
		M.perfil = { dir = dir, datos = datos }
		for _, b in ipairs(vim.api.nvim_list_bufs()) do
			if vim.api.nvim_buf_is_loaded(b) and vim.bo[b].filetype == "go" then
				pintar_cobertura(b)
			end
		end
		local pct = (r.stdout or ""):match("coverage: ([%d.]+%%)") or "?"
		vim.notify(("Cobertura: %s. Verde, probado; rojo, sin probar%s"):format(pct, r.code ~= 0 and ". OJO: hay pruebas que fallan" or ""))
	end))
end

function M.setup()
	local grupo = vim.api.nvim_create_augroup("Pruebas", {})
	vim.api.nvim_create_autocmd("FileType", {
		group = grupo, pattern = "go",
		callback = function(ev)
			if vim.bo[ev.buf].buftype ~= "" then
				return
			end
			pintar(ev.buf)
			vim.keymap.set("n", "<LeftRelease>", clic, { buffer = ev.buf, silent = true })
		end,
	})
	vim.api.nvim_create_autocmd({ "TextChanged", "InsertLeave", "BufWritePost" }, {
		group = grupo, pattern = "*.go", callback = function(ev) pintar(ev.buf) end,
	})
	vim.api.nvim_create_autocmd("BufWinEnter", {
		group = grupo, pattern = "*.go",
		callback = function(ev)
			if M.perfil then
				pintar_cobertura(ev.buf)
			end
		end,
	})
end

return M
