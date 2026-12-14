# coBank — native build & per-client licensing (VENDOR guide)

This covers producing the **native** (GraalVM) Windows deployable and locking each copy to one
client machine. The client bundle itself is documented in `native/README.md`; this file is
for you, the vendor. The native exe has **no `.class` files** to decompile — that is the point.

> **Layout note.** These scripts live in the `devops-utilities` repo, separate from the banking
> source. They build the **coBankBackend** checkout, which defaults to `C:\vc\github\coBankBackend`
> — override with the `BACKEND_DIR` env var (`build-native.bat`) or `-BackendDir` (the `.ps1`
> scripts). The frontend defaults to `coBankBackend\..\coBankFrontend`. Run the commands below from
> this `cobank-deploy\` folder. The native-image config they rely on (the Hibernate enhancement in
> `common/pom.xml`, the `native` Maven profile in `cbsapi/pom.xml`, and
> `LicenseVerifier.VENDOR_PUBLIC_KEY_B64`) lives in the coBankBackend repo.

## Build machine prerequisites (one-time)

- **GraalVM for JDK 25+** (Spring Boot 4's reachability metadata needs GraalVM 23+; CE 21 builds an
  exe that fails to boot). Install, then either set `GRAALVM_HOME` or put it under
  `C:\Program Files\Java\graalvm*`.
- **Build Tools for Visual Studio** (2019/2022/2026) with the **Desktop development with C++**
  workload (provides MSVC `cl.exe`). `build-native.bat` finds it via `vswhere`.
- **Smart App Control (SAC) OFF.** SAC blocks native-image's unsigned helper exes with
  `CreateProcess error=4551` (GraalVM mislabels this "antivirus"). Turn it off in Windows Security →
  App & browser control → Smart App Control, then reboot. (It only exists on some Windows 11
  installs; turning it off is permanent.)
- If Windows Defender quarantines a build helper, exclude the scratch dir (`C:\vc\graal-tmp` by
  default) in Defender, or set `GRAAL_TMP` to an excluded folder.

Why the exe needs none of this on the **client**: the client just runs a finished binary.

## 1. Vendor key pair (one-time, ever)

The license is signed with an Ed25519 key. Generate the pair once and keep the private key offline:

```
java license\com\eaglex\cbs\devops\IssueLicense.java keygen .license-vendor
```

This writes `.license-vendor\vendor-private.key` + `vendor-public.key` and prints the public
key. The public key is already embedded in `LicenseVerifier.VENDOR_PUBLIC_KEY_B64` (in the
coBankBackend repo); if you generate a **new** pair you must paste the new public key there and
rebuild. **Never commit or ship `vendor-private.key`.** (`.license-vendor/` holds the current pair;
it is gitignored in this repo.)

## 2. Build the native exe

```
build-native.bat
```

Installs the enhanced `common` module, then compiles `cbsapi\target\cbsapi.exe` under `BACKEND_DIR`
(several minutes).
The build also emits sidecar DLLs (`awt.dll`, `fontmanager.dll`, `jvm.dll` shim, …) that must ship
**with** the exe.

> Hibernate note: native runtime disables Hibernate's bytecode provider, so lazy associations need
> build-time enhancement. That is configured in the coBankBackend repo's `common/pom.xml`
> (`org.hibernate.orm:hibernate-maven-plugin`, `enhance`); nothing to do per build.

### Build in GitHub Actions instead (keeps Smart App Control on)

If your machine has Smart App Control on, build on a GitHub-hosted Windows runner instead:
`.github/workflows/build-native.yml` does the same two Maven steps as `build-native.bat`
(GraalVM for JDK 25 + the runner's MSVC).

1. One-time: add a repository secret `BACKEND_REPO_TOKEN` in this repo (Settings → Secrets and
   variables → Actions) holding a fine-grained PAT with **Contents: Read-only** on
   `AdminEagleX/coBankBackend`.
2. Push the coBankBackend native config (the `native` profile in `cbsapi/pom.xml`, the Hibernate
   enhancement in `common/pom.xml`) to the branch you want to build. CI builds what is on GitHub,
   not your local working copy.
3. Actions → **Build native exe** → Run workflow, choosing the backend branch (default `develop`).
4. Download the `cbsapi-native-windows-x64` artifact and extract it into
   `coBankBackend\cbsapi\target\`, then run `package-native.ps1` (without `-Build`) as below.

## 3. Package the client bundle

```
powershell -ExecutionPolicy Bypass -File package-native.ps1          # uses the built exe
powershell -ExecutionPolicy Bypass -File package-native.ps1 -Build   # compile first, then package
powershell -ExecutionPolicy Bypass -File package-native.ps1 -SkipFrontend
```

Produces `out\cobank-native\` and a shareable `out\cobank-native-<stamp>.zip`
(without `.env`, `license.key` or logs). Hand the zip to the client.

## 4. Issue a license for a client machine

The client runs `fingerprint.bat` in their unzipped folder and sends you the 64-char fingerprint.
Then:

```
powershell -ExecutionPolicy Bypass -File issue-license.ps1 -ClientId ACME -Fingerprint <value> -Expires 2027-12-31
```

Send the resulting `license.key` back; the client drops it next to `cbsapi.exe`. On start the app
verifies the signature **and** that the fingerprint matches this machine, else it refuses to start.

## End-to-end summary

```
vendor:  build-native.bat  ->  package-native.ps1  ->  cobank-native-<stamp>.zip  ->  client
client:  unzip -> fingerprint.bat -> send fingerprint ------------------------------>  vendor
vendor:  issue-license.ps1 -> license.key ------------------------------------------>  client
client:  license.key beside cbsapi.exe -> set .env -> start.bat -> runs on :9001
```

## Optional hardening

- **Code-sign `cbsapi.exe`** so Windows SmartScreen/clients don't warn on an unknown publisher.
- **`-H:AdvancedObfuscation`** (experimental GraalVM option) further obfuscates remaining symbol
  names in the binary. Native already removes bytecode; this is extra.
