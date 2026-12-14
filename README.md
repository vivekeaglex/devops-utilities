# devops-utilities

Build, packaging and deployment tooling, kept separate from application source.

## cobank-deploy

Everything needed to ship the **coBank** core-banking system to an on-prem client — in two
flavours — plus the per-client node-locked licensing workflow.

| Flavour | What the client gets | Client needs | Build with |
|---------|----------------------|--------------|------------|
| **Native** (source-protected) | `cbsapi.exe` + DLLs, no `.class` files to decompile | PostgreSQL + a `license.key` you issue | `cobank-deploy\build-native.bat` → `package-native.ps1` |
| **JVM jar** | `app.jar` + frontend | a JVM + PostgreSQL | `cobank-deploy\build-deployable.ps1` (`.sh` for Linux/macOS) |

Both bundle the built frontend, start/stop scripts and a Cloudflare quick-tunnel option.

### Important: this repo builds the sibling source repos

The build scripts compile the separate **coBankBackend** (and **coBankFrontend**) checkouts. They
default to:

- backend  → `C:\vc\github\coBankBackend`
- frontend → `C:\vc\github\coBankFrontend`

Override with `BACKEND_DIR` / `-BackendDir` and `--frontend-dir` / `-FrontendDir`.

### Guides

- `cobank-deploy/README-native.md` — vendor runbook for the native build + licensing.
- `cobank-deploy/README.md` — the client-facing instructions packaged into each bundle.

### Secrets

- `cobank-deploy/.license-vendor/vendor-private.key` is the Ed25519 **license signing key**. It is
  gitignored and must **never** be committed or shipped.
- `out/` and any `.env` are gitignored (the `.env` carries the database password).
