# Security audit — NEXO private copy of all-uncensored-ai

**Date:** 2026-12-19  
**Branch:** `auditoria-seguridad`  
**Scope:** static review of repository source, installers, model-update path, GrokBot bridge, and GitHub Actions. No installer, binary, model, or application code was executed during this review.

## Current conclusion

**Not certified safe. Do not install or run it yet.** No confirmed malware, credential stealer, or deliberate backdoor has been demonstrated in the files reviewed so far. This is not proof of absence. The project downloads and executes third-party components and model artifacts, so absolute safety cannot be established from source inspection alone.

## Changes already made on this branch

1. Removed direct links to the original author's GitHub repository from the README, Windows/Linux installers, GrokBot guide, phone guide, and runtime model-update code.
2. Changed the model-list runtime URLs away from the original author's GitHub repository to the published model-list site. This is still an external trust dependency and is not cryptographically authenticated by this project.
3. Changed the model-update workflow commit identity to the repository owner.
4. Disabled scheduled end-to-end runs. The E2E workflow remains manual-only because it installs Ollama, downloads a model, and executes a model during its test.
5. Changed the model-list refresh workflow to manual-only. It has write permission because it commits model-list updates; do not run it until its external inputs and output diff have been reviewed.
6. Disabled automatic download and execution of Cloudflare Tunnel binaries. GrokBot now requires cloudflared to be installed separately from Cloudflare's official distribution channel.
7. Changed GrokBot autostart to local-only; it no longer automatically creates a public Cloudflare tunnel at login.

## Findings and residual risks

### High — third-party installers are executed without project-level integrity pinning

- Windows installer invokes the Astral `uv` installer through PowerShell.
- Linux/macOS installer downloads and runs the Astral `uv` installer.
- Ollama installation downloads and executes the vendor's installer or setup executable.
- HTTPS protects transport but does not independently prove the downloaded artifact is the expected, untampered release. The project currently does not pin and verify vendor checksums/signatures before execution.

**Status:** open. Before release, add vendor signature/checksum verification where vendors publish verifiable metadata, or require manual installation.

### High — model catalog and model artifacts are external trust inputs

- Model metadata is downloaded from an external website and Hugging Face APIs.
- The model list contains Hugging Face repository identifiers and quantization data used to choose downloads.
- Model weights are executable input to the inference runtime in the broad sense: malformed or malicious model files can exploit vulnerabilities in the runtime or influence model behavior.
- JSON shape validation is not equivalent to publisher authenticity or model safety.

**Status:** open. Require a reviewed allowlist, validate every repository identifier and file reference, preserve source/provenance, and verify hashes where publishers provide them. Treat all downloaded model files as untrusted.

### Medium — GrokBot can expose the local model through a public tunnel

- The bridge binds to loopback and checks a random bearer key using constant-time comparison.
- A Cloudflare quick tunnel can nevertheless make the endpoint reachable from the Internet. Anyone who obtains the key can submit prompts and read permitted inbox files.
- Inbox file access blocks path traversal and symlinks, and limits extensions and size. This is positive, but the feature still expands the attack surface.

**Status:** partially mitigated. Automatic binary download is disabled and autostart is local-only. Public tunneling remains an explicit opt-in feature when a user separately installs cloudflared and starts GrokBot without `--local-only`. Do not use it until a dedicated review of its lifecycle, key handling, and remote exposure is complete.

### Medium — GitHub Actions supply-chain and write permissions

- Actions are referenced by mutable version tags rather than immutable commit SHAs.
- The model-update workflow has `contents: write` and runs repository Python code plus network requests to external services.
- The workflow is now manual-only, but any run can update model metadata and push a commit.

**Status:** partially mitigated. Pin third-party Actions to verified full commit SHAs, keep permissions minimal, and review the complete diff before accepting model-list updates.

### Review notes

- The inspected subprocess calls generally pass argument arrays rather than shell command strings. That reduces shell-injection risk; it does not make the called programs or downloaded inputs trusted.
- The GrokBot HTTP handler binds to `127.0.0.1`, requires a bearer key, bounds request size, and rejects path traversal in inbox filenames.
- The GrokBot cloudflared tarball path currently extracts only the selected file stream rather than calling `extractall`; this avoids the common archive path-traversal pattern.
- No confirmed credential exfiltration, hidden persistence mechanism, or malicious payload has been established in the portions reviewed. Persistence features such as optional autostart are documented and user-invoked.

## Remaining work before any safety verdict

- Complete a line-by-line review of every Python module, test, installer, workflow, and bundled data file.
- Review model-reference parsing and ensure downloads cannot be redirected to arbitrary hosts.
- Verify all destructive operations and process-management code, including GrokBot PID handling and uninstall behavior.
- Pin GitHub Actions to immutable SHAs and inspect each action's permissions and provenance.
- Add dependency inventory and vulnerability scanning; currently the application primarily uses the Python standard library, but the external installers and runtime are still dependencies.
- Run unit tests and static scanners in an isolated, credential-free environment only after reviewing the test code.
- Test installation and removal in disposable virtual machines with network monitoring, not on the user's everyday computer.
- Record exact commits, tool versions, test results, and remaining risks in this report.

## Operating rule

Until the open high-risk findings are resolved, do not run `install.ps1`, `install.sh`, `uai update`, `uai grokbot`, or any model download on a personal machine. Keep `main` unchanged; all remediation belongs on `auditoria-seguridad`.
