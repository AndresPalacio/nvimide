-- Encuentra los repos del equipo y permite elegir uno.
local M = {}
local git = require("visor.git")
local datos = require("visor.datos")
M.raices = { "~/Desktop" }
M.profundidad = 4

local OMITIR = {
	node_modules = true, vendor = true, target = true, build = true, dist = true, AppData = true, __pycache__ = true,
}

--- Busca carpetas con .git (carpeta, o archivo en los worktrees).
---@param raices string[]
---@param encontrado fun(ruta:string)
---@param pausa? fun() se llama a menudo para no bloquear la interfaz
function M.buscar(raices, profundidad, encontrado, pausa)
	local vistos, n = {}, 0
	local function bajar(dir, nivel)
		local fs = vim.uv.fs_scandir(dir)
		if not fs then
			return
		end
		n = n + 1
		if pausa and n % 40 == 0 then
			pausa()
		end
		local hijas = {}
		while true do
			local nombre, tipo = vim.uv.fs_scandir_next(fs)
			if not nombre then
				break
			end
			if nombre == ".git" then
				if not vistos[dir] then
					vistos[dir] = true
					encontrado(dir)
				end
				return
			elseif tipo == "directory" and not OMITIR[nombre] and nombre:sub(1, 1) ~= "." then
				hijas[#hijas + 1] = nombre
			end
		end
		if nivel < profundidad then
			for _, h in ipairs(hijas) do
				bajar(dir .. "/" .. h, nivel + 1)
			end
		end
	end
	for _, r in ipairs(raices) do
		bajar(vim.fs.normalize(r), 0)
	end
end

local function resumen(raiz)
	local s = datos.cambios(raiz)
	if not s then
		return "no se pudo leer"
	end
	local n = #s.sin_preparar + #s.preparados + #s.conflictos
	return s.rama .. (n > 0 and ("  %d %s"):format(n, n == 1 and "cambio" or "cambios") or "")
end

function M.elegir(al_elegir)
	local items = {}
	local s = require("editor.selector").abrir({
		titulo = "Repos",
		elegir = function(it)
			al_elegir(it.raiz)
		end,
	})
	local pendiente = false
	local function repintar()
		if not pendiente then
			pendiente = true
			vim.defer_fn(function()
				pendiente = false
				if s.abierto() then
					s.poner(items)
				end
			end, 100)
		end
	end
	git.async(function()
		M.buscar(M.raices, M.profundidad, function(ruta)
			local casa = vim.fs.normalize("~")
			items[#items + 1] = { raiz = ruta, texto = vim.startswith(ruta, casa .. "/") and ruta:sub(#casa + 2) or ruta }
			repintar()
		end, function()
			git.esperar(function(cb) cb() end)
		end)
		if #items == 0 then
			vim.notify("No se encontraron repos en " .. table.concat(M.raices, ", "), vim.log.levels.WARN)
		end
		table.sort(items, function(a, b)
			return a.texto:lower() < b.texto:lower()
		end)
		repintar()
		-- Rama y cambios, de cuatro en cuatro y solo mientras siga abierto.
		local sig = 0
		for _ = 1, 4 do
			git.async(function()
				while sig < #items and s.abierto() do
					sig = sig + 1
					local it = items[sig]
					it.extra = resumen(it.raiz)
					repintar()
				end
			end)
		end
	end)
	return s
end

return M
