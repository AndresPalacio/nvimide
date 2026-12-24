-- Funciones puras que convierten la salida de git (-z) en tablas.
local M = {}

local function campos(s)
	local t = vim.split(s, "\0", { plain = true })
	if t[#t] == "" then
		t[#t] = nil
	end
	return t
end
M.campos = campos

--- git status --porcelain=v2 -z --branch
function M.status(salida)
	local s = { rama = "", sin_preparar = {}, preparados = {}, conflictos = {}, delante = 0, detras = 0 }
	local t, i = campos(salida), 1
	while i <= #t do
		local l = t[i]
		local tipo = l:sub(1, 1)
		if tipo == "#" then
			local clave, valor = l:match("^# branch%.(%S+) (.*)$")
			if clave == "head" then
				s.rama = valor
			elseif clave == "oid" then
				s.oid = valor ~= "(initial)" and valor or nil
			elseif clave == "upstream" then
				s.upstream = valor
			elseif clave == "ab" then
				local a, b = valor:match("%+(%d+) %-(%d+)")
				s.delante, s.detras = tonumber(a), tonumber(b)
			end
		elseif tipo == "1" or tipo == "2" then
			local x, y, sub, resto = l:match("^%d (.)(.) (%S+) %S+ %S+ %S+ %S+ %S+ (.*)$")
			local ruta, vieja = resto, nil
			if tipo == "2" then
				ruta = resto:match("^%S+ (.*)$")
				i = i + 1
				vieja = t[i]
			end
			local modulo = sub:sub(1, 1) == "S" or nil
			if x ~= "." then
				s.preparados[#s.preparados + 1] = {
					estado = x, ruta = ruta, submodulo = modulo, ruta_vieja = (x == "R" or x == "C") and vieja or nil,
				}
			end
			if y ~= "." then
				s.sin_preparar[#s.sin_preparar + 1] = {
					estado = y, ruta = ruta, submodulo = modulo, ruta_vieja = (y == "R" or y == "C") and vieja or nil,
				}
			end
		elseif tipo == "u" then
			local ruta = l:match("^u %S+ %S+ %S+ %S+ %S+ %S+ %S+ %S+ %S+ (.*)$")
			s.conflictos[#s.conflictos + 1] = { estado = "U", ruta = ruta }
		elseif tipo == "?" then
			s.sin_preparar[#s.sin_preparar + 1] = { estado = "?", ruta = l:sub(3) }
		end
		i = i + 1
	end
	return s
end

--- git diff --numstat -z: ruta -> { mas, menos, binario }
function M.numstat(salida)
	local r, t, i = {}, campos(salida), 1
	while i <= #t do
		local mas, menos, ruta = t[i]:match("^(%S+)\t(%S+)\t(.*)$")
		if mas then
			if ruta == "" then -- renombrado: siguen la ruta vieja y la nueva
				ruta = t[i + 2]
				i = i + 2
			end
			r[ruta] = { mas = tonumber(mas) or 0, menos = tonumber(menos) or 0, binario = mas == "-" or nil }
		end
		i = i + 1
	end
	return r
end

--- git diff-tree -r -z --raw
function M.raw(salida)
	local r, t, i = {}, campos(salida), 1
	while i <= #t do
		local m1, m2, estado = t[i]:match("^:(%d+) (%d+) %S+ %S+ (%a)")
		if estado then
			local a = { estado = estado, submodulo = (m1 == "160000" or m2 == "160000") or nil }
			if estado == "R" or estado == "C" then
				a.ruta_vieja, a.ruta = t[i + 1], t[i + 2]
				i = i + 2
			else
				a.ruta = t[i + 1]
				i = i + 1
			end
			r[#r + 1] = a
		end
		i = i + 1
	end
	return r
end

--- Agrupa campos separados por NUL en registros con nombre.
local function registros(salida, nombres)
	local t = vim.split(salida, "\0", { plain = true })
	local r = {}
	for i = 1, #t - #nombres + 1, #nombres do
		local reg = {}
		for j, n in ipairs(nombres) do
			reg[n] = t[i + j - 1]
		end
		r[#r + 1] = reg
	end
	return r
end

M.FORMATO_LOG = "--format=%H%x00%P%x00%an%x00%ar%x00%D%x00%s"
function M.log(salida)
	local r = registros(salida, { "sha", "padres", "autor", "fecha", "refs", "asunto" })
	for _, c in ipairs(r) do
		c.padres = vim.split(c.padres, " ", { trimempty = true })
	end
	return r
end

M.FORMATO_STASH = "--format=%H%x00%P%x00%cr%x00%gs"
function M.stash(salida)
	local r = registros(salida, { "sha", "padres", "fecha", "asunto" })
	for i, s in ipairs(r) do
		s.indice = i - 1
		s.padres = vim.split(s.padres, " ", { trimempty = true })
	end
	return r
end

M.FORMATO_RAMAS = "--format=%(HEAD)%00%(refname)%00%(refname:short)%00%(committerdate:relative)%00%(symref)%00%(subject)"
function M.ramas(salida)
	local r = {}
	for linea in salida:gmatch("[^\n]+") do
		local c = vim.split(linea, "\0", { plain = true })
		if c[2] and c[5] == "" then -- symref: origin/HEAD, se omite
			r[#r + 1] = {
				actual = c[1] == "*", ref = c[2], nombre = c[3], fecha = c[4], asunto = c[6],
				remota = vim.startswith(c[2], "refs/remotes/"),
			}
		end
	end
	return r
end

--- Convierte rutas en un árbol: { nombre, ruta, hijos } o { nombre, ruta }.
function M.arbol(rutas)
	local raiz = { hijos = {}, dirs = {} }
	local vistas = {}
	for _, ruta in ipairs(rutas) do
		if not vistas[ruta] then -- un conflicto aparece varias veces
			vistas[ruta] = true
			local nodo, partes, hasta = raiz, vim.split(ruta, "/", { plain = true, trimempty = true }), nil
			for i = 1, #partes - 1 do
				hasta = hasta and hasta .. "/" .. partes[i] or partes[i]
				local d = nodo.dirs[partes[i] ]
				if not d then
					d = { nombre = partes[i], ruta = hasta, hijos = {}, dirs = {} }
					nodo.dirs[partes[i] ] = d
					nodo.hijos[#nodo.hijos + 1] = d
				end
				nodo = d
			end
			nodo.hijos[#nodo.hijos + 1] = { nombre = partes[#partes], ruta = ruta }
		end
	end
	local function ordenar(n)
		table.sort(n.hijos, function(a, b)
			if (a.hijos ~= nil) ~= (b.hijos ~= nil) then
				return a.hijos ~= nil
			end
			local x, y = a.nombre:lower(), b.nombre:lower()
			return x < y or x == y and a.nombre < b.nombre
		end)
		for _, h in ipairs(n.hijos) do
			if h.hijos then
				ordenar(h)
			end
		end
	end
	ordenar(raiz)
	return raiz
end

--- Separa un parche -U0 de un archivo en cabecera y bloques.
function M.bloques(parche)
	local inicio = parche:find("\n@@ ", 1, true)
	if not inicio then
		return nil, {}
	end
	local cabecera, r, pos = parche:sub(1, inicio), {}, inicio + 1
	while pos do
		local sig = parche:find("\n@@ ", pos, true)
		local texto = parche:sub(pos, sig or #parche)
		local vi, vn, ni, nn = texto:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
		r[#r + 1] = {
			texto = texto,
			viejo = { tonumber(vi), tonumber(vn) or 1 },
			nuevo = { tonumber(ni), tonumber(nn) or 1 },
		}
		pos = sig and sig + 1
	end
	return cabecera, r
end

--- Bloque que cubre una línea de un lado ("viejo" o "nuevo").
function M.bloque_en(bloques, lado, linea)
	for _, b in ipairs(bloques) do
		local ini, n = b[lado][1], b[lado][2]
		-- Sin líneas en este lado: el cambio cae entre ini e ini + 1.
		local fin = n == 0 and ini + 1 or ini + n - 1
		if linea >= ini and linea <= fin then
			return b
		end
	end
end

return M
