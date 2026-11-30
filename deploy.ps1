# deploy.ps1 - build the site and publish it to the gh-pages branch.
# Usage: ./deploy.ps1 [-Message "Publish site"] [-BaseURL "https://vtles.com/"]

param(
  [string]$Message = "Publish site",
  [string]$BaseURL = "https://vtles.com/"
)

$ErrorActionPreference = "Stop"

$root = $PSScriptRoot
$out = Join-Path (Split-Path $root -Parent) ".pages-build"
$remote = "https://github.com/Flwsno/calabruix-blog.git"

Write-Host "Building with Hugo..." -ForegroundColor Cyan
hugo --gc --minify --baseURL $BaseURL --destination $out --cleanDestinationDir
if ($LASTEXITCODE -ne 0) { throw "hugo build failed" }

if (-not (Test-Path (Join-Path $out ".git"))) {
  Write-Host "Initialising output repository..." -ForegroundColor Cyan
  git init -q -b gh-pages $out
}

git -C $out add -A
git -C $out -c user.name="Calabruix" -c user.email="noreply@vtles.com" commit -m $Message
if ($LASTEXITCODE -ne 0) { Write-Host "Nothing to publish." -ForegroundColor Yellow; exit 0 }

Write-Host "Publishing to gh-pages..." -ForegroundColor Cyan
git -C $out push $remote gh-pages:gh-pages
if ($LASTEXITCODE -ne 0) { throw "push failed" }

Write-Host "Done - https://vtles.com" -ForegroundColor Green
