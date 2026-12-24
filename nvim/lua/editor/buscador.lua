-- Buscar archivos, texto y buffers. Usa ripgrep.
local M = {}
local selector = require("editor.selector")

local function hay_rg()
	if vim.fn.executable("rg") == 1 then
		return true
	end
	vim.notify("Falta ripgrep: winget install BurntSushi.ripgrep.MSVC", vim.log.levels.ERROR)
end

local function abrir(ruta, modo, linea, col)
	require("editor.abrir")(ruta, modo)
	if linea then
		pcall(vim.api.nvim_win_set_cursor, 0, { linea, col - 1 })
		vim.cmd("normal! zz")
	end
end

function M.archivos()
	if not hay_rg() then
		return
	end
	local cwd = vim.fn.getcwd()
	local s = selector.abrir({
		titulo = "Archivos",
		cargando = true,
		elegir = function(it, modo)
			abrir(vim.fs.joinpath(cwd, it.texto), modo)
		end,
	})
	vim.system({ "rg", "--files", "--hidden", "--null", "--glob", "!.git" }, { cwd = cwd }, vim.schedule_wrap(function(r)
		local items = {}
		for ruta in (r.stdout or ""):gmatch("%Z+") do
			items[#items + 1] = { texto = (ruta:gsub("\\", "/")) }
		end
		table.sort(items, function(a, b)
			return a.texto < b.texto
		end)
		if s.abierto() then
			s.poner(items)
		end
	end))
end

--- Convierte la salida de `rg --null` en items.
function M.leer_rg(salida)
	local items = {}
	for linea in salida:gmatch("[^\n]+") do
		local ruta, l, c, texto = linea:match("^(%Z+)%z(%d+):(%d+):(.*)$")
		if ruta then
			ruta = ruta:gsub("\\", "/")
			items[#items + 1] = {
				texto = ("%s:%s"):format(ruta, l), extra = vim.trim(texto),
				ruta = ruta, linea = tonumber(l), col = tonumber(c),
			}
			if #items >= 300 then
				break
			end
		end
	end
	return items
end

function M.texto()
	if not hay_rg() then
		return
	end
	local cwd, reloj, proceso, turno = vim.fn.getcwd(), assert(vim.uv.new_timer()), nil, 0
	local function parar()
		reloj:stop()
		if proceso then
			proceso:kill(15)
			proceso = nil
		end
	end
	selector.abrir({
		titulo = "Texto",
		al_cerrar = function()
			turno = turno + 1
			parar()
			reloj:close()
		end,
		consultar = function(q, poner)
			turno = turno + 1
			local mio = turno
			parar()
			if #q < 2 then
				return poner({})
			end
			reloj:start(150, 0, vim.schedule_wrap(function()
				if mio ~= turno then
					return
				end
				proceso = vim.system({
					"rg", "--null", "--line-number", "--column", "--no-heading", "--color=never", "--smart-case",
					"--hidden", "--glob", "!.git", "--max-columns=300", "--max-count=50", "--", q, ".",
				}, { cwd = cwd }, vim.schedule_wrap(function(r)
					if mio == turno then
						poner(M.leer_rg(r.stdout or ""))
					end
				end))
			end))
		end,
		elegir = function(it, modo)
			abrir(vim.fs.joinpath(cwd, it.ruta), modo, it.linea, it.col)
		end,
	})
end

function M.buffers()
	local items = {}
	for _, b in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		if b.name ~= "" then
			items[#items + 1] = {
				texto = vim.fn.fnamemodify(b.name, ":~:."):gsub("\\", "/"),
				extra = b.changed == 1 and "[+]" or nil, buf = b.bufnr, usado = b.lastused,
			}
		end
	end
	table.sort(items, function(a, b)
		return a.usado > b.usado
	end)
	selector.abrir({
		titulo = "Abiertos",
		items = items,
		elegir = function(it, modo)
			require("editor.zona").enfocar()
			if modo ~= "edit" then
				vim.cmd[modo]()
			end
			vim.api.nvim_win_set_buf(0, it.buf)
		end,
	})
end

return M
