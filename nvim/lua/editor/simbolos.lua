-- Saltar a funciones y tipos, del archivo o de todo el proyecto.
local M = {}
local nombres = {
	[5] = "tipo", [6] = "método", [8] = "campo", [11] = "interfaz", [12] = "función", [13] = "variable",
	[14] = "constante", [23] = "struct",
}

local function gopls()
	local _, buf = require("editor.zona").archivo()
	local c = buf and vim.lsp.get_clients({ bufnr = buf, name = "gopls" })[1]
	if not c then
		c = vim.lsp.get_clients({ name = "gopls" })[1]
	end
	if not c or not c.initialized then
		vim.notify("Abre un archivo de Go y espera a que gopls esté listo", vim.log.levels.WARN)
		return nil
	end
	return c, buf
end

local function ir(ruta, pos)
	require("editor.zona").enfocar()
	vim.cmd("normal! m'")
	if vim.fs.normalize(vim.api.nvim_buf_get_name(0)):lower() ~= ruta:lower() then
		require("editor.abrir")(ruta)
	end
	pcall(vim.api.nvim_win_set_cursor, 0, { pos.line + 1, pos.character })
	vim.cmd("normal! zz")
end

function M.archivo()
	local c, buf = gopls()
	if not c or not buf or vim.bo[buf].filetype ~= "go" then
		return c and vim.notify("Abre primero un archivo de Go", vim.log.levels.WARN)
	end
	c:request("textDocument/documentSymbol", { textDocument = vim.lsp.util.make_text_document_params(buf) }, function(err, r)
		if err then
			return vim.notify(err.message, vim.log.levels.ERROR)
		end
		local items = {}
		local function bajar(lista, nivel)
			for _, x in ipairs(lista or {}) do
				local pos = (x.selectionRange or x.location.range).start
				items[#items + 1] = {
					texto = ("  "):rep(nivel) .. x.name, extra = ("%s  línea %d"):format(nombres[x.kind] or "", pos.line + 1), pos = pos,
				}
				bajar(x.children, nivel + 1)
			end
		end
		bajar(r, 0)
		require("editor.selector").abrir({
			titulo = "Funciones y tipos de este archivo", items = items, alinear = true,
			elegir = function(it) ir(vim.fs.normalize(vim.api.nvim_buf_get_name(buf)), it.pos) end,
		})
	end, buf)
end

function M.proyecto()
	local c = gopls()
	if not c then
		return
	end
	local turno, reloj = 0, assert(vim.uv.new_timer())
	require("editor.selector").abrir({
		titulo = "Funciones y tipos del proyecto",
		al_cerrar = function()
			turno = turno + 1
			reloj:close()
		end,
		consultar = function(q, poner)
			turno = turno + 1
			local mio = turno
			if vim.trim(q) == "" then
				return poner({})
			end
			reloj:start(120, 0, vim.schedule_wrap(function()
				c:request("workspace/symbol", { query = vim.trim(q) }, function(_, r)
					if mio ~= turno then
						return
					end
					local items = {}
					for _, x in ipairs(r or {}) do
						local ruta = vim.fs.normalize(vim.uri_to_fname(x.location.uri))
						items[#items + 1] = {
							texto = x.name, ruta = ruta, pos = x.location.range.start,
							extra = ("%s  %s"):format(nombres[x.kind] or "", vim.fs.relpath(vim.fs.normalize(vim.fn.getcwd()), ruta) or vim.fs.basename(ruta)),
						}
					end
					poner(items)
				end)
			end))
		end,
		elegir = function(it) ir(it.ruta, it.pos) end,
	})
end

return M
