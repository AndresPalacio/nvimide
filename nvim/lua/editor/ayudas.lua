-- Ayudas mientras se escribe Go: parámetros, usos resaltados y plegado.
local M = {}
local ns = vim.api.nvim_create_namespace("parametros")
local v = { turno = 0 }

local function cerrar()
	v.turno = v.turno + 1
	if v.win and vim.api.nvim_win_is_valid(v.win) then
		vim.api.nvim_win_close(v.win, true)
	end
	v.win = nil
end
M.cerrar = cerrar

--- Muestra la firma de la función que se está llamando, con el parámetro actual.
local function firma(cliente, buf)
	v.turno = v.turno + 1
	local mio, win = v.turno, vim.api.nvim_get_current_win()
	cliente:request("textDocument/signatureHelp", vim.lsp.util.make_position_params(win, cliente.offset_encoding), function(_, r)
		if mio ~= v.turno or vim.api.nvim_get_current_buf() ~= buf or not vim.api.nvim_get_mode().mode:match("^i") then
			return
		end
		local s = r and r.signatures and r.signatures[(r.activeSignature or 0) + 1]
		if not s then
			return cerrar()
		end
		local texto = (s.label:gsub("\n", " "))
		if not v.buf or not vim.api.nvim_buf_is_valid(v.buf) then
			v.buf = vim.api.nvim_create_buf(false, true)
		end
		vim.api.nvim_buf_set_lines(v.buf, 0, -1, false, { texto })
		local par = s.parameters and s.parameters[(s.activeParameter or r.activeParameter or 0) + 1]
		local a, b
		if par and type(par.label) == "table" then
			a, b = par.label[1], par.label[2]
		elseif par then
			local desde, hasta = texto:find(par.label, (texto:find("(", 1, true) or 0) + 1, true)
			a, b = desde and desde - 1, hasta
		end
		if a and b and b <= #texto then
			vim.api.nvim_buf_set_extmark(v.buf, ns, 0, a, { end_col = b, hl_group = "LspSignatureActiveParameter" })
		end
		local config = {
			relative = "cursor", anchor = "SW", row = 0, col = 0, height = 1, style = "minimal", border = "rounded",
			width = math.max(1, math.min(vim.fn.strdisplaywidth(texto), vim.o.columns - 6)), focusable = false, noautocmd = true,
		}
		if vim.fn.screenrow() < 5 then
			config.anchor, config.row = "NW", 1
		end
		if v.win and vim.api.nvim_win_is_valid(v.win) then
			config.noautocmd = nil
			vim.api.nvim_win_set_config(v.win, config)
		else
			v.win = vim.api.nvim_open_win(v.buf, false, config)
		end
	end, buf)
end

function M.conectar(cliente, buf)
	local grupo = vim.api.nvim_create_augroup("Ayudas" .. buf, {})
	local function auto(ev, cb)
		vim.api.nvim_create_autocmd(ev, { group = grupo, buffer = buf, callback = cb })
	end
	if cliente:supports_method("textDocument/signatureHelp") then
		auto({ "TextChangedI", "TextChangedP" }, function()
			local antes = vim.api.nvim_get_current_line():sub(1, vim.api.nvim_win_get_cursor(0)[2])
			if v.win or antes:match("[(,]%s*$") then
				firma(cliente, buf)
			end
		end)
		auto({ "InsertLeave", "BufLeave" }, cerrar)
	end
	if cliente:supports_method("textDocument/documentHighlight") then
		auto("CursorHold", function()
			vim.lsp.buf.clear_references()
			if #vim.lsp.get_clients({ bufnr = buf, id = cliente.id }) > 0 then
				vim.lsp.buf.document_highlight()
			end
		end)
		auto({ "CursorMoved", "InsertEnter", "BufLeave" }, vim.lsp.buf.clear_references)
	end
	if cliente:supports_method("textDocument/foldingRange") then
		for _, w in ipairs(vim.fn.win_findbuf(buf)) do
			if not vim.wo[w].diff then
				vim.wo[w][0].foldmethod = "expr"
				vim.wo[w][0].foldexpr = "v:lua.vim.lsp.foldexpr()"
				vim.wo[w][0].foldtext = ""
			end
		end
	end
end

return M
