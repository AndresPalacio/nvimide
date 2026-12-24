-- LSP nativo: autocompletado, saltos, errores y formato al guardar.
local M = {}
local iconos = require("editor.iconos")
local grupo = vim.api.nvim_create_augroup("EditorLsp", {})

-- Terminales abiertas antes de instalar Go no tienen estas carpetas en PATH.
local function asegurar_path()
	local sep = vim.fn.has("win32") == 1 and ";" or ":"
	for programa, dirs in pairs({
		go = { "C:/Program Files/Go/bin", "/usr/local/go/bin" },
		gopls = { vim.fn.expand("~/go/bin") },
		dlv = { vim.fn.expand("~/go/bin") },
	}) do
		for _, dir in ipairs(dirs) do
			if vim.fn.executable(programa) == 0 and vim.uv.fs_stat(dir) then
				vim.env.PATH = vim.env.PATH .. sep .. dir
			end
		end
	end
end

--- Añade los imports que faltan y quita los que sobran. Es síncrono.
function M.imports(buf)
	local cliente = vim.lsp.get_clients({ bufnr = buf, name = "gopls" })[1]
	if not cliente then
		return
	end
	local fin = vim.api.nvim_buf_line_count(buf)
	local r = cliente:request_sync("textDocument/codeAction", {
		textDocument = vim.lsp.util.make_text_document_params(buf),
		range = { start = { line = 0, character = 0 }, ["end"] = { line = fin, character = 0 } },
		context = { only = { "source.organizeImports" }, diagnostics = {} },
	}, 2000, buf)
	for _, accion in ipairs(r and r.result or {}) do
		if not accion.edit and accion.data then
			local res = cliente:request_sync("codeAction/resolve", accion, 2000, buf)
			accion = res and res.result or accion
		end
		if accion.edit then
			vim.lsp.util.apply_workspace_edit(accion.edit, cliente.offset_encoding)
		end
	end
	return cliente
end

--- Ordena los imports y formatea. Es síncrono porque corre antes de guardar.
function M.formatear(buf)
	local cliente = M.imports(buf)
	if not cliente then
		return
	end
	vim.lsp.buf.format({ bufnr = buf, id = cliente.id, async = false, timeout_ms = 2000 })
end

local function usos()
	vim.lsp.buf.references({ includeDeclaration = false })
end

--- Va a la definición de lo que hay bajo el cursor. Si ya está en ella,
--- muestra dónde se usa.
function M.definicion()
	local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
	local fila = vim.api.nvim_win_get_cursor(win)[1]
	if #vim.lsp.get_clients({ bufnr = buf, method = "textDocument/definition" }) == 0 then
		return vim.notify("gopls todavía no está listo para este archivo", vim.log.levels.WARN)
	end
	vim.lsp.buf.definition({ on_list = function(r)
		local it = r.items[1]
		if not it then
			return vim.notify("No se encontró la definición", vim.log.levels.WARN)
		end
		local destino = vim.fs.normalize(it.filename)
		local mismo = destino:lower() == vim.fs.normalize(vim.api.nvim_buf_get_name(buf)):lower()
		if mismo and it.lnum == fila then
			return usos()
		end
		vim.cmd("normal! m'") -- para poder volver con Ctrl+O
		if not mismo then
			require("editor.abrir")(destino)
		end
		pcall(vim.api.nvim_win_set_cursor, 0, { it.lnum, it.col - 1 })
		vim.cmd("normal! zz")
	end })
end

--- Lleva el cursor al punto del clic. Devuelve true si es código con gopls.
local function al_raton()
	local m = vim.fn.getmousepos()
	if m.winid == 0 or m.line == 0 then
		return false
	end
	local buf = vim.api.nvim_win_get_buf(m.winid)
	if #vim.lsp.get_clients({ bufnr = buf, name = "gopls" }) == 0 then
		return false
	end
	vim.api.nvim_set_current_win(m.winid)
	vim.api.nvim_win_set_cursor(m.winid, { m.line, math.max(0, m.column - 1) })
	return true
end

function M.ctrl_clic()
	if al_raton() then
		M.definicion()
	end
end

--- Menú del clic derecho sobre código Go. Devuelve false si no es código Go.
function M.menu_raton()
	if not al_raton() then
		return false
	end
	vim.cmd("silent! aunmenu GoMenu")
	for i, x in ipairs({
		{ "Ir a la definición", "gd" }, { "Ver dónde se usa", "gr" }, { "Quién la llama", "<Space>cl" }, { "Implementaciones", "gI" },
		{ "Documentación", "K" }, { "Renombrar...", "<Space>cr" }, { "Arreglos...", "<Space>ca" }, { "Rellenar struct", "<Space>cs" }, { "Crear prueba", "<Space>ct" },
		{ "Ver o deshacer el cambio", "<Space>gd" }, { "Poner o quitar pausa", "<F9>" }, { "Volver atrás", "<C-o>" },
	}) do
		vim.cmd(("nmenu <silent> 1.%d GoMenu.%s %s"):format(i, vim.fn.escape(x[1], " .\\|"), x[2]))
	end
	vim.cmd("popup! GoMenu")
	return true
end

local function al_conectar(ev)
	local buf = ev.buf
	local cliente = assert(vim.lsp.get_client_by_id(ev.data.client_id))
	if cliente:supports_method("textDocument/completion") then
		-- Por defecto solo se completa tras "."; así también al escribir letras.
		local letras = { "." }
		for b = string.byte("a"), string.byte("z") do
			letras[#letras + 1] = string.char(b)
			letras[#letras + 1] = string.char(b):upper()
		end
		cliente.server_capabilities.completionProvider.triggerCharacters = letras
		vim.lsp.completion.enable(true, cliente.id, buf, { autotrigger = true })
	end
	require("editor.ayudas").conectar(cliente, buf)
	local function map(modo, tecla, fn, desc)
		vim.keymap.set(modo, tecla, fn, { buffer = buf, silent = true, nowait = true, desc = desc })
	end
	local l = vim.lsp.buf
	map("n", "gd", M.definicion, "Ir a la definición")
	map("n", "gr", usos, "Usos")
	map("n", "gI", l.implementation, "Implementaciones")
	map("n", "gy", l.type_definition, "Tipo")
	map("n", "K", l.hover, "Documentación")
	map("n", "gK", l.signature_help, "Firma")
	map("i", "<C-k>", l.signature_help, "Firma")
	map({ "n", "x" }, "<leader>ca", l.code_action, "Acciones")
	map("n", "<leader>cr", l.rename, "Renombrar")
	map("n", "<leader>f", function() M.formatear(buf) end, "Formatear")
end

function M.setup()
	asegurar_path()
	vim.diagnostic.config({
		severity_sort = true,
		virtual_text = { spacing = 4, prefix = "●" },
		signs = { text = {
			[vim.diagnostic.severity.ERROR] = iconos.error, [vim.diagnostic.severity.WARN] = iconos.aviso,
			[vim.diagnostic.severity.INFO] = "i", [vim.diagnostic.severity.HINT] = "·",
		} },
	})
	vim.keymap.set("n", "<C-j>", function()
		vim.diagnostic.jump({ count = 1, float = true })
	end, { desc = "Error siguiente" })

	local clic = "<Cmd>lua require('editor.lsp').ctrl_clic()<CR>"
	vim.keymap.set("n", "<C-LeftMouse>", clic, { desc = "Ir a la definición" })
	vim.keymap.set({ "i", "x" }, "<C-LeftMouse>", "<Esc>" .. clic, { desc = "Ir a la definición" })
	vim.keymap.set({ "n", "i", "x" }, "<C-LeftRelease>", "<Nop>")
	for _, t in ipairs({ "<A-Left>", "<X1Mouse>" }) do
		vim.keymap.set("n", t, "<C-o>", { desc = "Volver atrás" })
	end
	for _, t in ipairs({ "<A-Right>", "<X2Mouse>" }) do
		vim.keymap.set("n", t, "<C-i>", { desc = "Ir adelante" })
	end
	-- En las listas de usos y errores, un clic abre el resultado.
	vim.api.nvim_create_autocmd("FileType", {
		group = grupo, pattern = "qf",
		callback = function(ev)
			vim.keymap.set("n", "<LeftRelease>", function()
				if vim.fn.getmousepos().winid == vim.api.nvim_get_current_win() then
					vim.api.nvim_feedkeys(vim.keycode("<CR>"), "n", false)
				end
			end, { buffer = ev.buf })
			vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = ev.buf })
		end,
	})

	vim.api.nvim_create_autocmd("LspAttach", { group = grupo, callback = al_conectar })
	vim.api.nvim_create_autocmd("BufWritePre", {
		group = grupo,
		pattern = "*.go",
		callback = function(ev)
			if not vim.g.sin_formato then
				M.formatear(ev.buf)
			end
		end,
	})
	vim.api.nvim_create_user_command("Formato", function()
		vim.g.sin_formato = not vim.g.sin_formato
		vim.notify("Formato al guardar: " .. (vim.g.sin_formato and "no" or "sí"))
	end, { desc = "Activa o desactiva el formato al guardar" })

	if vim.fn.executable("gopls") == 1 then
		vim.lsp.enable("gopls")
	else
		vim.api.nvim_create_autocmd("FileType", {
			group = grupo, pattern = "go", once = true,
			callback = function()
				vim.notify("Falta gopls: go install golang.org/x/tools/gopls@latest", vim.log.levels.WARN)
			end,
		})
	end
end

return M
