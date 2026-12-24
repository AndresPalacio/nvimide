-- Tema propio. La paleta deriva de solarized-osaka.nvim, estilo "vivid"
-- (Copyright 2024 Takuya Matsuyama, licencia Apache 2.0), modificada y reducida
-- a los grupos que usa este editor.
vim.cmd.highlight("clear")
vim.g.colors_name = "osaka"
vim.o.background = "dark"

local c = {
	fondo = "#031219", panel = "#002831", linea = "#06232d", borde = "#1b4552",
	texto = "#91a8aa", claro = "#f0ebdc", tenue = "#6e8b95",
	rojo = "#f86265", verde = "#94b109", amarillo = "#d49a0a", azul = "#529ef9",
	magenta = "#f8579a", cian = "#32b9aa", naranja = "#fb5c41", violeta = "#8987d3",
	d_mas = "#12301f", d_menos = "#3a1820", d_cambio = "#0b2b38",
	d_mas_texto = "#23603a", d_menos_texto = "#7a2a38",
}

-- vim.g.osaka_transparente = true deja ver el fondo de la terminal.
local fondo = vim.g.osaka_transparente and "NONE" or c.fondo

local grupos = {
	Normal = { fg = c.texto, bg = fondo },
	NormalFloat = { fg = c.texto, bg = c.fondo },
	FloatBorder = { fg = c.borde, bg = c.fondo },
	FloatTitle = { fg = c.amarillo, bg = c.fondo, bold = true },
	Cursor = { fg = c.fondo, bg = c.texto },
	CursorLine = { bg = c.linea },
	CursorLineNr = { fg = c.amarillo, bold = true },
	LineNr = { fg = "#3f5f69" },
	SignColumn = { bg = fondo },
	Folded = { fg = c.tenue, bg = c.linea },
	FoldColumn = { fg = c.tenue, bg = fondo },
	WinSeparator = { fg = c.borde },
	Visual = { bg = "#124352" },
	Search = { fg = c.fondo, bg = c.amarillo },
	CurSearch = { fg = c.fondo, bg = c.naranja },
	IncSearch = { link = "CurSearch" },
	MatchParen = { fg = c.naranja, bold = true, underline = true },
	NonText = { fg = "#34525c" },
	Whitespace = { link = "NonText" },
	EndOfBuffer = { fg = c.fondo },
	Directory = { fg = c.azul },
	Title = { fg = c.naranja, bold = true },
	ErrorMsg = { fg = c.rojo }, WarningMsg = { fg = c.amarillo },
	MoreMsg = { fg = c.cian }, ModeMsg = { fg = c.texto }, Question = { fg = c.cian },
	Pmenu = { fg = c.texto, bg = c.panel }, PmenuSel = { fg = c.claro, bg = "#124352", bold = true },
	PmenuSbar = { bg = c.panel }, PmenuThumb = { bg = c.borde },
	PmenuMatch = { fg = c.cian, bold = true },
	StatusLine = { fg = c.texto, bg = c.panel }, StatusLineNC = { fg = c.tenue, bg = c.panel },
	TabLine = { fg = c.tenue, bg = c.panel }, TabLineFill = { bg = fondo },
	TabLineSel = { fg = c.fondo, bg = c.azul, bold = true },
	WinBar = { fg = c.amarillo, bold = true }, WinBarNC = { fg = c.tenue },
	QuickFixLine = { bg = c.linea, bold = true },

	Comment = { fg = c.tenue, italic = true },
	Constant = { fg = c.cian }, String = { fg = c.cian }, Number = { fg = c.magenta },
	Boolean = { fg = c.magenta }, Identifier = { fg = c.texto }, Function = { fg = c.azul },
	Statement = { fg = c.verde }, Keyword = { fg = c.verde }, Operator = { fg = c.verde },
	PreProc = { fg = c.naranja }, Type = { fg = c.amarillo }, Special = { fg = c.naranja },
	Delimiter = { fg = c.texto }, Underlined = { fg = c.violeta, underline = true },
	Error = { fg = c.rojo }, Todo = { fg = c.fondo, bg = c.violeta, bold = true },

	["@variable"] = { fg = c.texto },
	["@lsp.type.namespace"] = { fg = c.violeta },
	["@lsp.type.parameter"] = { fg = c.naranja },
	["@lsp.type.property"] = { fg = c.texto },
	["@lsp.type.variable"] = {},
	["@lsp.mod.readonly"] = { fg = c.magenta },

	DiagnosticError = { fg = c.rojo }, DiagnosticWarn = { fg = c.amarillo },
	DiagnosticInfo = { fg = c.azul }, DiagnosticHint = { fg = c.cian }, DiagnosticOk = { fg = c.verde },
	DiagnosticUnderlineError = { undercurl = true, sp = c.rojo },
	DiagnosticUnderlineWarn = { undercurl = true, sp = c.amarillo },
	DiagnosticUnderlineInfo = { undercurl = true, sp = c.azul },
	DiagnosticUnderlineHint = { undercurl = true, sp = c.cian },

	-- Lado nuevo del diff (el viejo cambia estos grupos con 'winhighlight')
	DiffAdd = { bg = c.d_mas }, DiffChange = { bg = c.d_cambio },
	DiffText = { bg = c.d_mas_texto, fg = c.claro }, DiffTextAdd = { link = "DiffText" },
	DiffDelete = { fg = "#1d3a44" },
	Added = { fg = c.verde }, Changed = { fg = c.amarillo }, Removed = { fg = c.rojo },
	diffAdded = { link = "Added" }, diffRemoved = { link = "Removed" }, diffChanged = { link = "Changed" },

	VisorViejo = { bg = c.d_menos },
	VisorViejoTexto = { bg = c.d_menos_texto, fg = c.claro },
	VisorTitulo = { fg = c.naranja, bold = true },
	VisorPestana = { fg = c.tenue }, VisorPestanaActiva = { fg = c.fondo, bg = c.amarillo, bold = true },
	VisorRama = { fg = c.violeta, bold = true }, VisorSha = { fg = c.amarillo },
	VisorTenue = { fg = c.tenue }, VisorMarca = { fg = c.magenta, bold = true },
	LspReferenceText = { bg = "#12333f" }, LspReferenceRead = { link = "LspReferenceText" },
	LspReferenceWrite = { bg = "#12333f", underline = true },
	LspSignatureActiveParameter = { fg = c.amarillo, bold = true, underline = true },
	BotonEjecutar = { fg = c.verde }, BotonDepurar = { fg = c.rojo },
	CoberturaSi = { bg = "#0d2a1c" }, CoberturaNo = { bg = "#321820" },
	DepuradorValor = { fg = c.violeta, italic = true },
	DepuradorLinea = { bg = "#3a3412" },
	BarraBoton = { fg = c.claro, bg = "#124352" }, BarraTecla = { fg = c.amarillo, bg = "#124352" },
	BarraModo = { fg = c.fondo, bg = c.azul, bold = true },
	BarraRama = { fg = c.violeta, bg = c.panel, bold = true },
	BarraError = { fg = c.rojo, bg = c.panel }, BarraAviso = { fg = c.amarillo, bg = c.panel },
	BarraMas = { fg = c.verde, bg = c.panel }, BarraMenos = { fg = c.rojo, bg = c.panel },
}
for nombre, def in pairs(grupos) do
	vim.api.nvim_set_hl(0, nombre, def)
end

for i, color in ipairs({
	c.panel, c.rojo, c.verde, c.amarillo, c.azul, c.magenta, c.cian, c.claro,
	c.tenue, c.naranja, c.tenue, "#7895a0", c.texto, c.violeta, "#9fb2b2", "#fdf7e7",
}) do
	vim.g["terminal_color_" .. (i - 1)] = color
end
