# Security audit — corre00/corre_uncensored-ai

**Original review date:** 2026-12-19  
**Branch:** `auditoria-seguridad`  
**Scope:** static review of repository source, installers, model-update path, GrokBot bridge, and GitHub Actions, followed by unit-test and CI validation. No external installer, Ollama binary, or model was executed during this review.

## Current conclusion

**Not certified safe for installation on a daily-use machine.** No confirmed malware, credential stealer, or deliberate backdoor has been demonstrated in the files reviewed so far. The unit suite and CI checks now pass, but disposable-VM installer tests, dependency provenance checks, and network-behavior review remain outstanding. This is not proof of absence.

## Changes already made on this branch

1. Removed direct links to the original author's GitHub repository from the README, Windows/Linux installers, GrokBot guide, phone guide, and runtime model-update code.
2. Changed the model-list runtime URLs away from the original author's GitHub repository to the published model-list site. This is still an external trust dependency and is not cryptographically authenticated by this project.
3. Changed the model-update workflow commit identity to the repository owner.
4. Disabled scheduled end-to-end runs. The E2E workflow remains manual-only because it installs Ollama, downloads a model, and executes a model during its test.
5. Changed the model-list refresh workflow to manual-only. It has write permission because it commits model-list updates; do not run it until its external inputs and output diff have been reviewed.
6. Initially disabled unverified Cloudflare Tunnel downloads; later restored automatic installation with GitHub release SHA-256 verification and a user confirmation prompt.
7. Autostart defaults to local-only, but preserves an active public tunnel only when the user explicitly enables autostart while that verified tunnel is running.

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

**Status:** partially mitigated. Cloudflared downloads are now verified against GitHub's published SHA-256 release digest. Public tunneling remains an explicit opt-in feature and still exposes the bridge to the Internet; the bearer key, inbox controls and request limits reduce but do not eliminate risk.

### Medium — GitHub Actions supply-chain and write permissions

- Actions are referenced by mutable version tags rather than immutable commit SHAs.
- The model-update workflow has `contents: write` and runs repository Python code plus network requests to external services.
- The workflow is now manual-only, but any run can update model metadata and push a commit.

**Status:** partially mitigated. Pin third-party Actions to verified full commit SHAs, keep permissions minimal, and review the complete diff before accepting model-list updates.

### Review notes

- The inspected subprocess calls generally pass argument arrays rather than shell command strings. That reduces shell-injection risk; it does not make the called programs or downloaded inputs trusted.
- The GrokBot HTTP handler binds to `127.0.0.1`, requires a bearer key, bounds request size, and rejects path traversal in inbox filenames.
- The GrokBot cloudflared tarball path reads only one regular `cloudflared` member and never extracts archive paths to disk.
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

## Additional checks performed on 2026-12-19

- Reviewed the primary Python modules for process execution, network access, filesystem writes, credential handling, and deletion behavior. No confirmed malicious payload was found in the reviewed code. Static review is not a substitute for dynamic testing.
- Checked the GrokBot bridge's authentication, request-size limits, inbox filename validation, and archive handling. The current bridge is loopback-bound and requires a bearer key; public tunneling remains an opt-in risk.
- Checked the model metadata parser and GGUF metadata fetch path. The GGUF metadata requests are constructed against Hugging Face's fixed resolve host, not a host taken directly from model metadata. Model repository identifiers and weights are still untrusted external input.
- Checked the principal documentation, installer, runtime update, and workflow files for references to the original GitHub repository. No `51bodila` references remain in those checked files. The `main` branch was left unchanged.
- Unit tests, static-analysis tools, dependency scanners, installer execution, and VM/network tests have **not** been run. No claim of safety or malware-free status is made.

## Newly confirmed implementation details

- `uai remove` removes only models recorded in the app state and a Modelfile whose resolved path is inside the app's home directory; uninstalling Ollama is separately confirmed because it affects all Ollama models.
- `uai grokbot` has optional autostart and process management. Autostart preserves remote mode only if a verified public tunnel is active when the user enables it; otherwise it is local-only. PID-file and process identity checks have since been hardened.
- The installer and Ollama setup paths still execute vendor-provided installers after user confirmation. Their provenance and integrity verification remain open items.

## Functional-preservation review — 2026-12-19

The audit must not turn into feature removal. The changes below are safeguards around automation or an optional network exposure, not removal of the core application:

- Core CLI, model detection, hardware fit calculation, model selection, Ollama installation, model download, chat, comparison, tests, removal, and local operation remain present in the branch.
- The E2E workflow is still available through **Actions → End-to-end → Run workflow**. Only unattended schedule and repository-dispatch triggers were removed. The test itself remains available for an explicitly approved run because it installs Ollama, downloads and executes a model.
- The model-list refresh workflow remains available through **Actions → Update model list → Run workflow**. It is manual-only because it consumes external Hugging Face/model metadata and has repository write permission. Review the resulting data diff before accepting it.
- GrokBot remains in the project. Its local HTTP bridge and optional remote-tunnel capability remain available. Automatic Cloudflared installation is restored with GitHub SHA-256 verification. Autostart preserves the user's explicit remote choice; without an active tunnel it starts locally.
- Installer commands now use the public corre00/corre_uncensored-ai repository and default to auditoria-seguridad; normal installer entry points remain available.

**Do not describe these safeguards as permanent feature removals.** If later verification supplies artifact signatures/checksums and a safe workflow design, automation can be restored with verification gates.

## Safe CI validation

The normal CI workflow remains enabled for pushes and pull requests. It compiles Python sources, runs unit tests, hardware detection, model listing, and installer syntax checks on Linux and Windows; it does not install Ollama or download/run a model. The macOS CI workflow remains available manually. A push to this branch can therefore run the non-installing test suite without running the risky E2E installer workflow.

## Current branch comparison

The branch comparison is updated in the latest review entry below. Changes are confined to audit documentation, installer repository references, model-update credential handling, GitHub workflow hardening, tests, and GrokBot security fixes; the model-selection, detection, Ollama, chat, and removal features remain present.

## CI runner status — 2026-12-19

A push to `auditoria-seguridad` triggered the normal CI workflow, but all four matrix jobs ended in failure within seconds and GitHub reported empty step lists, no runner IDs, and no runner names. Therefore the unit-test and syntax-check steps did not run. This is a runner allocation / workflow-start failure, not evidence that the source tests passed or failed. Investigate GitHub Actions runner availability and workflow configuration before relying on CI results. Do not mark the code as tested based on these runs.

## Second review pass — 2026-12-19

### Confirmed issues corrected on this branch

1. **GrokBot local-only mode could leave a previous public tunnel running.** If the bridge was first started remotely and later invoked with `--local-only`, the prior tunnel PID and URL remained active. Local-only mode now terminates the recorded tunnel and removes its public URL from runtime state. A regression test was added.
2. **GrokBot inbox reads were unbounded and accepted non-regular filesystem objects.** A named pipe or special file could block a request, and a very large text file could consume excessive memory before truncation. Reads are now restricted to regular files and capped to a bounded byte read before decoding. A regression test rejects directories; the existing long-file test covers truncation.
3. **Hugging Face token could be forwarded by Python's default redirect handler.** The model-list refresh script used `urllib.request.urlopen` with an Authorization header. Python's default redirect behavior can carry that header to a different host. A same-origin redirect handler now strips Authorization on cross-origin or scheme/port changes. A local HTTP test verifies that a redirected destination does not receive the token.
4. **GitHub Actions used mutable version tags.** Checkout and setup-python actions are now pinned to the immutable commit SHAs corresponding to checkout v7.0.1 and setup-python v7.1.0 in CI, macOS CI, E2E and model-update workflows.
5. **Runtime catalog fallback pointed to the same external URL after removing the upstream repository URL.** The duplicate fallback has been removed. The updater now uses the primary catalog endpoint only; its generic fallback behavior remains testable with explicit alternate URLs. The stale test expectation for the original creator's repository was replaced.

### Important remaining risks

- GrokBot still uses a PID file as the source of process IDs. PID reuse or a modified `run.json` could cause stop operations to target an unrelated process. The next code change should validate process identity before terminating a PID, and the state file should be created atomically with restrictive permissions.
- The inbox path validation now bounds reads and rejects symlinks/non-regular files, but there remains a narrow time-of-check/time-of-use race on platforms without `O_NOFOLLOW`. Windows reparse-point handling needs separate validation.
- The threaded HTTP server now caps active request threads at 16, limits the accept backlog to 32 and applies a 15-second socket timeout. This reduces, but does not eliminate, remote resource-exhaustion risk.
- Installer downloads (Astral uv and Ollama) still execute third-party installers without verifying a pinned vendor signature or checksum. This is a supply-chain risk, not proof of malicious behavior.
- The installers now target the current public repository and default to the audited branch. CI validates their syntax; real installation and upgrade behavior still require disposable-VM testing.
- The external model catalog is trusted over HTTPS but has no project-controlled signature or pinned digest. Its model repository references are constrained to Hugging Face by the parser, but downloaded model weights remain untrusted artifacts.

### Test status

Regression tests were added for the local-only tunnel shutdown, non-regular inbox files, and cross-origin credential stripping. They have not yet been executed because the repository's GitHub Actions jobs continue to fail before a runner is assigned (no runner ID/name or step records are returned). The tests are therefore **added but unverified**.

6. **GrokBot request-thread exhaustion.** The bridge used an unbounded `ThreadingHTTPServer`. A reachable endpoint could create many request threads and exhaust resources. The server now caps active request threads at 16, limits the accept backlog to 32, and applies a 15-second socket timeout. Normal single-user model requests remain supported; excess concurrent connections are closed.

## Third review pass — 2026-12-19

### Additional GrokBot process-management fixes

- `run.json` is now parsed defensively; non-object JSON is ignored.
- Runtime state is written through a temporary file and atomic replacement, with restrictive POSIX permissions.
- Process status and termination now require a positive integer PID and a command line matching the exact project `uai.py` path, the GrokBot `serve` command, and the recorded port. Tunnel termination also requires a `cloudflared tunnel` command targeting the recorded loopback port.
- Windows process liveness is checked through the Windows process query; the implementation deliberately avoids `os.kill(pid, 0)` on Windows because that signal value is not a safe cross-platform existence probe there.
- Missing or malformed recorded ports fail closed: the process is not considered owned and will not be terminated.
- A regression test covers process identity checks and verifies that an unrelated process is not killed.

### Repository content review

- Reviewed all 20 application Python modules, the two installers, model-list updater, GitHub workflows, test modules, documentation/agent instruction files, chart/diagram scripts, and structured JSON data.
- The model catalog contains 381 entries. All model repository identifiers checked matched the expected `org/repo` pattern. The model command strings are descriptive Ollama references; the application parses these references and does not execute the command strings from the catalog.
- The inspected JSON data and static chart/diagram scripts contained no embedded shell commands, script payloads, or unexpected external host references. Chart/diagram rendering scripts use local Playwright/Chromium for build-time screenshots.
- Static image and font assets are non-executable content; their binary contents and metadata have not been independently forensically analyzed.

### Current test limitation

The latest CI jobs still terminate before any runner is assigned. GitHub returns no runner ID/name, no step list, and no downloadable job log. The repository's tests therefore remain unexecuted in GitHub Actions. Rapid commits also cancelled some earlier runs through the branch concurrency policy; the final run for each stable commit still failed before steps started. This does not indicate a code-test failure, but it prevents validation.

### Remaining work

- Add tests for malformed runtime-state files and process identity on Windows, Linux, and macOS.
- Review installer archive extraction and temporary-file handling on Windows and POSIX in disposable environments.
- Verify vendor signatures/checksums for uv and Ollama. Cloudflared now uses GitHub's published SHA-256 digest; an independent Cloudflare signature would provide stronger provenance.
- Review the full model-update pipeline and external catalog provenance; add a signed or independently verifiable catalog manifest if a suitable signing workflow can be established.
- Add a bounded, credential-free static-analysis and dependency-audit workflow, then resolve the GitHub runner allocation problem.
- The full unit suite has passed in CI; run installation, upgrade and uninstallation tests in disposable VMs with network monitoring.
- Review Ollama's remote-host configuration and clearly warn when prompts are sent to a non-loopback server.

**Verdict remains: not yet proven safe; do not install this branch on a daily-use machine.** No malicious payload has been confirmed in the source reviewed so far.

### Restoring Cloudflared without removing the feature

The earlier safeguard that disabled automatic Cloudflared download has now been replaced. Automatic installation is restored, but the code now:

- Retrieves release metadata only from the official `cloudflare/cloudflared` GitHub API.
- Requires the exact platform asset name, an HTTPS download URL on `github.com`, the expected release path, a valid SHA-256 digest and a bounded asset size.
- Checks the downloaded byte count and SHA-256 digest against GitHub's release metadata before writing or running the binary.
- For macOS tarballs, reads only the single regular `cloudflared` member and never extracts the archive tree.
- Preserves the user's confirmation prompt and the optional public-tunnel feature.

This verifies the binary against GitHub's published release digest. It does **not** provide an independent Cloudflare code signature; trust still depends on Cloudflare's release process and GitHub's release metadata. If GitHub omits the digest, installation fails safely and the user can install Cloudflared manually from Cloudflare's official documentation.

### Updated GrokBot process hardening

The runtime-state and PID protections were strengthened further: status and termination now require the exact local `uai.py` path or the `cloudflared tunnel` command, together with the recorded loopback port. Invalid/missing ports fail closed. Runtime state uses atomic replacement and restrictive permissions. These changes have regression tests, but cross-platform execution is still pending.

### Functionality preservation — autostart

Autostart no longer forces local-only mode in every case. If the user has an active, verified public tunnel when enabling autostart, the login entry preserves that explicitly selected remote mode. If no verified tunnel is active, autostart remains local-only. This preserves the user's chosen behavior without silently enabling a public endpoint.

### Model-catalog terminal output

External model names, notes, labels and tags are now sanitized to remove terminal control characters and bidirectional text overrides before display. This reduces terminal spoofing risk if the remote model catalog contains hostile display strings. A regression test covers ANSI escape and bidi control characters.


## Validation update — 2026-12-20

- Repository visibility is public. Audited changes remain isolated on auditoria-seguridad; main was not changed.
- Installer defaults and README clone commands point to the current repository and the audited branch.
- CI run 71 for commit e0d534a6254a455dd39746e6ba99ff914d52c144 passed on Ubuntu 24.04 / Python 3.9, Ubuntu latest / Python 3.12, Windows / Python 3.9, and Windows / Python 3.12.
- Each job ran 315 unit tests and passed. Hardware detection, model listing, shell-installer syntax, and Windows PowerShell parsing also passed.
- Terminal-output sanitization was corrected to remove complete ANSI sequences before remaining control and bidirectional characters. GrokBot inbox directory entries are rejected before opening.
- CI now explicitly compiles the Python sources using python -m compileall -q uai tests uai.py.

### Validation limits that remain

- CI does not execute install.ps1, install.sh, Ollama's installer, model downloads, or GrokBot tunnel setup. Disposable-VM installation, upgrade, removal, and network-capture tests remain outstanding.
- uv and Ollama vendor installers still lack project-enforced pinned signature/checksum verification.
- The external model catalog has no project-controlled signature or immutable manifest digest. Model weights remain untrusted external artifacts.
- Windows reparse-point / TOCTOU handling for the GrokBot inbox needs dedicated testing.
- Ollama remote-host configuration still needs review and an explicit warning when prompts leave the local machine.

Current assessment: source fixes and the non-installing test matrix are validated. Security is still NOT CERTIFIED; successful unit tests do not prove that third-party installers or model artifacts are safe.


### Final CI confirmation — 2026-12-20

CI run 72 for commit 78c0a31190e6db0bf9e555132d1687754978cea2 completed successfully. The new Python compileall step passed on Ubuntu and Windows; all four platform/Python jobs again passed the 315-test suite, hardware detection, model listing, and installer syntax checks. The Windows README command now uses the installer's documented PowerShell execution-policy bypass. This remains a syntax-and-unit-test validation, not a real installation test.
