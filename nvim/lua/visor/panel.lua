-- Panel izquierdo: carga la vista activa, la dibuja y sigue al cursor.
local M = {}
local git = require("visor.git")
local datos = require("visor.datos")
local diff = require("visor.diff")
local iconos = require("editor.iconos")
local ns = vim.api.nvim_create_namespace("visor")

M.VISTAS = { "Cambios", "Stash", "Historial", "Ramas", "Árbol" }
M.ARBOL = 5
local GRUPOS = { { "conflictos", "Conflictos" }, { "sin_preparar", "Sin preparar" }, { "preparados", "Preparados" } }
local COLOR = { M = "Changed", A = "Added", ["?"] = "Added", D = "Removed", R = "VisorRama", C = "VisorRama", U = "DiagnosticError" }

-- Dibujo -------------------------------------------------------------------

--- Añade una línea hecha de trozos { texto, color }.
local function linea(e, item, ...)
	local texto, colores = "", {}
	for _, t in ipairs({ ... }) do
		local s = t[1]:gsub("[\r\n%z]", " ")
		if t[2] and s ~= "" then
			colores[#colores + 1] = { #texto, #texto + #s, t[2] }
		end
		texto = texto .. s
	end
	e.lineas[#e.lineas + 1] = { texto = texto, colores = colores, item = item }
end

local function archivo(e, a, sangria)
	local marcado = e.marcas[a.ruta] and (a.grupo == "sin_preparar" or a.grupo == "preparados")
	local cuenta = {}
	if a.binario then
		cuenta = { { "  bin", "VisorTenue" } }
	elseif a.mas then
		cuenta = { { "  +" .. a.mas, "Added" }, { " -" .. a.menos, "Removed" } }
	end
	local nombre, dir = vim.fs.basename(a.ruta), vim.fs.dirname(a.ruta)
	if a.ruta:sub(-1) == "/" then
		nombre, dir = a.ruta, "."
	end
	linea(e, { tipo = "archivo", archivo = a, clave = a.grupo .. ":" .. (a.dueno or "") .. ":" .. a.ruta },
		{ sangria }, { marcado and "●" or " ", "VisorMarca" },
		{ a.estado .. " ", COLOR[a.estado] or "Changed" }, { iconos.de(a.ruta) .. " " .. nombre },
		{ a.ruta_vieja and "  ← " .. vim.fs.basename(a.ruta_vieja) or "", "VisorTenue" },
		cuenta[1] or { "" }, cuenta[2] or { "" }, { dir ~= "." and "  " .. dir or "", "VisorTenue" })
end

--- Archivos de un commit, stash o rama desplegado.
local function hijos(e, clave)
	local lista = e.abiertos[clave] and e.archivos[clave]
	for _, a in ipairs(lista or {}) do
		archivo(e, a, "  ")
	end
	if lista and #lista == 0 then
		linea(e, nil, { "    sin cambios", "VisorTenue" })
	end
end
local function flecha(e, clave)
	return { e.abiertos[clave] and "▾ " or "▸ ", "VisorTenue" }
end

local dibujar_vista = {
	function(e)
		local s = e.datos
		for _, g in ipairs(GRUPOS) do
			local lista = s[g[1]]
			if #lista > 0 then
				linea(e, { tipo = "grupo", grupo = g[1], clave = "grupo:" .. g[1] }, { ("%s (%d)"):format(g[2], #lista), "VisorTitulo" })
				for _, a in ipairs(lista) do
					a.grupo = g[1]
					archivo(e, a, "")
				end
				linea(e, nil, { "" })
			end
		end
		if #s.conflictos + #s.sin_preparar + #s.preparados == 0 then
			linea(e, nil, { " Sin cambios", "VisorTenue" })
		end
	end,
	function(e)
		for _, s in ipairs(e.datos) do
			linea(e, { tipo = "stash", dato = s, clave = s.sha }, flecha(e, s.sha), { s.asunto }, { "  " .. s.fecha, "VisorTenue" })
			hijos(e, s.sha)
		end
		if #e.datos == 0 then
			linea(e, nil, { " No hay stashes. Créalos con S en Cambios", "VisorTenue" })
		end
	end,
	function(e)
		if e.solo then
			linea(e, nil, { " Solo " .. e.solo .. "  (f: ver todo)", "VisorRama" })
		end
		for _, c in ipairs(e.datos) do
			linea(e, { tipo = "commit", dato = c, clave = c.sha }, flecha(e, c.sha), { c.sha:sub(1, 7) .. " ", "VisorSha" }, { c.asunto },
				{ c.refs ~= "" and "  (" .. c.refs .. ")" or "", "VisorRama" },
				{ "  " .. c.autor .. ", " .. c.fecha, "VisorTenue" })
			hijos(e, c.sha)
		end
		if #e.datos == 0 then
			linea(e, nil, { " Sin commits todavía", "VisorTenue" })
		elseif #e.datos >= e.cuantos then
			linea(e, { tipo = "mas", clave = "mas" }, { " + cargar más", "VisorTenue" })
		end
	end,
	function(e)
		for _, remota in ipairs({ false, true }) do
			local titulo = false
			for _, r in ipairs(e.datos) do
				if r.remota == remota then
					if not titulo then
						linea(e, nil, { remota and "Remotas" or "Locales", "VisorTitulo" })
						titulo = true
					end
					linea(e, { tipo = "rama", dato = r, clave = r.ref }, flecha(e, r.ref),
						{ (r.actual and "* " or "") .. r.nombre, r.actual and "VisorRama" or nil },
						{ "  " .. r.fecha .. "  " .. r.asunto, "VisorTenue" })
					hijos(e, r.ref)
				end
			end
		end
	end,
	function(e)
		-- Estado de cada archivo y carpetas que contienen cambios
		local estado, con_cambios = {}, {}
		for _, g in ipairs({ "preparados", "sin_preparar", "conflictos" }) do
			for _, a in ipairs(e.estado[g]) do
				a.grupo = g
				estado[a.ruta] = a
				for dir in vim.fs.parents(a.ruta) do
					con_cambios[dir] = true
				end
			end
		end
		local function nivel(nodo, sangria)
			for _, n in ipairs(nodo.hijos) do
				local clave = "arbol:" .. n.ruta
				if n.hijos then
					local abierta = e.abiertos[clave]
					linea(e, { tipo = "carpeta", clave = clave }, { sangria }, { abierta and "▾ " or "▸ ", "VisorTenue" },
						{ iconos.carpeta .. " " .. n.nombre, "Directory" }, { con_cambios[n.ruta] and " ●" or "", "Changed" })
					if abierta then
						nivel(n, sangria .. "  ")
					end
				else
					local a = estado[n.ruta]
					local color = a and (COLOR[a.estado] or "Changed")
					linea(e, { tipo = "archivo", clave = clave, archivo = a or { grupo = "arbol", estado = " ", ruta = n.ruta } },
						{ sangria .. "  " }, { iconos.de(n.nombre) .. " " .. n.nombre, color }, { a and "  " .. a.estado or "", color })
				end
			end
		end
		nivel(e.datos, "")
		if #e.datos.hijos == 0 then
			linea(e, nil, { " Repo vacío", "VisorTenue" })
		end
	end,
}

function M.dibujar(e)
	if not vim.api.nvim_buf_is_valid(e.buf) or not vim.api.nvim_win_is_valid(e.win.panel) then
		return
	end
	local antes = M.item(e)
	local fila = vim.api.nvim_win_get_cursor(e.win.panel)[1]
	e.lineas = {}
	local s = e.estado
	local pos = (s.delante > 0 and " ↑" .. s.delante or "") .. (s.detras > 0 and " ↓" .. s.detras or "")
	linea(e, nil, { " " .. vim.fs.basename(e.raiz) .. "  ", "Title" }, { iconos.rama .. " " .. s.rama .. pos, "VisorRama" })
	local pestanas = {}
	for i, v in ipairs(M.VISTAS) do
		pestanas[i] = { (" %d %s "):format(i, v), i == e.vista and "VisorPestanaActiva" or "VisorPestana" }
	end
	-- Si no caben, las inactivas muestran solo su número.
	local total = 0
	for _, p in ipairs(pestanas) do
		total = total + vim.fn.strdisplaywidth(p[1])
	end
	if total > vim.api.nvim_win_get_width(e.win.panel) then
		for i, p in ipairs(pestanas) do
			p[1] = i == e.vista and p[1] or (" %d "):format(i)
		end
	end
	e.zonas = {} -- columnas de cada pestaña, para el ratón
	local col = 1
	for i, p in ipairs(pestanas) do
		local ancho = vim.fn.strdisplaywidth(p[1])
		e.zonas[i] = { col, col + ancho - 1 }
		col = col + ancho
	end
	linea(e, nil, unpack(pestanas))
	linea(e, nil, { "" })
	if e.datos then
		dibujar_vista[e.vista](e)
	end

	local textos = {}
	for i, l in ipairs(e.lineas) do
		textos[i] = l.texto
	end
	vim.bo[e.buf].modifiable = true
	vim.api.nvim_buf_set_lines(e.buf, 0, -1, false, textos)
	vim.bo[e.buf].modifiable = false
	vim.api.nvim_buf_clear_namespace(e.buf, ns, 0, -1)
	for i, l in ipairs(e.lineas) do
		for _, c in ipairs(l.colores) do
			vim.api.nvim_buf_set_extmark(e.buf, ns, i - 1, c[1], { end_col = c[2], hl_group = c[3] })
		end
	end

	-- El cursor sigue al mismo elemento; si ya no está, al más cercano.
	local destino
	for i, l in ipairs(e.lineas) do
		if antes and l.item and l.item.clave == antes.clave then
			destino = i
		end
	end
	if not destino then
		fila = math.max(4, math.min(fila, #e.lineas))
		for d = 0, #e.lineas do
			for _, i in ipairs({ fila + d, fila - d }) do
				local it = e.lineas[i] and e.lineas[i].item
				if not destino and it and it.tipo ~= "grupo" and it.tipo ~= "mas" then
					destino = i
				end
			end
		end
	end
	vim.api.nvim_win_set_cursor(e.win.panel, { destino or math.min(fila, #e.lineas), 0 })
end

function M.item(e)
	if not vim.api.nvim_win_is_valid(e.win.panel) then
		return nil
	end
	local l = e.lineas[vim.api.nvim_win_get_cursor(e.win.panel)[1]]
	return l and l.item
end

-- Carga --------------------------------------------------------------------

--- Archivos de un commit, stash o rama. Los SHA no cambian: se guardan.
function M.cargar_archivos(e, it)
	if e.archivos[it.clave] then
		return e.archivos[it.clave]
	end
	local leer = { commit = datos.de_commit, stash = datos.de_stash, rama = datos.de_rama }
	local lista, err = leer[it.tipo](e.raiz, it.dato)
	if not lista then
		git.error(err)
		return nil
	end
	for _, a in ipairs(lista) do
		a.grupo, a.dueno = it.tipo, it.clave
		a.etiqueta = it.tipo == "rama" and it.dato.nombre or it.tipo == "stash" and "stash" or nil
	end
	e.archivos[it.clave] = lista
	return lista
end

--- Muestra el diff del elemento bajo el cursor.
function M.previsualizar(e)
	local it = M.item(e)
	if not it then
		return
	end
	if it.tipo == "archivo" then
		diff.mostrar(e, it.archivo)
	elseif it.tipo == "commit" or it.tipo == "stash" then
		git.async(function()
			local lista = M.cargar_archivos(e, it)
			local ahora = M.item(e)
			if lista and ahora and ahora.clave == it.clave then
				local elegido = lista[1]
				for _, a in ipairs(lista) do
					if a.ruta == e.solo then
						elegido = a
					end
				end
				diff.mostrar(e, elegido)
			end
		end)
	end
end

function M.desplegar(e, it)
	git.async(function()
		if e.abiertos[it.clave] then
			e.abiertos[it.clave] = nil
		elseif M.cargar_archivos(e, it) then
			e.abiertos[it.clave] = true
		end
		M.dibujar(e)
	end)
end

--- Relee el repo y redibuja. Si llegan varias a la vez, gana la última.
function M.refrescar(e)
	e.turno = (e.turno or 0) + 1
	local mio = e.turno
	git.async(function()
		local estado, err = datos.cambios(e.raiz)
		if not estado then
			return git.error(err)
		end
		local d
		if e.vista == 1 then
			d = estado
		elseif e.vista == 2 then
			d = datos.stashes(e.raiz)
		elseif e.vista == 3 then
			d, err = datos.historial(e.raiz, e.cuantos, e.solo)
		elseif e.vista == M.ARBOL then
			local rutas
			rutas, err = datos.rutas(e.raiz)
			d = rutas and require("visor.parse").arbol(rutas)
		else
			d, err = datos.ramas(e.raiz)
			-- Una rama puede moverse: no vale lo guardado.
			for clave in pairs(e.archivos) do
				if vim.startswith(clave, "refs/") then
					e.archivos[clave], e.abiertos[clave] = nil, nil
				end
			end
		end
		if not d then
			return git.error(err)
		end
		if e.turno ~= mio or not vim.api.nvim_tabpage_is_valid(e.tab) then
			return
		end
		local existe = {}
		for _, g in ipairs({ "sin_preparar", "preparados" }) do
			for _, a in ipairs(estado[g]) do
				existe[a.ruta] = true
			end
		end
		for ruta in pairs(e.marcas) do
			if not existe[ruta] then
				e.marcas[ruta] = nil
			end
		end
		e.estado, e.datos = estado, d
		M.dibujar(e)
		local it = M.item(e)
		if it and it.tipo == "carpeta" and e.archivo then
			-- Se conserva el archivo que ya estaba a la vista.
		elseif it and it.tipo ~= "rama" and it.tipo ~= "carpeta" then
			M.previsualizar(e)
		else
			diff.mostrar(e, nil)
		end
		vim.api.nvim_exec_autocmds("User", { pattern = "VisorListo" })
	end)
end

return M
