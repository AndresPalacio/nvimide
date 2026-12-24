-- Uso: nvim --headless -l tests/run.lua [grupo]
-- Grupos: Datos, Preparar, Commit, Stash, Historial, Interfaz, Editor, Raton, Remoto,
-- Pantalla, Depurar, Ejecutar, Saltos,
-- Cambio, Cursores, Edicion, Generar, Cobertura, Avanzado. Cada uno
-- es independiente, así que pueden correr en paralelo.
-- Crea repos en una carpeta temporal; nunca toca los tuyos.
local aqui = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))))
vim.opt.rtp:prepend(aqui)
vim.o.columns, vim.o.lines = 160, 45
local tmp = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(tmp, "p")
tmp = vim.fs.normalize(vim.uv.fs_realpath(tmp))
vim.env.XDG_STATE_HOME = tmp .. "/estado"
-- Configuración de git aislada
vim.fn.writefile({ "[user]", "name = Prueba", "email = prueba@example.com", "[init]", "defaultBranch = main", "[core]", "autocrlf = false" }, tmp .. "/gitconfig")
vim.env.GIT_CONFIG_GLOBAL = tmp .. "/gitconfig"
vim.env.GIT_CONFIG_NOSYSTEM = "1"

local avisos = {}
vim.notify = function(m) avisos[#avisos + 1] = tostring(m) end
dofile(aqui .. "/init.lua")

local git = require("visor.git")
local parse = require("visor.parse")
local datos = require("visor.datos")
local acc = require("visor.acciones")
local visor = require("visor")
local panel = require("visor.panel")

local respuestas, confirma = {}, true
acc.confirmar = function() return confirma end
acc.preguntar = function() return table.remove(respuestas, 1) end

local ok_n, fallos = 0, {}
local function igual(a, b, que)
	if vim.deep_equal(a, b) then
		ok_n = ok_n + 1
	else
		error(("%s\n  esperado: %s\n  obtenido: %s"):format(que or "", vim.inspect(b), vim.inspect(a)), 2)
	end
end
local function cierto(v, que) igual(not not v, true, que) end

local function sh(dir, ...)
	local r = vim.system({ "git", ... }, { cwd = dir, text = false }):wait()
	if r.code ~= 0 then error("git " .. table.concat({ ... }, " ") .. "\n" .. r.stderr, 2) end
	return r.stdout
end
local function escribir(ruta, texto)
	vim.fn.mkdir(vim.fs.dirname(ruta), "p")
	local f = assert(io.open(ruta, "wb"))
	f:write(texto)
	f:close()
end
local function leer(ruta)
	local f = io.open(ruta, "rb")
	if not f then return nil end
	local t = f:read("*a")
	f:close()
	return t
end
local n = 0
local function repo(archivos)
	n = n + 1
	local d = tmp .. "/repo" .. n
	vim.fn.mkdir(d, "p")
	sh(d, "init", "-q")
	if archivos then
		for r, t in pairs(archivos) do escribir(d .. "/" .. r, t) end
		sh(d, "add", "-A")
		sh(d, "commit", "-qm", "inicial")
	end
	return d
end
local function co(fn)
	local fin, res, err = false, nil, nil
	git.async(function()
		local ok, r = pcall(fn)
		if ok then res = r else err = r end
		fin = true
	end)
	assert(vim.wait(15000, function() return fin end, 5), "tiempo agotado")
	if err then error(err, 0) end
	return res
end
local pedido, activo = _G.arg and _G.arg[1], true
local function grupo(nombre)
	activo = not pedido or vim.startswith(nombre, pedido)
	if activo then print(nombre) end
end
local function prueba(nombre, fn)
	if not activo then return end
	avisos = {}
	local ok, err = xpcall(fn, debug.traceback)
	if ok then
		print("  bien   " .. nombre)
	else
		fallos[#fallos + 1] = nombre
		print("  FALLO  " .. nombre .. "\n" .. err .. "\n  avisos: " .. vim.inspect(avisos))
	end
end
local function cambios(d) return co(function() return datos.cambios(d) end) end
local function lineas(t) return table.concat(t, "\n") .. "\n" end
local DIEZ = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "10" }
local function con(cambios_, fin)
	local t = vim.deepcopy(DIEZ)
	for k, v in pairs(cambios_) do t[k] = v end
	return table.concat(t, fin or "\n") .. (fin or "\n")
end

grupo("Datos")
prueba("status: nuevos, borrados, renombrados, espacios y acentos", function()
	local d = repo({ ["a b.txt"] = con({}), ["ñandú/café.txt"] = con({}), ["viejo.txt"] = con({ [1] = "x" }), ["fuera.txt"] = "z\n" })
	escribir(d .. "/a b.txt", con({ [2] = "dos" }))
	escribir(d .. "/ñandú/café.txt", con({ [3] = "tres" }))
	escribir(d .. "/nuevo uno.go", "package a\n")
	sh(d, "mv", "viejo.txt", "otro nombre.txt")
	os.remove(d .. "/fuera.txt")
	local s = cambios(d)
	local por = {}
	for _, a in ipairs(s.sin_preparar) do por[a.ruta] = a end
	igual(por["a b.txt"].mas, 1)
	igual(por["ñandú/café.txt"].estado, "M")
	igual(por["nuevo uno.go"].estado, "?")
	igual(por["fuera.txt"].estado, "D")
	igual({ s.preparados[1].estado, s.preparados[1].ruta_vieja, s.preparados[1].ruta }, { "R", "viejo.txt", "otro nombre.txt" })
	igual(s.rama, "main")
end)
prueba("bloques: posición de inserciones y borrados", function()
	local cab, b = parse.bloques("diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -2 +2 @@\n-2\n+dos\n@@ -5,0 +6,2 @@\n+a\n+b\n@@ -9 +11,0 @@\n-9\n")
	cierto(cab:match("%+%+%+ b/x\n$"))
	igual(#b, 3)
	igual(b[2].texto, "@@ -5,0 +6,2 @@\n+a\n+b\n")
	igual(parse.bloque_en(b, "nuevo", 7), b[2])
	igual(parse.bloque_en(b, "viejo", 9), b[3])
	igual(parse.bloque_en(b, "nuevo", 12), b[3])
	igual(parse.bloque_en(b, "nuevo", 4), nil)
end)
prueba("búsqueda de repos: worktrees sí, node_modules no", function()
	local base = tmp .. "/arbol"
	for _, p in ipairs({ "uno/.git/x", "g/dos/.git/x", "uno/dentro/.git/x", "node_modules/no/.git/x", "a/b/c/d/e/.git/x" }) do
		escribir(base .. "/" .. p, "")
	end
	escribir(base .. "/arbol/.git", "gitdir: x")
	local r = {}
	require("visor.repos").buscar({ base }, 4, function(x) r[#r + 1] = x:sub(#base + 2) end)
	table.sort(r)
	igual(r, { "arbol", "g/dos", "uno" })
end)

grupo("Preparar, quitar y descartar")
for nombre, fin in pairs({ LF = "\n", CRLF = "\r\n" }) do
	prueba("un solo bloque, " .. nombre, function()
		local d = repo({ ["f.txt"] = con({}, fin) })
		escribir(d .. "/f.txt", con({ [2] = "dos", [8] = "ocho" }, fin))
		cierto(co(function() return acc.bloque(d, "f.txt", "preparar", "nuevo", 8) end))
		igual(sh(d, "show", ":f.txt"), con({ [8] = "ocho" }, fin))
		igual(co(function() return acc.bloque(d, "f.txt", "preparar", "nuevo", 5) end), false)
		cierto(co(function() return acc.bloque(d, "f.txt", "preparar", "viejo", 2) end))
		cierto(co(function() return acc.bloque(d, "f.txt", "quitar", "nuevo", 8) end))
		igual(sh(d, "show", ":f.txt"), con({ [2] = "dos" }, fin))
		cierto(co(function() return acc.bloque(d, "f.txt", "descartar", "nuevo", 8) end))
		igual(leer(d .. "/f.txt"), con({ [2] = "dos" }, fin))
	end)
end
prueba("bloque con autocrlf=true (lo normal en Windows)", function()
	local d = repo({ ["f.txt"] = con({}) })
	sh(d, "config", "core.autocrlf", "true")
	escribir(d .. "/f.txt", con({ [2] = "dos", [8] = "ocho" }, "\r\n"))
	cierto(co(function() return acc.bloque(d, "f.txt", "preparar", "nuevo", 2) end))
	igual(sh(d, "show", ":f.txt"), con({ [2] = "dos" }))
	cierto(co(function() return acc.bloque(d, "f.txt", "descartar", "nuevo", 8) end))
	igual(leer(d .. "/f.txt"), con({ [2] = "dos" }, "\r\n"))
end)
prueba("bloque sin salto de línea final", function()
	local d = repo({ ["f.txt"] = "a\nb" })
	escribir(d .. "/f.txt", "a\nc")
	cierto(co(function() return acc.bloque(d, "f.txt", "preparar", "nuevo", 2) end))
	igual(sh(d, "show", ":f.txt"), "a\nc")
end)
prueba("archivo entero: preparar y quitar, también renombrado y borrado", function()
	local d = repo({ ["a.txt"] = con({}), ["b.txt"] = "b\n" })
	sh(d, "mv", "a.txt", "c[1].txt")
	os.remove(d .. "/b.txt")
	local s = cambios(d)
	cierto(co(function() return acc.preparar(d, s.sin_preparar) end))
	s = cambios(d)
	igual({ #s.sin_preparar, #s.preparados }, { 0, 2 })
	cierto(co(function() return acc.quitar(d, s.preparados) end))
	igual(#cambios(d).preparados, 0)
end)
prueba("quitar en un repo sin commits", function()
	local d = repo()
	escribir(d .. "/a.txt", "a\n")
	sh(d, "add", "-A")
	cierto(co(function() return acc.quitar(d, cambios(d).preparados) end))
	igual(cambios(d).sin_preparar[1].estado, "?")
end)
prueba("descartar: pide confirmación y deja copia", function()
	local d = repo({ ["f.txt"] = "a\n" })
	escribir(d .. "/f.txt", "cambiado\n")
	escribir(d .. "/nuevo.txt", "valioso\n")
	confirma = false
	igual(co(function() return acc.descartar(d, { estado = "M", ruta = "f.txt" }) end), false)
	igual(leer(d .. "/f.txt"), "cambiado\n")
	confirma = true
	cierto(co(function() return acc.descartar(d, { estado = "M", ruta = "f.txt" }) end))
	igual(leer(d .. "/f.txt"), "a\n")
	cierto(co(function() return acc.descartar(d, { estado = "?", ruta = "nuevo.txt" }) end))
	igual(leer(d .. "/nuevo.txt"), nil)
	igual(leer(avisos[#avisos]:match("Copia en (.*)$")), "valioso\n")
end)
prueba("no actúa si el archivo está sin guardar", function()
	local d = repo({ ["f.txt"] = "a\n" })
	vim.cmd.edit(d .. "/f.txt")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "sin guardar" })
	igual(co(function() return acc.preparar(d, { { estado = "M", ruta = "f.txt" } }) end), false)
	cierto(avisos[#avisos]:match("Guarda primero"))
	vim.cmd("bwipeout!")
end)

grupo("Commit")
prueba("commit con # y acentos; un hook que falla se muestra", function()
	local d = repo({ ["f.txt"] = "a\n" })
	escribir(d .. "/f.txt", "b\n")
	sh(d, "add", "-A")
	escribir(d .. "/.git/hooks/pre-commit", "#!/bin/sh\necho 'hook dice no' >&2\nexit 1\n")
	igual(co(function() return acc.commit(d, "corrección\n") end), false)
	cierto(avisos[#avisos]:match("hook dice no"))
	os.remove(d .. "/.git/hooks/pre-commit")
	cierto(co(function() return acc.commit(d, "corrección\n") end))
	igual(vim.trim(sh(d, "log", "-1", "--format=%s")), "corrección")
end)

grupo("Stash")
prueba("ciclo completo: crear, ver, aplicar, borrar y recuperar", function()
	local d = repo({ ["f.txt"] = "a\n", ["g.txt"] = "g\n" })
	escribir(d .. "/f.txt", "b\n")
	escribir(d .. "/g.txt", "g2\n")
	escribir(d .. "/nuevo ñ.txt", "n\n")
	local s = cambios(d)
	local marcados = vim.tbl_filter(function(a) return a.ruta ~= "g.txt" end, s.sin_preparar)
	respuestas = { "mi stash" }
	cierto(co(function() return acc.stash_crear(d, marcados, s) end))
	igual({ leer(d .. "/f.txt"), leer(d .. "/g.txt"), leer(d .. "/nuevo ñ.txt") }, { "a\n", "g2\n" }, "solo lo marcado")
	local lista = co(function() return datos.stashes(d) end)
	igual(#lista, 1)
	cierto(lista[1].asunto:match("mi stash"))
	local archivos = co(function() return datos.de_stash(d, lista[1]) end)
	igual(vim.tbl_map(function(a) return a.estado .. a.ruta end, archivos), { "Mf.txt", "?nuevo ñ.txt" })

	-- Otro stash por encima: el índice cambia, el SHA manda.
	respuestas = { "segundo" }
	cierto(co(function() return acc.stash_crear(d, {}, cambios(d)) end))
	cierto(co(function() return acc.stash_borrar(d, lista[1]) end))
	igual(vim.trim(sh(d, "stash", "list", "--format=%gs")), "On main: segundo")
	cierto(co(function() return acc.stash_recuperar(d) end))
	cierto(co(function() return acc.stash_aplicar(d, lista[1], true) end))
	igual({ leer(d .. "/f.txt"), leer(d .. "/nuevo ñ.txt") }, { "b\n", "n\n" })
	igual(#co(function() return datos.stashes(d) end), 1)
end)
prueba("avisa si git fuera a incluir archivos no marcados", function()
	local d = repo({ ["f.txt"] = "a\n", ["g.txt"] = "g\n" })
	escribir(d .. "/f.txt", "b\n")
	sh(d, "add", "f.txt")
	escribir(d .. "/g.txt", "g2\n")
	local s = cambios(d)
	igual(co(function() return acc.stash_crear(d, s.sin_preparar, s) end), false)
	cierto(avisos[#avisos]:match("f.txt está preparado"))
end)
prueba("aplicar con conflicto conserva el stash", function()
	local d = repo({ ["f.txt"] = "a\n" })
	escribir(d .. "/f.txt", "stash\n")
	respuestas = { "x" }
	co(function() return acc.stash_crear(d, {}, cambios(d)) end)
	escribir(d .. "/f.txt", "otro\n")
	sh(d, "commit", "-qam", "otro")
	local s = co(function() return datos.stashes(d) end)[1]
	co(function() return acc.stash_aplicar(d, s, true) end)
	igual(#co(function() return datos.stashes(d) end), 1)
	igual(cambios(d).conflictos[1].ruta, "f.txt")
end)
prueba("stash a rama nueva", function()
	local d = repo({ ["f.txt"] = "a\n" })
	escribir(d .. "/f.txt", "b\n")
	respuestas = { "x", "desde-stash" }
	co(function() return acc.stash_crear(d, {}, cambios(d)) end)
	local s = co(function() return datos.stashes(d) end)[1]
	cierto(co(function() return acc.stash_a_rama(d, s) end))
	igual({ git.rama(d), leer(d .. "/f.txt") }, { "desde-stash", "b\n" })
end)

grupo("Historial y ramas")
prueba("commit raíz, merge, y archivo renombrado", function()
	local d = repo({ ["a.txt"] = con({}) })
	sh(d, "switch", "-qc", "otra")
	escribir(d .. "/b.txt", "b\n")
	sh(d, "add", "-A")
	sh(d, "commit", "-qm", "en otra")
	sh(d, "switch", "-q", "main")
	sh(d, "mv", "a.txt", "z.txt")
	sh(d, "commit", "-qm", "renombra")
	sh(d, "merge", "-q", "--no-edit", "otra")
	local h = co(function() return datos.historial(d, 200) end)
	igual(#h, 4)
	igual(#h[1].padres, 2)
	igual(co(function() return datos.de_commit(d, h[1]) end)[1].ruta, "b.txt")
	igual(co(function() return datos.de_commit(d, h[#h]) end)[1].estado, "A")
	igual(#co(function() return datos.historial(d, 200, "z.txt") end), 2)
end)
prueba("ramas: listar, comparar, crear y cambiar (también remotas)", function()
	local origen = repo({ ["a.txt"] = "a\n" })
	sh(origen, "branch", "remota/x")
	local d = tmp .. "/clon"
	sh(tmp, "clone", "-q", origen, d)
	respuestas = { "nueva" }
	cierto(co(function() return acc.crear_rama(d) end))
	escribir(d .. "/b.txt", "b\n")
	sh(d, "add", "-A")
	sh(d, "commit", "-qm", "b")
	sh(d, "switch", "-q", "main")
	local por = {}
	for _, r in ipairs(co(function() return datos.ramas(d) end)) do por[r.nombre] = r end
	igual({ por.main.actual, por["origin/HEAD"], por["origin"] }, { true })
	igual(co(function() return datos.de_rama(d, por.nueva) end)[1].ruta, "b.txt")
	cierto(co(function() return acc.cambiar_rama(d, por["origin/remota/x"]) end))
	igual(git.rama(d), "remota/x")
	cierto(co(function() return acc.cambiar_rama(d, por["origin/main"]) end))
	igual(git.rama(d), "main")
end)

grupo("Interfaz")
local function esperar_evento(patron, fn)
	local listo = false
	local id = vim.api.nvim_create_autocmd("User", { pattern = patron, callback = function() listo = true end })
	fn()
	local ok = vim.wait(10000, function() return listo end, 5)
	pcall(vim.api.nvim_del_autocmd, id)
	assert(ok, "no llegó " .. patron)
	vim.wait(250) -- deja terminar la carga del diff
end
local function pulsar(t)
	vim.api.nvim_feedkeys(vim.keycode(t), "xt", false)
	vim.wait(600)
end
local function texto(win) return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false) end
local function ir_a(e, patron)
	vim.api.nvim_set_current_win(e.win.panel)
	for i, l in ipairs(texto(e.win.panel)) do
		if l:find(patron, 1, true) then
			vim.api.nvim_win_set_cursor(e.win.panel, { i, 0 })
			vim.api.nvim_exec_autocmds("CursorMoved", { buffer = e.buf })
			vim.wait(500)
			return
		end
	end
	error("no está en el panel: " .. patron .. "\n" .. table.concat(texto(e.win.panel), "\n"))
end

prueba("recorrido completo por el visor", function()
	local d = repo({ ["main.go"] = con({}), ["b.txt"] = "b\n", ["bin.dat"] = "a\0b" })
	escribir(d .. "/main.go", con({ [2] = "dos", [8] = "ocho" }))
	escribir(d .. "/nuevo.txt", "n\n")
	escribir(d .. "/bin.dat", "a\0c")
	esperar_evento("VisorListo", function() visor.abrir(d) end)
	local e = visor.actual()
	pulsar("1")
	igual(#vim.api.nvim_tabpage_list_wins(0), 3)
	ir_a(e, "main.go")
	igual({ texto(e.win.viejo)[2], texto(e.win.nuevo)[2] }, { "2", "dos" })
	cierto(vim.wo[e.win.viejo].diff and vim.wo[e.win.nuevo].diff, "modo diff")
	igual(vim.bo[vim.api.nvim_win_get_buf(e.win.nuevo)].buftype, "", "lado nuevo editable")
	ir_a(e, "bin.dat")
	cierto(texto(e.win.nuevo)[2]:match("binario"))

	-- Bloque desde el diff con teclas reales
	ir_a(e, "main.go")
	pulsar("<CR>")
	igual(vim.api.nvim_get_current_win(), e.win.nuevo)
	vim.api.nvim_win_set_cursor(0, { 8, 0 })
	pulsar("<Space>s")
	igual(sh(d, "show", ":main.go"), con({ [8] = "ocho" }))
	igual(vim.api.nvim_get_current_win(), e.win.nuevo, "el foco no salta")

	-- Commit
	vim.api.nvim_set_current_win(e.win.panel)
	pulsar("c")
	igual(vim.bo.filetype, "gitcommit")
	vim.api.nvim_buf_set_lines(0, 0, 1, false, { "desde el visor" })
	vim.cmd("write")
	vim.wait(3000, function() return vim.bo.filetype ~= "gitcommit" end)
	igual(vim.trim(sh(d, "log", "-1", "--format=%B")), "desde el visor")

	-- Marcar + stash
	vim.wait(500)
	ir_a(e, "nuevo.txt")
	pulsar("m")
	cierto(e.marcas["nuevo.txt"])
	respuestas = { "parcial" }
	vim.api.nvim_set_current_win(e.win.panel)
	pulsar("S")
	igual(leer(d .. "/nuevo.txt"), nil)
	pulsar("2")
	ir_a(e, "parcial")
	igual({ texto(e.win.viejo), texto(e.win.nuevo) }, { { "" }, { "n" } })
	pulsar("p")
	igual(leer(d .. "/nuevo.txt"), "n\n")

	-- Historial
	pulsar("3")
	ir_a(e, "desde el visor")
	igual({ texto(e.win.viejo)[8], texto(e.win.nuevo)[8] }, { "8", "ocho" })
	pulsar("<CR>")
	ir_a(e, "main.go")
	pulsar("<CR>")
	igual(vim.api.nvim_get_current_win(), e.win.nuevo)
	pulsar("<Esc>")
	igual(vim.api.nvim_get_current_win(), e.win.panel, "Esc vuelve al historial")
	pulsar("<CR>")
	pulsar("4")
	igual({ e.vista, vim.api.nvim_get_current_win() }, { 4, e.win.panel }, "los números funcionan desde el diff")
	pulsar("3")
	ir_a(e, "main.go")
	pulsar("f")
	igual(e.solo, "main.go")
	pulsar("f")

	-- Ramas
	respuestas = { "tema" }
	pulsar("4")
	ir_a(e, "main")
	pulsar("n")
	igual(git.rama(d), "tema")
	vim.wait(300)

	igual(avisos[#avisos], "En la rama tema")
	pulsar("q")
	igual(visor.actual(), nil)
	vim.cmd.edit(d .. "/main.go")
	igual({ vim.wo.diff, vim.wo.scrollbind }, { false, false }, "el diff no deja restos")
end)
prueba("árbol: carpetas, diff de lo cambiado y cursor estable al guardar", function()
	local d = repo({ ["cmd/app/main.go"] = con({}), ["cmd/z.txt"] = "z\n", ["a.txt"] = "a\n", [".gitignore"] = "*.log\n" })
	escribir(d .. "/cmd/app/main.go", con({ [2] = "dos", [8] = "ocho" }))
	escribir(d .. "/ruido.log", "x")
	esperar_evento("VisorListo", function() visor.abrir(d) end)
	local e = visor.actual()
	local function panel_txt() return table.concat(texto(e.win.panel), "\n") end
	cierto(panel_txt():match("▸ [^\n]*cmd ●"), "carpeta con cambios")
	cierto(not panel_txt():match("ruido") and not panel_txt():match("main.go"))
	ir_a(e, "a.txt")
	igual({ #vim.api.nvim_tabpage_list_wins(0), texto(e.win.nuevo) }, { 2, { "a" } }, "sin cambios: una ventana")
	ir_a(e, "cmd")
	pulsar("<CR>")
	ir_a(e, "app")
	pulsar("l")
	ir_a(e, "main.go")
	igual({ #vim.api.nvim_tabpage_list_wins(0), texto(e.win.viejo)[2], texto(e.win.nuevo)[2] }, { 3, "2", "dos" })
	pulsar("<CR>")
	vim.api.nvim_win_set_cursor(0, { 9, 0 })
	vim.cmd("write")
	vim.wait(1200)
	igual(vim.api.nvim_win_get_cursor(0)[1], 9, "guardar no mueve el cursor")
	vim.api.nvim_set_current_win(e.win.panel)
	pulsar("h")
	pulsar("h")
	cierto(not panel_txt():match("main.go"), "h cierra la carpeta")
	ir_a(e, "z.txt")
	igual(#vim.api.nvim_tabpage_list_wins(0), 2)
	igual(avisos, {})
	pulsar("q")
end)
prueba("conflicto, repo vacío y borrado", function()
	local d = repo()
	esperar_evento("VisorListo", function() visor.abrir(d) end)
	cierto(table.concat(texto(visor.actual().win.panel), "\n"):match("Repo vacío"))
	pulsar("1")
	cierto(table.concat(texto(visor.actual().win.panel), "\n"):match("Sin cambios"))
	for v = 2, 5 do pulsar(tostring(v)) end
	igual(avisos, {})
	pulsar("q")

	d = repo({ ["f.txt"] = "a\n", ["g.txt"] = "g\n" })
	sh(d, "switch", "-qc", "x")
	escribir(d .. "/f.txt", "x\n")
	sh(d, "commit", "-qam", "x")
	sh(d, "switch", "-q", "main")
	escribir(d .. "/f.txt", "m\n")
	sh(d, "commit", "-qam", "m")
	vim.system({ "git", "merge", "x" }, { cwd = d }):wait()
	os.remove(d .. "/g.txt")
	esperar_evento("VisorListo", function() visor.abrir(d) end)
	local e = visor.actual()
	pulsar("1")
	ir_a(e, "f.txt")
	igual(texto(e.win.viejo), { "m" })
	cierto(texto(e.win.nuevo)[1]:match("^<<<<<<<"))
	ir_a(e, "g.txt")
	igual({ texto(e.win.viejo), texto(e.win.nuevo) }, { { "g" }, { "" } })
	igual(avisos, {})
	visor.cerrar(e)
end)

grupo("Editor")
prueba("explorador: crear, renombrar y no pisar", function()
	local ex = require("editor.explorador")
	local d = tmp .. "/exp"
	vim.fn.mkdir(d, "p")
	cierto(ex.crear(d, "sub/a.go"))
	cierto(ex.crear(d, "carpeta/"))
	igual((ex.crear(d, "sub/a.go")), nil)
	vim.cmd.edit(d .. "/sub/a.go")
	cierto(ex.renombrar(d .. "/sub", "a.go", "b.go"))
	igual(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "b.go")
	ex.crear(d, "c.go")
	ex.crear(d, "d.go")
	igual((ex.renombrar(d, "c.go", "d.go")), nil)
	ex.abrir(d)
	cierto(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):match("carpeta/"))
	pulsar("q")
end)
prueba("buscador: archivos y texto", function()
	local d = tmp .. "/bus"
	escribir(d .. "/uno.go", "package uno\n// aguja: aquí\n")
	escribir(d .. "/con % raro.txt", "x\n")
	vim.api.nvim_set_current_dir(d)
	local r = vim.system({ "rg", "--null", "-n", "--column", "--no-heading", "--color=never", "--", "aguja", "." }, { cwd = d }):wait()
	local it = require("editor.buscador").leer_rg(r.stdout)
	igual({ #it, it[1].linea, it[1].col, it[1].extra }, { 1, 2, 4, "// aguja: aquí" })
	require("editor.abrir")(d .. "/con % raro.txt")
	igual(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "con % raro.txt")
	local elegido
	local s = require("editor.selector").abrir({
		titulo = "x", items = { { texto = "alfa" }, { texto = "beta", dato = 7 } },
		elegir = function(i) elegido = i.dato end,
	})
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "bt" })
	vim.api.nvim_exec_autocmds("TextChangedI", { buffer = 0 })
	igual(#s.visibles(), 1)
	s.elegir()
	vim.wait(100)
	igual(elegido, 7)
end)
prueba("marcas en el margen", function()
	local d = repo({ ["f.txt"] = con({}) })
	escribir(d .. "/f.txt", con({ [3] = "tres" }))
	vim.cmd.edit(d .. "/f.txt")
	vim.wait(5000, function() return vim.b.git_cuenta ~= nil end)
	igual(vim.b.git_cuenta, { 1, 1 })
	igual(vim.b.git_rama, "main")
	pulsar("]c")
	igual(vim.api.nvim_win_get_cursor(0)[1], 3)
end)
prueba("pares y barra", function()
	vim.cmd("enew")
	vim.api.nvim_feedkeys(vim.keycode("iif(a[1]=\"x\"){<CR>y<Esc>"), "xt", false)
	igual(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "if(a[1]=\"x\"){", "  y", "}" })
	local b = require("editor.barra")
	cierto(#b.estado() > 0 and #b.pestanas() > 0)
	for _, cual in ipairs({ "editor", "visor" }) do
		require("editor.ayuda").abrir(cual)
		vim.cmd("close")
	end
	vim.cmd("bwipeout!")
end)

grupo("Raton")
prueba("clics reales: pestañas, carpetas, archivos, menú y lista", function()
	local d = repo({ ["cmd/main.go"] = con({}), ["a.txt"] = "a\n" })
	escribir(d .. "/cmd/main.go", con({ [2] = "dos" }))
	local job = vim.fn.jobstart({ "nvim", "--embed", "--headless", "--clean", "--cmd", "set columns=150 lines=36 rtp^=" .. aqui,
		"-u", aqui .. "/init.lua", "+Visor " .. d }, { rpc = true, cwd = aqui })
	local function lua(c, ...) return vim.rpcrequest(job, "nvim_exec_lua", c, { ... }) end
	local function hasta(c, que) cierto(vim.wait(10000, function() return lua(c) end, 50), que) end
	local function clic(boton, linea, col, veces)
		local p = lua("local p = vim.fn.screenpos(require('visor').actual().win.panel, ..., 1) return { p.row, p.col }", linea)
		for _ = 1, veces or 1 do
			vim.rpcrequest(job, "nvim_input_mouse", boton, "press", "", 0, p[1] - 1, p[2] + col - 2)
			vim.rpcrequest(job, "nvim_input_mouse", boton, "release", "", 0, p[1] - 1, p[2] + col - 2)
		end
		vim.wait(700)
	end
	local V = "local e = require('visor').actual() "
	local function fila(t)
		return lua(V .. "for i, l in ipairs(e.lineas) do if l.texto:find(..., 1, true) then return i end end return false", t)
	end
	hasta(V .. "return e and e.datos ~= nil and #e.lineas > 3", "abre")
	vim.wait(500)
	clic("left", fila("cmd"), 5)
	cierto(fila("main.go"), "clic abre la carpeta")
	clic("left", fila("main.go"), 8)
	igual(lua(V .. "return e.archivo and e.archivo.ruta"), "cmd/main.go")
	vim.wait(600) -- fuera del plazo de doble clic
	clic("left", fila("main.go"), 8, 2)
	igual(lua(V .. "return vim.api.nvim_get_current_win() == e.win.nuevo"), true, "doble clic entra")
	igual(lua("return vim.api.nvim_get_mode().mode"), "n", "sin selección")
	vim.rpcrequest(job, "nvim_input", "<BS>")
	hasta(V .. "return vim.api.nvim_get_current_win() == e.win.panel", "retroceso vuelve")
	vim.wait(600)
	clic("left", fila("main.go"), 8, 2)
	-- Con el foco en el diff, un clic en la pestaña debe funcionar.
	clic("left", 2, lua(V .. "return e.zonas[1][1] + 1"))
	igual(lua(V .. "return e.vista"), 1)
	hasta(V .. "return e.datos ~= nil and #e.lineas > 4")
	clic("right", fila("main.go"), 6)
	vim.rpcrequest(job, "nvim_input", "<Down><CR>")
	hasta(V .. "return #e.estado.preparados == 1", "el menú prepara el archivo")
	vim.fn.jobstop(job)
end)

grupo("Remoto")
prueba("publicar, subir, bajar y ramas separadas", function()
	local servidor = tmp .. "/servidor.git"
	sh(tmp, "init", "-q", "--bare", servidor)
	local d = repo({ ["a.txt"] = "a\n" })
	local function commit(dir, archivo)
		escribir(dir .. "/" .. archivo, "x\n")
		sh(dir, "add", "-A")
		sh(dir, "commit", "-qm", archivo)
	end
	igual(co(function() return acc.subir(d) end), false, "sin servidor")
	cierto(avisos[#avisos]:match("ningún servidor"))
	sh(d, "remote", "add", "origin", servidor)
	confirma = false
	igual(co(function() return acc.subir(d) end), false, "sin confirmar no sube")
	igual(sh(servidor, "for-each-ref"), "")
	confirma = true
	cierto(co(function() return acc.subir(d) end), "publica la rama")
	igual(sh(servidor, "rev-parse", "main"), sh(d, "rev-parse", "HEAD"))
	igual(co(function() return acc.subir(d) end), false, "nada que subir")

	local otro = tmp .. "/otro"
	sh(tmp, "clone", "-q", servidor, otro)
	commit(otro, "b.txt")
	cierto(co(function() return acc.subir(otro) end))
	cierto(co(function() return acc.consultar(d) end))
	igual(co(function() return datos.cambios(d) end).detras, 1)
	igual(leer(d .. "/b.txt"), nil, "fetch no toca archivos")
	cierto(co(function() return acc.bajar(d) end))
	igual(leer(d .. "/b.txt"), "x\n")

	-- Separadas: ni pull ni push fuerzan nada
	commit(otro, "c.txt")
	co(function() return acc.subir(otro) end)
	commit(d, "d.txt")
	local antes, remoto = sh(d, "rev-parse", "HEAD"), sh(servidor, "rev-parse", "main")
	co(function() return acc.bajar(d) end)
	cierto(avisos[#avisos]:match("1 commits tuyos y 1 del servidor"))
	igual(co(function() return acc.subir(d) end), false)
	igual({ sh(d, "rev-parse", "HEAD"), sh(servidor, "rev-parse", "main") }, { antes, remoto })
end)

-- nvim completo en otro proceso, manejado con teclas y clics reales.
local function pantalla(dir, ...)
	local p = {}
	p.job = vim.fn.jobstart({ "nvim", "--embed", "--headless", "--clean", "--cmd", "set columns=150 lines=40 rtp^=" .. aqui,
		"-u", aqui .. "/init.lua", ... }, { rpc = true, cwd = dir })
	function p.lua(c, ...) return vim.rpcrequest(p.job, "nvim_exec_lua", c, { ... }) end
	function p.teclas(t)
		vim.rpcrequest(p.job, "nvim_input", t)
		vim.wait(400)
	end
	function p.foto()
		return p.lua([[vim.cmd("redraw!") local t = {}
			for f = 1, vim.o.lines do local l = {} for c = 1, vim.o.columns do l[c] = vim.fn.screenstring(f, c) end t[f] = l end return t]])
	end
	function p.texto()
		return table.concat(vim.tbl_map(table.concat, p.foto()), "\n")
	end
	function p.hasta(t, ms)
		local ok = vim.wait(ms or 10000, function() return p.texto():find(t, 1, true) ~= nil end, 100)
		if not ok then error("no aparece «" .. t .. "»\n" .. p.texto() .. "\n" .. p.lua("return vim.fn.execute('messages')"), 2) end
		ok_n = ok_n + 1
	end
	--- Clic en la primera aparición de un texto (o en la última).
	function p.clic(t, boton, ultima, tecla)
		local fila, col
		for f, l in ipairs(p.foto()) do
			for c = 1, #l do
				if (ultima or not fila) and table.concat(l, "", c, math.min(#l, c + vim.fn.strchars(t) - 1)) == t then
					fila, col = f, c
				end
			end
		end
		if not fila then error("no se ve «" .. t .. "»\n" .. p.texto(), 2) end
		for _, a in ipairs({ "press", "release" }) do
			vim.rpcrequest(p.job, "nvim_input_mouse", boton or "left", a, tecla or "", 0, fila - 1, col - 1)
		end
		vim.wait(700)
	end
	return p
end
local function proyecto_go()
	return repo({
		["go.mod"] = "module demo\n\ngo 1.21\n",
		["main.go"] = 'package main\n\nimport "fmt"\n\nfunc doble(n int) int {\n\tr := n * 2\n\treturn r\n}\n\nfunc main() {\n\tlista := []int{4, 5}\n\tfmt.Println("salida", doble(lista[0]))\n}\n',
		["main_test.go"] = 'package main\n\nimport "testing"\n\nfunc TestDoble(t *testing.T) {\n\tif doble(2) != 4 {\n\t\tt.Fatal("mal")\n\t}\n}\n',
		["sub/nota.txt"] = "aguja\n",
	})
end

grupo("Pantalla")
prueba("carpetas, menú, atajos, botones, terminal y salir", function()
	local d = proyecto_go()
	local p = pantalla(d, "+Ide")
	p.hasta("main_test.go")
	p.hasta("Un clic o Enter")
	p.clic("sub")
	p.clic("nota.txt")
	p.hasta("aguja")
	igual(p.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2)
	p.clic("main.go")
	p.hasta("package main")
	-- Escribir, deshacer y guardar
	p.teclas("ggOhola<C-s>")
	vim.wait(300)
	cierto(leer(d .. "/main.go"):match("^hola\n"), "Ctrl+S desde insertar")
	p.teclas("<Esc><C-z><C-s>")
	vim.wait(500)
	cierto(leer(d .. "/main.go"):match("^package main"), "Ctrl+Z")
	-- Menú: con acentos o sin ellos, y con Enter inmediato
	p.teclas("<Space>")
	p.hasta("¿Qué quieres hacer?")
	p.teclas("depuracion")
	p.hasta("Go: depurar")
	p.teclas("<Esc>")
	p.teclas("<F1>archivo abiertos<CR>")
	p.hasta(" Abiertos ")
	p.teclas("<Esc>")
	p.teclas("<C-p>nota<CR>")
	igual(p.lua("return vim.fs.basename(vim.api.nvim_buf_get_name(0))"), "nota.txt", "Enter sin esperar al filtro")
	-- Pestañas de archivos
	p.clic("main.go ")
	igual(p.lua("return vim.fs.basename(vim.api.nvim_buf_get_name(0))"), "main.go")
	-- Botones
	p.clic(" Terminal", nil, true)
	igual(p.lua("return vim.bo.buftype"), "terminal")
	vim.fn.jobstop(p.job)
end)
prueba("terminal, abrir desde ella, visor y salir", function()
	local d = proyecto_go()
	local p = pantalla(d, "main.go", "+Ide")
	p.hasta("package main")
	p.teclas("<C-t>")
	p.hasta("PS ", 15000)
	p.teclas("echo ('a'+'guja')<CR>")
	p.hasta("│aguja")
	p.teclas("<C-t>")
	igual(p.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2, "se oculta")
	p.teclas("<C-t>")
	p.hasta("│aguja") -- sigue viva
	p.clic("go.mod")
	igual(p.lua("return { vim.fs.basename(vim.api.nvim_buf_get_name(0)), #vim.api.nvim_tabpage_list_wins(0) }"), { "go.mod", 3 })
	igual(p.lua("local w = require('editor.lateral').ventana() return vim.api.nvim_win_get_position(w)"), { 1, 0 })
	-- Visor y vuelta
	p.teclas(";g")
	p.hasta("5 Árbol")
	p.clic(" Volver")
	igual(p.lua("return #vim.api.nvim_list_tabpages()"), 1)
	-- Cerrar archivo conserva la distribución
	p.teclas(";q")
	igual(p.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 3)
	-- Crear desde el árbol
	p.teclas("<C-b>")
	igual(p.lua("return require('editor.lateral').ventana() == nil"), true)
	p.teclas("<C-b>")
	p.hasta("main_test.go")
	-- :q con terminal viva sale de nvim
	pcall(vim.rpcrequest, p.job, "nvim_input", ":q<CR>")
	igual(vim.fn.jobwait({ p.job }, 5000)[1], 0, "sale con la terminal abierta")
end)
prueba("abrir una carpeta como argumento", function()
	local p = pantalla(proyecto_go(), "sub")
	p.hasta("Un clic o Enter")
	p.hasta("nota.txt")
	igual(p.lua("return vim.fs.basename(vim.fn.getcwd())"), "sub")
	vim.fn.jobstop(p.job)
end)
prueba("no se pierde nada al salir ni al cerrar", function()
	local d = proyecto_go()
	local p = pantalla(d, "main.go", "+Ide")
	p.hasta("package main")
	p.teclas("Ax<Esc>:q<CR>")
	vim.wait(500)
	igual(p.lua("return { vim.bo.modified, #vim.api.nvim_tabpage_list_wins(0) }"), { true, 2 })
	vim.fn.jobstop(p.job)
end)

grupo("Depurar")
prueba("separar mensajes partidos", function()
	local dep = require("editor.depurador")
	local m = 'Content-Length: 9\r\n\r\n{"seq":1}'
	local r, resto = dep.separar(m .. m:sub(1, 25))
	igual({ #r, r[1].seq, resto }, { 1, 1, m:sub(1, 25) })
end)
prueba("pausa, variables, pasos, salida y fin", function()
	local d = proyecto_go()
	local p = pantalla(d, "main.go", "+Ide")
	p.hasta("package main")
	p.clic(" 12 ") -- clic en el número de línea
	p.hasta("●")
	p.teclas("<F5>")
	p.hasta("▶", 40000)
	p.hasta("lista = []int")
	p.clic("lista = []int", nil, true)
	p.hasta("[1] = 5")
	p.teclas("<F7>")
	p.hasta("n = 4")
	p.teclas("<F10>")
	p.teclas("<F10>")
	p.hasta("r = 8")
	p.clic("Seguir")
	p.hasta("salida 8")
	p.hasta("Terminado")
	igual(p.lua("return require('editor.depurador').activo()"), false)
	p.teclas("<F6>")
	igual(p.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2, "F6 cierra el panel")
	vim.fn.jobstop(p.job)
end)
grupo("Cambio")
prueba("clic en la marca: ver, deshacer, recuperar y preparar", function()
	local d = repo({ ["f.txt"] = con({}) })
	-- 3 cambiada, 6 borrada y una añadida al final
	local l = vim.split(con({ [3] = "tres" }), "\n")
	table.remove(l, 6)
	table.insert(l, #l, "extra")
	local original = table.concat(l, "\n")
	escribir(d .. "/f.txt", original)
	local p = pantalla(d, "f.txt")
	p.hasta("▎")
	local function buffer() return p.lua("return table.concat(vim.api.nvim_buf_get_lines(vim.fn.bufnr('f.txt'), 0, -1, false), '\\n') .. '\\n'") end
	p.clic("▎")
	p.hasta("Cambio 1 de 3")
	p.hasta("- 3")
	p.hasta("+ tres")
	p.clic("Siguiente")
	p.hasta("Cambio 2 de 3")
	p.hasta("- 6")
	p.clic("Deshacer")
	igual(select(2, buffer():gsub("\n6\n", "")), 1, "vuelve la línea borrada")
	igual(leer(d .. "/f.txt"), original, "no guarda solo")
	p.teclas("<C-z>")
	igual(buffer(), original, "Ctrl+Z lo recupera")
	-- Deshacer los tres deja el archivo como en git
	for _ = 1, 3 do
		p.teclas("gg]c")
		if p.lua("return vim.fn.line('.')") == 1 then break end
		p.teclas("<Space>gdd")
	end
	igual(buffer(), con({}))
	p.teclas("<C-s>")
	vim.wait(500)
	igual(sh(d, "status", "--porcelain"), "")
	-- Preparar solo un cambio
	escribir(d .. "/f.txt", original)
	p.lua("vim.cmd('silent! checktime')")
	p.hasta("▎")
	p.teclas("3G<Space>gds")
	vim.wait(1500)
	igual(sh(d, "show", ":f.txt"), con({ [3] = "tres" }))
	p.teclas("4G<Space>gd")
	p.hasta("Esta línea no tiene cambios")
	vim.fn.jobstop(p.job)
end)

grupo("Cursores")
prueba("Alt+clic escribe en varias líneas y Esc lo termina", function()
	local d = repo({ ["f.txt"] = "uno\ndos\ntres\n" })
	local p = pantalla(d, "f.txt")
	p.hasta("tres")
	local function lineas() return p.lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)") end
	p.clic("dos", nil, nil, "A")
	p.clic("tres", nil, nil, "A")
	p.teclas("ix<Esc>")
	igual(lineas(), { "xuno", "xdos", "xtres" })
	p.teclas("<Esc>")
	p.teclas("ggiy<Esc>")
	igual(lineas(), { "yxuno", "xdos", "xtres" }, "Esc deja un solo cursor")
	vim.fn.jobstop(p.job)
end)

grupo("Saltos")
prueba("Ctrl+clic, volver, usos y menú del clic derecho", function()
	local d = proyecto_go()
	escribir(d .. "/caja.go", "package main\n\ntype Caja struct{}\n\nfunc (c Caja) Abrir() int {\n\treturn 1\n}\n\nfunc usar() int {\n\treturn Caja{}.Abrir()\n}\n")
	escribir(d .. "/otro.go", "package main\n\nfunc otro() int {\n\tvar c Caja\n\treturn c.Abrir() + doble(3)\n}\n")
	local p = pantalla(d, "otro.go", "+Ide")
	local donde = "return vim.fs.basename(vim.api.nvim_buf_get_name(0)) .. ':' .. vim.fn.line('.')"
	cierto(vim.wait(30000, function()
		return p.lua("local k = vim.lsp.get_clients({ name = 'gopls', bufnr = 0 })[1] return k ~= nil and k.initialized == true")
	end, 200), "gopls")
	vim.wait(2000)
	local function llega(a) cierto(vim.wait(8000, function() return p.lua(donde) == a end, 100), a .. " / " .. p.lua(donde)) end
	p.clic("Abrir()", nil, nil, "C")
	llega("caja.go:5")
	p.teclas("<C-o>")
	llega("otro.go:5")
	p.teclas("i") -- también mientras se escribe
	p.clic("doble(3)", nil, nil, "C")
	llega("main.go:5")
	igual(p.lua("return vim.api.nvim_get_mode().mode"), "n")
	-- Sobre la propia definición: lista de usos, y un clic abre uno
	p.clic("doble(n", nil, nil, "C")
	cierto(vim.wait(8000, function() return p.lua("return vim.bo.buftype") == "quickfix" end, 100), "usos")
	p.clic("otro.go|5")
	llega("otro.go:5")
	p.teclas("<C-w>j:q<CR>")
	-- Clic derecho
	p.clic("Abrir()", "right")
	vim.rpcrequest(p.job, "nvim_input", "<Down><CR>")
	llega("caja.go:5")
	igual(p.lua("return vim.fn.execute('messages')"):match("E%d+"), nil)
	vim.fn.jobstop(p.job)
end)

grupo("Ejecutar")
prueba("ejecutar, probar y depurar una prueba", function()
	local d = proyecto_go()
	local p = pantalla(d, "main_test.go", "+Ide")
	p.hasta("TestDoble")
	p.clic("Ejecutar", nil, true)
	p.hasta("salida 8", 40000)
	p.teclas("<Space>t")
	p.hasta("ok  ", 40000)
	igual(p.lua("return #vim.api.nvim_tabpage_list_wins(0)"), 3, "una sola salida")
	p.teclas("6G<F9><F5>")
	p.hasta("demo.TestDoble", 40000)
	p.teclas("<F6>")
	vim.wait(1500)
	igual(p.lua("return { require('editor.depurador').activo(), vim.fn.execute('messages') }"), { false, "" })
	vim.fn.jobstop(p.job)
end)

--- Espera a que gopls esté listo en la pantalla p.
local function con_gopls(p)
	cierto(vim.wait(30000, function()
		return p.lua("local k = vim.lsp.get_clients({ name = 'gopls', bufnr = 0 })[1] return k ~= nil and k.initialized == true")
	end, 200), "gopls")
	vim.wait(2000)
end
local function codigo(p) return p.lua("return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\\n')") end
local function espera_codigo(p, t)
	cierto(vim.wait(9000, function() return codigo(p):find(t, 1, true) ~= nil end, 100), t .. "\n" .. codigo(p) .. "\n" .. p.lua("return vim.fn.execute('messages')"))
end

grupo("Edicion")
prueba("comentar, mover líneas y reabrir donde se dejó", function()
	local d = repo({ ["a.lua"] = "uno\ndos\ntres\n", ["b.txt"] = con({}) })
	local p = pantalla(d, "+Ide")
	p.hasta("Un clic o Enter")
	p.clic("a.lua")
	p.hasta("tres")
	p.teclas("gg<A-Down>")
	igual(codigo(p), "dos\nuno\ntres")
	p.teclas("<A-Up><A-Up>")
	igual(codigo(p), "uno\ndos\ntres")
	p.teclas("Vj<A-Down>")
	igual(codigo(p), "tres\nuno\ndos")
	p.teclas("<Esc>gg<C-/>")
	igual(codigo(p), "-- tres\nuno\ndos")
	p.teclas("<C-_><C-s>")
	igual(codigo(p), "tres\nuno\ndos")
	p.clic("b.txt")
	p.hasta("8")
	p.teclas("7G")
	pcall(vim.rpcrequest, p.job, "nvim_input", ":qa<CR>")
	igual(vim.fn.jobwait({ p.job }, 5000)[1], 0)
	p = pantalla(d, "+Ide")
	p.hasta("a.lua ×")
	igual(p.lua("return { vim.fs.basename(vim.api.nvim_buf_get_name(0)), vim.fn.line('.') }"), { "b.txt", 7 })
	vim.fn.jobstop(p.job)
end)
prueba("reemplazar: literal, elegir líneas y deshacer", function()
	local r = require("editor.reemplazar")
	igual({ r.cambiar("a.b a.b axb", "a.b", "%1") }, { "%1 %1 axb", 2 })
	local d = repo({ ["x/a.txt"] = "viejo uno\r\nviejo dos\r\n", ["b.txt"] = "un viejo viejo\nVIEJO\n", [".gitignore"] = "n.log\n", ["c.txt"] = "nada\n" })
	escribir(d .. "/n.log", "viejo\n")
	local p = pantalla(d, "c.txt", "+Ide")
	p.hasta("nada")
	p.teclas(";R")
	p.teclas("<C-u>viejo<CR>")
	p.teclas("nuevo<CR>")
	p.hasta("3 de 3 líneas marcadas")
	p.clic("viejo dos")
	p.hasta("2 de 3 líneas marcadas")
	p.teclas("a")
	p.hasta("Cambiadas 2 líneas en 2 archivos")
	igual({ leer(d .. "/x/a.txt"), leer(d .. "/b.txt"), leer(d .. "/n.log") }, { "nuevo uno\r\nviejo dos\r\n", "un nuevo nuevo\nVIEJO\n", "viejo\n" })
	p.teclas("<C-p>b.txt<CR>")
	p.hasta("un nuevo nuevo")
	p.teclas("<C-z>")
	igual(codigo(p), "un viejo viejo\nVIEJO")
	vim.fn.jobstop(p.job)
end)

grupo("Generar")
prueba("struct, json, interfaz, extraer y prueba", function()
	local d = proyecto_go()
	escribir(d .. "/caja.go", "package main\n\ntype Caja struct {\n\tNombre string\n\tEdad   int\n}\n\nfunc crear() Caja {\n\tc := Caja{}\n\tx := 2 + 3*4\n\tc.Edad = x\n\treturn c\n}\n")
	local p = pantalla(d, "caja.go", "+Ide")
	con_gopls(p)
	p.teclas("9G<Space>cs")
	espera_codigo(p, 'Nombre: "",')
	p.teclas("4G<Space>cj")
	espera_codigo(p, "`json:\"")
	p.teclas("4G<Space>ci")
	p.teclas("io.Reader<CR>")
	espera_codigo(p, "Read(p []byte) (n int, err error)")
	espera_codigo(p, 'import "io"')
	p.teclas("<Esc>/3\\*4<CR>")
	p.teclas("v2l<Space>")
	p.hasta("Con la selección")
	p.teclas("variable<CR>")
	espera_codigo(p, "= 3 * 4")
	p.teclas("<Esc><C-s>")
	vim.wait(1500)
	igual(p.lua("return #vim.diagnostic.get(0, { severity = vim.diagnostic.severity.ERROR })"), 0, "el resultado compila")
	-- Ir a la prueba y volver
	p.teclas(";t")
	igual(p.lua("return vim.fs.basename(vim.api.nvim_buf_get_name(0))"), "caja_test.go")
	igual(vim.uv.fs_stat(d .. "/caja_test.go"), nil, "no se crea sin guardar")
	p.teclas(";t")
	igual(p.lua("return vim.fs.basename(vim.api.nvim_buf_get_name(0))"), "caja.go")
	vim.fn.jobstop(p.job)
end)
prueba("símbolos, parámetros, usos resaltados, plegado, llamadas y crear prueba", function()
	local d = proyecto_go()
	local p = pantalla(d, "main.go", "+Ide")
	con_gopls(p)
	p.teclas(";s")
	p.hasta("Funciones y tipos de este archivo")
	p.teclas("doble<CR>")
	igual(p.lua("return vim.fn.line('.')"), 5)
	p.teclas("G;S")
	p.teclas("TestDob")
	p.hasta("main_test.go")
	p.teclas("<CR>")
	igual(p.lua("return vim.fs.basename(vim.api.nvim_buf_get_name(0)) .. vim.fn.line('.')"), "main_test.go5")
	p.teclas("<C-p>main.go<CR>")
	-- Parámetros al escribir
	p.teclas("11Godoble(")
	p.hasta("doble(n int) int")
	p.teclas("<Esc>u")
	-- Usos de la variable r
	p.teclas("6G0fr")
	cierto(vim.wait(5000, function()
		return p.lua("local n = 0 for k, id in pairs(vim.api.nvim_get_namespaces()) do if k:find('references') then n = n + #vim.api.nvim_buf_get_extmarks(0, id, 0, -1, {}) end end return n") >= 2
	end, 100), "usos resaltados")
	-- Plegar
	p.teclas("6Gza")
	igual(p.lua("return { vim.fn.foldclosed(6), vim.fn.foldclosedend(6) > 6 }"), { 5, true })
	p.teclas("za")
	-- Quién llama
	p.teclas("5G0fd<Space>cl")
	p.hasta("main.go|12", 8000)
	p.teclas("<C-w>j:q<CR>")
	-- Prueba nueva para una función que no la tiene
	escribir(d .. "/solo.go", "package main\n\nfunc triple(n int) int {\n\treturn n * 3\n}\n")
	p.teclas("<C-p>solo.go<CR>")
	con_gopls(p)
	p.teclas("4G<Space>ct")
	cierto(vim.wait(9000, function()
		return p.lua("for _, b in ipairs(vim.api.nvim_list_bufs()) do if vim.api.nvim_buf_get_name(b):match('solo_test.go$') then return table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), '\\n') end end return ''"):find("Test_triple", 1, true) ~= nil
			or (leer(d .. "/solo_test.go") or ""):find("Test_triple", 1, true) ~= nil
	end, 100), "prueba creada: " .. p.lua("return vim.fn.execute('messages')"))
	vim.fn.jobstop(p.job)
end)

grupo("Cobertura")
prueba("botones de cada prueba y colores de cobertura", function()
	local pr = require("editor.pruebas")
	igual({ pr.en_linea("func TestX(t *testing.T) {", true), pr.en_linea("func TestMain(m *testing.M) {", true), pr.en_linea("func main() {", false) }, { { nombre = "TestX" }, nil, { main = true } })
	igual(pr.leer_perfil("mode: set\nx/a.go:3.20,5.2 1 1\nx/a.go:7.1,7.9 1 0\n"), { ["a.go"] = { { 3, 4, 1 }, { 7, 7, 0 } } })
	local d = proyecto_go()
	escribir(d .. "/main_test.go", leer(d .. "/main_test.go") .. "\nfunc TestOtra(t *testing.T) {\n\tt.Log(\"soy otra\")\n}\n")
	local p = pantalla(d, "main_test.go", "+Ide")
	p.hasta("▶ Ejecutar")
	p.clic("▶ Ejecutar", nil, true)
	p.hasta("soy otra", 40000)
	p.hasta("PASS: TestOtra")
	cierto(not p.texto():find("PASS: TestDoble", 1, true), "solo corre esa")
	p.teclas("<C-p>main.go<CR>")
	p.lua("require('editor.pruebas').cobertura()")
	p.hasta("Cobertura: ", 40000)
	local marcas = p.lua("local r = {} for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace('cobertura'), 0, -1, { details = true })) do r[tostring(m[2] + 1)] = m[4].line_hl_group end return r")
	igual({ marcas["6"], marcas["11"] }, { "CoberturaSi", "CoberturaNo" })
	vim.fn.jobstop(p.job)
end)

grupo("Avanzado")
prueba("depurar con argumentos, condición, valores en línea y goroutines", function()
	igual(require("editor.go").separar('a "b c" "" d'), { "a", "b c", "", "d" })
	local d = repo({
		["go.mod"] = "module demo\n\ngo 1.21\n",
		["main.go"] = 'package main\n\nimport (\n\t"fmt"\n\t"os"\n\t"time"\n)\n\nfunc main() {\n\tgo func() { time.Sleep(time.Hour) }()\n\ttime.Sleep(50 * time.Millisecond)\n\ttotal := 0\n\tfor i := 0; i < 6; i++ {\n\t\ttotal += i\n\t}\n\tfmt.Println("fin", total, os.Args[1:])\n}\n',
	})
	local p = pantalla(d, "main.go", "+Ide")
	p.hasta("package main")
	p.teclas("<F1>argumentos del<CR>")
	p.hasta("Argumentos del programa:")
	p.teclas('uno "dos tres"<CR>')
	p.teclas("14G<S-F9>")
	p.teclas("i == 4<CR>")
	p.hasta("◆")
	p.teclas("<F5>")
	p.hasta("total = 6", 40000)
	p.hasta("i = 4")
	cierto(p.lua("return #vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace('depurador-valores'), 0, -1, {}) > 0"), "valores junto al código")
	p.hasta("GOROUTINES")
	p.teclas("<F5>")
	p.hasta("fin 15 [uno dos tres]")
	igual(p.lua("return require('editor.depurador').activo()"), false)
	vim.fn.jobstop(p.job)
end)

vim.api.nvim_set_current_dir("/")
vim.fn.delete(tmp, "rf")
print(("\n%d comprobaciones, %d pruebas con fallo"):format(ok_n, #fallos))
os.exit(#fallos == 0 and ok_n > 0 and 0 or 1)
