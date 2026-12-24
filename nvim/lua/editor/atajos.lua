-- Atajos heredados de craftzdog/config/keymaps.lua, más los del editor.
local function map(modo, tecla, accion, desc)
	vim.keymap.set(modo, tecla, accion, { silent = true, desc = desc })
end
-- Carga el módulo solo cuando se usa el atajo.
local function de(modulo, funcion, ...)
	local args = { ... }
	return function()
		require(modulo)[funcion](unpack(args))
	end
end

-- Editar sin pisar los registros
map("n", "x", '"_x')
map({ "n", "v" }, "<leader>p", '"0p', "Pegar lo último copiado")
map({ "n", "v" }, "<leader>d", '"_d', "Borrar sin copiar")
map("n", "+", "<C-a>")
map("n", "-", "<C-x>")
map("n", "dw", 'vb"_d')
map("n", "<C-a>", "gg<S-v>G", "Seleccionar todo")
-- Esc quita lo resaltado y los cursores extra.
map("n", "<Esc>", function()
	vim.cmd("nohlsearch")
	vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace("nvim.multicursor"), 0, -1)
end)
-- Alt+clic pone o quita un cursor (en nvim es Ctrl+clic, que aquí va a la definición).
map("n", "<A-LeftMouse>", "<C-LeftMouse>", "Cursor extra")
map("n", "<A-LeftRelease>", "<Nop>")

-- Pestañas y ventanas
-- Comentar y mover líneas. En muchas terminales Ctrl+/ llega como Ctrl+_.
for _, t in ipairs({ "<C-/>", "<C-_>" }) do
	vim.keymap.set("n", t, "gcc", { remap = true, desc = "Comentar" })
	vim.keymap.set("x", t, "gc", { remap = true, desc = "Comentar" })
	vim.keymap.set("i", t, "<C-o>gcc", { remap = true, desc = "Comentar" })
end
for _, t in ipairs({ { "<A-Up>", -2 }, { "<A-Down>", 1 } }) do
	map({ "n", "i" }, t[1], function()
		local destino = vim.fn.line(".") + t[2]
		if vim.bo.modifiable and destino >= 0 and destino <= vim.fn.line("$") then
			vim.cmd("silent move " .. destino)
		end
	end, "Mover la línea")
end
map("x", "<A-Up>", function() return vim.fn.min({ vim.fn.line("."), vim.fn.line("v") }) > 1 and ":move '<-2<CR>gv" or "" end)
map("x", "<A-Down>", function() return vim.fn.max({ vim.fn.line("."), vim.fn.line("v") }) < vim.fn.line("$") and ":move '>+1<CR>gv" or "" end)
for _, t in ipairs({ "<A-Up>", "<A-Down>" }) do
	local m = vim.fn.maparg(t, "x", false, true)
	vim.keymap.set("x", t, m.callback, { expr = true, silent = true, desc = "Mover las líneas" })
end

map("n", "te", "<cmd>tabedit<CR>", "Pestaña nueva")
-- Tab recorre los archivos abiertos, o las pestañas desde el visor.
local function recorrer(paso)
	return function()
		if vim.bo.buftype == "" and not require("editor.zona").es_visor() then
			vim.cmd(paso > 0 and "silent! bnext" or "silent! bprevious")
		else
			vim.cmd(paso > 0 and "tabnext" or "tabprevious")
		end
	end
end
map("n", "<tab>", recorrer(1), "Archivo siguiente")
map("n", "<s-tab>", recorrer(-1), "Archivo anterior")
map("n", "ss", "<cmd>split<CR>", "Dividir horizontal")
map("n", "sv", "<cmd>vsplit<CR>", "Dividir vertical")
for _, d in ipairs({ "h", "j", "k", "l" }) do
	map("n", "s" .. d, "<C-w>" .. d)
end
map("t", "<Esc><Esc>", [[<C-\><C-n>]], "Salir del modo terminal")

-- Buscar
map("n", ";f", de("editor.buscador", "archivos"), "Buscar archivos")
map("n", ";r", de("editor.buscador", "texto"), "Buscar texto")
map("n", "\\\\", de("editor.buscador", "buffers"), "Archivos abiertos")
map("n", ";e", function()
	vim.diagnostic.setqflist()
end, "Lista de errores")
map("n", "sf", de("editor.explorador", "abrir"), "Explorador")
map("n", "<leader>?", de("editor.ayuda", "abrir", "editor"), "Ayuda")
