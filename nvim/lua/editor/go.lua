-- Ejecutar y probar programas de Go en el panel de abajo.
local M = {}

--- Carpeta del archivo actual, o la del proyecto.
local function carpeta()
	local archivo = require("editor.zona").archivo()
	return archivo and vim.fn.isdirectory(vim.fs.dirname(archivo)) == 1 and vim.fs.dirname(archivo)
		or vim.fs.normalize(vim.fn.getcwd())
end

local function hay_go()
	if vim.fn.executable("go") == 1 then
		return true
	end
	vim.notify("Falta Go: winget install GoLang.Go", vim.log.levels.ERROR)
end

--- Busca la carpeta con el `package main` que se quiere correr y llama a cb.
function M.principal(cb)
	local dir = carpeta()
	local mod = vim.fs.find({ "go.mod", "go.work" }, { path = dir, upward = true })[1]
	if not mod then
		return vim.notify("No hay go.mod aquí. Créalo en la terminal: go mod init mi-programa", vim.log.levels.WARN)
	end
	local raiz = vim.fs.dirname(mod)
	vim.system({ "go", "list", "-e", "-f", '{{if eq .Name "main"}}{{.Dir}}{{end}}', "./..." }, { cwd = raiz, text = true }, vim.schedule_wrap(function(r)
		local items = {}
		for l in (r.stdout or ""):gmatch("[^\r\n]+") do
			local d = vim.fs.normalize(l)
			if d:lower() == dir:lower() then
				return cb(d) -- el archivo abierto ya es de un programa
			end
			items[#items + 1] = { texto = vim.fs.relpath(raiz, d) or d, dir = d }
		end
		if #items == 0 then
			local err = vim.trim(r.stderr or "")
			vim.notify(err ~= "" and err or "Este proyecto no tiene ningún programa (package main)", vim.log.levels.WARN)
		elseif #items == 1 then
			cb(items[1].dir)
		else
			require("editor.selector").abrir({
				titulo = "¿Qué programa?", items = items,
				elegir = function(it) cb(it.dir) end,
			})
		end
	end))
end

--- Argumentos que recibe el programa del proyecto.
function M.argumentos()
	return require("editor.sesion").leer(vim.fn.getcwd()).argumentos or {}
end

--- Separa por espacios; las comillas dobles agrupan.
function M.separar(texto)
	local r, actual, dentro = {}, nil, false
	for c in texto:gmatch(".") do
		if c == '"' then
			dentro, actual = not dentro, actual or ""
		elseif c:match("%s") and not dentro then
			r[#r + 1], actual = actual, nil
		else
			actual = (actual or "") .. c
		end
	end
	r[#r + 1] = actual
	return r
end

function M.pedir_argumentos()
	local unidos = {}
	for _, a in ipairs(M.argumentos()) do
		unidos[#unidos + 1] = (a == "" or a:find("%s")) and '"' .. a .. '"' or a
	end
	vim.ui.input({ prompt = "Argumentos del programa: ", default = table.concat(unidos, " ") }, function(t)
		if t then
			local lista = M.separar(t)
			require("editor.sesion").guardar(vim.fn.getcwd(), { argumentos = #lista > 0 and lista or vim.empty_dict() })
			vim.notify(#lista > 0 and "Ejecutar y Depurar usarán estos argumentos" or "Sin argumentos")
		end
	end)
end

--- Ejecuta el programa de una carpeta.
function M.en(dir, args)
	args = args and #args > 0 and args or M.argumentos()
	require("editor.terminal").correr(vim.list_extend({ "go", "run", "." }, args), dir)
end

--- Busca fallos de seguridad conocidos en las dependencias.
function M.seguridad()
	if hay_go() then
		local mod = vim.fs.find("go.mod", { path = carpeta(), upward = true })[1]
		if not mod then
			return vim.notify("No hay go.mod aquí", vim.log.levels.WARN)
		end
		require("editor.terminal").correr({ "go", "run", "golang.org/x/vuln/cmd/govulncheck@latest", "./..." }, vim.fs.dirname(mod), true)
	end
end

function M.ejecutar(args)
	if hay_go() then
		vim.cmd("silent! wall")
		M.principal(function(dir)
			M.en(dir, args)
		end)
	end
end

function M.probar(todo, args)
	if not hay_go() then
		return
	end
	vim.cmd("silent! wall")
	local dir = carpeta()
	if todo then
		local mod = vim.fs.find("go.mod", { path = dir, upward = true })[1]
		dir = mod and vim.fs.dirname(mod) or dir
	end
	require("editor.terminal").correr(vim.list_extend({ "go", "test", todo and "./..." or "." }, args or {}), dir, true)
end

function M.setup()
	vim.api.nvim_create_user_command("GoRun", function(o)
		M.ejecutar(o.fargs)
	end, { nargs = "*", desc = "Ejecuta el programa; acepta argumentos" })
	vim.api.nvim_create_user_command("GoTest", function(o)
		M.probar(o.bang, o.fargs)
	end, { nargs = "*", bang = true, desc = "Prueba el paquete; con ! todo el proyecto" })

	vim.api.nvim_create_autocmd("FileType", {
		pattern = { "go", "gomod" },
		callback = function(ev)
			vim.bo[ev.buf].expandtab = false
			vim.bo[ev.buf].tabstop, vim.bo[ev.buf].shiftwidth, vim.bo[ev.buf].softtabstop = 4, 4, 0
		end,
	})
end

return M
