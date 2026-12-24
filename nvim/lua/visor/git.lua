-- Único módulo que ejecuta git. Siempre con lista de argumentos, sin shell.
local M = {}
local propias = setmetatable({}, { __mode = "k" }) -- corrutinas creadas aquí

local function seguir(co, ...)
	local ok, err = coroutine.resume(co, ...)
	if not ok then
		vim.notify(debug.traceback(co, tostring(err)), vim.log.levels.ERROR)
	end
end

--- Ejecuta fn en una corrutina: dentro, M.run no bloquea la interfaz.
function M.async(fn, ...)
	local co = coroutine.create(fn)
	propias[co] = true
	seguir(co, ...)
end

--- Espera una función con callback, desde una corrutina de M.async.
function M.esperar(iniciar)
	local co = coroutine.running()
	assert(co and propias[co], "esperar() fuera de async()")
	iniciar(vim.schedule_wrap(function(...)
		seguir(co, ...)
	end))
	return coroutine.yield()
end

---@return {code:integer, stdout:string, stderr:string}
function M.run(cwd, args, opts)
	opts = opts or {}
	local cmd = {
		"git", "--no-optional-locks", "--literal-pathspecs",
		"-c", "core.quotepath=false", "-c", "color.ui=false", "-c", "core.commentChar=#",
	}
	vim.list_extend(cmd, args)
	local sys = { cwd = cwd, text = false, stdin = opts.stdin, env = { GIT_TERMINAL_PROMPT = "0" } }
	local co = coroutine.running()
	local ok, r
	if co and propias[co] then
		r = M.esperar(function(cb)
			ok, r = pcall(vim.system, cmd, sys, cb)
			if not ok then
				cb({ code = -1, stdout = "", stderr = tostring(r) })
			end
		end)
	else
		ok, r = pcall(function()
			return vim.system(cmd, sys):wait()
		end)
		r = ok and r or { code = -1, stdout = "", stderr = tostring(r) }
	end
	r.stdout, r.stderr = r.stdout or "", r.stderr or ""
	return r
end

--- Muestra el error de git tal cual.
function M.error(r)
	local msg = vim.trim(r.stderr ~= "" and r.stderr or r.stdout)
	vim.notify(msg ~= "" and msg or ("git terminó con código " .. r.code), vim.log.levels.ERROR)
end

local function una_linea(r)
	return r.code == 0 and vim.trim(r.stdout) or nil
end

--- Raíz del repo que contiene la ruta (archivo o carpeta), o nil.
function M.raiz(ruta)
	local dir = vim.fn.isdirectory(ruta) == 1 and ruta or vim.fs.dirname(ruta)
	if vim.fn.isdirectory(dir) == 0 then
		return nil
	end
	local r = una_linea(M.run(dir, { "rev-parse", "--show-toplevel" }))
	return r and r ~= "" and vim.fs.normalize(r) or nil
end

--- Ruta relativa a la raíz, resolviendo enlaces y mayúsculas de Windows.
function M.relativa(raiz, ruta)
	ruta = vim.fs.normalize(vim.uv.fs_realpath(ruta) or ruta)
	raiz = vim.fs.normalize(vim.uv.fs_realpath(raiz) or raiz)
	return vim.fs.relpath(raiz, ruta) or ruta
end

function M.rama(raiz)
	return una_linea(M.run(raiz, { "symbolic-ref", "--short", "-q", "HEAD" }))
		or una_linea(M.run(raiz, { "rev-parse", "--short", "HEAD" }))
		or ""
end

function M.hay_head(raiz)
	return M.run(raiz, { "rev-parse", "--verify", "-q", "HEAD" }).code == 0
end

--- Árbol vacío, para comparar el primer commit. Vale para SHA-1 y SHA-256.
function M.arbol_vacio(raiz)
	return una_linea(M.run(raiz, { "hash-object", "-t", "tree", "--stdin" }, { stdin = "" }))
end

return M
