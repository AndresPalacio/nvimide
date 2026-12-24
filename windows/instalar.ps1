# Instala el editor nvimide. Se puede ejecutar varias veces.
#   powershell -ExecutionPolicy Bypass -File windows\instalar.ps1
#   -SoloConfig   omite los programas y solo enlaza la configuración
param([switch]$SoloConfig)
$ErrorActionPreference = 'Stop'

if (-not $SoloConfig) {
	foreach ($id in 'Neovim.Neovim', 'BurntSushi.ripgrep.MSVC', 'GoLang.Go', 'DEVCOM.JetBrainsMonoNerdFont') {
		winget list --id $id --exact --source winget --accept-source-agreements --disable-interactivity | Out-Null
		if ($LASTEXITCODE -eq 0) { Write-Host "Ya instalado: $id"; continue }
		Write-Host "Instalando $id"
		winget install --id $id --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
		if ($LASTEXITCODE -ne 0) { throw "winget no pudo instalar $id (código $LASTEXITCODE)" }
	}
	$go = (Get-Command go -ErrorAction SilentlyContinue).Source
	if (-not $go) { $go = Join-Path $env:ProgramFiles 'Go\bin\go.exe' }
	Write-Host 'Instalando gopls'
	& $go install golang.org/x/tools/gopls@latest
	if ($LASTEXITCODE -ne 0) { throw 'No se pudo instalar gopls' }
	Write-Host 'Instalando el depurador (delve)'
	& $go install github.com/go-delve/delve/cmd/dlv@latest
	if ($LASTEXITCODE -ne 0) { throw 'No se pudo instalar delve' }
}

# La configuración queda enlazada: lo que edites en el repo se aplica al abrir nvim.
$origen = (Resolve-Path (Join-Path $PSScriptRoot '..\nvim')).Path
$destino = Join-Path $env:LOCALAPPDATA 'nvim'
$actual = Get-Item $destino -Force -ErrorAction SilentlyContinue
if (-not $actual) {
	New-Item -ItemType Junction -Path $destino -Target $origen | Out-Null
	Write-Host "Enlazado: $destino -> $origen"
} elseif ($actual.LinkType -eq 'Junction' -and @($actual.Target)[0] -eq $origen) {
	Write-Host 'La configuración ya estaba enlazada'
} else {
	throw "Ya existe $destino. Muévela o renómbrala y vuelve a ejecutar; no se ha tocado."
}

# El comando "nvimide", en la carpeta de programas de Go, que ya está en el PATH.
$bin = Join-Path $env:USERPROFILE 'go\bin'
New-Item -ItemType Directory -Force $bin | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'nvimide.cmd') $bin -Force

# Perfiles y colores para Windows Terminal, sin modificar settings.json.
$fragmentos = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\nvim-go'
New-Item -ItemType Directory -Force $fragmentos | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'terminal-fragment.json') (Join-Path $fragmentos 'nvim-go.json') -Force
Write-Host 'Listo. Cierra y abre Windows Terminal, y escribe nvimide'
