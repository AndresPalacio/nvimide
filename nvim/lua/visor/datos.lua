-- Lee del repo lo que muestra cada vista. Se usa dentro de git.async.
local M = {}
local git = require("visor.git")
local parse = require("visor.parse")

local function leer(raiz, args)
	local r = git.run(raiz, args)
	if r.code ~= 0 then
		return nil, r
	end
	return r.stdout
end

local function con_cuenta(lista, cuenta)
	for _, a in ipairs(lista) do
		local n = cuenta[a.ruta]
		if n then
			a.mas, a.menos, a.binario = n.mas, n.menos, n.binario
		end
	end
	return lista
end

function M.cambios(raiz)
	local salida, err = leer(raiz, { "status", "--porcelain=v2", "-z", "--branch", "--untracked-files=all" })
	if not salida then
		return nil, err
	end
	local s = parse.status(salida)
	con_cuenta(s.sin_preparar, parse.numstat(leer(raiz, { "diff", "--numstat", "-z", "--no-ext-diff" }) or ""))
	con_cuenta(s.preparados, parse.numstat(leer(raiz, { "diff", "--cached", "--numstat", "-z", "-M", "--no-ext-diff" }) or ""))
	return s
end

--- Archivos que cambian entre dos commits o árboles.
function M.entre(raiz, a, b)
	local salida, err = leer(raiz, { "diff-tree", "-r", "-z", "-M", "--raw", a, b })
	if not salida then
		return nil, err
	end
	local lista = con_cuenta(parse.raw(salida), parse.numstat(leer(raiz, { "diff-tree", "-r", "-z", "-M", "--numstat", a, b }) or ""))
	for _, x in ipairs(lista) do
		x.a, x.b = a, b
	end
	return lista
end

function M.de_commit(raiz, c)
	return M.entre(raiz, c.padres[1] or git.arbol_vacio(raiz), c.sha)
end

--- Un stash guarda los archivos nuevos en un tercer padre.
function M.de_stash(raiz, s)
	local lista, err = M.entre(raiz, s.padres[1], s.sha)
	if lista and s.padres[3] then
		for _, x in ipairs(M.entre(raiz, git.arbol_vacio(raiz), s.padres[3]) or {}) do
			x.estado = "?"
			lista[#lista + 1] = x
		end
	end
	return lista, err
end

function M.de_rama(raiz, rama)
	local base = leer(raiz, { "merge-base", "HEAD", rama.ref })
	if not base then
		return nil, { code = 1, stdout = "", stderr = "Las ramas no tienen historia en común" }
	end
	return M.entre(raiz, vim.trim(base), rama.ref)
end

function M.stashes(raiz)
	-- Falla si nunca hubo un stash: equivale a lista vacía.
	return parse.stash(leer(raiz, { "stash", "list", "-z", parse.FORMATO_STASH }) or "")
end

function M.historial(raiz, cuantos, archivo)
	if not git.hay_head(raiz) then
		return {}
	end
	local args = { "log", "-z", "-n", tostring(cuantos), parse.FORMATO_LOG }
	if archivo then
		vim.list_extend(args, { "--follow", "--", archivo })
	end
	local salida, err = leer(raiz, args)
	return salida and parse.log(salida), err
end

function M.ramas(raiz)
	local salida, err = leer(raiz, { "for-each-ref", "--sort=-committerdate", parse.FORMATO_RAMAS, "refs/heads", "refs/remotes" })
	return salida and parse.ramas(salida), err
end

--- Todas las rutas del repo, menos las ignoradas por git.
function M.rutas(raiz)
	local salida, err = leer(raiz, { "ls-files", "-z", "--cached", "--others", "--exclude-standard" })
	if not salida then
		return nil, err
	end
	return parse.campos(salida)
end

return M
