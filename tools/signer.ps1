<#
Signature d'auteur des versions publiées de J.A.R.V.I.S. (v3.33, check-up du 28/11/2026).

Jusqu'à la v3.32, la mise à jour en ligne [U] contrôlait le fichier téléchargé avec l'empreinte donnée par GitHub
dans la même réponse : quelqu'un qui prendrait la main sur le compte GitHub pouvait publier un faux fichier, que
toutes les copies installées auraient accepté. Depuis la v3.33, chaque version publiée est accompagnée d'un fichier
JARVIS.cmd.sig : la signature du fichier par une clé qui n'existe que sur le PC de l'auteur (certificat
« J.A.R.V.I.S. Publication » de son compte Windows). Les copies installées portent la partie publique de cette clé
(Get-JarvisSignKeys dans src\jarvis-checkup.ps1) et refusent une mise à jour sans signature valable.

  -Creer                                  crée la clé (une seule fois), affiche la partie publique à inscrire
  -ClePublique                            affiche la partie publique de la clé
  -Signer -Fichier f -Sortie f.sig        signe un fichier (appelé par tools\publier.py)
  -Verifier -Fichier f -Signature f.sig -Source s
                                          la signature est-elle acceptée par le code de s (source .ps1 ou JARVIS.cmd) ?
                                          Fait tourner la vraie fonction Test-JarvisSignature et les clés de ce fichier.
  -CompterCles -Source s                  nombre de clés que le code de s exige (0 : aucune signature demandée, ou
                                          version d'avant la v3.33). C'est le vrai Get-JarvisSignKeys de s qui répond.
  -Sauvegarder -Sortie cle.pfx            copie de secours de la clé, protégée par un mot de passe demandé à l'écran

La clé perdue (PC en panne, sans copie de secours) : les copies installées refuseraient toute mise à jour [U] ; il
faudrait leur faire retélécharger une version qui porte une nouvelle clé. D'où -Sauvegarder, à ranger hors du PC.
RSA 3072 bits, signature PKCS#1 v1.5 sur SHA-256, écrite en base64 sur une ligne.
#>
param(
    [switch]$Creer, [switch]$ClePublique, [switch]$Signer, [switch]$Verifier, [switch]$Sauvegarder, [switch]$CompterCles,
    [string]$Fichier = '', [string]$Signature = '', [string]$Sortie = '', [string]$Source = ''
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$Subject = 'CN=J.A.R.V.I.S. Publication'

function Stop-Script([string]$Message) { Write-Host ('[FAIL] ' + $Message) -ForegroundColor Red; exit 1 }

function Get-SignCert {
    $c = @(Get-ChildItem -Path Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $Subject -and $_.HasPrivateKey })
    if ($c.Count -eq 0) { Stop-Script ('clé de publication absente de ce compte Windows (certificat « ' + $Subject + ' ») : tools\signer.ps1 -Creer, ou restaurer la copie de secours') }
    if ($c.Count -gt 1) { Stop-Script ('plusieurs certificats « ' + $Subject + ' » : n''en garder qu''un (certmgr.msc, Personnel > Certificats)') }
    return $c[0]
}

function Get-SourceFunctions([string]$Path, [string[]]$Names) {
    # Fonctions de ce fichier (source .ps1 ou JARVIS.cmd), lues sans rien lancer. Texte lu en UTF-8 : JARVIS.cmd n'a
    # pas de marque d'encodage, l'analyseur le lirait sinon dans l'encodage du PC.
    $text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).Path, [Text.Encoding]::UTF8)
    $ast = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$null)
    return @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $Names -contains $n.Name }, $true))
}

function Get-PublicText($Cert) {
    $rsa = [Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($Cert)
    $p = $rsa.ExportParameters($false)
    if ([Convert]::ToBase64String($p.Exponent) -ne 'AQAB') { Stop-Script 'exposant de la clé inattendu' }
    return [Convert]::ToBase64String($p.Modulus)
}

if ($Creer) {
    $have = @(Get-ChildItem -Path Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $Subject })
    if ($have.Count -gt 0) { Stop-Script 'une clé de publication existe déjà sur ce compte : rien n''est créé' }
    $c = New-SelfSignedCertificate -Type Custom -Subject $Subject -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
        -KeyUsage DigitalSignature -KeyExportPolicy Exportable -CertStoreLocation Cert:\CurrentUser\My `
        -NotAfter (Get-Date).AddYears(30) -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3')
    Write-Host ('[ OK ] clé créée dans le magasin de certificats du compte (empreinte du certificat ' + $c.Thumbprint + ')')
    Write-Host 'Partie publique, à inscrire dans Get-JarvisSignKeys :'
    Write-Output (Get-PublicText $c)
    exit 0
}

if ($ClePublique) {
    Write-Output (Get-PublicText (Get-SignCert))
    exit 0
}

if ($Signer) {
    if (-not $Fichier -or -not (Test-Path -LiteralPath $Fichier)) { Stop-Script ('fichier à signer introuvable : ' + $Fichier) }
    if (-not $Sortie) { Stop-Script '-Sortie manquant' }
    $bytes = [IO.File]::ReadAllBytes($Fichier)
    $rsa = [Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey((Get-SignCert))
    $sig = $rsa.SignData($bytes, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    [IO.File]::WriteAllText($Sortie, ([Convert]::ToBase64String($sig) + "`r`n"), (New-Object Text.UTF8Encoding $false))
    Write-Host ('[ OK ] signé : {0} octets, signature de {1} octets' -f $bytes.Length, $sig.Length)
    exit 0
}

if ($Verifier) {
    foreach ($f in @($Fichier, $Signature, $Source)) { if (-not $f -or -not (Test-Path -LiteralPath $f)) { Stop-Script ('fichier introuvable : ' + $f) } }
    # Le vrai code de la version donnée : fonctions Test-JarvisSignature et Get-JarvisSignKeys
    $defs = @(Get-SourceFunctions $Source @('Test-JarvisSignature', 'Get-JarvisSignKeys'))
    if ($defs.Count -ne 2) { Write-Host '[INFO] ce fichier ne contrôle pas la signature (version d''avant la v3.33)'; exit 2 }
    foreach ($d in $defs) { . ([scriptblock]::Create($d.Extent.Text)) }
    $ok = Test-JarvisSignature ([IO.File]::ReadAllBytes($Fichier)) ([IO.File]::ReadAllText($Signature)) @(Get-JarvisSignKeys)
    if (-not $ok) { Stop-Script 'signature refusée par le code de ce fichier' }
    Write-Host '[ OK ] signature acceptée par le code de ce fichier'
    exit 0
}

if ($CompterCles) {
    if (-not $Source -or -not (Test-Path -LiteralPath $Source)) { Stop-Script ('fichier introuvable : ' + $Source) }
    $defs = @(Get-SourceFunctions $Source @('Get-JarvisSignKeys'))
    if ($defs.Count -gt 1) { Stop-Script 'plusieurs fonctions Get-JarvisSignKeys dans ce fichier' }
    if ($defs.Count -eq 0) { Write-Output 'CLES=0'; exit 0 }
    . ([scriptblock]::Create($defs[0].Extent.Text))
    Write-Output ('CLES=' + @(Get-JarvisSignKeys).Count)
    exit 0
}

if ($Sauvegarder) {
    if (-not $Sortie) { Stop-Script '-Sortie manquant (fichier .pfx à créer)' }
    if (Test-Path -LiteralPath $Sortie) { Stop-Script ('ce fichier existe déjà : ' + $Sortie) }
    $c = Get-SignCert
    $p1 = Read-Host -AsSecureString -Prompt 'Mot de passe de la copie de secours'
    $p2 = Read-Host -AsSecureString -Prompt 'Le même, une seconde fois'
    $a = (New-Object Net.NetworkCredential('', $p1)).Password
    $b = (New-Object Net.NetworkCredential('', $p2)).Password
    if ($a.Length -lt 8 -or $a -cne $b) { Stop-Script 'mots de passe différents, ou de moins de 8 caractères : rien n''est écrit' }
    $null = Export-PfxCertificate -Cert $c -FilePath $Sortie -Password $p1
    Write-Host ('[ OK ] copie de secours écrite : ' + $Sortie)
    Write-Host '       À ranger hors de ce PC (clé USB, coffre de mots de passe), avec son mot de passe.'
    Write-Host '       Pour la remettre sur un PC : double-clic sur le fichier, « Utilisateur actuel », cocher « clé exportable ».'
    exit 0
}

Write-Host 'Options : -Creer, -ClePublique, -Signer -Fichier f -Sortie f.sig, -Verifier -Fichier f -Signature f.sig -Source s, -CompterCles -Source s, -Sauvegarder -Sortie cle.pfx'
exit 1
