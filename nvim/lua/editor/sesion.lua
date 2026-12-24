-- Recuerda, por proyecto, los archivos abiertos y otros datos pequeños.
local M = { lineas = {} } -- lineas: ruta en minúsculas -> dónde se dejó

local function ruta(raiz)
	return vim.fs.joinpath(vim.fn.stdpath("state"), "proyectos", vim.fn.sha256(vim.fs.normalize(raiz):lower()):sub(1, 20) .. ".json")
end

function M.leer(raiz)
	local f = io.open(ruta(raiz), "rb")
	if not f then
		return {}
	end
	local t = f:read("*a")
	f:close()
	local ok, r = pcall(vim.json.decode, t)
	return ok and type(r) == "table" and r or {}
end

--- Mezcla `cambios` con lo guardado.
function M.guardar(raiz, cambios)
	local datos = vim.tbl_extend("force", M.leer(raiz), cambios)
	datos.raiz = vim.fs.normalize(raiz)
	vim.fn.mkdir(vim.fs.dirname(ruta(raiz)), "p")
	local f = io.open(ruta(raiz), "wb")
	if f then
		f:write(vim.json.encode(datos))
		f:close()
	end
end

--- Guarda qué archivos del proyecto están abiertos.
function M.recordar()
	local raiz = require("editor.lateral").estado.raiz
	if not raiz then
		return
	end
	local archivos, lineas = {}, vim.empty_dict()
	for _, b in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
		local n = vim.fs.normalize(b.name)
		if vim.bo[b.bufnr].buftype == "" and vim.startswith(n:lower(), raiz:lower() .. "/") then
			archivos[#archivos + 1] = n:sub(#raiz + 2)
			-- Un archivo que no se llegó a ver conserva su línea anterior.
			lineas[n:sub(#raiz + 2)] = b.loaded == 1 and b.lnum > 0 and b.lnum or M.lineas[n:lower()]
		end
	end
	local activo = require("editor.zona").archivo()
	if activo and vim.startswith(activo:lower(), raiz:lower() .. "/") then
		activo = activo:sub(#raiz + 2)
	else
		activo = nil
	end
	M.guardar(raiz, { archivos = #archivos > 0 and archivos or vim.empty_dict(), activo = activo or "", lineas = lineas })
end

--- Reabre los archivos de la última vez. Devuelve true si abrió alguno.
function M.restaurar(raiz)
	local d, abierto = M.leer(raiz), nil
	for _, a in ipairs(d.archivos or {}) do
		local r = vim.fs.joinpath(raiz, a)
		if vim.uv.fs_stat(r) then
			M.lineas[r:lower()] = tonumber((d.lineas or {})[a])
			vim.bo[vim.fn.bufadd(r)].buflisted = true
			abierto = (a == d.activo or not abierto) and r or abierto
		end
	end
	if abierto then
		require("editor.abrir")(abierto)
	end
	return abierto ~= nil
end

function M.setup()
	vim.api.nvim_create_autocmd("VimLeavePre", { callback = function() pcall(M.recordar) end })
	-- Cada archivo se abre donde se dejó.
	vim.api.nvim_create_autocmd("BufReadPost", {
		callback = function(ev)
			local m = vim.api.nvim_buf_get_mark(ev.buf, '"')
			local n = vim.fs.normalize(vim.api.nvim_buf_get_name(ev.buf)):lower()
			if M.lineas[n] then
				m, M.lineas[n] = { M.lineas[n], 0 }, nil
			end
			if vim.bo[ev.buf].filetype ~= "gitcommit" and m[1] > 0 and m[1] <= vim.api.nvim_buf_line_count(ev.buf) and vim.api.nvim_get_current_buf() == ev.buf
				and vim.api.nvim_win_get_cursor(0)[1] == 1 then
				pcall(vim.api.nvim_win_set_cursor, 0, m)
			end
		end,
	})
end

return M
