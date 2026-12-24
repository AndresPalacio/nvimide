-- Operaciones que modifican el repo. Todas corren dentro de git.async y
-- devuelven true si hubo cambios.
local M = {}
local git = require("visor.git")
local datos = require("visor.datos")
local parse = require("visor.parse")

M.ultimo_borrado = {} -- raíz -> { sha, asunto } del último stash borrado

-- Reemplazables en las pruebas
function M.confirmar(msg)
	return vim.fn.confirm(msg, "&Sí\n&No", 2) == 1
end
function M.preguntar(msg, defecto)
	local r = git.esperar(function(cb)
		vim.ui.input({ prompt = msg, default = defecto }, cb)
	end)
	r = r and vim.trim(r) or ""
	return r ~= "" and r or nil
end

local function aviso(msg)
	vim.notify(msg, vim.log.levels.WARN)
	return false
end
local function info(msg)
	vim.notify(msg)
	return true
end
local function ejecutar(raiz, args, opts)
	local r = git.run(raiz, args, opts)
	if r.code ~= 0 then
		git.error(r)
		return false
	end
	return true
end
local function rutas_de(a)
	return a.ruta_vieja and { a.ruta_vieja, a.ruta } or { a.ruta }
end
local function juntar(archivos)
	local r = {}
	for _, a in ipairs(archivos) do
		vim.list_extend(r, rutas_de(a))
	end
	return r
end

--- Comprueba que no haya archivos del repo sin guardar.
---@param solo? string[] rutas relativas; nil = todo el repo
function M.todo_guardado(raiz, solo)
	local base, pendientes = raiz:lower() .. "/", {}
	local mirar = {}
	for _, r in ipairs(solo or {}) do
		mirar[(base .. r):lower()] = true
	end
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[b].modified and vim.bo[b].buftype == "" then
			local n = vim.fs.normalize(vim.api.nvim_buf_get_name(b))
			if solo and mirar[n:lower()] or not solo and vim.startswith(n:lower(), base) then
				pendientes[#pendientes + 1] = n:sub(#base + 1)
			end
		end
	end
	if #pendientes > 0 then
		return aviso("Guarda primero (:w): " .. table.concat(pendientes, ", "))
	end
	return true
end

-- Cambios ------------------------------------------------------------------

function M.preparar(raiz, archivos)
	local rutas = juntar(archivos)
	if #rutas == 0 or not M.todo_guardado(raiz, rutas) then
		return false
	end
	for _, a in ipairs(archivos) do
		if a.estado == "U" then
			local ok, lineas = pcall(vim.fn.readfile, raiz .. "/" .. a.ruta)
			local texto = ok and "\n" .. table.concat(lineas, "\n") or ""
			if texto:find("\n<<<<<<< ", 1, true) and not M.confirmar(a.ruta .. " aún tiene marcas de conflicto. ¿Prepararlo igual?") then
				return false
			end
		end
	end
	return ejecutar(raiz, vim.list_extend({ "add", "-A", "--" }, rutas))
end

function M.quitar(raiz, archivos)
	local rutas = juntar(archivos)
	if #rutas == 0 then
		return false
	end
	local args = git.hay_head(raiz) and { "restore", "--staged", "--" } or { "rm", "--cached", "-q", "--" }
	return ejecutar(raiz, vim.list_extend(args, rutas))
end

local function parche_de(raiz, ruta, preparado)
	local args = {
		"diff", "-U0", "--inter-hunk-context=0", "--no-ext-diff", "--no-textconv", "--no-renames",
		"--src-prefix=a/", "--dst-prefix=b/",
	}
	if preparado then
		args[#args + 1] = "--cached"
	end
	local r = git.run(raiz, vim.list_extend(args, { "--", ruta }))
	return parse.bloques(r.stdout)
end

--- Prepara, quita o descarta el bloque bajo una línea.
---@param que "preparar"|"quitar"|"descartar"
function M.bloque(raiz, ruta, que, lado, linea)
	if not M.todo_guardado(raiz, { ruta }) then
		return false
	end
	local cabecera, bloques = parche_de(raiz, ruta, que == "quitar")
	local b = parse.bloque_en(bloques, lado, linea)
	if not cabecera or not b then
		return aviso("No hay ningún cambio en esta línea")
	end
	local args = { "apply", "--unidiff-zero", "--whitespace=nowarn" }
	if que == "descartar" then
		if not M.confirmar("¿Descartar este bloque de " .. ruta .. "?") or not M.respaldar(raiz, ruta) then
			return false
		end
		args[#args + 1] = "--reverse"
	else
		args[#args + 1] = "--cached"
		if que == "quitar" then
			args[#args + 1] = "--reverse"
		end
	end
	args[#args + 1] = "-"
	return ejecutar(raiz, args, { stdin = cabecera .. b.texto })
end

--- Desde un archivo normal, fuera del visor.
function M.bloque_suelto(raiz, ruta, linea)
	git.async(function()
		if M.bloque(raiz, ruta, "preparar", "nuevo", linea) then
			vim.notify("Bloque preparado")
			vim.api.nvim_exec_autocmds("User", { pattern = "VisorCambio" })
		end
	end)
end

--- Copia el archivo antes de perder cambios. Devuelve la ruta de la copia.
function M.respaldar(raiz, ruta)
	local origen = raiz .. "/" .. ruta
	if not vim.uv.fs_lstat(origen) then
		return "" -- ya no existe en disco: no hay nada que perder
	end
	local ms = math.floor(vim.uv.hrtime() / 1e6) % 1000
	local destino = ("%s/visor-descartes/%s-%s-%03d/%s"):format(
		vim.fn.stdpath("state"), vim.fs.basename(raiz), os.date("%Y%m%d-%H%M%S"), ms, ruta)
	vim.fn.mkdir(vim.fs.dirname(destino), "p")
	local ok, err = vim.uv.fs_copyfile(origen, destino)
	if not ok then
		vim.notify("No se descartó nada: falló la copia de respaldo. " .. tostring(err), vim.log.levels.ERROR)
		return nil
	end
	return destino
end

function M.descartar(raiz, a)
	if a.estado == "U" then
		return aviso("Resuelve el conflicto en el archivo")
	elseif a.submodulo or a.ruta:sub(-1) == "/" then
		return aviso("Es otro repo: ábrelo con ;p")
	elseif not M.todo_guardado(raiz, { a.ruta }) then
		return false
	end
	local nuevo = a.estado == "?"
	local msg = nuevo and "¿Borrar el archivo nuevo %s?" or "¿Descartar los cambios de %s?"
	if not M.confirmar(msg:format(a.ruta)) then
		return false
	end
	local copia = M.respaldar(raiz, a.ruta)
	if not copia then
		return false
	end
	if nuevo then
		local ok, err = vim.uv.fs_unlink(raiz .. "/" .. a.ruta)
		if not ok then
			return aviso(err)
		end
	elseif not ejecutar(raiz, { "restore", "--worktree", "--", a.ruta }) then
		return false
	end
	return info(copia ~= "" and "Descartado. Copia en " .. copia or "Restaurado")
end

function M.commit(raiz, mensaje)
	local r = git.run(raiz, { "commit", "--cleanup=strip", "-F", "-" }, { stdin = mensaje })
	if r.code ~= 0 then
		git.error(r)
		return false
	end
	return info(vim.split(vim.trim(r.stdout), "\n")[1])
end

-- Stash --------------------------------------------------------------------

--- Guarda todo, o solo los archivos marcados.
function M.stash_crear(raiz, marcados, estado)
	if #estado.conflictos > 0 then
		return aviso("Resuelve los conflictos antes de guardar un stash")
	elseif not estado.oid then
		return aviso("Hace falta al menos un commit para usar stash")
	elseif #estado.sin_preparar + #estado.preparados == 0 then
		return aviso("No hay cambios que guardar")
	elseif not M.todo_guardado(raiz) then
		return false
	end
	local args = { "stash", "push", "--include-untracked", "-m" }
	local rutas = juntar(marcados)
	if #rutas > 0 then
		-- git mete en el stash todo lo preparado, aunque no se le pida.
		local elegido = {}
		for _, r in ipairs(rutas) do
			elegido[r] = true
		end
		for _, a in ipairs(estado.preparados) do
			if not elegido[a.ruta] then
				return aviso(a.ruta .. " está preparado y git lo incluiría también. Márcalo o quítalo de preparados")
			end
		end
	end
	local nombre = M.preguntar(#marcados > 0 and ("Nombre del stash (%d archivos): "):format(#marcados) or "Nombre del stash (todo): ")
	if not nombre then
		return false
	end
	args[#args + 1] = nombre
	if #rutas > 0 then
		args[#args + 1] = "--"
		vim.list_extend(args, rutas)
	end
	return ejecutar(raiz, args) and info("Stash guardado: " .. nombre)
end

--- El índice puede haber cambiado desde que se dibujó la lista.
local function referencia(raiz, sha)
	for _, s in ipairs(datos.stashes(raiz)) do
		if s.sha == sha then
			return "stash@{" .. s.indice .. "}"
		end
	end
	aviso("Ese stash ya no existe")
end

function M.stash_aplicar(raiz, s, quitar)
	if not M.todo_guardado(raiz) then
		return false
	end
	local r = git.run(raiz, { "stash", "apply", s.sha })
	if r.code ~= 0 then
		git.error({ code = r.code, stdout = "", stderr = vim.trim(r.stderr .. "\n" .. r.stdout) .. "\nEl stash se conserva." })
		return true -- puede haber dejado conflictos: hay que refrescar
	end
	if quitar then
		local ref = referencia(raiz, s.sha)
		if not ref or not ejecutar(raiz, { "stash", "drop", "-q", ref }) then
			return true
		end
		M.ultimo_borrado[raiz] = s
	end
	return info(quitar and "Stash aplicado y quitado" or "Stash aplicado")
end

function M.stash_borrar(raiz, s)
	if not M.confirmar("¿Borrar el stash?\n" .. s.asunto) then
		return false
	end
	local ref = referencia(raiz, s.sha)
	if not ref or not ejecutar(raiz, { "stash", "drop", "-q", ref }) then
		return false
	end
	M.ultimo_borrado[raiz] = s
	return info("Stash borrado. Pulsa u para recuperarlo")
end

function M.stash_recuperar(raiz)
	local s = M.ultimo_borrado[raiz]
	if not s then
		return aviso("No hay ningún stash borrado en esta sesión")
	end
	if not ejecutar(raiz, { "stash", "store", "-m", s.asunto, s.sha }) then
		return false
	end
	M.ultimo_borrado[raiz] = nil
	return info("Stash recuperado")
end

function M.stash_a_rama(raiz, s)
	if not M.todo_guardado(raiz) then
		return false
	end
	local nombre = M.preguntar("Rama nueva con este stash: ")
	local ref = nombre and referencia(raiz, s.sha)
	return ref and ejecutar(raiz, { "stash", "branch", nombre, ref }) and info("En la rama " .. nombre)
end

-- Remoto -------------------------------------------------------------------

local function linea(raiz, args)
	local r = git.run(raiz, args)
	return r.code == 0 and vim.trim(r.stdout) or nil
end

--- Rama actual, su rama remota (o nil) y el servidor que le toca.
local function destino(raiz)
	local rama = linea(raiz, { "symbolic-ref", "--short", "-q", "HEAD" })
	if not rama then
		aviso("No estás en ninguna rama")
		return nil
	end
	local remoto = linea(raiz, { "config", "branch." .. rama .. ".remote" })
	local arriba = linea(raiz, { "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}" })
	if not remoto or remoto == "." then
		local lista = vim.split(linea(raiz, { "remote" }) or "", "\n", { trimempty = true })
		remoto = vim.tbl_contains(lista, "origin") and "origin" or lista[1]
	end
	if not remoto then
		aviso("Este repo no tiene ningún servidor configurado (git remote add)")
		return nil
	end
	return rama, arriba, remoto
end

function M.subir(raiz)
	local rama, arriba, remoto = destino(raiz)
	if not rama then
		return false
	end
	local cuantos
	if arriba then
		cuantos = tonumber(linea(raiz, { "rev-list", "--count", "@{upstream}..HEAD" }))
		if cuantos == 0 then
			return aviso("No hay commits por subir")
		end
	end
	-- Sin usuario ni clave, por si la dirección los lleva dentro.
	local url = (linea(raiz, { "remote", "get-url", "--push", remoto }) or remoto):gsub("://[^/@]*@", "://")
	local que = arriba and ("¿Subir %d %s de %s a %s?"):format(cuantos, cuantos == 1 and "commit" or "commits", rama, arriba)
		or ("¿Publicar la rama nueva %s en %s?"):format(rama, remoto)
	if not M.confirmar(que .. "\n" .. url) then
		return false
	end
	vim.notify("Subiendo...")
	local args = { "push", "--set-upstream", remoto, "refs/heads/" .. rama }
	if arriba then
		local mezcla = linea(raiz, { "config", "branch." .. rama .. ".merge" })
		args = { "push", remoto, "refs/heads/" .. rama .. ":" .. mezcla }
	end
	return ejecutar(raiz, args) and info("Subido")
end

function M.bajar(raiz)
	local rama, arriba = destino(raiz)
	if not rama then
		return false
	elseif not arriba then
		return aviso("La rama " .. rama .. " todavía no está en el servidor")
	elseif not M.todo_guardado(raiz) then
		return false
	end
	vim.notify("Trayendo cambios...")
	if not ejecutar(raiz, { "fetch", "--quiet" }) then
		return false
	end
	local n = vim.split(linea(raiz, { "rev-list", "--left-right", "--count", "HEAD...@{upstream}" }) or "0\t0", "\t")
	local mios, suyos = tonumber(n[1]), tonumber(n[2])
	if suyos == 0 then
		return info("Ya estás al día")
	elseif mios > 0 then
		aviso(("Hay %d commits tuyos y %d del servidor: únelos en la terminal con git pull --rebase o git merge"):format(mios, suyos))
		return true
	end
	return ejecutar(raiz, { "merge", "--ff-only", "--quiet", "@{upstream}" })
		and info(("Traídos %d %s"):format(suyos, suyos == 1 and "commit" or "commits"))
end

function M.consultar(raiz)
	vim.notify("Mirando si hay novedades...")
	return ejecutar(raiz, { "fetch", "--quiet" }) and info("Consultado. ↓ en el panel indica commits nuevos")
end

-- Ramas --------------------------------------------------------------------

function M.cambiar_rama(raiz, rama)
	if rama.actual then
		return aviso("Ya estás en esa rama")
	elseif not M.todo_guardado(raiz) then
		return false
	end
	local args = { "switch", rama.nombre }
	if rama.remota then
		local corto = rama.ref:match("^refs/remotes/[^/]+/(.+)$")
		local existe = git.run(raiz, { "show-ref", "--verify", "-q", "refs/heads/" .. corto }).code == 0
		args = existe and { "switch", corto } or { "switch", "--track", rama.nombre }
	end
	return ejecutar(raiz, args) and info("En la rama " .. git.rama(raiz))
end

function M.crear_rama(raiz, desde)
	if not M.todo_guardado(raiz) then
		return false
	end
	local nombre = M.preguntar("Rama nueva desde " .. (desde and desde.nombre or "HEAD") .. ": ")
	if not nombre then
		return false
	end
	local args = { "switch", "--no-track", "-c", nombre }
	args[#args + 1] = desde and desde.ref or nil
	return ejecutar(raiz, args) and info("En la rama " .. nombre)
end

return M
