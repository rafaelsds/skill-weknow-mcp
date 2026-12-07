<#
.SYNOPSIS
    Instala (registra) o MCP do Weknow no Claude Code.

.DESCRIPTION
    Tres modos de uso:

    1) Gerar arquivo de configuracao (sem senha) e abri-lo no Bloco de Notas:
         .\instalar-weknow-mcp.ps1 -CriarConfig -BaseUrl http://servidor -AccountToken "{guid}" -Usuario fulano
       A pessoa preenche SENHA= no arquivo e salva.

    2) Instalar a partir do arquivo de configuracao:
         .\instalar-weknow-mcp.ps1 -ArquivoConfig .\weknow-mcp.ini -Substituir
       A senha e lida do arquivo, nunca exibida, e apagada do arquivo depois de instalar.

    3) Interativo (sem parametros): pergunta tudo no terminal, senha oculta.

    Este script faz parte da skill weknow-mcp e nao precisa ficar junto do exe.
    A pasta do MCP (com weknow-mcp.exe) vem de -PastaMcp; sem ele, e procurada nas
    pastas acima do script e depois no diretorio atual. O weknow-mcp.ini fica nela.

    Em todos os modos: normaliza a URL (sufixo /weknow), testa a conexao executando o
    proprio weknow-mcp.exe e so entao registra o servidor com `claude mcp add`.
#>
[CmdletBinding()]
param(
    [string]$BaseUrl,
    [string]$AccountToken,
    [string]$Usuario,
    [string]$Senha,
    [ValidateSet('user', 'project', 'local')]
    [string]$Escopo,
    [string]$Nome = 'weknow',
    [string]$PastaMcp,
    [string]$ArquivoConfig,
    [switch]$CriarConfig,
    [switch]$NaoAbrir,
    [switch]$SemTeste,
    [switch]$Substituir
)

$ErrorActionPreference = 'Stop'

# --- Localiza a pasta do MCP (onde esta o weknow-mcp.exe) ---------------------
# Ordem: -PastaMcp; pastas acima deste script (skill dentro do projeto:
# <PASTA>\.claude\skills\weknow-mcp\); diretorio atual.
function Find-PastaMcp {
    if ($PastaMcp) {
        if (-not (Test-Path -LiteralPath (Join-Path $PastaMcp 'weknow-mcp.exe'))) {
            throw "weknow-mcp.exe nao encontrado em -PastaMcp '$PastaMcp'"
        }
        return (Resolve-Path -LiteralPath $PastaMcp).Path
    }
    $d = $PSScriptRoot
    while ($d) {
        if (Test-Path -LiteralPath (Join-Path $d 'weknow-mcp.exe')) { return $d }
        $d = Split-Path -Parent $d
    }
    $atual = (Get-Location).Path
    if (Test-Path -LiteralPath (Join-Path $atual 'weknow-mcp.exe')) { return $atual }
    throw 'Pasta do MCP nao encontrada (weknow-mcp.exe). Informe com -PastaMcp "<caminho da pasta>".'
}
$PastaMcp = Find-PastaMcp
$configPadrao = Join-Path $PastaMcp 'weknow-mcp.ini'

function Read-Valor([string]$rotulo, [string]$padrao) {
    $texto = if ($padrao) { "$rotulo [$padrao]" } else { $rotulo }
    do {
        $v = Read-Host $texto
        if (-not $v -and $padrao) { $v = $padrao }
    } while (-not $v)
    return $v.Trim()
}

function Read-Senha([string]$rotulo) {
    do {
        $sec = Read-Host $rotulo -AsSecureString
        $v = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
            [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    } while (-not $v)
    return $v
}

function Read-Ini([string]$caminho) {
    $h = @{}
    foreach ($linha in Get-Content -LiteralPath $caminho -Encoding UTF8) {
        $l = $linha.Trim()
        if (-not $l -or $l.StartsWith(';') -or $l.StartsWith('#')) { continue }
        $i = $l.IndexOf('=')
        if ($i -lt 1) { continue }
        $h[$l.Substring(0, $i).Trim().ToUpper()] = $l.Substring($i + 1).Trim()
    }
    return $h
}

function Clear-SenhaIni([string]$caminho) {
    $linhas = Get-Content -LiteralPath $caminho -Encoding UTF8 |
        ForEach-Object { if ($_ -match '^\s*SENHA\s*=') { 'SENHA=' } else { $_ } }
    Set-Content -LiteralPath $caminho -Value $linhas -Encoding UTF8
}

function Find-Claude {
    $cmd = Get-Command claude -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in "$env:USERPROFILE\.local\bin\claude.exe", "$env:APPDATA\npm\claude.cmd") {
        if (Test-Path $p) { return $p }
    }
    throw 'Claude Code (claude.exe) nao encontrado. Instale o Claude Code antes de continuar.'
}

function Test-WeknowMcp([string]$exe, [hashtable]$envVars) {
    # Sobe o MCP via stdio, faz o handshake e chama uma ferramenta somente-leitura.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    foreach ($k in $envVars.Keys) { $psi.EnvironmentVariables[$k] = $envVars[$k] }
    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $send = {
            param($obj)
            $proc.StandardInput.WriteLine(($obj | ConvertTo-Json -Compress -Depth 10))
            $proc.StandardInput.Flush()
        }
        $recv = {
            $task = $proc.StandardOutput.ReadLineAsync()
            if (-not $task.Wait(60000)) { throw 'Tempo esgotado aguardando resposta do weknow-mcp.exe.' }
            if ($null -eq $task.Result) { throw "weknow-mcp.exe encerrou: $($proc.StandardError.ReadToEnd())" }
            return ($task.Result | ConvertFrom-Json)
        }
        & $send @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{
                protocolVersion = '2025-06-18'; capabilities = @{}; clientInfo = @{ name = 'instalador'; version = '1' } } }
        $null = & $recv
        & $send @{ jsonrpc = '2.0'; method = 'notifications/initialized' }
        & $send @{ jsonrpc = '2.0'; id = 2; method = 'tools/call'; params = @{ name = 'wk_listar_dashboards'; arguments = @{} } }
        $r = & $recv
        $texto = ($r.result.content | ForEach-Object { $_.text }) -join ' '
        return [pscustomobject]@{ Ok = -not $r.result.isError; Detalhe = $texto }
    }
    finally {
        if (-not $proc.HasExited) { $proc.Kill() }
    }
}

function Format-Url([string]$u) {
    $u = $u.Trim().TrimEnd('/')
    if ($u -notmatch '^https?://') { $u = "http://$u" }
    if ($u -notmatch '/weknow$') { $u = "$u/weknow" }
    return $u
}

# --- Modo 1: gerar arquivo de configuracao -----------------------------------
if ($CriarConfig) {
    $destino = if ($ArquivoConfig) { $ArquivoConfig } else { $configPadrao }
    if (-not $Escopo) { $Escopo = 'user' }
    $conteudo = @(
        '; Configuracao do MCP do Weknow para o Claude Code'
        ';'
        '; 1. Preencha a SENHA logo abaixo (depois do sinal =, sem aspas).'
        '; 2. Salve (Ctrl+S) e feche este arquivo.'
        '; 3. Volte ao Claude e avise que terminou.'
        ';'
        '; A senha e apagada deste arquivo automaticamente depois da instalacao.'
        ''
        "SENHA="
        ''
        '; Dados ja informados (pode corrigir se precisar):'
        "URL=$BaseUrl"
        "TOKEN=$AccountToken"
        "USUARIO=$Usuario"
        '; ESCOPO: user = todos os projetos | project = .mcp.json da pasta | local = so esta pasta'
        "ESCOPO=$Escopo"
    )
    Set-Content -LiteralPath $destino -Value $conteudo -Encoding UTF8
    Write-Host "Arquivo de configuracao criado: $((Resolve-Path -LiteralPath $destino).Path)"
    if (-not $NaoAbrir) { Start-Process notepad.exe -ArgumentList "`"$((Resolve-Path -LiteralPath $destino).Path)`"" }
    exit 0
}

# --- Localiza o executavel ---------------------------------------------------
$exe = Join-Path $PastaMcp 'weknow-mcp.exe'
$claude = Find-Claude

Write-Host ''
Write-Host '=== Instalacao do MCP do Weknow no Claude Code ===' -ForegroundColor Cyan
Write-Host "Executavel: $exe"
Write-Host ''

# --- Coleta os dados ---------------------------------------------------------
if ($ArquivoConfig) {
    if (-not (Test-Path -LiteralPath $ArquivoConfig)) { throw "Arquivo de configuracao nao encontrado: $ArquivoConfig" }
    $iniCompleto = (Resolve-Path -LiteralPath $ArquivoConfig).Path
    $ini = Read-Ini $iniCompleto
    if (-not $BaseUrl)      { $BaseUrl      = $ini['URL'] }
    if (-not $AccountToken) { $AccountToken = $ini['TOKEN'] }
    if (-not $Usuario)      { $Usuario      = $ini['USUARIO'] }
    if (-not $Senha)        { $Senha        = $ini['SENHA'] }
    if (-not $Escopo -and $ini['ESCOPO']) { $Escopo = $ini['ESCOPO'].ToLower() }
    $faltando = @()
    if (-not $BaseUrl)      { $faltando += 'URL' }
    if (-not $AccountToken) { $faltando += 'TOKEN' }
    if (-not $Usuario)      { $faltando += 'USUARIO' }
    if (-not $Senha)        { $faltando += 'SENHA' }
    if ($faltando) {
        Write-Host "Campos vazios em ${ArquivoConfig}: $($faltando -join ', ')" -ForegroundColor Red
        Write-Host 'Preencha, salve o arquivo e rode novamente.' -ForegroundColor Red
        exit 2
    }
}
else {
    if (-not $BaseUrl)      { $BaseUrl      = Read-Valor 'URL do servidor Weknow (ex.: http://localhost ou http://servidor/weknow)' 'http://localhost' }
    if (-not $AccountToken) { $AccountToken = Read-Valor 'Token da conta (account token)' '' }
    if (-not $Usuario)      { $Usuario      = Read-Valor 'Usuario Weknow' 'admin' }
    if (-not $Senha)        { $Senha        = Read-Senha 'Senha' }
}
if (-not $Escopo) { $Escopo = 'user' }
if ($Escopo -notin 'user', 'project', 'local') { throw "Escopo invalido: $Escopo (use user, project ou local)" }

$BaseUrl = Format-Url $BaseUrl

$envVars = @{
    WEKNOW_BASE_URL      = $BaseUrl
    WEKNOW_ACCOUNT_TOKEN = $AccountToken
    WEKNOW_USER          = $Usuario
    WEKNOW_PASSWORD      = $Senha
}

Write-Host "URL base: $BaseUrl"
Write-Host "Usuario:  $Usuario"
Write-Host "Senha:    ********"
Write-Host "Escopo:   $Escopo"

# --- Testa a conexao ---------------------------------------------------------
if (-not $SemTeste) {
    Write-Host ''
    Write-Host 'Testando conexao (wk_listar_dashboards)...'
    $teste = Test-WeknowMcp $exe $envVars
    if (-not $teste.Ok) {
        $detalhe = $teste.Detalhe.Replace($Senha, '********')
        Write-Host "Falha no teste: $detalhe" -ForegroundColor Red
        Write-Host 'Nada foi registrado. Confira URL, token, usuario e senha (ou use -SemTeste).' -ForegroundColor Red
        exit 1
    }
    Write-Host 'Conexao OK.' -ForegroundColor Green
}

# --- Registra no Claude Code -------------------------------------------------
# No PowerShell 5.1, stderr de programa nativo com EAP=Stop vira excecao.
$ErrorActionPreference = 'Continue'
# Escopos local/project valem para o diretorio atual: usa sempre a pasta do MCP.
Set-Location -LiteralPath $PastaMcp
# Caminho relativo do .ini continua valido depois do Set-Location.
if ($ArquivoConfig) { $ArquivoConfig = $iniCompleto }
$existente = & $claude mcp get $Nome 2>$null
if ($LASTEXITCODE -eq 0 -and $existente) {
    if (-not $Substituir) {
        $resp = Read-Host "Ja existe um MCP chamado '$Nome'. Substituir? (s/N)"
        if ($resp -notmatch '^[sS]') { Write-Host 'Cancelado.'; exit 0 }
    }
    foreach ($s in 'user', 'project', 'local') { & $claude mcp remove $Nome -s $s 2>$null | Out-Null }
}

$cmdArgs = @('mcp', 'add', '--scope', $Escopo, $Nome)
foreach ($k in $envVars.Keys) { $cmdArgs += @('-e', "$k=$($envVars[$k])") }
$cmdArgs += @('--', $exe)

& $claude @cmdArgs
if ($LASTEXITCODE -ne 0) { throw 'Falha ao registrar o MCP no Claude Code.' }

if ($ArquivoConfig) {
    Clear-SenhaIni $ArquivoConfig
    Write-Host "Senha apagada de $ArquivoConfig."
}

# Mostra o resultado sem expor a senha
Write-Host ''
(& $claude mcp get $Nome) -replace '(WEKNOW_PASSWORD=).*', '$1********' | Write-Host
Write-Host ''
Write-Host "Pronto. Abra uma nova sessao do Claude Code para usar as ferramentas wk_*." -ForegroundColor Green
Write-Host "Para remover: claude mcp remove $Nome -s $Escopo"
