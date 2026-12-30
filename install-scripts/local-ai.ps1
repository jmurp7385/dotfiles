$ErrorActionPreference = "Stop"

$LocalAiRoot = if ($env:LOCAL_AI_ROOT) { $env:LOCAL_AI_ROOT } elseif ($env:DOTFILES_LOCAL_AI_ROOT) { $env:DOTFILES_LOCAL_AI_ROOT } else { Join-Path $HOME ".local\share\local-ai" }
$LlamaDir = Join-Path $LocalAiRoot "src\llama.cpp"
$ModelDir = Join-Path $LocalAiRoot "models"
$ModelName = if ($env:DOTFILES_LOCAL_AI_MODEL) { $env:DOTFILES_LOCAL_AI_MODEL } else { "qwen2.5-coder-7b-instruct-q4_k_m.gguf" }
$ModelAlias = if ($env:DOTFILES_LOCAL_AI_MODEL_NAME) { $env:DOTFILES_LOCAL_AI_MODEL_NAME } else { "qwen2.5-coder-7b-instruct-q4_k_m" }
$ModelPath = Join-Path $ModelDir $ModelName
$ModelUrl = if ($env:DOTFILES_LOCAL_AI_MODEL_URL) { $env:DOTFILES_LOCAL_AI_MODEL_URL } else { "https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main/qwen2.5-coder-7b-instruct-q4_k_m.gguf" }
$LlmHost = if ($env:DOTFILES_LOCAL_AI_HOST) { $env:DOTFILES_LOCAL_AI_HOST } else { "127.0.0.1" }
$LlmPort = if ($env:DOTFILES_LOCAL_AI_PORT) { $env:DOTFILES_LOCAL_AI_PORT } else { "8080" }
$Threads = if ($env:DOTFILES_LOCAL_AI_THREADS) { [int]$env:DOTFILES_LOCAL_AI_THREADS } else { 12 }
$ContextSize = if ($env:DOTFILES_LOCAL_AI_CONTEXT_SIZE) { [int]$env:DOTFILES_LOCAL_AI_CONTEXT_SIZE } else { 32768 }

New-Item -ItemType Directory -Path $ModelDir -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $LocalAiRoot "bin") -Force | Out-Null

if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Write-Error "npm is required to install the OpenCode CLI. Ensure Node/NPM is available and rerun this script."
    exit 1
}

if (-not (Get-Command opencode -ErrorAction SilentlyContinue)) {
    Write-Host "=== Installing OpenCode CLI ===" -ForegroundColor Cyan
    npm config set allow-scripts='@opencode/cli' --location=user --silent 2>$null
    npm install -g --allow-scripts='@opencode/cli' @opencode/cli --silent
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Error "git is required. Install Git and rerun this script."
    exit 1
}

if ((Test-Path $LlamaDir) -and -not (Test-Path (Join-Path $LlamaDir ".git"))) {
    throw "A non-repository directory already exists at $LlamaDir. Refusing to overwrite it."
}

if (-not (Test-Path (Join-Path $LlamaDir ".git"))) {
    Write-Host "=== Cloning llama.cpp ===" -ForegroundColor Cyan
    git clone --depth 1 https://github.com/ggml-org/llama.cpp.git $LlamaDir
}

$LlamaBin = Join-Path $LlamaDir "build\bin\llama-server.exe"
if (-not (Test-Path $LlamaBin)) {
    Write-Host "=== Building llama.cpp ===" -ForegroundColor Cyan
    $cmake = if (Get-Command cmake -ErrorAction SilentlyContinue) { (Get-Command cmake).Source } else { $null }
    if (-not $cmake) {
        $cmakeCandidates = @(
            "$env:ProgramFiles\CMake\bin\cmake.exe",
            "$env:ProgramFiles(x86)\CMake\bin\cmake.exe",
            "$env:LOCALAPPDATA\Programs\CMake\bin\cmake.exe"
        )
        $cmake = $cmakeCandidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    }
    if (-not $cmake) {
        Write-Host "Installing CMake via winget..." -ForegroundColor Yellow
        winget install --id Kitware.CMake --silent --accept-package-agreements --accept-source-agreements --exact --no-upgrade
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")
        $cmake = if (Get-Command cmake -ErrorAction SilentlyContinue) { (Get-Command cmake).Source } else { "$env:ProgramFiles\CMake\bin\cmake.exe" }
    }
    if (-not (Test-Path $cmake)) {
        throw "CMake is required for llama.cpp. Install it via winget and rerun this script."
    }

    $generator = "Ninja"
    if (-not (Get-Command ninja -ErrorAction SilentlyContinue)) {
        $generator = $null
        if (Get-Command cl -ErrorAction SilentlyContinue) {
            $generator = "Ninja"
        }
    }

    if (-not $generator) {
        Write-Host "No Windows C++ compiler toolchain was detected. Installing Visual Studio Build Tools..." -ForegroundColor Yellow
        winget install --id Microsoft.VisualStudio.2022.BuildTools --override "--passive --wait --add Microsoft.VisualStudio.Workload.NativeDesktop --includeRecommended --includeOptional" --silent --accept-package-agreements --accept-source-agreements --exact --no-upgrade
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")
        if (Get-Command cl -ErrorAction SilentlyContinue) {
            $generator = "Ninja"
        }
    }

    if (-not $generator) {
        throw "Windows C++ build tools are required to compile llama.cpp. Install Visual Studio Build Tools or a compatible C/C++ toolchain, then rerun this script."
    }

    $cudaEnabled = $false
    if (Get-Command nvcc -ErrorAction SilentlyContinue) {
        $cudaEnabled = $true
    }

    $cmakeArgs = @(
        "-S", $LlamaDir,
        "-B", (Join-Path $LlamaDir "build"),
        "-G", $generator,
        "-DGGML_NATIVE=ON",
        "-DLLAMA_CURL=OFF"
    )
    if ($cudaEnabled) {
        $cmakeArgs += "-DGGML_CUDA=ON"
    } else {
        $cmakeArgs += "-DGGML_CUDA=OFF"
    }

    & $cmake @cmakeArgs
    & $cmake --build (Join-Path $LlamaDir "build") --config Release --parallel
}

if ((-not (Test-Path $ModelPath)) -or ((Get-Item $ModelPath).Length -eq 0)) {
    Write-Host "=== Downloading local model ===" -ForegroundColor Cyan
    $ProgressPreference = 'SilentlyContinue'
    if (Test-Path $ModelPath) { Remove-Item $ModelPath -Force }
    Invoke-WebRequest -Uri $ModelUrl -OutFile $ModelPath
}

$Launcher = Join-Path $LocalAiRoot "start-local-llm.ps1"
@"
$ErrorActionPreference = "Stop"
$ModelPath = "$ModelPath"
$LlamaBin = "$LlamaBin"
if (-not (Test-Path $ModelPath)) {
    throw "Model file not found at $ModelPath"
}
if (-not (Test-Path $LlamaBin)) {
    throw "llama-server not built yet: $LlamaBin"
}
& $LlamaBin --model $ModelPath --host ${LlmHost} --port ${LlmPort} --ctx-size ${ContextSize} --threads ${Threads} --n-gpu-layers 999
"@ | Set-Content -Path $Launcher -Encoding UTF8

$OpenCodeConfigDir = Join-Path $HOME ".config\opencode"
$OpenCodeConfigPath = Join-Path $OpenCodeConfigDir "opencode.jsonc"
New-Item -ItemType Directory -Path $OpenCodeConfigDir -Force | Out-Null
@'
{
  "$schema": "https://opencode.ai/config.schema.json",
  // Keep local llama.cpp as the default provider so this repo stays privacy-first.
  "provider": "local-llama",
  "model": "qwen2.5-coder-7b-instruct-q4_k_m",
  "providers": {
    "local-llama": {
      "type": "openai",
      "baseURL": "http://127.0.0.1:8080/v1",
      "apiKey": "local-only",
      "models": [
        "qwen2.5-coder-7b-instruct-q4_k_m",
        "llama-3.1-8b-instruct-q4_k_m"
      ]
    },
    // Optional GitHub Copilot connection.
    // Export GITHUB_TOKEN before launching OpenCode if you want to use this provider.
    "copilot": {
      "type": "openai",
      "baseURL": "https://api.githubcopilot.com",
      "apiKey": "${GITHUB_TOKEN}",
      "models": [
        "gpt-4o",
        "o3",
        "claude-sonnet-4"
      ]
    }
  }
}
'@ | Set-Content -Path $OpenCodeConfigPath -Encoding UTF8

$BashLauncher = Join-Path $LocalAiRoot "start-local-llm.sh"
$bashScript = @'
#!/usr/bin/env bash
set -euo pipefail
LLAMA_BIN="$(cygpath -u ''$LlamaBin'' 2>/dev/null || printf ''%s'' ''$LlamaBin'')"
MODEL_PATH="$(cygpath -u ''$ModelPath'' 2>/dev/null || printf ''%s'' ''$ModelPath'')"
exec "$LLAMA_BIN" \
  --model "$MODEL_PATH" \
  --host '$LlmHost' \
  --port '$LlmPort' \
  --ctx-size '$ContextSize' \
  --threads '$Threads' \
  --n-gpu-layers 999
'@
$bashScript | Set-Content -Path $BashLauncher -Encoding UTF8
if (Get-Command bash -ErrorAction SilentlyContinue) {
    & bash -lc "chmod +x '$BashLauncher'" 2>$null
} elseif (Get-Command git -ErrorAction SilentlyContinue) {
    $gitExe = (Get-Command git).Source
    & $gitExe --version 2>$null | Out-Null
    $bashPath = Join-Path (Split-Path (Split-Path $gitExe -Parent) -Parent) "usr\bin\chmod.exe"
    if (Test-Path $bashPath) {
        & $bashPath +x $BashLauncher 2>$null
    }
}

$ServiceName = "LocalAiLlamaServer"
$psExe = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"

if (-not (Get-Command nssm -ErrorAction SilentlyContinue)) {
    Write-Host "=== Installing NSSM (Windows service manager) ===" -ForegroundColor Cyan
    winget install --id NSSM.NSSM --silent --accept-package-agreements --accept-source-agreements --exact --no-upgrade
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")
}

$serviceExists = $false
try {
    $existingService = Get-Service -Name $ServiceName -ErrorAction Stop
    if ($existingService) {
        $serviceExists = $true
    }
} catch {
    $serviceExists = $false
}

if (-not $serviceExists) {
    Write-Host "=== Installing Windows service for local llama.cpp ===" -ForegroundColor Cyan
    if (Get-Command nssm -ErrorAction SilentlyContinue) {
        $nssm = (Get-Command nssm).Source
        & $nssm install $ServiceName $psExe "-NoProfile -ExecutionPolicy Bypass -File `"$Launcher`"" | Out-Null
        & $nssm set $ServiceName AppDirectory (Split-Path $Launcher -Parent) | Out-Null
        & $nssm set $ServiceName Description "Local llama.cpp OpenAI-compatible API service" | Out-Null
        & $nssm set $ServiceName Start SERVICE_AUTO_START | Out-Null
        & $nssm set $ServiceName AppExit Default Restart | Out-Null
    } else {
        $serviceCommand = 'binPath= "' + $psExe + '" -NoProfile -ExecutionPolicy Bypass -File "' + $Launcher + '"'
        & sc.exe create $ServiceName $serviceCommand start= auto obj= LocalSystem displayname= "Local llama.cpp OpenAI-compatible API service" | Out-Null
        & sc.exe description $ServiceName "Local llama.cpp OpenAI-compatible API service" | Out-Null
    }
}

if (Get-Command nssm -ErrorAction SilentlyContinue) {
    try {
        $service = Get-Service -Name $ServiceName -ErrorAction Stop
        if ($service.Status -eq "Paused") {
            Write-Warning "Service is paused; resetting and resuming it before start."
            & (Get-Command nssm).Source reset $ServiceName 2>$null | Out-Null
            & (Get-Command nssm).Source continue $ServiceName 2>$null | Out-Null
        }
        if ($service.Status -eq "Running") {
            & (Get-Command nssm).Source stop $ServiceName 2>$null | Out-Null
        }
    } catch {
    }
    & (Get-Command nssm).Source start $ServiceName 2>$null | Out-Null
} else {
    & sc.exe start $ServiceName 2>$null | Out-Null
}

Write-Host "=== Local AI ready ===" -ForegroundColor Green
Write-Host "llama.cpp source: $LlamaDir"
Write-Host "model: $ModelPath"
Write-Host "OpenCode model alias: $ModelAlias"
Write-Host "launcher: $Launcher"
Write-Host "OpenCode should talk to: http://${LlmHost}:${LlmPort}/v1"
Write-Host "Windows service: $ServiceName"
