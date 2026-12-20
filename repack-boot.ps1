param(
    [Parameter(Mandatory=$true)][string]$StockBoot,
    [Parameter(Mandatory=$true)][string]$NewZImage,
    [Parameter(Mandatory=$true)][string]$OutBoot
)

$ErrorActionPreference = 'Stop'

function Get-Pad([int]$n, [int]$p) {
    $r = $n % $p
    if ($r -eq 0) { return 0 } else { return ($p - $r) }
}

function Write-Padded([IO.MemoryStream]$ms, [byte[]]$blob, [int]$p) {
    if ($null -eq $blob -or $blob.Length -eq 0) { return }
    $ms.Write($blob, 0, $blob.Length)
    $pad = Get-Pad $blob.Length $p
    if ($pad -gt 0) { $ms.Write((New-Object byte[] $pad), 0, $pad) }
}

$StockBootPath = (Resolve-Path $StockBoot).Path
$NewZImagePath = (Resolve-Path $NewZImage).Path
$OutBootPath = if ([IO.Path]::IsPathRooted($OutBoot)) { $OutBoot } else { Join-Path (Get-Location).ProviderPath $OutBoot }

$img = [IO.File]::ReadAllBytes($StockBootPath)
$newKernel = [IO.File]::ReadAllBytes($NewZImagePath)

$magic = [Text.Encoding]::ASCII.GetString($img, 0, 8)
if ($magic -ne 'ANDROID!') { throw "Nieprawidlowy naglowek boot.img: $magic" }

$oldKernelSz = [BitConverter]::ToInt32($img, 8)
$ramdiskSz   = [BitConverter]::ToInt32($img, 16)
$secondSz    = [BitConverter]::ToInt32($img, 24)
$pageSz      = [BitConverter]::ToInt32($img, 36)
$dtSz        = [BitConverter]::ToInt32($img, 40)

if ($pageSz -notin @(2048, 4096, 8192, 16384)) { throw "Nieprawidlowy page_size: $pageSz" }
if ($dtSz -le 0) { throw "Brak sekcji SPRD dt.img (dt_size=$dtSz)" }

$offKernel  = $pageSz
$offRamdisk = $offKernel  + $oldKernelSz + (Get-Pad $oldKernelSz $pageSz)
$offSecond  = $offRamdisk + $ramdiskSz   + (Get-Pad $ramdiskSz   $pageSz)
$offDt      = $offSecond  + $secondSz    + (Get-Pad $secondSz    $pageSz)

$dtMagic = [Text.Encoding]::ASCII.GetString($img, $offDt, 4)
if ($dtMagic -ne 'SPRD') { throw "Oczekiwano tablicy SPRD DT na offsecie $offDt, znaleziono: $dtMagic" }

$ramdisk = New-Object byte[] $ramdiskSz
if ($ramdiskSz -gt 0) { [Array]::Copy($img, $offRamdisk, $ramdisk, 0, $ramdiskSz) }

$second = New-Object byte[] $secondSz
if ($secondSz -gt 0) { [Array]::Copy($img, $offSecond, $second, 0, $secondSz) }

$dt = New-Object byte[] $dtSz
[Array]::Copy($img, $offDt, $dt, 0, $dtSz)

# Recompute SHA-1 id (kernel+len, ramdisk+len, second+len, dt+len)
$sha = [Security.Cryptography.SHA1]::Create()
$msHash = New-Object IO.MemoryStream
$msHash.Write($newKernel, 0, $newKernel.Length)
$msHash.Write([BitConverter]::GetBytes([uint32]$newKernel.Length), 0, 4)
if ($ramdisk.Length -gt 0) { $msHash.Write($ramdisk, 0, $ramdisk.Length) }
$msHash.Write([BitConverter]::GetBytes([uint32]$ramdisk.Length), 0, 4)
if ($second.Length -gt 0) { $msHash.Write($second, 0, $second.Length) }
$msHash.Write([BitConverter]::GetBytes([uint32]$second.Length), 0, 4)
$msHash.Write($dt, 0, $dt.Length)
$msHash.Write([BitConverter]::GetBytes([uint32]$dt.Length), 0, 4)
$digest = $sha.ComputeHash($msHash.ToArray())

# Copy original header page and update kernel_size (offset 8) + id (offset 576..608)
$hdr = New-Object byte[] $pageSz
[Array]::Copy($img, 0, $hdr, 0, $pageSz)
[Array]::Copy([BitConverter]::GetBytes([uint32]$newKernel.Length), 0, $hdr, 8, 4)
[Array]::Clear($hdr, 576, 32)
[Array]::Copy($digest, 0, $hdr, 576, $digest.Length)

# Assemble output boot.img + SEANDROIDENFORCE
$out = New-Object IO.MemoryStream
$out.Write($hdr, 0, $hdr.Length)
Write-Padded $out $newKernel $pageSz
if ($ramdiskSz -gt 0) { Write-Padded $out $ramdisk $pageSz }
if ($secondSz  -gt 0) { Write-Padded $out $second  $pageSz }
Write-Padded $out $dt        $pageSz
$trailer = [Text.Encoding]::ASCII.GetBytes("SEANDROIDENFORCE`n")
$out.Write($trailer, 0, $trailer.Length)

$finalBytes = $out.ToArray()
if ($finalBytes.Length -gt 16777216) {
    throw "Wynikowy boot.img jest za duzy ($($finalBytes.Length) > 16777216 bajtow)!"
}

[IO.File]::WriteAllBytes($OutBootPath, $finalBytes)
Write-Host ("OK! Zbudowano $OutBootPath ($($finalBytes.Length) B) | old_zImage=$oldKernelSz B -> new_zImage=$($newKernel.Length) B | ramdisk=$ramdiskSz B | dt=$dtSz B (SPRD)")
