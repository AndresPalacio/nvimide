-- Iconos mínimos (requieren una Nerd Font).
local M = {
	rama = vim.fn.nr2char(0xe0a0),
	carpeta = vim.fn.nr2char(0xf07b),
	archivo = vim.fn.nr2char(0xf15b),
	error = vim.fn.nr2char(0xf057),
	aviso = vim.fn.nr2char(0xf071),
}

local por_extension = {
	go = 0xe627, lua = 0xe620, md = 0xe73e, json = 0xe60b, js = 0xe74e, ts = 0xe628,
	tsx = 0xe7ba, jsx = 0xe7ba, html = 0xe736, css = 0xe749, py = 0xe73c, java = 0xe738,
	kt = 0xe634, rs = 0xe7a8, sh = 0xf489, ps1 = 0xf489, yml = 0xf013, yaml = 0xf013,
	toml = 0xf013, mod = 0xe627, sum = 0xe627, png = 0xf1c5, jpg = 0xf1c5, svg = 0xf1c5,
}

function M.de(ruta)
	local codigo = por_extension[(ruta:match("%.([^./\\]+)$") or ""):lower()]
	return codigo and vim.fn.nr2char(codigo) or M.archivo
end

return M
