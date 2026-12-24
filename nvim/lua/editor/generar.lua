-- Generar y transformar código Go. El trabajo lo hace gopls.
local M = {}

local function aviso(msg)
	vim.notify(msg, vim.log.levels.WARN)
end

local function cliente()
	require("editor.zona").enfocar()
	local buf = vim.api.nvim_get_current_buf()
	local c = vim.lsp.get_clients({ bufnr = buf, name = "gopls" })[1]
	if not c then
		aviso("Abre un archivo de Go y espera a que gopls esté listo")
	end
	return c, buf
end

--- Rango LSP de una selección o del cursor. Filas desde 1, columnas desde 0.
local function rango(c, buf, a, b)
	local function pos(p)
		local linea = vim.api.nvim_buf_get_lines(buf, p[1] - 1, p[1], false)[1] or ""
		return { line = p[1] - 1, character = vim.str_utfindex(linea, c.offset_encoding, math.min(p[2], #linea), false) }
	end
	return { start = pos(a), ["end"] = pos(b or a) }
end

--- Pide acciones de un tipo y aplica la primera que cumpla `filtro`.
---@param cb? fun(ok:boolean)
local function aplicar(c, buf, r, tipo, filtro, cb)
	local diags = {}
	for _, d in ipairs(vim.diagnostic.get(buf, { lnum = r.start.line })) do
		diags[#diags + 1] = d.user_data and d.user_data.lsp
	end
	c:request("textDocument/codeAction", {
		textDocument = vim.lsp.util.make_text_document_params(buf), range = r,
		context = { diagnostics = diags, only = { tipo } },
	}, function(err, acciones)
		local elegida
		for _, a in ipairs(acciones or {}) do
			if not a.disabled and (not filtro or a.title:match(filtro)) then
				elegida = elegida or a
			end
		end
		if err or not elegida then
			return cb and cb(false)
		end
		local function hacer(a)
			if a.edit then
				vim.lsp.util.apply_workspace_edit(a.edit, c.offset_encoding)
			end
			if a.command then
				c:exec_cmd(a.command, { bufnr = buf }, function(e)
					if e then
						vim.notify(e.message, vim.log.levels.ERROR)
					end
					if cb then
						cb(not e)
					end
				end)
			elseif cb then
				cb(true)
			end
		end
		if not elegida.edit and elegida.data then
			c:request("codeAction/resolve", elegida, function(e, res)
				if e then
					vim.notify(e.message, vim.log.levels.ERROR)
				else
					hacer(res or elegida)
				end
			end, buf)
		else
			hacer(elegida)
		end
	end, buf)
end

--- Declaración que contiene el cursor: primera y última línea, y su texto.
local function declaracion(patron)
	local fila = vim.api.nvim_win_get_cursor(0)[1]
	local lineas = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	for i = fila, 1, -1 do
		if lineas[i]:match(patron) then
			for j = i, #lineas do
				if j > i and lineas[j]:match("^}") or j == i and lineas[j]:match("}%s*$") then
					return j >= fila and i or nil, j, lineas[i]
				end
			end
		elseif i < fila and lineas[i]:match("^}") then
			return nil
		end
	end
end
M.declaracion = declaracion

function M.rellenar()
	local c, buf = cliente()
	if not c then
		return
	end
	local p = vim.api.nvim_win_get_cursor(0)
	-- Vale cualquier punto de la línea: se busca la llave del struct.
	local llave = vim.api.nvim_get_current_line():find("{", 1, true)
	local r = rango(c, buf, { p[1], llave or p[2] })
	aplicar(c, buf, r, "refactor.rewrite.fillStruct", nil, function(ok)
		if not ok then
			aplicar(c, buf, r, "refactor.rewrite.fillSwitch", nil, function(ok2)
				if not ok2 then
					aviso("Pon el cursor en un struct vacío, como Persona{}, o en un switch")
				end
			end)
		end
	end)
end

function M.etiquetas()
	local c, buf = cliente()
	if not c then
		return
	end
	local a, b = declaracion("^type%s+[%w_]+.*struct%s*{")
	if not a or b - a < 2 then
		return aviso("Pon el cursor dentro de un struct con campos")
	end
	local ultima = vim.api.nvim_buf_get_lines(buf, b - 2, b - 1, false)[1]
	aplicar(c, buf, rango(c, buf, { a + 1, 1 }, { b - 1, #ultima }), "refactor.rewrite.addTags", nil, function(ok)
		if not ok then
			aviso("gopls no pudo añadir las etiquetas")
		end
	end)
end

function M.prueba()
	local c, buf = cliente()
	if not c then
		return
	end
	local fila, _, texto = declaracion("^func%s")
	if not fila then
		return aviso("Pon el cursor dentro de una función")
	end
	local nombre = texto:match("^func%s+%b()%s*()[%w_]") or texto:match("^func%s+()[%w_]")
	aplicar(c, buf, rango(c, buf, { fila, nombre - 1 }), "source.addTest", nil, function(ok)
		if not ok then
			aviso("gopls no puede crear una prueba para esta función")
		end
	end)
end

--- Declara `var _ Interfaz = (*Tipo)(nil)` y pide a gopls los métodos que faltan.
function M.interfaz(nombre)
	local c, buf = cliente()
	if not c then
		return
	end
	local _, fin, texto = declaracion("^type%s+[%w_]+")
	local tipo = texto and texto:match("^type%s+([%w_]+)")
	if not tipo then
		return aviso("Pon el cursor dentro del tipo que debe implementar la interfaz")
	end
	local function seguir(i)
		i = vim.trim(i or "")
		if i == "" then
			return
		elseif not i:match("^[%w_]+%.?[%w_]*$") then
			return aviso("Escribe el nombre de la interfaz, por ejemplo io.Reader")
		end
		vim.api.nvim_buf_set_lines(buf, fin, fin, false, { "", ("var _ %s = (*%s)(nil)"):format(i, tipo) })
		local fila = fin + 2
		require("editor.lsp").imports(buf)
		-- Los imports pueden haber movido la línea.
		for n, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			if l:find(("var _ %s = (*%s)(nil)"):format(i, tipo), 1, true) then
				fila = n
			end
		end
		local intentos = 0
		local function probar()
			intentos = intentos + 1
			local l = vim.api.nvim_buf_get_lines(buf, fila - 1, fila, false)[1] or ""
			aplicar(c, buf, rango(c, buf, { fila, (l:find("(*", 1, true) or 1) + 1 }), "quickfix", "^Declare missing", function(ok)
				if ok then
					vim.notify("Métodos creados: complétalos")
				elseif intentos < 20 and vim.api.nvim_buf_is_valid(buf) then
					vim.defer_fn(probar, 250) -- gopls aún está analizando
				else
					aviso("No faltan métodos, o no existe la interfaz " .. i)
				end
			end)
		end
		vim.defer_fn(probar, 250)
	end
	if nombre then
		return seguir(nombre)
	end
	vim.ui.input({ prompt = "Interfaz (por ejemplo io.Reader): " }, seguir)
end

--- Extrae la última selección a una función o variable y pide un nombre.
---@param que "function"|"variable"
function M.extraer(que)
	local c, buf = cliente()
	if not c then
		return
	end
	local a, b = vim.api.nvim_buf_get_mark(buf, "<"), vim.api.nvim_buf_get_mark(buf, ">")
	if a[1] == 0 then
		return aviso("Selecciona antes el código")
	end
	local linea = vim.api.nvim_buf_get_lines(buf, b[1] - 1, b[1], false)[1] or ""
	if vim.fn.visualmode() == "V" then
		local primera = vim.api.nvim_buf_get_lines(buf, a[1] - 1, a[1], false)[1]
		a[2], b[2] = #primera:match("^%s*"), #linea
	else
		b[2] = math.min(#linea, b[2] + #vim.fn.matchstr(linea:sub(b[2] + 1), "."))
	end
	aplicar(c, buf, rango(c, buf, a, b), que == "function" and "refactor.extract.function" or "refactor.extract",
		que == "variable" and "^Extract [vc]%a+$" or nil, function(ok) -- un valor fijo se extrae como constante
		if not ok then
			aviso(que == "function" and "Selecciona líneas completas de una función" or "Selecciona una expresión completa, como a + b")
		end
	end)
end

function M.arreglar_todo()
	local c, buf = cliente()
	if c then
		aplicar(c, buf, rango(c, buf, { 1, 0 }), "source.fixAll", nil, function(ok)
			vim.notify(ok and "Arreglado" or "No hay nada que arreglar automáticamente")
		end)
	end
end

function M.llamadas()
	if cliente() then
		vim.lsp.buf.incoming_calls()
	end
end

--- Va del código a su prueba y al revés. Crea la prueba si no existe.
function M.alternar_prueba()
	local archivo = require("editor.zona").archivo()
	if not archivo or not archivo:match("%.go$") then
		return aviso("Abre un archivo de Go")
	end
	local es_prueba = archivo:match("_test%.go$")
	local otro = es_prueba and archivo:gsub("_test%.go$", ".go") or archivo:gsub("%.go$", "_test.go")
	if vim.uv.fs_stat(otro) then
		return require("editor.abrir")(otro)
	elseif es_prueba then
		return aviso("No existe " .. vim.fs.basename(otro))
	end
	local _, buf = require("editor.zona").archivo()
	local paquete = "main"
	for _, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, 200, false)) do
		paquete = l:match("^package%s+([%w_]+)") or paquete
	end
	-- Queda sin guardar: si no se quiere, basta con cerrarlo.
	require("editor.abrir")(otro)
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "package " .. paquete, "", 'import "testing"', "", "func Test(t *testing.T) {", "\t", "}" })
	vim.api.nvim_win_set_cursor(0, { 5, 9 })
	vim.notify("Prueba nueva: ponle nombre tras Test y guarda con Ctrl+S")
end

--- Acciones para el texto seleccionado.
function M.menu_seleccion()
	local go = vim.bo.filetype == "go"
	local items = {
		{ texto = "Copiar", extra = "Ctrl+C", fn = function() vim.cmd('normal! gv"+y') end },
		{ texto = "Comentar o quitar comentario", extra = "Ctrl+/", fn = function() vim.api.nvim_feedkeys("gvgc", "m", false) end },
		{ texto = "Buscar y reemplazar en el proyecto", fn = function() require("editor.reemplazar").pedir(M.seleccion()) end },
	}
	if go then
		table.insert(items, 1, { texto = "Extraer a una función", fn = function() M.extraer("function") end })
		table.insert(items, 2, { texto = "Extraer a una variable", fn = function() M.extraer("variable") end })
	end
	require("editor.selector").abrir({
		titulo = "Con la selección", items = items, alinear = true,
		elegir = function(it) it.fn() end,
	})
end

--- Texto de la última selección si es de una sola línea.
function M.seleccion()
	local a, b = vim.api.nvim_buf_get_mark(0, "<"), vim.api.nvim_buf_get_mark(0, ">")
	if a[1] ~= 0 and a[1] == b[1] then
		local t = vim.fn.getregion(vim.fn.getpos("'<"), vim.fn.getpos("'>"), { type = "v" })
		return t[1]
	end
end

return M
