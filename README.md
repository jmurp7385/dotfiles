# dotfiles
These are my dotfiles and other configs


## Windows

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force; winget install twpayne.chezmoi --accept-package-agreements; $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User"); chezmoi init --apply https://github.com/jmurp7385/dotfiles.git
```

## macOS/fedora

```bash
sh -c "$(curl -fsLS get.chezmoi.io)" -- init --apply https://github.com/jmurp7385/dotfiles.git
```

## First-run bootstrap notes

- Chezmoi runs one-time bootstrap scripts from [`home/`](./home/) using `run_once_*` naming.
- Monaspace Nerd Font is installed automatically for Windows, macOS, and Linux via:
  - [`home/run_onchange_install-monaspace-nerd-font.ps1.tmpl`](./home/run_onchange_install-monaspace-nerd-font.ps1.tmpl)
  - [`home/run_onchange_install-monaspace-nerd-font.sh.tmpl`](./home/run_onchange_install-monaspace-nerd-font.sh.tmpl)
- If Monaspace Nerd Font is unavailable, bootstrap falls back to **FiraCode Nerd Font**.
- Terminal defaults are configured to use **Monaspace Krypton NF 12** (fallback: **FiraCode Nerd Font Mono 12**) and set Windows Terminal to the **dark** app theme via:
  - [`home/run_onchange_zz_configure-terminal-font.ps1.tmpl`](./home/run_onchange_zz_configure-terminal-font.ps1.tmpl) (Windows Terminal)
  - [`home/run_onchange_zz_configure-terminal-font.sh.tmpl`](./home/run_onchange_zz_configure-terminal-font.sh.tmpl) (Terminal.app on macOS, GNOME Terminal on Fedora)
  - [`home/run_onchange_zz_configure-vscode-terminal-font.ps1.tmpl`](./home/run_onchange_zz_configure-vscode-terminal-font.ps1.tmpl) (VS Code on Windows)

## Zsh layout

- [`home/dot_zshrc.tmpl`](./home/dot_zshrc.tmpl) is the main loader and prompt selector.
- [`home/dot_dotfiles.env.tmpl`](./home/dot_dotfiles.env.tmpl) is a central env config (`~/.dotfiles.env`) for theme and other toggles.
- [`home/dot_tooling.zsh.tmpl`](./home/dot_tooling.zsh.tmpl) contains shared SDK/tooling `PATH`, aliases, and Node/NVM initialization.
- [`home/dot_work.zsh.tmpl`](./home/dot_work.zsh.tmpl) is for work/private enterprise environment settings.

Prompt selection is controlled with `DOTFILES_PROMPT_THEME`:

- `p10k`: uses `powerlevel10k/powerlevel10k` and loads `~/.p10k.zsh` when present.
- `starship` (default): skips p10k and initializes Starship when available.
- First-run bootstrap now installs prompt dependencies for the selected theme:
  - `DOTFILES_PROMPT_THEME=p10k`: installs `powerlevel10k` into `~/.oh-my-zsh/custom/themes/powerlevel10k` when `~/.oh-my-zsh` exists.
  - `DOTFILES_PROMPT_THEME=starship`: installs Starship on each platform when needed.

Common env options live in `~/.dotfiles.env`:

- `DOTFILES_PROMPT_THEME` (`p10k` or `starship`)
- `DOTFILES_ENABLE_LOCAL_AI` (`true`/`1` to opt in)
- `LOCAL_AI_ROOT` (local AI install/data path override)
- `DOTFILES_LOCAL_AI_MODEL` (GGUF filename to use)
- `DOTFILES_LOCAL_AI_MODEL_URL` (direct GPU model URL)
- `DOTFILES_LOCAL_AI_CONTEXT_SIZE` (LLM context size)
- `DOTFILES_LOCAL_AI_THREADS` (thread count)
- `DOTFILES_LOCAL_AI_HOST` / `DOTFILES_LOCAL_AI_PORT` (localhost server bind)

These values are read by both the zsh profile and the local AI installer scripts, so the per-machine settings stay centralized in one place.

## Local AI / zero-telemetry stack

This repo now includes a local, privacy-first OpenCode + llama.cpp workflow for a desktop workstation with a 16GB VRAM GPU such as the RTX 5060 Ti.

Recommended local stack:

- OpenCode as the coding agent frontend
- llama.cpp + llama-server as the local OpenAI-compatible API backend
- a 7B–8B instruction-tuned GGUF model in 4-bit quantization for the best speed/quality tradeoff
- localhost-only networking, with no cloud model provider, no outbound telemetry, and no remote API key required

Best-fit model for this hardware:

- Qwen2.5-Coder-7B-Instruct-Q4_K_M
- fallback: Llama-3.1-8B-Instruct-Q4_K_M

The helper scripts live under [`install-scripts/`](./install-scripts/):

- [`install-scripts/local-ai.sh`](./install-scripts/local-ai.sh) for macOS/Linux
- [`install-scripts/local-ai.ps1`](./install-scripts/local-ai.ps1) for Windows

The local OpenCode config is in [`home/dot_config/opencode/opencode.jsonc`](./home/dot_config/opencode/opencode.jsonc). It defaults to the localhost llama-server instance and keeps a second optional GitHub Copilot provider available for machines that also want a Copilot-backed fallback.

The default OpenCode model is intentionally set to `qwen2.5-coder-7b-instruct-q4_k_m` so that the local backend starts with the best-fit 7B coding model for a 16GB VRAM workstation. If the model file is missing or the local server is not running, OpenCode will not be able to complete requests until the bundle is built and the server is started.

To enable the optional local AI bootstrap during first-run setup, export `DOTFILES_ENABLE_LOCAL_AI=true` before running chezmoi or before the bootstrap scripts run. The current bootstrap remains unchanged unless that flag is set.

The helper scripts are intentionally idempotent: rerunning them will skip the clone/build when the local llama.cpp checkout already exists, skip the model download when the GGUF file is already present and non-empty, and regenerate the local `start-local-llm` launcher without clobbering any unrelated settings. They also install the OpenCode CLI with the required allow-scripts configuration when the `opencode` command is not already available.

On Windows, both launcher styles are generated so the same local AI setup works from PowerShell and Git Bash:

```powershell
$HOME\.local\share\local-ai\start-local-llm.ps1
```

```bash
~/.local/share/local-ai/start-local-llm.sh
```

The shell profile also defines `start-local-llm`, `stop-local-llm`, and `status-local-llm` after a fresh zsh reload. If the Windows service is installed, `stop-local-llm` and `status-local-llm` ask the `LocalAiLlamaServer` service first and fall back to a direct `llama-server` process check.

If the local model is unavailable, the fallback path is to run the local server manually and then restart OpenCode. The startup command is:

```bash
~/.local/share/local-ai/start-local-llm.sh
```

On Windows, the equivalent is:

```powershell
$HOME\.local\share\local-ai\start-local-llm.ps1
```

If you are inside Git Bash on Windows, the same path resolves to `/c/Users/<your-user>/.local/share/local-ai/start-local-llm.sh` and is created automatically by the Windows installer.

On Windows, the local AI installer now ensures `nssm` is installed via winget and uses it to register a `LocalAiLlamaServer` service so the model runs as a background daemon. The zsh profile also adds a convenience alias so you can run:

```bash
start-local-llm
```

from any new shell session after the repo is applied.

Example local endpoint:

```text
http://127.0.0.1:8080/v1
```

The model directory is intentionally kept local under the user's home directory so that no telemetry, remote sync, or cloud provider is involved.

### Local AI workflow

1. Enable the optional bootstrap flag:

   ```bash
   export DOTFILES_ENABLE_LOCAL_AI=true
   ```

2. Run the bootstrap scripts normally.
3. Start the local server when needed:

   ```bash
   ~/.local/share/local-ai/start-local-llm.sh
   ```

4. OpenCode reads the config from [`home/dot_config/opencode/opencode.jsonc`](./home/dot_config/opencode/opencode.jsonc) and uses the localhost API.

This stack is safe to rerun: repeated executions are no-ops for completed steps and only build or download what is missing.
