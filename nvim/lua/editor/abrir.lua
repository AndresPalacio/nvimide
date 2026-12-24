--- Abre una ruta tal cual, sin que nvim expanda %, # o espacios. Si el foco está
--- en las carpetas, la terminal o el visor, la abre en la zona de edición.
---@param ruta string
---@param modo? string edit, split, vsplit o tabedit
return function(ruta, modo)
	require("editor.zona").enfocar()
	vim.cmd[modo or "edit"]({ args = { ruta }, magic = { file = false, bar = false } })
end
