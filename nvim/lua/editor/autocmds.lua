local grupo = vim.api.nvim_create_augroup("Editor", {})
local function auto(eventos, cb, patron)
	vim.api.nvim_create_autocmd(eventos, { group = grupo, pattern = patron, callback = cb })
end

auto({ "VimEnter", "WinEnter", "BufWinEnter" }, function()
	vim.wo.cursorline = true
end)
auto("WinLeave", function()
	-- El panel del visor conserva la línea para saber qué archivo se está viendo.
	if vim.bo.filetype ~= "visor" then
		vim.wo.cursorline = false
	end
end)
auto("TextYankPost", function()
	vim.hl.on_yank()
end)
auto("FocusGained", function()
	if vim.fn.getcmdwintype() == "" then
		vim.cmd("silent! checktime")
	end
end)

-- Resaltar TODO, FIXME... en cualquier archivo
auto({ "VimEnter", "WinNew", "BufWinEnter" }, function()
	if vim.w.todo_match then
		pcall(vim.fn.matchdelete, vim.w.todo_match)
		vim.w.todo_match = nil
	end
	if vim.bo.buftype == "" then
		vim.w.todo_match = vim.fn.matchadd("Todo", [[\v\C<(TODO|FIXME|HACK|BUG|NOTA)>\ze(\(.{-}\))?:]])
	end
end)
