-- Editor para Go con visor Git. Todo el código vive en esta carpeta: no se
-- descarga ningún plugin. Programas externos que usa: git, rg, go y gopls.
vim.loader.enable()

require("editor.opciones")
require("editor.atajos")
require("editor.autocmds")
vim.cmd.colorscheme("osaka")
require("editor.barra").setup()
require("editor.pares").setup()
require("editor.explorador").setup()
require("editor.marcas").setup()
require("editor.lsp").setup()
require("editor.go").setup()
require("editor.terminal").setup()
require("editor.lateral").setup()
require("editor.ide").setup()
require("editor.depurador").setup()
require("editor.pruebas").setup()
require("editor.sesion").setup()
require("editor.menu").setup()

require("visor").setup({
	-- Carpetas donde se buscan repos y cuántos niveles se baja en cada una.
	raices = { "~/Desktop", "~/StudioProjects" },
	profundidad = 4,
})
