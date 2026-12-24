-- Vista de trabajo: carpetas a la izquierda, archivo a la derecha.
local M = {}

local function bienvenida()
	local buf = vim.api.nvim_create_buf(false, true)
	local lineas = vim.split([[

   Un clic o Enter en las carpetas abre un archivo.

   Espacio     menú con todo lo que puedes hacer
   Ctrl+P      buscar un archivo
   Ctrl+F      buscar texto en el proyecto
   Ctrl+S      guardar
   Ctrl+T      mostrar u ocultar la terminal
   Ctrl+B      mostrar u ocultar las carpetas

   Ctrl+clic   ir a un método            Ctrl+O   volver
   ;g          ver cambios, commit, stash e historial
   F5          depurar el programa de Go

   i           empezar a escribir        Esc   dejar de escribir]], "\n")
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lineas)
	vim.bo[buf].modifiable = false
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].filetype = "bienvenida"
	vim.api.nvim_win_set_buf(0, buf)
	vim.wo[0][0].number = false
	vim.wo[0][0].cursorline = false
	vim.fn.matchadd("VisorTitulo", [[\v^   \zs(Espacio|Ctrl\+clic|Ctrl\+.|;g|F5|i )]])
	vim.fn.matchadd("VisorTitulo", [[\vEsc\ze   dejar|Ctrl\+O\ze   volver]])
	vim.api.nvim_create_autocmd("BufWinLeave", {
		buffer = buf, once = true,
		callback = function() pcall(vim.fn.clearmatches) end,
	})
end

--- Abre una carpeta o repo como proyecto.
function M.abrir(dir)
	dir = vim.fs.normalize(dir)
	local zona = require("editor.zona")
	if zona.es_visor() then
		zona.enfocar()
	end
	vim.cmd.tcd({ args = { dir }, magic = { file = false } })
	local w = zona.buscar() or zona.enfocar()
	vim.api.nvim_set_current_win(w)
	local sesion, vacio = require("editor.sesion"), vim.api.nvim_buf_get_name(0) == "" and not vim.bo.modified
	local antes = require("editor.lateral").estado.raiz
	if antes and antes ~= dir then
		sesion.recordar()
	end
	require("editor.lateral").abrir(dir)
	if vacio and not sesion.restaurar(dir) then
		bienvenida()
	end
end

function M.setup()
	vim.api.nvim_create_user_command("Ide", function(o)
		if o.args ~= "" then
			return M.abrir(vim.fn.fnamemodify(o.args, ":p"))
		end
		-- El proyecto del archivo abierto, o el de la carpeta actual.
		local archivo = require("editor.zona").archivo()
		local raiz = require("visor.git").raiz(archivo or vim.fn.getcwd())
		if not raiz and archivo then
			raiz = vim.fs.dirname(archivo)
		end
		if raiz then
			M.abrir(raiz)
		else
			require("visor.repos").elegir(M.abrir)
		end
	end, { nargs = "?", complete = "dir", desc = "Abrir el proyecto con carpetas a la izquierda" })
end

return M
