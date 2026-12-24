-- Cierre automático de paréntesis, llaves y comillas.
local M = {}
local pares = { ["("] = ")", ["["] = "]", ["{"] = "}" }
local IZQ = "<C-g>U<Left>" -- mueve sin cortar el deshacer
local DER = "<C-g>U<Right>"

local function alrededor()
	local linea, col = vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)[2]
	return linea:sub(col, col), linea:sub(col + 1, col + 1)
end

--- Enter entre { y }: deja el cursor en una línea intermedia con sangría.
function M.abrir_bloque()
	local fila, col = unpack(vim.api.nvim_win_get_cursor(0))
	local base = vim.api.nvim_get_current_line():match("^%s*")
	local dentro = base .. (vim.bo.expandtab and (" "):rep(vim.fn.shiftwidth()) or "\t")
	vim.api.nvim_buf_set_text(0, fila - 1, col, fila - 1, col, { "", dentro, base })
	vim.api.nvim_win_set_cursor(0, { fila + 1, #dentro })
end

function M.setup()
	local function map(tecla, fn)
		vim.keymap.set("i", tecla, fn, { expr = true, silent = true, replace_keycodes = true })
	end
	for abre, cierra in pairs(pares) do
		map(abre, function()
			local _, sig = alrededor()
			return sig:match("[%w_]") and abre or abre .. cierra .. IZQ
		end)
		map(cierra, function()
			local _, sig = alrededor()
			return sig == cierra and DER or cierra
		end)
	end
	for _, q in ipairs({ '"', "'", "`" }) do
		map(q, function()
			local ant, sig = alrededor()
			if sig == q then
				return DER
			end
			return (ant:match("[%w_\\]") or ant == q or sig:match("[%w_]")) and q or q .. q .. IZQ
		end)
	end
	map("<BS>", function()
		local ant, sig = alrededor()
		local par = pares[ant] == sig or (ant == sig and ant:match("[\"'`]"))
		return ant ~= "" and par and "<BS><Del>" or "<BS>"
	end)
	map("<CR>", function()
		if vim.fn.pumvisible() == 1 then
			return vim.fn.complete_info({ "selected" }).selected >= 0 and "<C-y>" or "<C-e><CR>"
		end
		local ant, sig = alrededor()
		return pares[ant] and pares[ant] == sig and "<Cmd>lua require('editor.pares').abrir_bloque()<CR>" or "<CR>"
	end)
	for tecla, mov in pairs({ ["<Tab>"] = "<C-n>", ["<S-Tab>"] = "<C-p>" }) do
		local dir = tecla == "<Tab>" and 1 or -1
		map(tecla, function()
			if vim.fn.pumvisible() == 1 then
				return mov
			elseif vim.snippet.active({ direction = dir }) then
				return ("<Cmd>lua vim.snippet.jump(%d)<CR>"):format(dir)
			end
			return tecla
		end)
	end
end

return M
