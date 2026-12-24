-- Basado en las opciones de craftzdog/config/options.lua
vim.g.mapleader = " "
vim.g.maplocalleader = " "
vim.g.loaded_netrw = 1 -- lo reemplaza editor/explorador.lua
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_nvim_dir_plugin = true -- listado de carpetas de nvim 0.13

local o = vim.opt
o.number = true
o.title = true
o.cursorline = true
o.wrap = false
o.scrolloff = 10
o.sidescrolloff = 8

o.tabstop = 2
o.shiftwidth = 2
o.softtabstop = 2
o.expandtab = true
o.smartindent = true

o.ignorecase = true
o.smartcase = true

o.termguicolors = true
o.signcolumn = "yes"
o.showmode = false
o.completeopt = "menuone,noselect,popup,fuzzy"
o.pumheight = 10
o.winborder = "rounded"
o.laststatus = 3
o.showtabline = 2

o.writebackup = false
o.swapfile = false
o.undofile = true
o.updatetime = 300
o.timeoutlen = 500
o.ttimeoutlen = 0
o.autoread = true

o.mouse = "a"
o.mousemodel = "popup_setpos"
o.clipboard:append("unnamedplus")
o.foldlevelstart = 99
o.splitbelow = true
o.splitright = true
o.wildmode = "longest:full,full"
o.wildignore:append({ "*/node_modules/*", "*.o", "*.obj", "*.exe" })
o.fillchars:append({ diff = "╱", eob = " " })
