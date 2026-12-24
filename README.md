# nvimide

Editor para **Go** sobre Neovim, con ratón, menús en español y un visor Git propio. Está escrito en Lua y **no usa plugins**: todo el código está en este repo.

## Instalar (Windows)

```powershell
powershell -ExecutionPolicy Bypass -File windows\instalar.ps1
```

Instala Neovim, ripgrep, Go, gopls, dlv y una fuente con iconos, enlaza `%LOCALAPPDATA%\nvim` con la carpeta `nvim` y añade el comando `nvimide`. Si ya tienes otra configuración de Neovim, se detiene sin tocarla. Hace falta Git, y Windows Terminal para los perfiles.

Para abrirlo, escribe `nvimide`: abre el proyecto en el que estás o, si no estás en uno, la lista de repos. También acepta una carpeta o un archivo. Funciona con ratón: carpetas a la izquierda, archivos arriba y botones abajo.

| Atajo | Acción |
|---|---|
| `Espacio` o `F1` | Menú con todas las acciones |
| `Ctrl+S` `Ctrl+P` `Ctrl+F` | Guardar, buscar archivo, buscar texto |
| `Ctrl+T` `Ctrl+B` | Terminal, carpetas |
| `F5` `F9` `F10` `F6` | Depurar o seguir, poner pausa, siguiente línea, terminar |
| `;p` / `;g` | Elegir un repo / abrir el visor en el actual |
| `1` `2` `3` `4` `5` | Cambios, Stash, Historial, Ramas, Árbol (`?` muestra las teclas) |
| `;f` / `;r` / `sf` | Buscar archivos / buscar texto / explorador |
| `Ctrl+clic` / `Ctrl+O` | Ir a un método / volver |
| `;s` / `;S` / `;t` | Funciones del archivo / del proyecto / ir a la prueba |
| `;R` | Buscar y reemplazar en el proyecto |
| `Espacio ?` | Todos los atajos |

Las carpetas donde se buscan repos se configuran en `nvim/init.lua`. Lo que descartas en el visor se copia antes en `%LOCALAPPDATA%\nvim-data\visor-descartes`.

## Carpetas

| Carpeta | Qué contiene |
|---|---|
| `nvim/lua/editor` | Menú, carpetas, terminal, buscador, Go, depurador |
| `nvim/lua/visor` | Visor Git: cambios, stash, historial, ramas, push y pull |
| `nvim/tests` | Pruebas |
| `windows` | Instalador, comando `nvimide` y perfiles de Windows Terminal |

## Pruebas

Desde la carpeta `nvim`. Usan repos temporales, nunca los tuyos:

```powershell
nvim --headless -l tests/run.lua          # todas
nvim --headless -l tests/run.lua Stash    # un grupo
```

## Créditos

Los atajos y el estilo parten de los [dotfiles de Takuya Matsuyama](https://github.com/craftzdog/dotfiles), y la paleta, de [solarized-osaka.nvim](https://github.com/craftzdog/solarized-osaka.nvim) (Apache 2.0).
