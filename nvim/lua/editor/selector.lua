-- Ventana flotante para filtrar y elegir. La usan el buscador y los repos.
local M = {}
local ns = vim.api.nvim_create_namespace("selector")
local MAXIMO = 300

--- Sin acentos, para que "depuracion" encuentre "depuración".
local function plano(t)
	if not t:find("[\128-\255]") then
		return t
	end
	return (t:gsub("[\195][\128-\191]", {
		["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
		["Á"] = "A", ["É"] = "E", ["Í"] = "I", ["Ó"] = "O", ["Ú"] = "U", ["Ü"] = "U", ["Ñ"] = "N",
	}))
end

---@class SelectorOpts
---@field titulo string
---@field items? {texto:string, extra?:string, busca?:string}[] `busca`: palabras que también lo encuentran
---@field consultar? fun(texto:string, poner:fun(items:table[])) búsqueda en vivo, sin filtro local
---@field elegir fun(item:table, modo:string) modo: edit, split, vsplit o tabedit
---@field alinear? boolean pone `extra` en columna
---@field cargando? boolean los items llegarán después con poner()
---@field al_cerrar? fun()

---@param opts SelectorOpts
function M.abrir(opts)
	local s = { items = opts.items or {}, visibles = {}, pos = 1, abierto = true }
	local ancho = math.max(20, math.min(110, vim.o.columns - 6))
	local alto = math.max(3, math.min(24, vim.o.lines - 9))
	local fila = math.max(0, math.floor((vim.o.lines - alto - 5) / 2))
	local col = math.floor((vim.o.columns - ancho) / 2)

	local function flotante(buf, foco, f, h, titulo)
		vim.bo[buf].bufhidden = "wipe"
		local win = vim.api.nvim_open_win(buf, foco, {
			relative = "editor", row = f, col = col, width = ancho, height = h,
			style = "minimal", border = "rounded", title = titulo,
		})
		vim.wo[win].wrap = false
		return win
	end
	s.lista = vim.api.nvim_create_buf(false, true)
	s.win_lista = flotante(s.lista, false, fila + 3, alto)
	s.entrada = vim.api.nvim_create_buf(false, true)
	s.win_entrada = flotante(s.entrada, true, fila, 1, " " .. opts.titulo .. " ")

	local function dibujar()
		if not s.abierto then
			return
		end
		s.pos = math.max(1, math.min(s.pos, #s.visibles))
		local lineas = {}
		for i, it in ipairs(s.visibles) do
			local hueco = opts.alinear and (" "):rep(math.max(0, 52 - vim.fn.strdisplaywidth(it.texto))) or ""
			lineas[i] = "  " .. (it.texto .. hueco .. (it.extra and "  " .. it.extra or "")):gsub("[\r\n%z]", " ")
		end
		vim.api.nvim_buf_set_lines(s.lista, 0, -1, false, #lineas > 0 and lineas or { "  Sin resultados" })
		vim.api.nvim_buf_clear_namespace(s.lista, ns, 0, -1)
		for i, it in ipairs(s.visibles) do
			if it.extra then
				vim.api.nvim_buf_set_extmark(s.lista, ns, i - 1, math.min(#it.texto + 2, #lineas[i]), {
					end_col = #lineas[i], hl_group = "VisorTenue",
				})
			end
		end
		if #s.visibles > 0 then
			vim.api.nvim_buf_set_extmark(s.lista, ns, s.pos - 1, 0, { line_hl_group = "PmenuSel" })
			vim.api.nvim_win_set_cursor(s.win_lista, { s.pos, 0 })
		end
		vim.api.nvim_win_set_config(s.win_lista, { title = (" %d de %d "):format(#s.visibles, #s.items) })
	end

	local function texto()
		return vim.api.nvim_buf_get_lines(s.entrada, 0, 1, false)[1] or ""
	end
	local function filtrar()
		local q = vim.trim(texto())
		s.filtrado = q
		if opts.consultar or q == "" then
			s.visibles = vim.list_slice(s.items, 1, MAXIMO)
		else
			s.visibles = {}
			for i, c in ipairs(vim.fn.matchfuzzypos(s.claves, plano(q), { key = "t", limit = MAXIMO })[1]) do
				s.visibles[i] = s.items[c.i]
			end
		end
		dibujar()
	end

	local api = {}
	function api.poner(items)
		s.items, s.claves = items, {}
		for i, it in ipairs(items) do
			s.claves[i] = { t = plano(it.busca and it.texto .. " " .. it.busca or it.texto), i = i }
		end
		filtrar()
		if s.pendiente and #items > 0 then
			api.elegir(s.pendiente)
		end
	end
	function api.cerrar()
		if not s.abierto then
			return
		end
		s.abierto = false
		vim.cmd.stopinsert()
		for _, w in ipairs({ s.win_entrada, s.win_lista }) do
			if vim.api.nvim_win_is_valid(w) then
				vim.api.nvim_win_close(w, true)
			end
		end
		if opts.al_cerrar then
			opts.al_cerrar()
		end
	end
	function api.abierto()
		return s.abierto
	end
	function api.mover(n)
		if #s.visibles > 0 then
			s.pos = (s.pos - 1 + n) % #s.visibles + 1
			dibujar()
		end
	end
	function api.elegir(modo)
		-- Al escribir muy rápido, Enter llega antes de filtrar lo último.
		if not opts.consultar and s.filtrado ~= vim.trim(texto()) then
			s.pos = 1
			filtrar()
		end
		s.pendiente = opts.cargando and #s.items == 0 and (modo or "edit") or nil
		local item = s.visibles[s.pos]
		if item then
			api.cerrar()
			vim.schedule(function()
				opts.elegir(item, modo or "edit")
			end)
		end
	end
	function api.visibles()
		return s.visibles
	end

	local function map(teclas, fn)
		for _, t in ipairs(teclas) do
			vim.keymap.set({ "i", "n" }, t, fn, { buffer = s.entrada, nowait = true })
		end
	end
	map({ "<Esc>", "<C-c>" }, api.cerrar)
	-- Clic en la lista elige; fuera, cierra. La rueda mueve la selección.
	map({ "<LeftMouse>" }, function()
		local m = vim.fn.getmousepos()
		if m.winid == s.win_lista and m.line > 0 and s.visibles[m.line] then
			s.pos = m.line
			api.elegir("edit")
		elseif m.winid ~= s.win_entrada and m.winid ~= s.win_lista then
			api.cerrar()
		end
	end)
	map({ "<LeftRelease>", "<LeftDrag>", "<2-LeftMouse>" }, function() end)
	map({ "<ScrollWheelDown>" }, function() api.mover(1) end)
	map({ "<ScrollWheelUp>" }, function() api.mover(-1) end)
	map({ "<CR>" }, function() api.elegir("edit") end)
	map({ "<C-s>" }, function() api.elegir("split") end)
	map({ "<C-v>", "<C-q>" }, function() api.elegir("vsplit") end)
	map({ "<C-t>" }, function() api.elegir("tabedit") end)
	map({ "<Down>", "<C-n>", "<C-j>", "<Tab>" }, function() api.mover(1) end)
	map({ "<Up>", "<C-p>", "<C-k>", "<S-Tab>" }, function() api.mover(-1) end)

	vim.api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
		buffer = s.entrada,
		callback = function()
			s.pos = 1
			if opts.consultar then
				opts.consultar(texto(), api.poner)
			else
				filtrar()
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinLeave", {
		buffer = s.entrada,
		callback = function()
			vim.schedule(api.cerrar)
		end,
	})
	api.poner(s.items)
	vim.cmd.startinsert()
	return api
end

return M
