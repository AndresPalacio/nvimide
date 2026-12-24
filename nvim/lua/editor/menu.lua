-- Todas las acciones del editor en un solo sitio: las usan el menú de Espacio,
-- los botones de la barra y los atajos con Ctrl.
local M = {}

local function de(modulo, fn, ...)
	local args = { ... }
	return function()
		require(modulo)[fn](unpack(args))
	end
end
local function teclas(t)
	return function()
		require("editor.zona").enfocar()
		vim.api.nvim_feedkeys(vim.keycode(t), "m", false)
	end
end
local function en_edicion(cmd)
	return function()
		require("editor.zona").enfocar()
		vim.cmd(cmd)
	end
end

function M.guardar()
	local zona = require("editor.zona")
	if vim.bo.buftype ~= "" and vim.bo.buftype ~= "acwrite" and not zona.es_visor() then
		zona.enfocar()
	end
	if vim.bo.buftype ~= "" and vim.bo.buftype ~= "acwrite" or vim.bo.filetype == "bienvenida" then
		return
	elseif vim.api.nvim_buf_get_name(0) == "" then
		vim.ui.input({ prompt = "Guardar como: ", completion = "file" }, function(n)
			if n and vim.trim(n) ~= "" then
				vim.cmd.write({ args = { vim.trim(n) }, magic = { file = false, bar = false } })
			end
		end)
		return
	end
	vim.cmd("write")
end

--- Cierra el archivo sin tocar la distribución de ventanas.
function M.cerrar(buf)
	buf = buf or select(2, require("editor.zona").archivo())
	if not buf or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
		return
	end
	if vim.bo[buf].modified then
		local nombre = vim.fs.basename(vim.api.nvim_buf_get_name(buf))
		local r = vim.fn.confirm("¿Guardar los cambios de " .. (nombre ~= "" and nombre or "este archivo") .. "?", "&Guardar\n&Descartar\n&Cancelar", 1)
		if r == 1 then
			local ok = pcall(vim.api.nvim_buf_call, buf, function() vim.cmd("write") end)
			if not ok or vim.bo[buf].modified then
				return vim.notify("No se pudo guardar", vim.log.levels.ERROR)
			end
		elseif r ~= 2 then
			return
		end
	end
	local otro
	for _, b in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		if b.bufnr ~= buf and b.name ~= "" and (not otro or b.lastused > otro.lastused) then
			otro = b
		end
	end
	for _, w in ipairs(vim.fn.win_findbuf(buf)) do
		vim.api.nvim_win_set_buf(w, otro and otro.bufnr or vim.api.nvim_create_buf(true, false))
	end
	pcall(vim.api.nvim_buf_delete, buf, { force = true })
end

local function visor(tecla, vista)
	return function()
		local v = require("visor")
		local e = v.actual()
		if e then
			vim.api.nvim_set_current_win(e.win.panel)
			vim.api.nvim_feedkeys(vim.keycode((vista or "") .. tecla), "m", false)
		end
	end
end
local function salir()
	require("editor.zona").enfocar()
	vim.cmd("confirm qall")
end

-- id, texto, atajo que se enseña, acción, cuándo aparece (nil = siempre)
local acciones = {
	{ "seguir", "Depurar: seguir hasta la próxima pausa", "F5", de("editor.depurador", "seguir"), "depurando" },
	{ "linea", "Depurar: siguiente línea", "F10", de("editor.depurador", "paso", "next"), "depurando" },
	{ "entrar", "Depurar: entrar en la función", "F7", de("editor.depurador", "paso", "stepIn"), "depurando" },
	{ "salir_fn", "Depurar: salir de la función", "F8", de("editor.depurador", "paso", "stepOut"), "depurando" },
	{ "evaluar", "Depurar: ver el valor de una expresión", "", de("editor.depurador", "evaluar"), "depurando" },
	{ "parar", "Depurar: terminar", "F6", de("editor.depurador", "parar"), "depurando" },

	{ "guardar", "Guardar", "Ctrl+S", M.guardar, "editor" },
	{ "archivos", "Buscar archivo", "Ctrl+P", de("editor.buscador", "archivos") },
	{ "texto", "Buscar texto en el proyecto", "Ctrl+F", de("editor.buscador", "texto") },
	{ "aqui", "Buscar en este archivo", "/", teclas("/"), "editor" },
	{ "deshacer", "Deshacer", "Ctrl+Z", en_edicion("silent undo"), "editor" },
	{ "rehacer", "Rehacer", "Ctrl+Y", en_edicion("silent redo"), "editor" },
	{ "abiertos", "Archivos abiertos", "\\\\", de("editor.buscador", "buffers") },
	{ "cerrar", "Cerrar archivo", ";q", function() M.cerrar() end, "editor" },
	{ "nuevo", "Archivo o carpeta nueva", "a en carpetas", de("editor.lateral", "nuevo"), "editor" },
	{ "reemplazar", "Buscar y reemplazar en el proyecto", ";R", function()
		require("editor.zona").enfocar()
		local p = vim.bo.buftype == "" and vim.fn.expand("<cword>") or ""
		require("editor.reemplazar").pedir(p)
	end },
	{ "simbolos", "Go: ir a una función de este archivo", ";s", de("editor.simbolos", "archivo"), "go" },
	{ "simbolos_todo", "Go: ir a una función del proyecto", ";S", de("editor.simbolos", "proyecto"), "go" },
	{ "comentar", "Comentar o quitar comentario", "Ctrl+/", teclas("gcc"), "editor" },
	{ "plegar", "Plegar o desplegar esta función", "za", teclas("za"), "editor" },
	{ "plegar_todo", "Plegar todo", "zM", teclas("zM"), "editor" },
	{ "desplegar", "Desplegar todo", "zR", teclas("zR"), "editor" },
	{ "terminal", "Mostrar u ocultar la terminal", "Ctrl+T", de("editor.terminal", "alternar") },
	{ "carpetas", "Mostrar u ocultar las carpetas", "Ctrl+B", de("editor.lateral", "alternar"), "editor" },

	{ "ejecutar", "Go: ejecutar el programa", "Espacio r", de("editor.go", "ejecutar") },
	{ "argumentos", "Go: argumentos del programa", "", de("editor.go", "pedir_argumentos") },
	{ "esta", "Go: ejecutar la prueba bajo el cursor", "Espacio u", de("editor.pruebas", "esta"), "go" },
	{ "esta_dep", "Go: depurar la prueba bajo el cursor", "", de("editor.pruebas", "esta", true), "go" },
	{ "cobertura", "Go: ver u ocultar qué líneas prueban las pruebas", "", de("editor.pruebas", "cobertura"), "go" },
	{ "alternar_prueba", "Go: ir a la prueba, o de la prueba al código", ";t", de("editor.generar", "alternar_prueba"), "go" },
	{ "gen_prueba", "Go: crear una prueba para esta función", "Espacio ct", de("editor.generar", "prueba"), "go" },
	{ "gen_struct", "Go: rellenar los campos de este struct", "Espacio cs", de("editor.generar", "rellenar"), "go" },
	{ "gen_json", "Go: añadir etiquetas json a este struct", "Espacio cj", de("editor.generar", "etiquetas"), "go" },
	{ "gen_interfaz", "Go: implementar una interfaz en este tipo", "Espacio ci", de("editor.generar", "interfaz"), "go" },
	{ "llamadas", "Go: ver quién llama a esta función", "Espacio cl", de("editor.generar", "llamadas"), "go" },
	{ "arreglar", "Go: aplicar los arreglos automáticos", "", de("editor.generar", "arreglar_todo"), "go" },
	{ "seguridad", "Go: buscar fallos de seguridad en dependencias", "", de("editor.go", "seguridad") },
	{ "probar", "Go: probar este paquete", "Espacio t", de("editor.go", "probar") },
	{ "probar_todo", "Go: probar todo el proyecto", ":GoTest!", de("editor.go", "probar", true) },
	{ "depurar", "Go: depurar (en un _test.go, depura las pruebas)", "F5", de("editor.depurador", "seguir"), "sin_depurar" },
	{ "pausa", "Go: poner o quitar una pausa en esta línea", "F9", de("editor.depurador", "pausa"), "editor" },
	{ "condicion", "Go: pausa con condición en esta línea", "Mayús+F9", de("editor.depurador", "pausa_condicion"), "editor" },
	{ "definicion", "Go: ir a la definición", "Ctrl+clic, gd", teclas("gd"), "go" },
	{ "atras", "Volver a donde estaba", "Ctrl+O", teclas("<C-o>"), "editor" },
	{ "usos", "Go: ver dónde se usa", "gr", teclas("gr"), "go" },
	{ "doc", "Go: documentación", "K", teclas("K"), "go" },
	{ "renombrar", "Go: renombrar en todo el proyecto", "Espacio cr", function()
		require("editor.zona").enfocar()
		vim.lsp.buf.rename()
	end, "go" },
	{ "arreglos", "Go: arreglos y acciones", "Espacio ca", function()
		require("editor.zona").enfocar()
		vim.lsp.buf.code_action()
	end, "go" },
	{ "errores", "Go: lista de errores", ";e", function() vim.diagnostic.setqflist() end },

	{ "git", "Git: ver cambios, commit, stash e historial", ";g", function() vim.cmd("Visor") end, "editor" },
	{ "cambio", "Git: ver o deshacer el cambio de esta línea", "Espacio gd", teclas("<Space>gd"), "editor" },
	{ "blame", "Git: quién cambió esta línea", "Espacio gb", teclas("<Space>gb"), "editor" },
	{ "preparar", "Git: preparar o quitar el archivo", "s", visor("s"), "cambios" },
	{ "commit", "Git: hacer commit", "c", visor("c"), "cambios" },
	{ "stash", "Git: guardar stash", "S", visor("S"), "cambios" },
	{ "v_cambios", "Git: vista Cambios", "1", visor("1"), "visor" },
	{ "v_stash", "Git: vista Stash", "2", visor("2"), "visor" },
	{ "v_historial", "Git: vista Historial", "3", visor("3"), "visor" },
	{ "v_ramas", "Git: vista Ramas", "4", visor("4"), "visor" },
	{ "bajar", "Git: traer cambios del servidor (pull)", "", de("visor", "remoto", "bajar") },
	{ "subir", "Git: subir commits al servidor (push)", "P en el visor", de("visor", "remoto", "subir") },
	{ "consultar", "Git: mirar si hay novedades (fetch)", "F en el visor", de("visor", "remoto", "consultar") },
	{ "volver", "Git: cerrar el visor y volver al editor", "q", visor("q"), "visor" },

	{ "repo", "Abrir otro proyecto", ";o", function() require("visor.repos").elegir(require("editor.ide").abrir) end },
	{ "ayuda", "Ayuda: todas las teclas", "Espacio ?", function()
		require("editor.ayuda").abrir(require("editor.zona").es_visor() and "visor" or "editor")
	end },
	{ "salir", "Salir", ":qa", salir },
}
-- Otras palabras con las que alguien buscaría cada acción.
local sinonimos = {
	depurar = "depuracion debug", pausa = "breakpoint punto de interrupcion depuracion", guardar = "save grabar",
	archivos = "abrir encontrar", texto = "encontrar find", carpetas = "arbol explorador archivos", terminal = "consola powershell",
	ejecutar = "correr run", probar = "test", git = "visor diff", subir = "enviar", bajar = "actualizar descargar",
	reemplazar = "replace sustituir cambiar", simbolos = "metodo simbolo outline", simbolos_todo = "metodo simbolo",
	esta = "test", cobertura = "coverage", alternar_prueba = "test", gen_prueba = "generar test", gen_struct = "fill generar",
	gen_json = "tags generar", gen_interfaz = "generar implement metodos", condicion = "breakpoint", argumentos = "args parametros",
	repo = "repositorio cambiar", ayuda = "atajos comandos", errores = "problemas", salir = "cerrar", renombrar = "rename",
}
local por_id = {}
for _, a in ipairs(acciones) do
	por_id[a[1]] = a
end

function M.contexto()
	local v = require("visor").actual()
	local dep = require("editor.depurador").activo()
	local _, buf = nil, nil
	if not v then
		_, buf = require("editor.zona").archivo()
	end
	return {
		visor = v ~= nil, cambios = v ~= nil and v.vista == 1, editor = v == nil,
		depurando = dep, sin_depurar = not dep,
		go = buf ~= nil and vim.bo[buf].filetype == "go",
	}
end

function M.lista()
	local ctx, r = M.contexto(), {}
	for _, a in ipairs(acciones) do
		if not a[5] or ctx[a[5]] then
			r[#r + 1] = { texto = a[2], extra = a[3] ~= "" and a[3] or nil, id = a[1], busca = sinonimos[a[1]] }
		end
	end
	return r
end

function M.hacer(id)
	por_id[id][4]()
end

function M.abrir()
	return require("editor.selector").abrir({
		titulo = "¿Qué quieres hacer? Escribe o elige",
		items = M.lista(),
		alinear = true,
		elegir = function(it) M.hacer(it.id) end,
	})
end

function M.setup()
	local function cmd(id)
		return ("<Cmd>lua require('editor.menu').hacer('%s')<CR>"):format(id)
	end
	local function map(modos, tecla, rhs, desc)
		vim.keymap.set(modos, tecla, rhs, { silent = true, desc = desc })
	end
	-- Desde cualquier modo: se vuelve a NORMAL antes de abrir algo.
	local function global(tecla, id, con_terminal)
		local desc = por_id[id][2]
		map("n", tecla, cmd(id), desc)
		map({ "i", "x" }, tecla, "<Esc>" .. cmd(id), desc)
		if con_terminal then
			map("t", tecla, [[<C-\><C-n>]] .. cmd(id), desc)
		end
	end
	local abrir = "<Cmd>lua require('editor.menu').abrir()<CR>"
	map("n", "<Space>", abrir, "Menú")
	map("n", "<F1>", abrir, "Menú")
	map({ "i", "x" }, "<F1>", "<Esc>" .. abrir, "Menú")
	map("t", "<F1>", [[<C-\><C-n>]] .. abrir, "Menú")

	map({ "n", "i", "x" }, "<C-s>", cmd("guardar"), "Guardar")
	global("<C-p>", "archivos")
	global("<C-f>", "texto")
	global("<C-t>", "terminal", true)
	global("<C-b>", "carpetas")
	map("n", "<C-z>", cmd("deshacer"), "Deshacer")
	map("i", "<C-z>", "<C-o>u", "Deshacer")
	map("x", "<C-z>", "<Esc>u", "Deshacer")
	map("n", "<C-y>", cmd("rehacer"), "Rehacer")
	map("i", "<C-y>", "<C-o><C-r>", "Rehacer")
	map("x", "<C-c>", '"+y', "Copiar")
	map("n", ";q", cmd("cerrar"), "Cerrar archivo")
	map("n", ";o", cmd("repo"), "Abrir otro proyecto")
	map("n", "<leader>r", cmd("ejecutar"), "Ejecutar")
	for tecla, id in pairs({
		[";R"] = "reemplazar", [";s"] = "simbolos", [";S"] = "simbolos_todo", [";t"] = "alternar_prueba", ["<leader>u"] = "esta",
		["<leader>ct"] = "gen_prueba", ["<leader>cs"] = "gen_struct", ["<leader>cj"] = "gen_json", ["<leader>ci"] = "gen_interfaz",
		["<leader>cl"] = "llamadas", ["<S-F9>"] = "condicion", ["<F21>"] = "condicion",
	}) do
		map("n", tecla, cmd(id), por_id[id][2])
	end
	-- Con texto seleccionado, Espacio y el clic derecho ofrecen qué hacer con él.
	for _, t in ipairs({ "<Space>", "<RightMouse>" }) do
		map("x", t, "<Esc><Cmd>lua require('editor.generar').menu_seleccion()<CR>", "Con la selección")
	end
	map("x", "<RightRelease>", "<Nop>")
	map("n", "<leader>t", cmd("probar"), "Probar")
	global("<F5>", "depurar", true)
	global("<F6>", "parar", true)
	global("<F7>", "entrar")
	global("<F8>", "salir_fn")
	global("<F9>", "pausa")
	global("<F10>", "linea")
end

return M
