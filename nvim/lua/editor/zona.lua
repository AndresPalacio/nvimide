-- Distingue las ventanas donde se edita de las auxiliares (carpetas, terminal,
-- salida). Las auxiliares llevan vim.w.auxiliar.
local M = {}

function M.es_edicion(win)
	if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_config(win).relative ~= "" then
		return false
	end
	local tipo = vim.bo[vim.api.nvim_win_get_buf(win)].buftype
	return not vim.w[win].auxiliar and (tipo == "" or vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "bienvenida")
end

function M.es_visor(tab)
	return require("visor").estados[tab or vim.api.nvim_get_current_tabpage()] ~= nil
end

--- Ventana de edición de la pestaña actual, o nil.
function M.buscar()
	local actual, previa = vim.api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr("#"))
	for _, w in ipairs({ actual, previa }) do
		if w ~= 0 and M.es_edicion(w) then
			return w
		end
	end
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if M.es_edicion(w) then
			return w
		end
	end
end

--- Lleva el foco a una ventana de edición; la crea si no hay.
function M.enfocar()
	if M.es_visor() then
		local dir = vim.fn.getcwd()
		local destino
		for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
			if not M.es_visor(tab) then
				destino = destino or tab
			end
		end
		if destino then
			vim.api.nvim_set_current_tabpage(destino)
		else
			vim.cmd("tabnew")
			vim.cmd.tcd({ args = { dir }, magic = { file = false } })
		end
	end
	local w = M.buscar()
	if not w then
		vim.cmd("topleft new")
		w = vim.api.nvim_get_current_win()
		for k, v in pairs({ winfixbuf = false, winfixwidth = false, winfixheight = false, number = true, signcolumn = "yes" }) do
			vim.wo[w][k] = v
		end
		require("editor.lateral").recolocar()
	end
	vim.api.nvim_set_current_win(w)
	return w
end

--- Archivo en el que se está trabajando, aunque el foco esté en otra zona.
function M.archivo()
	local w = M.buscar()
	local b = w and vim.api.nvim_win_get_buf(w)
	local n = b and vim.bo[b].buftype == "" and vim.api.nvim_buf_get_name(b) or ""
	return n ~= "" and vim.fs.normalize(n) or nil, b
end

return M
