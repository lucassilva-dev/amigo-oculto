<#
  AMIGO OCULTO POR E-MAIL
  =======================
  Sorteia o amigo oculto e manda para cada participante, por e-mail, quem ele tirou.
  O resultado nunca aparece na tela: nem quem organiza fica sabendo.
  Tutorial completo no README.md.

  Arquivos desta pasta:
    participantes.json       a lista (nome, tamanho, e-mail) e os textos do e-mail
                             (comece copiando o participantes.exemplo.json)
    resultado-definido.json  (opcional) pares já definidos; se existir, o programa não sorteia
    sorteio.cmd              atalho para rodar este programa

  Como usar (no PowerShell, dentro desta pasta):
    .\sorteio.cmd conferir          confere a lista e monta a prévia; não envia nada
    .\sorteio.cmd teste             manda um e-mail de TESTE (de mentira) para o organizador
    .\sorteio.cmd enviar            sorteia e manda o resultado de verdade para todo mundo
    .\sorteio.cmd reenviar Bruno    reenvia o e-mail de quem perdeu
    .\sorteio.cmd limpar            apaga de novo as cópias e os avisos de falha na conta que enviou
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('conferir', 'teste', 'enviar', 'reenviar', 'limpar')]
    [string]$Acao = 'conferir',

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [string[]]$Nomes
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$Pasta            = $PSScriptRoot
$ArqParticipantes = Join-Path $Pasta 'participantes.json'
$ArqDefinido      = Join-Path $Pasta 'resultado-definido.json'
$ArqLacrado       = Join-Path $Pasta 'resultado-lacrado.txt'
$ArqRegistro      = Join-Path $Pasta 'envio-registro.csv'
$ArqPrevia        = Join-Path $Pasta 'previa-email.html'
$Utf8             = New-Object System.Text.UTF8Encoding($false)
$Rng              = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$RegexEmail       = '^[^@\s]+@[^@\s]+\.[^@\s]+$'

# =====================================================================
#  Utilidades
# =====================================================================

function Get-Campo($obj, [string]$nome, $padrao = '') {
    if ($null -eq $obj) { return $padrao }
    $prop = $obj.PSObject.Properties[$nome]
    if ($prop -and $null -ne $prop.Value -and "$($prop.Value)".Trim() -ne '') { return $prop.Value }
    return $padrao
}

function Get-Chave([string]$texto) {
    # minúsculas e sem acento, para comparar nomes ("José" = "jose")
    $d = "$texto".Trim().ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    return ($d -replace '\p{Mn}', '')
}

function Get-NomeExibicao($p) { return [string](Get-Campo $p 'apelido' $p.nome) }

function Get-HtmlSeguro([string]$texto) { return [System.Net.WebUtility]::HtmlEncode($texto) }

function Set-Campos([string]$modelo, [hashtable]$valores) {
    foreach ($k in $valores.Keys) { $modelo = $modelo.Replace("{{$k}}", [string]$valores[$k]) }
    return $modelo
}

function Format-Nomes([string[]]$nomes) {
    # nomes prontos para colar no comando: "Maria Eduarda" vai entre aspas
    return (@($nomes | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' ')
}

function Write-Ok([string]$texto)    { Write-Host "  [OK] $texto" -ForegroundColor Green }
function Write-Aviso([string]$texto) { Write-Host "  [!]  $texto" -ForegroundColor Yellow }
function Write-Erro([string]$texto)  { Write-Host "  [X]  $texto" -ForegroundColor Red }

function Get-MensagemErro($erro) {
    $ex = $erro
    if ($erro -is [System.Management.Automation.ErrorRecord]) { $ex = $erro.Exception }
    $partes = New-Object System.Collections.Generic.List[string]
    while ($null -ne $ex) {
        if (-not ($ex -is [System.Management.Automation.MethodInvocationException]) -and -not $partes.Contains($ex.Message)) {
            $partes.Add($ex.Message)
        }
        $ex = $ex.InnerException
    }
    return ($partes -join ' | ')
}

# =====================================================================
#  Lista de participantes
# =====================================================================

function Read-Config {
    if (-not (Test-Path $ArqParticipantes)) { throw "Não achei o arquivo $ArqParticipantes" }
    try {
        $cfg = [IO.File]::ReadAllText($ArqParticipantes, $Utf8) | ConvertFrom-Json
    } catch {
        throw "O participantes.json tem algum erro de digitação (vírgula ou aspas): $(Get-MensagemErro $_)"
    }
    $lista = @($cfg.participantes)
    if ($lista.Count -lt 3) { throw 'O amigo oculto precisa de pelo menos 3 participantes.' }
    $vistos = @{}
    foreach ($p in $lista) {
        $nome = [string](Get-Campo $p 'nome')
        if (-not $nome) { throw 'Tem participante sem nome no participantes.json.' }
        $chave = Get-Chave $nome
        if ($vistos.ContainsKey($chave)) { throw "Nome repetido no participantes.json: $nome" }
        $vistos[$chave] = $true
        $email = [string](Get-Campo $p 'email')
        if ($email -notmatch $RegexEmail) { throw "E-mail inválido para ${nome}: '$email'" }
    }
    return $cfg
}

function Resolve-Nome($cfg, [string]$nome) {
    # acha o participante pelo nome ou apelido, sem ligar para acento e maiúscula
    $chave = Get-Chave $nome
    foreach ($p in @($cfg.participantes)) {
        if ((Get-Chave $p.nome) -eq $chave -or (Get-Chave (Get-NomeExibicao $p)) -eq $chave) { return [string]$p.nome }
    }
    return $null
}

function Write-Lista($cfg) {
    $lista = @($cfg.participantes)
    Write-Host ''
    Write-Host ('{0} - Família {1} - Natal {2}' -f (Get-Campo $cfg 'evento' 'Amigo Oculto'), (Get-Campo $cfg 'familia' '?'), (Get-Campo $cfg 'ano' (Get-Date).Year)) -ForegroundColor Cyan
    Write-Host ('{0} participantes:' -f $lista.Count)
    foreach ($p in $lista) {
        $obs = ''
        $resp = [string](Get-Campo $p 'responsavel')
        if ($resp) { $obs = "   (o e-mail vai para $resp)" }
        Write-Host ('  {0,-10} {1,-6} {2}{3}' -f (Get-NomeExibicao $p), (Get-Campo $p 'tamanho' '?'), $p.email, $obs)
    }
    Write-Host ''
}

# =====================================================================
#  Resultado: sorteio aleatório ou pares combinados
# =====================================================================

function Get-Aleatorio([int]$max) {
    # inteiro em [0, max) sem viés, com o gerador criptográfico do Windows
    $bytes = New-Object byte[] 4
    [long]$total = 4294967296
    [long]$limite = $total - ($total % $max)
    do {
        $Rng.GetBytes($bytes)
        [long]$v = [BitConverter]::ToUInt32($bytes, 0)
    } while ($v -ge $limite)
    return [int]($v % $max)
}

function New-Sorteio([string[]]$nomes) {
    # Embaralha todo mundo e fecha uma corrente: cada um tira o próximo da fila e o
    # último tira o primeiro. Ninguém tira a si mesmo e, na revelação, a corrente
    # passa por todos sem quebrar.
    $fila = [string[]]$nomes.Clone()
    for ($i = $fila.Length - 1; $i -gt 0; $i--) {
        $j = Get-Aleatorio ($i + 1)
        $troca = $fila[$i]; $fila[$i] = $fila[$j]; $fila[$j] = $troca
    }
    $pares = @{}
    for ($i = 0; $i -lt $fila.Length; $i++) { $pares[$fila[$i]] = $fila[($i + 1) % $fila.Length] }
    return $pares
}

function Test-Pares($pares, [string[]]$nomes) {
    # cada um tira exatamente 1 pessoa, é tirado exatamente 1 vez e ninguém tira a si mesmo
    if ($pares.Count -ne $nomes.Count) { return $false }
    $tirados = @{}
    foreach ($n in $nomes) {
        if (-not $pares.ContainsKey($n)) { return $false }
        $t = $pares[$n]
        if ($t -eq $n -or $tirados.ContainsKey($t) -or ($nomes -notcontains $t)) { return $false }
        $tirados[$t] = $true
    }
    return $true
}

function Get-Rodas($pares) {
    # tamanho de cada "roda" da revelação (1 roda só = corrente única)
    $vistos = @{}
    $rodas = New-Object System.Collections.Generic.List[int]
    foreach ($inicio in @($pares.Keys)) {
        if ($vistos.ContainsKey($inicio)) { continue }
        $n = 0
        $atual = $inicio
        while (-not $vistos.ContainsKey($atual)) { $vistos[$atual] = $true; $n++; $atual = $pares[$atual] }
        $rodas.Add($n)
    }
    return $rodas.ToArray()
}

function Read-Definido($cfg) {
    # lê os pares combinados e confere se estão certinhos
    try {
        $obj = [IO.File]::ReadAllText($ArqDefinido, $Utf8) | ConvertFrom-Json
    } catch {
        throw "O resultado-definido.json tem algum erro de digitação: $(Get-MensagemErro $_)"
    }
    $pares = @{}
    $quemTirou = @{}
    $problemas = New-Object System.Collections.Generic.List[string]
    $props = @()
    if ($obj.pares) { $props = @($obj.pares.PSObject.Properties) }
    foreach ($prop in $props) {
        $de = Resolve-Nome $cfg $prop.Name
        $para = Resolve-Nome $cfg ([string]$prop.Value)
        if (-not $de)   { $problemas.Add("'$($prop.Name)' não está no participantes.json"); continue }
        if (-not $para) { $problemas.Add("'$($prop.Value)' (que $de tirou) não está no participantes.json"); continue }
        if ($pares.ContainsKey($de)) { $problemas.Add("$de aparece duas vezes tirando alguém"); continue }
        if ($de -eq $para) { $problemas.Add("$de tirou a si mesmo") }
        if ($quemTirou.ContainsKey($para)) { $problemas.Add("$para foi tirado duas vezes ($($quemTirou[$para]) e $de)") }
        else { $quemTirou[$para] = $de }
        $pares[$de] = $para
    }
    foreach ($p in @($cfg.participantes)) {
        if (-not $pares.ContainsKey([string]$p.nome))     { $problemas.Add("$($p.nome) não tirou ninguém") }
        if (-not $quemTirou.ContainsKey([string]$p.nome)) { $problemas.Add("ninguém tirou $($p.nome)") }
    }
    if ($problemas.Count -gt 0) {
        throw ("O resultado-definido.json não está certinho:`n    - " + ($problemas -join "`n    - "))
    }
    return $pares
}

function Resolve-Pares($cfg, $pares) {
    # reescreve os pares com os nomes como estão hoje no participantes.json
    $novo = @{}
    foreach ($k in @($pares.Keys)) {
        $de = Resolve-Nome $cfg $k
        $para = Resolve-Nome $cfg ([string]$pares[$k])
        if (-not $de -or -not $para) { throw 'Os nomes do participantes.json mudaram depois do envio. Para reenviar, os nomes têm que ser os mesmos (e-mail e tamanho podem mudar).' }
        $novo[$de] = $para
    }
    if ($novo.Count -ne @($cfg.participantes).Count) { throw 'A lista de participantes mudou depois do envio. Para reenviar, ela tem que ter as mesmas pessoas.' }
    return $novo
}

# =====================================================================
#  Resultado guardado e registro do envio
# =====================================================================

function Save-Lacrado($pares) {
    # guarda o resultado embaralhado, só para poder reenviar o e-mail de quem perder
    $json = ConvertTo-Json -InputObject $pares -Compress
    $linhas = [string[]]@(
        '# RESULTADO LACRADO DO AMIGO OCULTO - NAO ABRA, NAO EDITE, NAO APAGUE.',
        '# Ele so serve para reenviar o e-mail de quem perder:  .\sorteio.cmd reenviar Nome',
        [Convert]::ToBase64String($Utf8.GetBytes($json))
    )
    [IO.File]::WriteAllLines($ArqLacrado, $linhas, $Utf8)
}

function Read-Lacrado {
    $dados = (@([IO.File]::ReadAllLines($ArqLacrado, $Utf8)) | Where-Object { $_ -and -not $_.StartsWith('#') }) -join ''
    $obj = $Utf8.GetString([Convert]::FromBase64String($dados.Trim())) | ConvertFrom-Json
    $pares = @{}
    foreach ($prop in $obj.PSObject.Properties) { $pares[$prop.Name] = [string]$prop.Value }
    return $pares
}

function Read-Registro {
    if (-not (Test-Path $ArqRegistro)) { return @() }
    return @(Import-Csv -Path $ArqRegistro -Encoding UTF8)
}

function Save-Registro($registro) {
    @($registro) | Select-Object participante, email, messageId, enviadoEm, copiaApagada |
        Export-Csv -Path $ArqRegistro -NoTypeInformation -Encoding UTF8
}

function Add-Registro($participante, [string]$messageId) {
    $registro = @(Read-Registro)
    $registro += [pscustomobject]@{
        participante = [string]$participante.nome
        email        = [string]$participante.email
        messageId    = $messageId
        enviadoEm    = (Get-Date).ToString('dd/MM/yyyy HH:mm:ss')
        copiaApagada = 'nao'
    }
    Save-Registro $registro
}

# =====================================================================
#  O e-mail
# =====================================================================

$ModeloDocumento = @'
<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light only">
<meta name="supported-color-schemes" content="light">
<title>{{TITULO}}</title>
<style>
body{-webkit-text-size-adjust:100%;-ms-text-size-adjust:100%;}
@media only screen and (max-width:420px){
.envelope{padding-left:6px !important;padding-right:6px !important;}
.copa{padding-left:4px !important;padding-right:4px !important;}
.galho{padding-left:3px !important;padding-right:3px !important;}
.enfeite{font-size:10px !important;line-height:14px !important;padding-left:6px !important;padding-right:6px !important;margin:2px 1px !important;}
.enfeite-eu{padding-left:4px !important;padding-right:4px !important;}
.titulo{font-size:32px !important;line-height:38px !important;}
.tirado{font-size:34px !important;line-height:42px !important;}
}
</style>
</head>
<body style="margin:0;padding:0;background:#f1e9dc;-webkit-text-size-adjust:100%;-ms-text-size-adjust:100%;">
<div style="display:none;font-size:1px;line-height:1px;max-height:0;max-width:0;opacity:0;overflow:hidden;mso-hide:all;">{{PREHEADER}}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#f1e9dc;">
<tr><td class="envelope" style="padding:28px 12px 40px;">
{{CORPO}}
</td></tr>
</table>
</body>
</html>
'@

$ModeloCartao = @'
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:520px;margin:0 auto;background:#ffffff;border-radius:22px;overflow:hidden;font-family:Arial,Helvetica,sans-serif;color:#2a2420;">
  <tr>
    <td style="background:#a50e2d;padding:30px 26px 26px;text-align:center;">
      <div style="font-size:11px;line-height:16px;letter-spacing:3px;text-transform:uppercase;font-weight:bold;color:#f6c945;">{{NATAL}} &middot; {{EVENTO}}</div>
      <div class="titulo" style="font-family:Georgia,'Times New Roman',serif;font-size:38px;line-height:44px;color:#ffffff;margin-top:10px;">{{CABECALHO}}</div>
      <div style="font-family:Georgia,'Times New Roman',serif;font-style:italic;font-size:15px;line-height:22px;color:#ffd6c4;margin-top:8px;">{{FRASE}}</div>
    </td>
  </tr>
  <tr>
    <td style="padding:0;font-size:0;line-height:0;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>
        <td width="34%" height="6" style="background:#009b3a;font-size:0;line-height:0;">&nbsp;</td>
        <td width="33%" height="6" style="background:#fedf00;font-size:0;line-height:0;">&nbsp;</td>
        <td width="33%" height="6" style="background:#002776;font-size:0;line-height:0;">&nbsp;</td>
      </tr></table>
    </td>
  </tr>
{{AVISO_TESTE}}
  <tr>
    <td class="copa" style="background:#fbf6ec;padding:24px 8px 22px;text-align:center;">
      {{ARVORE}}
      <div style="font-family:Georgia,'Times New Roman',serif;font-style:italic;font-size:14px;line-height:20px;color:#7a6650;margin-top:14px;">{{LEGENDA}}</div>
    </td>
  </tr>
  <tr>
    <td style="padding:28px 30px 4px;">
      <div style="font-family:Georgia,'Times New Roman',serif;font-size:24px;line-height:30px;color:#1d1a17;">Oi, {{SAUDACAO}}!</div>
      <div style="font-size:15px;line-height:23px;color:#4d453d;margin-top:8px;">{{INTRO}}</div>
    </td>
  </tr>
  <tr>
    <td style="padding:20px 30px 6px;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#ffd100;border-radius:20px;">
        <tr>
          <td style="padding:8px;">
            <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="border:2px dashed #b08f00;border-radius:15px;">
              <tr>
                <td style="padding:14px 16px 24px;text-align:center;">
                  <div style="display:inline-block;width:12px;height:12px;border-radius:50%;background:#fbf6ec;border:3px solid #8c7200;font-size:0;line-height:0;">&nbsp;</div>
                  <div style="font-size:11px;line-height:16px;letter-spacing:3px;text-transform:uppercase;font-weight:bold;color:#6e5800;margin-top:12px;">{{ROTULO}}</div>
                  <div class="tirado" style="font-family:Georgia,'Times New Roman',serif;font-size:40px;line-height:48px;font-weight:bold;color:#1a1612;margin:6px 0 8px;">{{TIRADO}}</div>
                  <div style="font-size:14px;line-height:20px;color:#4d3f00;">{{TAMANHO}}</div>
                </td>
              </tr>
            </table>
          </td>
        </tr>
      </table>
    </td>
  </tr>
  <tr>
    <td style="padding:20px 30px 26px;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="font-size:14px;line-height:21px;color:#4d453d;">
{{REGRAS}}
      </table>
    </td>
  </tr>
  <tr>
    <td style="background:#0f4d2e;padding:22px 26px 24px;text-align:center;">
      <div style="font-family:Georgia,'Times New Roman',serif;font-style:italic;font-size:18px;line-height:25px;color:#fbf1dc;">{{ASSINATURA}} &#128155;</div>
      <div style="font-size:12px;line-height:18px;color:#a9cdb6;margin-top:6px;">Feliz Natal e um {{ANO_NOVO}} com o pé direito!</div>
    </td>
  </tr>
</table>
'@

$ModeloAvisoTeste = @'
  <tr>
    <td style="background:#1d1a17;padding:10px 16px;text-align:center;font-size:12px;line-height:16px;letter-spacing:2px;font-weight:bold;color:#ffd100;">ISTO É SÓ UM TESTE &middot; NÃO VALE</td>
  </tr>
'@

$ModeloTopoPrevia = @'
<div style="max-width:520px;margin:0 auto;font-family:Arial,Helvetica,sans-serif;background:#1d1a17;color:#ffffff;border-radius:14px;padding:14px 18px;font-size:13px;line-height:19px;">
  <b style="color:#ffd100;">Prévia</b> &middot; é assim que o e-mail chega. Os nomes no cartão amarelo são de mentira (Papai Noel e Mamãe Noel).
</div>
'@

$ModeloCabecalhoPrevia = @'
<div style="max-width:520px;margin:30px auto 12px;font-family:Arial,Helvetica,sans-serif;">
  <div style="font-size:11px;line-height:16px;letter-spacing:2px;text-transform:uppercase;font-weight:bold;color:#8a7a63;">{{TITULO}}</div>
  <div style="font-size:14px;line-height:21px;color:#2a2420;margin-top:6px;"><b>Para:</b> {{PARA}}</div>
  <div style="font-size:14px;line-height:21px;color:#2a2420;"><b>Assunto:</b> {{ASSUNTO}}</div>
  <div style="font-size:13px;line-height:19px;color:#6b6157;"><b>Prévia na caixa de entrada:</b> {{PREHEADER}}</div>
</div>
'@

function New-ArvoreHtml($cfg, [string]$nomeDestaque, [string]$tronco) {
    # Árvore de Natal da família: cada enfeite é um participante e o da estrelinha
    # é quem recebe o e-mail.
    $lista = @($cfg.participantes)
    $ordem = New-Object System.Collections.Generic.List[object]
    $usados = @{}
    $topo = [string](Get-Campo $cfg 'topo_da_arvore')
    foreach ($p in $lista) {
        if ($topo -and (Get-Chave $p.nome) -eq (Get-Chave $topo)) { $ordem.Add($p); $usados[[string]$p.nome] = $true }
    }
    foreach ($p in $lista) {
        if (-not $usados.ContainsKey([string]$p.nome)) { $ordem.Add($p); $usados[[string]$p.nome] = $true }
    }

    # fileiras com 1, 2, 3... enfeites; o que sobrar engorda as fileiras de baixo
    $fileiras = New-Object System.Collections.Generic.List[int]
    $soma = 0
    $k = 1
    while ($soma + $k -le $ordem.Count) { $fileiras.Add($k); $soma += $k; $k++ }
    $i = $fileiras.Count - 1
    while ($soma -lt $ordem.Count) {
        $fileiras[$i] = $fileiras[$i] + 1
        $soma++
        $i--
        if ($i -lt 0) { $i = $fileiras.Count - 1 }
    }

    $enfeites = @('#ffd100|#3a2e00', '#e4002b|#ffffff', '#2d7ff9|#ffffff', '#ff7ab6|#4a0f2a', '#ff8c1a|#3b1e00', '#9be15d|#1d3a08')
    $verdes   = @('#3d9e64', '#318e57', '#277e4b', '#1e6f40', '#166036', '#10522d')
    $fonte    = 'font-family:Arial,Helvetica,sans-serif;font-size:11px;line-height:15px;font-weight:bold;white-space:nowrap;'

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<div style="font-family:Arial,Helvetica,sans-serif;font-size:40px;line-height:40px;color:#f2b705;">&#9733;</div>')
    $pos = 0
    for ($f = 0; $f -lt $fileiras.Count; $f++) {
        $bolas = New-Object System.Text.StringBuilder
        for ($j = 0; $j -lt $fileiras[$f]; $j++) {
            $p = $ordem[$pos]
            # a cor vem da posição na árvore: cada pessoa tem sempre o mesmo enfeite
            $c = $enfeites[$pos % $enfeites.Count].Split('|')
            $pos++
            $nome = Get-HtmlSeguro (Get-NomeExibicao $p)
            if ($nomeDestaque -and (Get-Chave $p.nome) -eq (Get-Chave $nomeDestaque)) {
                [void]$bolas.Append("<span class=""enfeite enfeite-eu"" style=""display:inline-block;margin:2px;padding:3px 6px;border-radius:999px;background:#ffffff;border:2px solid #f2b705;color:#a50e2d;$fonte"">&#9733;&nbsp;$nome</span>")
            } else {
                [void]$bolas.Append("<span class=""enfeite"" style=""display:inline-block;margin:2px;padding:5px 8px;border-radius:999px;background:$($c[0]);color:$($c[1]);$fonte"">$nome</span>")
            }
        }
        $indice = [Math]::Min($f, $verdes.Count - 1)
        $verde = $verdes[$indice]
        [void]$sb.Append("<table role=""presentation"" align=""center"" cellpadding=""0"" cellspacing=""0"" border=""0"" style=""margin:0 auto;""><tr><td class=""galho"" style=""background:$verde;border-radius:18px;padding:4px 6px;text-align:center;"">$($bolas.ToString())</td></tr></table>")
    }
    [void]$sb.Append("<table role=""presentation"" align=""center"" cellpadding=""0"" cellspacing=""0"" border=""0"" style=""margin:0 auto;""><tr><td style=""background:#7a4a22;border-radius:0 0 8px 8px;padding:6px 18px 7px;font-family:Georgia,'Times New Roman',serif;font-size:11px;line-height:14px;letter-spacing:4px;font-weight:bold;color:#f6e2c2;"">$(Get-HtmlSeguro $tronco)</td></tr></table>")
    return $sb.ToString()
}

function Get-Regras($cfg) {
    $regras = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($cfg.regras)) {
        if ($r -and (Get-Campo $r 'texto')) {
            $regras.Add([pscustomobject]@{ icone = [string](Get-Campo $r 'icone' '•'); texto = [string]$r.texto })
        }
    }
    $regras.Add([pscustomobject]@{ icone = '✉️'; texto = 'Não responda este e-mail: a resposta levaria o seu resultado junto.' })
    return $regras.ToArray()
}

function New-RegrasHtml($cfg) {
    $regras = @(Get-Regras $cfg)
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $regras.Count; $i++) {
        $espaco = ''
        if ($i -lt $regras.Count - 1) { $espaco = 'padding:0 0 10px;' }
        [void]$sb.Append(('        <tr><td width="30" valign="top" style="{0}font-size:16px;line-height:21px;">{1}</td><td valign="top" style="{0}">{2}</td></tr>' -f $espaco, (Get-HtmlSeguro $regras[$i].icone), (Get-HtmlSeguro $regras[$i].texto)))
        [void]$sb.Append("`n")
    }
    return $sb.ToString()
}

function New-DocumentoHtml([string]$titulo, [string]$preheader, [string]$corpo) {
    # o "preheader" é a frase que aparece na caixa de entrada; o enchimento invisível
    # depois dela evita que a prévia mostre o resto do e-mail
    $pre = ''
    if ($preheader) { $pre = (Get-HtmlSeguro $preheader) + ('&#847;&zwnj;&nbsp;' * 80) }
    return (Set-Campos $ModeloDocumento @{ TITULO = (Get-HtmlSeguro $titulo); PREHEADER = $pre; CORPO = $corpo })
}

function New-Email($cfg, $quem, $tirado, [switch]$Teste) {
    $familia     = [string](Get-Campo $cfg 'familia')
    $evento      = [string](Get-Campo $cfg 'evento' 'Amigo Oculto')
    $ano         = [int](Get-Campo $cfg 'ano' (Get-Date).Year)
    $frase       = [string](Get-Campo $cfg 'frase')
    $nomeQuem    = Get-NomeExibicao $quem
    $nomeTirado  = Get-NomeExibicao $tirado
    $tamanho     = [string](Get-Campo $tirado 'tamanho')
    $responsavel = [string](Get-Campo $quem 'responsavel')

    if ($familia) {
        $cabecalho  = "Família $familia"
        $assinatura = "Com carinho, Família $familia"
        $tronco     = $familia.ToUpperInvariant()
        $nomeCurto  = "Amigo Oculto $familia"
    } else {
        $cabecalho  = $evento
        $assinatura = 'Com carinho'
        $tronco     = 'FAMÍLIA'
        $nomeCurto  = $evento
    }

    if ($responsavel) {
        # criança que ainda não tem e-mail: o resultado vai para o responsável
        $saudacao   = $responsavel
        $introHtml  = "<b>$(Get-HtmlSeguro $nomeQuem)</b> também está no amigo oculto! O resultado veio para você, que vai ajudar com o presente 🎁"
        $introTexto = "$nomeQuem também está no amigo oculto! O resultado veio para você, que vai ajudar com o presente."
        $rotulo     = "$nomeQuem tirou"
        $legenda    = "Cada enfeite é um de nós. O da estrelinha é $nomeQuem."
        $assunto    = "🎄 ${nomeCurto}: quem $nomeQuem tirou?"
        $preheader  = "Abra longe dos curiosos 🤫 Quem $nomeQuem tirou?"
    } else {
        $saudacao   = $nomeQuem
        $introHtml  = 'Chegou a hora de descobrir quem você tirou no amigo oculto. Leia longe dos curiosos 👀'
        $introTexto = 'Chegou a hora de descobrir quem você tirou no amigo oculto. Leia longe dos curiosos.'
        $rotulo     = 'Você tirou'
        $legenda    = 'Cada enfeite é um de nós. O da estrelinha é você.'
        $assunto    = "🎄 ${nomeCurto}: quem você tirou?"
        $preheader  = 'Abra longe dos curiosos 🤫 Seu amigo oculto chegou.'
    }
    # "presente" no participantes.json diz o que é o presente (ex.: Havaianas) e se tem tamanho
    $presente      = Get-Campo $cfg 'presente' $null
    $iconePresente = [string](Get-Campo $presente 'icone' '🎁')
    $nomePresente  = [string](Get-Campo $presente 'nome')
    $usaTamanho    = "$(Get-Campo $presente 'tem_tamanho' 'true')" -ne 'False'
    $linhaTamanho  = ''
    if ($usaTamanho) {
        if (-not $tamanho)    { $linhaTamanho = "$iconePresente Tamanho: descubra no privado 😉" }
        elseif ($nomePresente) { $linhaTamanho = "$iconePresente $nomePresente tamanho $tamanho" }
        else                  { $linhaTamanho = "$iconePresente Tamanho $tamanho" }
    }

    $avisoTeste = ''
    if ($Teste) {
        $assunto    = "[TESTE] $assunto"
        $avisoTeste = $ModeloAvisoTeste
    }

    $cartao = Set-Campos $ModeloCartao @{
        NATAL       = (Get-HtmlSeguro "Natal $ano")
        EVENTO      = (Get-HtmlSeguro $evento)
        CABECALHO   = (Get-HtmlSeguro $cabecalho)
        FRASE       = (Get-HtmlSeguro $frase)
        AVISO_TESTE = $avisoTeste
        ARVORE      = (New-ArvoreHtml $cfg ([string]$quem.nome) $tronco)
        LEGENDA     = (Get-HtmlSeguro $legenda)
        SAUDACAO    = (Get-HtmlSeguro $saudacao)
        INTRO       = $introHtml
        ROTULO      = (Get-HtmlSeguro $rotulo)
        TIRADO      = (Get-HtmlSeguro $nomeTirado)
        TAMANHO     = (Get-HtmlSeguro $linhaTamanho)
        REGRAS      = (New-RegrasHtml $cfg)
        ASSINATURA  = (Get-HtmlSeguro $assinatura)
        ANO_NOVO    = [string]($ano + 1)
    }

    $texto = New-Object System.Collections.Generic.List[string]
    if ($Teste) { $texto.Add('*** ISTO É SÓ UM TESTE: NÃO VALE ***'); $texto.Add('') }
    $texto.Add("Oi, $saudacao!")
    $texto.Add('')
    $texto.Add($introTexto)
    $texto.Add('')
    $texto.Add('(role para baixo)')
    for ($i = 0; $i -lt 6; $i++) { $texto.Add('.') }
    $texto.Add('')
    $texto.Add("$($rotulo): $nomeTirado")
    if ($linhaTamanho) { $texto.Add($linhaTamanho) }
    $texto.Add('')
    foreach ($r in @(Get-Regras $cfg)) { $texto.Add("- $($r.texto)") }
    $texto.Add('')
    $texto.Add("$assinatura.")
    $texto.Add("Feliz Natal e um $($ano + 1) com o pé direito!")

    return [pscustomobject]@{
        Para      = [string]$quem.email
        ParaNome  = $saudacao
        Assunto   = $assunto
        Preheader = $preheader
        Rotulo    = $rotulo
        Tirado    = $nomeTirado
        Cartao    = $cartao
        Html      = (New-DocumentoHtml $assunto $preheader $cartao)
        Texto     = ($texto -join "`r`n")
    }
}

function Save-Previa($cfg) {
    # prévia com nomes de mentira no cartão amarelo, para conferir o visual
    $lista = @($cfg.participantes)
    $org = [string](Get-Campo $cfg 'organizador_email')
    $ex1 = @($lista | Where-Object { -not (Get-Campo $_ 'responsavel') -and $_.email -ieq $org })[0]
    if (-not $ex1) { $ex1 = @($lista | Where-Object { -not (Get-Campo $_ 'responsavel') })[0] }
    $ex2 = @($lista | Where-Object { Get-Campo $_ 'responsavel' })[0]

    $exemplos = New-Object System.Collections.Generic.List[object]
    $exemplos.Add(@{ Quem = $ex1; Tirado = [pscustomobject]@{ nome = 'Papai Noel'; tamanho = '43/44' }; Titulo = 'Exemplo 1 · o e-mail que cada pessoa recebe' })
    if ($ex2) {
        $titulo2 = 'Exemplo 2 · o e-mail de {0}, que vai para {1}' -f (Get-NomeExibicao $ex2), (Get-Campo $ex2 'responsavel')
        $exemplos.Add(@{ Quem = $ex2; Tirado = [pscustomobject]@{ nome = 'Mamãe Noel'; tamanho = '' }; Titulo = $titulo2 })
    }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append($ModeloTopoPrevia)
    foreach ($ex in $exemplos) {
        $e = New-Email $cfg $ex.Quem $ex.Tirado
        [void]$sb.Append((Set-Campos $ModeloCabecalhoPrevia @{
            TITULO    = (Get-HtmlSeguro $ex.Titulo)
            PARA      = (Get-HtmlSeguro $e.Para)
            ASSUNTO   = (Get-HtmlSeguro $e.Assunto)
            PREHEADER = (Get-HtmlSeguro $e.Preheader)
        }))
        [void]$sb.Append($e.Cartao)
    }
    $html = New-DocumentoHtml 'Prévia do e-mail do amigo oculto' '' $sb.ToString()
    [IO.File]::WriteAllText($ArqPrevia, $html, $Utf8)
}

# =====================================================================
#  Envio (SMTP)
# =====================================================================

function Test-ContaRemetente($cfg, [string]$email) {
    # Barra antes de pedir a senha as contas que não conseguem enviar por aqui,
    # para a senha nunca ir parar no servidor errado.
    $dominio = ($email -split '@')[-1].ToLowerInvariant()
    if ($dominio -match '^(outlook|hotmail|live|msn)\.') {
        throw "Contas da Microsoft ($dominio) não servem para enviar: desde 2024 a Microsoft recusa senha e senha de app em programas de e-mail (só aceita um login especial, OAuth). Use uma conta Gmail."
    }
    $smtp = [string](Get-Campo $cfg.servidor 'smtp' 'smtp.gmail.com')
    if ($smtp -match 'gmail\.com$' -and $dominio -match '^(yahoo|ymail|rocketmail|icloud|me|mac|uol|bol|terra|ig|globo|globomail|aol|zoho|gmx|proton|protonmail)\.') {
        throw "O programa envia pelo servidor do Gmail, que só aceita contas do Google, e '$email' não é Gmail. Use uma conta Gmail (ou troque ""servidor"" no participantes.json)."
    }
}

function Get-Credencial($cfg) {
    $email = [string](Get-Campo $cfg.remetente 'email')
    if (-not $email) { $email = "$(Read-Host 'E-mail da conta que vai enviar (Gmail)')".Trim() }
    if ($email -notmatch $RegexEmail) { throw "O e-mail da conta que vai enviar está inválido: '$email'" }
    Test-ContaRemetente $cfg $email
    if ($email -ieq [string](Get-Campo $cfg 'organizador_email')) {
        Write-Aviso 'A conta que vai enviar é o seu e-mail pessoal. O ideal é usar a conta criada só para o amigo oculto.'
    }
    $segura = Read-Host "Senha de app do Google para $email (não aparece enquanto digita)" -AsSecureString
    $senha = ([System.Net.NetworkCredential]::new('', $segura).Password) -replace '\s', ''
    if (-not $senha) { throw 'A senha de app ficou vazia.' }
    return @{ Email = $email; Senha = $senha }
}

function New-ClienteSmtp($cfg, $cred) {
    $servidor = [string](Get-Campo $cfg.servidor 'smtp' 'smtp.gmail.com')
    $porta = [int](Get-Campo $cfg.servidor 'porta_smtp' 587)
    $smtp = New-Object System.Net.Mail.SmtpClient($servidor, $porta)
    $smtp.EnableSsl = $true
    $smtp.DeliveryMethod = [System.Net.Mail.SmtpDeliveryMethod]::Network
    $smtp.UseDefaultCredentials = $false
    $smtp.Credentials = New-Object System.Net.NetworkCredential($cred.Email, $cred.Senha)
    $smtp.Timeout = 60000
    return $smtp
}

function Send-Email($smtp, $cfg, [string]$remetente, $email) {
    # devolve o Message-ID, usado depois para achar e apagar a cópia em Enviados
    $dominio = $remetente.Split('@')[1]
    $messageId = '<{0}.{1}@{2}>' -f ([guid]::NewGuid().ToString('N')), (Get-Date -Format 'yyyyMMddHHmmss'), $dominio
    $nomeRemetente = [string](Get-Campo $cfg.remetente 'nome' 'Amigo Oculto')
    $msg = New-Object System.Net.Mail.MailMessage
    try {
        $msg.From = New-Object System.Net.Mail.MailAddress($remetente, $nomeRemetente, $Utf8)
        $msg.To.Add((New-Object System.Net.Mail.MailAddress($email.Para, $email.ParaNome, $Utf8)))
        $msg.Subject = $email.Assunto
        $msg.SubjectEncoding = $Utf8
        $msg.HeadersEncoding = $Utf8
        $msg.Headers.Add('Message-ID', $messageId)
        $msg.AlternateViews.Add([System.Net.Mail.AlternateView]::CreateAlternateViewFromString($email.Texto, $Utf8, 'text/plain'))
        $msg.AlternateViews.Add([System.Net.Mail.AlternateView]::CreateAlternateViewFromString($email.Html, $Utf8, 'text/html'))
        $smtp.Send($msg)
    } finally {
        $msg.Dispose()
    }
    return $messageId
}

function Send-Resultados($cfg, $cred, $pares, [string[]]$somente) {
    $lista = @($cfg.participantes)
    $porNome = @{}
    foreach ($p in $lista) { $porNome[[string]$p.nome] = $p }
    $falhas = New-Object System.Collections.Generic.List[string]
    $smtp = New-ClienteSmtp $cfg $cred
    try {
        # sempre na ordem da lista (nunca na ordem do resultado), para a tela não entregar nada
        foreach ($p in $lista) {
            $nome = [string]$p.nome
            if ($somente -and $somente.Count -gt 0 -and ($somente -notcontains $nome)) { continue }
            try {
                $email = New-Email $cfg $p $porNome[$pares[$nome]]
                $messageId = Send-Email $smtp $cfg $cred.Email $email
                Add-Registro $p $messageId
                Write-Ok (Get-NomeExibicao $p)
            } catch {
                $falhas.Add($nome)
                Write-Erro ('{0}: {1}' -f (Get-NomeExibicao $p), (Get-MensagemErro $_))
            }
        }
    } finally {
        $smtp.Dispose()
    }
    return $falhas.ToArray()
}

# =====================================================================
#  Limpeza (IMAP): apaga as cópias enviadas e os avisos de "não entregue",
#  que trazem o e-mail original (com o resultado) junto
# =====================================================================

function ConvertTo-Aspas([string]$s) { return '"' + ($s -replace '\\', '\\' -replace '"', '\"') + '"' }

function Read-ImapLinha($imap) {
    $buffer = New-Object System.IO.MemoryStream
    while ($true) {
        $b = $imap.Ssl.ReadByte()
        if ($b -lt 0) { throw 'O servidor de e-mail fechou a conexão.' }
        if ($b -eq 10) { break }
        if ($b -ne 13) { $buffer.WriteByte([byte]$b) }
    }
    $linha = $Utf8.GetString($buffer.ToArray())
    if ($linha -match '\{(\d+)\}$') {
        # "literal": o servidor avisa quantos bytes vêm a seguir
        $tamanho = [int]$Matches[1]
        $dados = New-Object byte[] $tamanho
        $lidos = 0
        while ($lidos -lt $tamanho) {
            $r = $imap.Ssl.Read($dados, $lidos, $tamanho - $lidos)
            if ($r -le 0) { throw 'O servidor de e-mail fechou a conexão.' }
            $lidos += $r
        }
        $linha = $linha + "`n" + $Utf8.GetString($dados) + (Read-ImapLinha $imap)
    }
    return $linha
}

function Invoke-Imap($imap, [string]$comando, [switch]$Login) {
    $imap.Seq = $imap.Seq + 1
    $tag = 'A{0:D3}' -f $imap.Seq
    $bytes = $Utf8.GetBytes("$tag $comando`r`n")
    $imap.Ssl.Write($bytes, 0, $bytes.Length)
    $imap.Ssl.Flush()
    $linhas = New-Object System.Collections.Generic.List[string]
    while ($true) {
        $linha = Read-ImapLinha $imap
        $linhas.Add($linha)
        if ($linha.StartsWith("$tag ")) {
            $status = $linha.Substring($tag.Length + 1)
            if ($status.StartsWith('OK')) { return $linhas.ToArray() }
            if ($Login) { throw "O Gmail recusou o login: $status" }
            throw ('O servidor de e-mail recusou "{0}": {1}' -f (($comando -split ' ')[0..1] -join ' '), $status)
        }
    }
}

function Get-ImapPastas($imap) {
    $pastas = @{ Inbox = 'INBOX' }
    foreach ($l in @(Invoke-Imap $imap 'LIST "" "*"')) {
        if ($l -match '^\* LIST \(([^)]*)\) (?:"[^"]*"|NIL) (.+)$') {
            $marcas = $Matches[1]
            $nome = $Matches[2].Trim()
            if ($marcas -match '\\Sent\b')  { $pastas.Sent = $nome }
            if ($marcas -match '\\Trash\b') { $pastas.Trash = $nome }
        }
    }
    if (-not $pastas.Sent -or -not $pastas.Trash) { throw 'Não achei as pastas Enviados e Lixeira na conta que envia (ela é do Gmail?).' }
    return $pastas
}

function Connect-Imap($cfg, $cred) {
    $servidor = [string](Get-Campo $cfg.servidor 'imap' 'imap.gmail.com')
    $porta = [int](Get-Campo $cfg.servidor 'porta_imap' 993)
    $tcp = New-Object System.Net.Sockets.TcpClient
    $tcp.Connect($servidor, $porta)
    $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false)
    $ssl.ReadTimeout = 60000
    $ssl.WriteTimeout = 60000
    $ssl.AuthenticateAsClient($servidor, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
    $imap = @{ Tcp = $tcp; Ssl = $ssl; Seq = 0; Caps = ''; Pastas = @{} }
    $saudacao = Read-ImapLinha $imap
    if ($saudacao -notmatch '^\* OK') { throw "O servidor de e-mail respondeu algo estranho: $saudacao" }
    [void](Invoke-Imap $imap ('LOGIN {0} {1}' -f (ConvertTo-Aspas $cred.Email), (ConvertTo-Aspas $cred.Senha)) -Login)
    $imap.Caps = (@(Invoke-Imap $imap 'CAPABILITY')) -join ' '
    $imap.Pastas = Get-ImapPastas $imap
    return $imap
}

function Disconnect-Imap($imap) {
    try { [void](Invoke-Imap $imap 'LOGOUT') } catch { }
    try { $imap.Ssl.Dispose() } catch { }
    try { $imap.Tcp.Close() } catch { }
}

function Select-ImapPasta($imap, [string]$pasta) { [void](Invoke-Imap $imap "SELECT $pasta") }

function Find-ImapUids($imap, [string]$criterio) {
    $uids = New-Object System.Collections.Generic.List[string]
    foreach ($l in @(Invoke-Imap $imap "UID SEARCH $criterio")) {
        if ($l -match '^\* SEARCH\b(.*)$') {
            foreach ($u in ($Matches[1].Trim() -split '\s+')) { if ($u) { $uids.Add($u) } }
        }
    }
    return $uids.ToArray()
}

function Find-ImapPorMessageId($imap, [string]$messageId) {
    $id = $messageId.Trim().Trim([char[]]'<>')
    $uids = @(Find-ImapUids $imap ('HEADER Message-ID {0}' -f (ConvertTo-Aspas $id)))
    if ($uids.Count -eq 0 -and $imap.Caps -match 'X-GM-EXT-1') {
        $uids = @(Find-ImapUids $imap ('X-GM-RAW {0}' -f (ConvertTo-Aspas "rfc822msgid:$id")))
    }
    return $uids
}

function Remove-ImapDeVez($imap, [string]$pasta, [string[]]$uids) {
    # move para a Lixeira e apaga de lá também: não sobra cópia em lugar nenhum
    $uids = @($uids | Where-Object { $_ })
    if ($uids.Count -eq 0) { return }
    $conjunto = $uids -join ','
    $lixeira = $imap.Pastas.Trash
    if ($pasta -ne $lixeira) {
        $idsGmail = @()
        if ($imap.Caps -match 'X-GM-EXT-1') {
            foreach ($l in @(Invoke-Imap $imap "UID FETCH $conjunto (X-GM-MSGID)")) {
                if ($l -match 'X-GM-MSGID (\d+)') { $idsGmail += $Matches[1] }
            }
        }
        if ($imap.Caps -match '\bMOVE\b') {
            $resposta = @(Invoke-Imap $imap "UID MOVE $conjunto $lixeira")
        } else {
            $resposta = @(Invoke-Imap $imap "UID COPY $conjunto $lixeira")
            [void](Invoke-Imap $imap "UID STORE $conjunto +FLAGS.SILENT (\Deleted)")
            [void](Invoke-Imap $imap 'EXPUNGE')
        }
        $naLixeira = ''
        foreach ($l in $resposta) { if ($l -match '\[COPYUID \d+ [\d:,]+ ([\d:,]+)\]') { $naLixeira = $Matches[1] } }
        Select-ImapPasta $imap $lixeira
        if (-not $naLixeira -and $idsGmail.Count -gt 0) {
            $achados = @()
            foreach ($g in $idsGmail) { $achados += @(Find-ImapUids $imap "X-GM-MSGID $g") }
            $naLixeira = (@($achados | Where-Object { $_ })) -join ','
        }
        if (-not $naLixeira) { throw 'As mensagens foram para a Lixeira, mas não consegui apagá-las de lá. Esvazie a Lixeira da conta que enviou sem abrir nada.' }
        $conjunto = $naLixeira
    }
    [void](Invoke-Imap $imap "UID STORE $conjunto +FLAGS.SILENT (\Deleted)")
    if ($imap.Caps -match '\bUIDPLUS\b') { [void](Invoke-Imap $imap "UID EXPUNGE $conjunto") }
    else { [void](Invoke-Imap $imap 'EXPUNGE') }
}

function Remove-CopiasEnviadas($imap, [string[]]$messageIds) {
    # devolve os Message-IDs cujas cópias foram apagadas
    Select-ImapPasta $imap $imap.Pastas.Sent
    $achados = @{}
    for ($tentativa = 1; $tentativa -le 8; $tentativa++) {
        foreach ($mid in $messageIds) {
            if ($achados.ContainsKey($mid)) { continue }
            $uids = @(Find-ImapPorMessageId $imap $mid)
            if ($uids.Count -gt 0) { $achados[$mid] = $uids }
        }
        if ($achados.Count -ge $messageIds.Count) { break }
        Start-Sleep -Seconds 4
        [void](Invoke-Imap $imap 'NOOP')
    }
    if ($achados.Count -gt 0) {
        $todos = @($achados.Values | ForEach-Object { $_ } | Sort-Object -Unique)
        Remove-ImapDeVez $imap $imap.Pastas.Sent $todos
    }
    return @($achados.Keys)
}

function Remove-AvisosDeFalha($imap, [string[]]$emailsConhecidos, [string[]]$messageIds) {
    # apaga os avisos "Mail Delivery Subsystem" sobre os nossos e-mails e diz para quem não chegou
    Select-ImapPasta $imap 'INBOX'
    $desde = (Get-Date).AddDays(-30).ToString('dd-MMM-yyyy', [Globalization.CultureInfo]::InvariantCulture)
    $candidatos = @()
    foreach ($de in 'mailer-daemon', 'postmaster') {
        $candidatos += @(Find-ImapUids $imap ('SINCE {0} FROM {1}' -f $desde, (ConvertTo-Aspas $de)))
    }
    $candidatos = @($candidatos | Where-Object { $_ } | Sort-Object -Unique)
    $conhecidos = @{}
    foreach ($e in $emailsConhecidos) { if ($e) { $conhecidos[$e.Trim().ToLowerInvariant()] = $true } }
    $apagar = @()
    $falhas = @()
    foreach ($uid in $candidatos) {
        $cabecalho = (@(Invoke-Imap $imap "UID FETCH $uid (BODY.PEEK[HEADER.FIELDS (X-FAILED-RECIPIENTS REFERENCES IN-REPLY-TO)])")) -join "`n"
        $destinos = @([regex]::Matches($cabecalho, '(?im)^X-Failed-Recipients:\s*(.+)$') |
            ForEach-Object { $_.Groups[1].Value -split ',' } |
            ForEach-Object { $_.Trim().ToLowerInvariant() } |
            Where-Object { $_ })
        $nossos = @($destinos | Where-Object { $conhecidos.ContainsKey($_) })
        $citaNosso = $false
        foreach ($mid in $messageIds) {
            if ($mid -and $cabecalho.Contains($mid.Trim().Trim([char[]]'<>'))) { $citaNosso = $true; break }
        }
        if ($nossos.Count -gt 0 -or $citaNosso) {
            $apagar += $uid
            $falhas += $nossos
        }
    }
    if ($apagar.Count -gt 0) { Remove-ImapDeVez $imap 'INBOX' ([string[]]$apagar) }
    return @($falhas | Sort-Object -Unique)
}

function Clear-Rastros($cfg, $cred, [int]$segundosEspera) {
    # apaga de vez as cópias em Enviados e os avisos de "não entregue" da conta que enviou
    $registro = @(Read-Registro)
    $pendentes = @($registro | Where-Object { $_.copiaApagada -ne 'sim' -and $_.email -ine $cred.Email })
    $imap = Connect-Imap $cfg $cred
    try {
        if ($pendentes.Count -gt 0) {
            Write-Host 'Apagando as cópias da pasta Enviados da conta que enviou...'
            $apagados = @(Remove-CopiasEnviadas $imap ([string[]]@($pendentes | ForEach-Object { $_.messageId })))
            foreach ($r in $registro) { if ($apagados -contains $r.messageId) { $r.copiaApagada = 'sim' } }
            Save-Registro $registro
            if ($apagados.Count -ge $pendentes.Count) {
                Write-Ok ('{0} de {1} cópias apagadas de vez (nem na Lixeira ficaram)' -f $apagados.Count, $pendentes.Count)
            } else {
                Write-Aviso ('{0} de {1} cópias apagadas. Não abra a pasta Enviados; rode .\sorteio.cmd limpar daqui a alguns minutos.' -f $apagados.Count, $pendentes.Count)
            }
        }
        $emails = @(@($cfg.participantes) | ForEach-Object { [string]$_.email }) + @([string](Get-Campo $cfg 'organizador_email'))
        $mids = @($registro | ForEach-Object { [string]$_.messageId })
        if ($segundosEspera -gt 0) { Write-Host ('Esperando {0} segundos para ver se algum e-mail voltou...' -f $segundosEspera) }
        $falhas = @()
        $fim = (Get-Date).AddSeconds($segundosEspera)
        while ($true) {
            $falhas += @(Remove-AvisosDeFalha $imap $emails $mids)
            if ((Get-Date) -ge $fim) { break }
            Start-Sleep -Seconds 15
        }
        $falhas = @($falhas | Where-Object { $_ } | Sort-Object -Unique)
        if ($falhas.Count -eq 0) {
            Write-Ok 'nenhum e-mail voltou'
        } else {
            foreach ($f in $falhas) {
                $quem = @(@($cfg.participantes) | Where-Object { $_.email -ieq $f } | ForEach-Object { [string]$_.nome })
                Write-Erro ('não chegou em {0} ({1}). Corrija o e-mail no participantes.json e rode: .\sorteio.cmd reenviar {2}' -f $f, ($quem -join ' e '), (Format-Nomes $quem))
            }
            Write-Host '       (o aviso de falha já foi apagado sem ninguém abrir)'
        }
    } finally {
        Disconnect-Imap $imap
    }
}

# =====================================================================
#  Ações
# =====================================================================

function Invoke-Conferir {
    $cfg = Read-Config
    Write-Lista $cfg
    $lista = @($cfg.participantes)
    $nomes = [string[]]@($lista | ForEach-Object { [string]$_.nome })
    $porNome = @{}
    foreach ($p in $lista) { $porNome[[string]$p.nome] = $p }

    if (Test-Path $ArqDefinido) {
        $pares = Read-Definido $cfg
        Write-Ok 'resultado combinado (resultado-definido.json) certinho: cada um tira 1 pessoa, cada um é tirado 1 vez e ninguém tira a si mesmo'
        $rodas = @(Get-Rodas $pares | Sort-Object -Descending)
        if ($rodas.Count -gt 1) {
            Write-Aviso ('na revelação ele forma {0} rodas ({1} pessoas): quando uma fecha, alguém que ainda não foi começa a próxima' -f $rodas.Count, ($rodas -join ' + '))
        } else {
            Write-Ok 'na revelação ele forma uma corrente só, passando por todo mundo'
        }
    } else {
        $vezes = 2000
        for ($i = 0; $i -lt $vezes; $i++) {
            $teste = New-Sorteio $nomes
            if (-not (Test-Pares $teste $nomes) -or @(Get-Rodas $teste).Count -ne 1) { throw 'Um sorteio de teste saiu errado. Não envie nada.' }
        }
        Write-Ok "$vezes sorteios de teste certinhos: ninguém tirou a si mesmo e a corrente passa por todo mundo"
        $pares = New-Sorteio $nomes
    }

    foreach ($p in $lista) {
        $tirado = $porNome[$pares[[string]$p.nome]]
        $e = New-Email $cfg $p $tirado
        if ($e.Para -ne $p.email) { throw "O e-mail de $($p.nome) iria para o endereço errado." }
        if ($e.Assunto.Contains($e.Tirado) -or $e.Preheader.Contains($e.Tirado)) { throw "O assunto ou a prévia do e-mail de $($p.nome) entregaria o resultado." }
        if (-not $e.Texto.Contains("$($e.Rotulo): $($e.Tirado)")) { throw "O e-mail de $($p.nome) ficaria sem o resultado." }
    }
    Write-Ok ('{0} e-mails montados sem enviar: cada um vai para o endereço certo e nem o assunto nem a prévia da caixa de entrada mostram o resultado' -f $lista.Count)

    Save-Previa $cfg
    Write-Ok "prévia salva em $ArqPrevia (com nomes de mentira)"

    $remetente = [string](Get-Campo $cfg.remetente 'email')
    if ($remetente) { Write-Ok "conta que vai enviar: $remetente" }
    else { Write-Aviso 'falta a conta que vai enviar: coloque o Gmail criado para o amigo oculto em "remetente" > "email" no participantes.json (ou digite quando o programa pedir)' }

    Write-Host ''
    if (Test-Path $ArqLacrado) { Write-Aviso 'o resultado de verdade já foi enviado (existe resultado-lacrado.txt)' }
    else { Write-Host 'Próximo passo: .\sorteio.cmd teste' -ForegroundColor Cyan }
}

function Invoke-Teste {
    $cfg = Read-Config
    $org = [string](Get-Campo $cfg 'organizador_email')
    if ($org -notmatch $RegexEmail) { throw 'Preencha "organizador_email" no participantes.json.' }
    $cred = Get-Credencial $cfg
    Write-Host ''
    Write-Host 'Entrando na conta que vai enviar...'
    $imap = Connect-Imap $cfg $cred
    Disconnect-Imap $imap
    Write-Ok 'login aceito'

    $quem = @(@($cfg.participantes) | Where-Object { $_.email -ieq $org -and -not (Get-Campo $_ 'responsavel') })[0]
    if (-not $quem) { $quem = [pscustomobject]@{ nome = 'Organizador'; email = $org } }
    $falso = [pscustomobject]@{ nome = 'Papai Noel 🎅'; tamanho = '43/44' }
    $email = New-Email $cfg $quem $falso -Teste
    $smtp = New-ClienteSmtp $cfg $cred
    try { $messageId = Send-Email $smtp $cfg $cred.Email $email } finally { $smtp.Dispose() }
    Write-Ok "e-mail de TESTE enviado para $org"

    if ($org -ieq $cred.Email) {
        Write-Aviso 'a conta que envia é o seu próprio e-mail, então a cópia do teste não foi apagada.'
        return
    }
    Write-Host 'Testando a limpeza da pasta Enviados...'
    $imap = Connect-Imap $cfg $cred
    try { $apagados = @(Remove-CopiasEnviadas $imap @($messageId)) } finally { Disconnect-Imap $imap }
    if ($apagados.Count -eq 1) { Write-Ok 'a cópia do teste foi apagada de vez da conta que enviou' }
    else { Write-Aviso 'não achei a cópia do teste na pasta Enviados para apagar (resolva isso antes do envio de verdade)' }
    Write-Host ''
    Write-Host "Confira a caixa de entrada de $org (e o spam). Se estiver tudo certo: .\sorteio.cmd enviar" -ForegroundColor Cyan
}

function Invoke-Enviar {
    $cfg = Read-Config
    $lista = @($cfg.participantes)
    Write-Lista $cfg
    if (Test-Path $ArqLacrado) {
        Write-Aviso 'O resultado JÁ FOI ENVIADO antes (existe o arquivo resultado-lacrado.txt). Nada foi enviado agora.'
        $enviados = @(Read-Registro | ForEach-Object { $_.participante })
        $faltam = @($lista | Where-Object { $enviados -notcontains $_.nome } | ForEach-Object { [string]$_.nome })
        if ($faltam.Count -gt 0) { Write-Aviso ('Faltou enviar para: {0}. Rode: .\sorteio.cmd reenviar {1}' -f ($faltam -join ', '), (Format-Nomes $faltam)) }
        else { Write-Host '  Para reenviar o e-mail de alguém: .\sorteio.cmd reenviar Nome' }
        return
    }
    $nomes = [string[]]@($lista | ForEach-Object { [string]$_.nome })
    $definido = Test-Path $ArqDefinido
    if ($definido) {
        $pares = Read-Definido $cfg
        Write-Ok 'resultado combinado conferido (resultado-definido.json)'
    }
    $cred = Get-Credencial $cfg
    Write-Host ''
    Write-Host 'Entrando na conta que vai enviar...'
    $imap = Connect-Imap $cfg $cred
    Disconnect-Imap $imap
    Write-Ok 'login aceito'
    Write-Host ''
    Write-Host ('Agora é pra valer: vou mandar {0} e-mails. Depois não dá para desfazer.' -f $lista.Count) -ForegroundColor Yellow
    $confirma = Read-Host 'Digite ENVIAR para continuar'
    if ("$confirma".Trim().ToUpperInvariant() -ne 'ENVIAR') { Write-Host 'Cancelado. Nada foi enviado.'; return }
    if (-not $definido) {
        do { $pares = New-Sorteio $nomes } until ((Test-Pares $pares $nomes) -and @(Get-Rodas $pares).Count -eq 1)
        Write-Ok 'sorteio feito'
    }
    Save-Lacrado $pares
    Write-Host 'Enviando...'
    $falhas = @(Send-Resultados $cfg $cred $pares @())
    Write-Host ''
    Clear-Rastros $cfg $cred 60
    Write-Host ''
    if ($falhas.Count -gt 0) {
        Write-Aviso ('Não consegui enviar para: {0}. Rode: .\sorteio.cmd reenviar {1}' -f ($falhas -join ', '), (Format-Nomes $falhas))
    } else {
        Write-Host 'Pronto! Todo mundo recebeu o seu amigo oculto.' -ForegroundColor Cyan
        Write-Host 'Peça para o pessoal olhar a caixa de entrada (e o spam / lixo eletrônico).' -ForegroundColor Cyan
    }
}

function Invoke-Reenviar([string[]]$quem) {
    $quem = @($quem | Where-Object { $_ })
    if ($quem.Count -eq 0) { throw 'Diga de quem é o e-mail. Exemplo: .\sorteio.cmd reenviar Bruno' }
    if (-not (Test-Path $ArqLacrado)) { throw 'Ainda não foi enviado nada. Use: .\sorteio.cmd enviar' }
    $cfg = Read-Config
    $pares = Resolve-Pares $cfg (Read-Lacrado)
    $alvos = New-Object System.Collections.Generic.List[string]
    foreach ($n in $quem) {
        $nome = Resolve-Nome $cfg $n
        if (-not $nome) { throw "Não achei '$n' na lista. Use o nome como está no participantes.json." }
        if (-not $alvos.Contains($nome)) { $alvos.Add($nome) }
    }
    Write-Host ('Reenviando para: {0}' -f ($alvos -join ', '))
    $cred = Get-Credencial $cfg
    $falhas = @(Send-Resultados $cfg $cred $pares $alvos.ToArray())
    Write-Host ''
    Clear-Rastros $cfg $cred 45
    if ($falhas.Count -gt 0) { Write-Aviso ('Não consegui reenviar para: {0}' -f ($falhas -join ', ')) }
}

function Invoke-Limpar {
    $cfg = Read-Config
    $cred = Get-Credencial $cfg
    Clear-Rastros $cfg $cred 0
}

# =====================================================================
#  Início
# =====================================================================

if ($MyInvocation.InvocationName -ne '.') {
    try {
        switch ($Acao) {
            'conferir' { Invoke-Conferir }
            'teste'    { Invoke-Teste }
            'enviar'   { Invoke-Enviar }
            'reenviar' { Invoke-Reenviar $Nomes }
            'limpar'   { Invoke-Limpar }
        }
    } catch {
        $mensagem = Get-MensagemErro $_
        Write-Host ''
        Write-Host "ERRO: $mensagem" -ForegroundColor Red
        if ($mensagem -match 'AUTHENTICATIONFAILED|Invalid credentials|5\.7\.8|5\.7\.0|Username and Password|not authenticated') {
            Write-Host 'Dica: use a SENHA DE APP de 16 letras (https://myaccount.google.com/apppasswords), não a senha normal da conta.' -ForegroundColor Yellow
        }
        exit 1
    }
}
