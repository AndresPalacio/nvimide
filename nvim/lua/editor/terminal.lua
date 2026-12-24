-- Terminal integrada (una por proyecto) y panel de salida de comandos.
local M = {}
local terminales = {} -- carpeta -> buffer
local ALTO = 14

local function abajo(buf)
	local win = vim.api.nvim_open_win(buf, true, { split = "below", win = -1, height = ALTO })
	vim.w[win].auxiliar = true
	for k, v in pairs({ number = false, relativenumber = false, signcolumn = "no", winbar = "", winfixheight = true }) do
		vim.wo[win][0][k] = v
	end
	require("editor.lateral").recolocar()
	return win
end

local function ventana_de(buf)
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if vim.api.nvim_win_get_buf(w) == buf then
			return w
		end
	end
end

local function shell()
	if vim.fn.has("win32") == 1 then
		return { vim.fn.executable("pwsh") == 1 and "pwsh" or "powershell", "-NoLogo" }
	end
	return { vim.o.shell }
end

--- Muestra u oculta la terminal del proyecto. Al ocultarla sigue corriendo.
function M.alternar()
	local dir = vim.fs.normalize(vim.fn.getcwd())
	local buf = terminales[dir]
	if buf and vim.api.nvim_buf_is_valid(buf) then
		local w = ventana_de(buf)
		if w then
			if #vim.api.nvim_tabpage_list_wins(0) > 1 then
				vim.api.nvim_win_close(w, false)
			end
			local e = require("editor.zona").buscar()
			if e then
				vim.api.nvim_set_current_win(e)
			end
			return
		end
		abajo(buf)
		return vim.cmd.startinsert()
	end
	buf = vim.api.nvim_create_buf(false, true)
	terminales[dir] = buf
	vim.bo[buf].bufhidden = "hide"
	abajo(buf)
	vim.b[buf].terminal = true
	vim.b[buf].trabajo = vim.fn.jobstart(shell(), {
		term = true, cwd = dir,
		on_exit = vim.schedule_wrap(function()
			terminales[dir] = nil
			if vim.api.nvim_buf_is_valid(buf) then
				vim.api.nvim_buf_delete(buf, { force = true })
			end
		end),
	})
	-- Volver a la terminal, también con un clic, deja listo para escribir.
	vim.api.nvim_create_autocmd("WinEnter", {
		buffer = buf,
		callback = function()
			vim.schedule(function()
				if vim.api.nvim_get_current_buf() == buf then
					vim.cmd.startinsert()
				end
			end)
		end,
	})
	vim.cmd.startinsert()
end

--- Cierra la salida anterior y termina su programa si sigue corriendo.
function M.cerrar_salida()
	if M.salida and vim.api.nvim_buf_is_valid(M.salida) then
		vim.api.nvim_buf_delete(M.salida, { force = true })
	end
end

--- Corre un comando en el panel de abajo; sustituye a la salida anterior.
---@param volver? boolean deja el foco en el editor
function M.correr(cmd, dir, volver)
	M.cerrar_salida()
	local buf = vim.api.nvim_create_buf(false, true)
	M.salida = buf
	vim.bo[buf].bufhidden = "wipe"
	abajo(buf)
	vim.b[buf].salida = true
	vim.fn.jobstart(cmd, { term = true, cwd = dir })
	vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = buf })
	vim.cmd("normal! G")
	if volver then
		require("editor.zona").enfocar()
	end
	return buf
end

function M.setup()
	-- Al salir se cierran las terminales, salvo que haya algo sin guardar.
	vim.api.nvim_create_autocmd("ExitPre", {
		callback = function()
			for _, b in ipairs(vim.api.nvim_list_bufs()) do
				if vim.bo[b].buftype == "" and vim.bo[b].modified then
					return
				end
			end
			for _, buf in pairs(terminales) do
				if vim.api.nvim_buf_is_valid(buf) then
					pcall(vim.api.nvim_buf_delete, buf, { force = true })
				end
			end
		end,
	})
end

return M
