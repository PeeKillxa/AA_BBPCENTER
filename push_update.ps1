[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location $PSScriptRoot

node build_autohub_bundle.mjs
if ($LASTEXITCODE -ne 0) { exit 1 }

git add AutoHub_AllInOne.luau AutoPlacement.luau AutoMain.luau AutoPlacement_UI.luau AutoHub_Loader.luau AutoHub_PartyAutoexec.luau build_autohub_bundle.mjs README.md .gitattributes push_update.ps1

$ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
git commit -m "Update AutoHub bundle ($ts)"
git push -u origin main

if ($LASTEXITCODE -eq 0) {
    foreach ($f in @("AutoHub_AllInOne.luau","AutoHub_Loader.luau","AutoHub_PartyAutoexec.luau","AutoPlacement.luau","AutoMain.luau","AutoPlacement_UI.luau")) {
        try {
            Invoke-RestMethod -Uri ("https://purge.jsdelivr.net/gh/PeeKillxa/AA_BBPCENTER@main/" + $f) -Method Get | Out-Null
        } catch {}
    }
    Write-Host "Pushed and purged CDN cache for PeeKillxa/AA_BBPCENTER." -ForegroundColor Green
}
