-- Barra de estado, nombre de archivo por ventana y pestañas.
local M = {}
local iconos = require("editor.iconos")

local modos = {
	n = "NORMAL", i = "INSERTAR", v = "VISUAL", V = "V-LÍNEA", ["\22"] = "V-BLOQUE",
	c = "COMANDO", t = "TERMINAL", R = "REEMPLAZAR", s = "SELECCIÓN",
}
local function esc(s)
	return (s:gsub("%%", "%%%%"))
end

-- Botones según lo que se esté haciendo: { acción, texto, tecla }.
local botones = {
	depurando = {
		{ "seguir", "Seguir", "F5" }, { "linea", "Línea", "F10" }, { "entrar", "Entrar", "F7" },
		{ "salir_fn", "Salir", "F8" }, { "parar", "Parar", "F6" },
	},
	cambios = {
		{ "preparar", "Preparar", "s" }, { "commit", "Commit", "c" }, { "stash", "Stash", "S" },
		{ "bajar", "Pull", "" }, { "subir", "Push", "P" }, { "volver", "Volver", "q" },
	},
	visor = {
		{ "v_cambios", "Cambios", "1" }, { "v_historial", "Historial", "3" }, { "bajar", "Pull", "" },
		{ "subir", "Push", "P" }, { "volver", "Volver", "q" },
	},
	editor = {
		{ "guardar", "Guardar", "^S" }, { "archivos", "Buscar", "^P" }, { "ejecutar", "Ejecutar", "" },
		{ "depurar", "Depurar", "F5" }, { "git", "Git", ";g" }, { "terminal", "Terminal", "^T" },
	},
}
function M.botones()
	local c = require("editor.menu").contexto()
	return botones[c.depurando and "depurando" or c.cambios and "cambios" or c.visor and "visor" or "editor"]
end

local function en_normal(fn)
	if vim.api.nvim_get_mode().mode ~= "n" then
		vim.api.nvim_feedkeys(vim.keycode([=[<C-\><C-n>]=]), "n", false)
	end
	vim.schedule(fn)
end
function _G.EditorBoton(i, _, boton)
	if boton == "l" then
		local b = M.botones()[i]
		en_normal(function()
			if i == 0 then
				require("editor.menu").abrir()
			elseif b then
				require("editor.menu").hacer(b[1])
			end
		end)
	end
end
function _G.EditorArchivo(buf, _, boton)
	en_normal(function()
		if boton == "m" then
			require("editor.menu").cerrar(buf)
		elseif boton == "l" and vim.api.nvim_buf_is_valid(buf) then
			require("editor.zona").enfocar()
			vim.api.nvim_win_set_buf(0, buf)
		end
	end)
end
function _G.EditorCerrar(buf)
	en_normal(function() require("editor.menu").cerrar(buf) end)
end

local function pintar_botones()
	local teclas = vim.o.columns >= 130
	local p = { "%0@v:lua.EditorBoton@%#BarraBoton# Menú", teclas and " %#BarraTecla#Espacio" or "", " %X" }
	for i, b in ipairs(M.botones()) do
		p[#p + 1] = ("%%#StatusLine# %%%d@v:lua.EditorBoton@%%#BarraBoton# %s"):format(i, b[2])
		p[#p + 1] = (teclas and b[3] ~= "" and " %#BarraTecla#" .. b[3] or "") .. " %X"
	end
	return table.concat(p) .. "%#StatusLine# "
end

function M.estado()
	local b = vim.api.nvim_get_current_buf()
	local modo = vim.api.nvim_get_mode().mode
	local p = { "%#BarraModo# ", modos[modo:sub(1, 1)] or modo, " %#StatusLine# " }
	local rama = vim.b[b].git_rama
	if rama and rama ~= "" then
		p[#p + 1] = "%#BarraRama#" .. iconos.rama .. " " .. esc(rama) .. "%#StatusLine#  "
	end
	p[#p + 1] = pintar_botones()
	p[#p + 1] = "%="
	local grabando = vim.fn.reg_recording()
	if grabando ~= "" then
		p[#p + 1] = "%#BarraAviso#grabando @" .. grabando .. "%#StatusLine#  "
	end
	local n = vim.diagnostic.count(b)
	local S = vim.diagnostic.severity
	if n[S.ERROR] then
		p[#p + 1] = "%#BarraError#" .. iconos.error .. " " .. n[S.ERROR] .. " "
	end
	if n[S.WARN] then
		p[#p + 1] = "%#BarraAviso#" .. iconos.aviso .. " " .. n[S.WARN] .. " "
	end
	local g = vim.b[b].git_cuenta
	if g and g[1] + g[2] > 0 then
		p[#p + 1] = ("%%#BarraMas#+%d %%#BarraMenos#-%d "):format(g[1], g[2])
	end
	p[#p + 1] = "%#StatusLine# %p%%  %l:%c "
	return table.concat(p)
end

function M.ventana()
	local nombre = vim.api.nvim_buf_get_name(0)
	if vim.bo.buftype ~= "" or nombre == "" then
		return ""
	end
	return "%=" .. (vim.bo.modified and "[+] " or "") .. iconos.de(nombre) .. " " .. esc(vim.fs.basename(nombre)) .. " "
end

function M.pestanas()
	local p, actual = {}, vim.api.nvim_get_current_tabpage()
	-- Archivos abiertos: clic los muestra; la × o el botón central los cierra.
	local _, visible = nil, nil
	if not require("editor.zona").es_visor() then
		_, visible = require("editor.zona").archivo()
	end
	local archivos, cuenta = {}, {}
	for _, b in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		if b.name ~= "" and vim.bo[b.bufnr].buftype == "" then
			archivos[#archivos + 1] = b
			local n = vim.fs.basename(b.name)
			cuenta[n] = (cuenta[n] or 0) + 1
		end
	end
	for _, b in ipairs(archivos) do
		local n = vim.fs.basename(b.name)
		if cuenta[n] > 1 then -- main.go repetido: se distingue por su carpeta
			n = vim.fs.basename(vim.fs.dirname(vim.fs.normalize(b.name))) .. "/" .. n
		end
		local g = b.bufnr == visible and "%#TabLineSel#" or "%#TabLine#"
		p[#p + 1] = ("%s%%%d@v:lua.EditorArchivo@ %s%s %%X%%%d@v:lua.EditorCerrar@× %%X"):format(g, b.bufnr, esc(n), b.changed == 1 and " ●" or "", b.bufnr)
	end
	local pestanas = vim.api.nvim_list_tabpages()
	p[#p + 1] = "%#TabLineFill#%="
	for i, tab in ipairs(#pestanas > 1 and pestanas or {}) do
		local ok, titulo = pcall(vim.api.nvim_tabpage_get_var, tab, "titulo")
		if not ok then
			titulo = "Editor"
		end
		titulo = ok and "Git: " .. titulo or vim.t[tab].titulo_simple or titulo
		p[#p + 1] = "%" .. i .. "T" .. (tab == actual and "%#TabLineSel# " or "%#TabLine# ") .. i .. " " .. esc(titulo) .. " "
	end
	return table.concat(p) .. "%T%#TabLineFill#"
end

function M.setup()
	vim.o.statusline = "%!v:lua.require'editor.barra'.estado()"
	vim.o.winbar = "%{%v:lua.require'editor.barra'.ventana()%}"
	vim.o.tabline = "%!v:lua.require'editor.barra'.pestanas()"
	vim.api.nvim_create_autocmd({ "ModeChanged", "DiagnosticChanged", "RecordingEnter", "RecordingLeave" }, {
		callback = function()
			vim.cmd.redrawstatus()
		end,
	})
end

return M
