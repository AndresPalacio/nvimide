-- Ayuda de atajos en una ventana flotante.
local M = {}

M.textos = {
	editor = [[
Espacio es la tecla <leader>. Esc vuelve al modo NORMAL.

LO QUE MÁS VAS A USAR
  Espacio o F1   menú con todo: escribe lo que buscas y Enter
  Ctrl+S         guardar             Ctrl+Z / Ctrl+Y  deshacer / rehacer
  Ctrl+P         buscar archivo      Ctrl+F  buscar texto en el proyecto
  Ctrl+T         terminal            Ctrl+B  carpetas
  Ctrl+/         comentar            Alt+↑/↓ mover la línea
  Tab            archivo siguiente   ;q      cerrar archivo
  ;o             abrir otro proyecto
  Los botones de abajo y las pestañas de arriba funcionan con clic

VARIOS CURSORES
  Alt+clic       poner o quitar un cursor (en modo NORMAL)
  i              escribir en todos a la vez
  Esc            en NORMAL, volver a un solo cursor

CARPETAS
  Clic o Enter   abrir archivo o carpeta
  a / r / d      crear / renombrar / borrar (pide confirmación)
  h / R          cerrar carpeta / refrescar

LO BÁSICO DE NVIM
  i / a          escribir antes / después del cursor
  v / V          seleccionar texto / líneas
  Ctrl-q         seleccionar un bloque (Ctrl-v pega en Windows Terminal)
  y, d, p        copiar, cortar, pegar (dd: línea entera)
  u / Ctrl-r     deshacer / rehacer
  w, b           palabra siguiente / anterior
  gg / G         inicio / final del archivo
  /texto, n      buscar en el archivo, siguiente
  :w  :q  :wq    guardar, salir, ambas

RATÓN
  Funciona en todo: clic, rueda, arrastrar para seleccionar y clic derecho
  Mayús + arrastrar usa la selección de Windows Terminal

BUSCAR
  ;f             archivos            ;r   texto en el proyecto
  \\             archivos abiertos   sf   explorador
  ;e             lista de errores     ;R   buscar y reemplazar
  En la lista: Ctrl-q, Ctrl-s o Ctrl-t abre en división o pestaña

VENTANAS Y PESTAÑAS
  ss / sv        dividir horizontal / vertical
  sh sj sk sl    moverse entre ventanas
  te             pestaña nueva

GO
  Ctrl+clic      ir al método, tipo o variable; sobre su definición, ver usos
  Ctrl+O         volver a donde estabas
  Clic derecho   menú: definición, usos, documentación, renombrar...
  gd / gr        definición / usos
  gI / gy        implementaciones / tipo
  K              documentación
  Ctrl-j         error siguiente
  Espacio cr     renombrar           Espacio ca   acciones
  Espacio f      formatear (también al guardar; :Formato lo apaga)
  Espacio r      ejecutar (con argumentos: :GoRun a b)
  Espacio t      probar el paquete (:GoTest! prueba todo)
  Espacio u      ejecutar la prueba bajo el cursor (o clic en ▶ Ejecutar)
  ;s / ;S        ir a una función del archivo / del proyecto
  ;t             ir del código a su prueba y al revés
  Espacio cl     quién llama a la función
  za / zM / zR   plegar la función / plegar todo / desplegar todo
  Al completar: Tab elige, Enter acepta

GENERAR CÓDIGO GO
  Espacio cs     rellenar un struct      Espacio cj   etiquetas json
  Espacio ci     implementar interfaz    Espacio ct   crear una prueba
  Selecciona código y pulsa Espacio: extraer a función o variable

DEPURAR GO
  Mayús+F9       pausa que solo para si se cumple una condición
  F9             poner o quitar una pausa (o clic en el número de línea)
  F5             empezar, o seguir hasta la próxima pausa
  F10            siguiente línea
  F7 / F8        entrar en la función / salir de ella
  F6             terminar
  En Variables, clic o Enter despliega un valor o salta a una llamada

GIT
  ;p             elegir repo         ;g   visor del repo actual
  ]c / [c        cambio siguiente / anterior
  Clic en la marca de color junto al número: ver el cambio y deshacerlo
  Espacio gd     lo mismo, con el teclado
  Espacio gh     preparar bloque     Espacio gb   quién cambió la línea
]],
	visor = [[
RATÓN
  Clic           ver archivo, abrir carpeta o commit, cambiar de vista
  Doble clic     entrar al archivo
  Clic derecho   menú con las acciones
  Rueda          desplazar; arrastra los bordes para cambiar tamaños

EN TODAS LAS VISTAS
  1 2 3 4 5      Cambios, Stash, Historial, Ramas, Árbol
  j / k          moverse y ver el diff
  Enter          entrar al diff o desplegar
  R / q          refrescar / cerrar
  P / F          subir commits (push) / mirar novedades (fetch)

1 CAMBIOS
  s              preparar o quitar (en el título: todo el grupo)
  x              descartar (guarda una copia)
  c              commit: escribe el mensaje y Ctrl+S
  p              traer cambios del servidor (pull)
  m              marcar archivos para el stash
  S              guardar stash: los marcados, o todo si no hay marcas

2 STASH
  a / p          aplicar / aplicar y quitar
  d / u          borrar / recuperar el último borrado
  b              crear una rama con el stash

3 HISTORIAL
  f              solo el archivo bajo el cursor (funciona en todas las vistas)
  +              cargar más

4 RAMAS
  Enter          cambiar a la rama
  c              ver qué cambia respecto a la actual
  n              rama nueva desde la seleccionada

5 ÁRBOL (todas las carpetas; es lo primero que se abre)
  Enter / l      abrir carpeta o entrar al archivo
  h              cerrar carpeta o subir
  Los archivos con cambios van en color y muestran su diff

DENTRO DEL DIFF
  ]c / [c        cambio siguiente / anterior
  Espacio s      preparar o quitar el bloque
  Espacio x      descartar el bloque
  Retroceso      volver al panel (también q o Esc si no es editable)
  Espacio q      cerrar el visor
]],
}

function M.abrir(cual)
	local lineas = vim.split(vim.trim(M.textos[cual]), "\n")
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lineas)
	vim.bo[buf].modifiable = false
	vim.bo[buf].bufhidden = "wipe"
	local ancho = math.min(78, vim.o.columns - 4)
	local alto = math.min(#lineas, vim.o.lines - 6)
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor", width = ancho, height = alto, style = "minimal", border = "rounded",
		row = math.floor((vim.o.lines - alto) / 2) - 1, col = math.floor((vim.o.columns - ancho) / 2),
		title = " Ayuda: q cierra ",
	})
	vim.api.nvim_win_call(win, function()
		vim.fn.matchadd("VisorTitulo", [[\v^[0-9A-ZÁÉÍÓÚÑ][0-9A-ZÁÉÍÓÚÑ ]+$]])
	end)
	for _, t in ipairs({ "q", "<Esc>", "?" }) do
		vim.keymap.set("n", t, "<cmd>close<CR>", { buffer = buf, nowait = true })
	end
end

return M
