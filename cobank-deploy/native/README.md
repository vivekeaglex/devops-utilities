# coBank — native deployable (Windows)

One folder runs the whole application. The backend API and the web frontend are served together
on one port (default **9001**) by a single native executable, `cbsapi.exe`. **No Java is needed** —
the exe is self-contained.

```
cbsapi.exe      the whole backend + API as one native Windows binary
*.dll           support libraries the exe needs — keep them in this folder
static\         the web frontend (served by the exe)
start.bat       start (double-click or cmd); start.ps1 for PowerShell
stop.bat        stop the app and its tunnel; stop.ps1 for PowerShell
fingerprint.bat print this machine's fingerprint (for licensing) → fingerprint.txt
.env.example    settings template → copy to .env
license.key     your per-machine license (you add this — see Licensing below)
```

## Requirements on this machine

| Needed | For | Install |
|---|---|---|
| **PostgreSQL** reachable from this machine | always | local or hosted; an empty database is fine (the schema is created on first start) |
| **cloudflared** | only for the optional public link | `winget install Cloudflare.cloudflared`, or start with `-NoTunnel` |

Windows 64-bit. **No Java, Node, Maven or source code** — none of it is needed or shipped.

## Licensing (one-time, per machine)

coBank is locked to the machine it runs on. Before the first start:

1. Run **`fingerprint.bat`** (double-click). It prints this machine's fingerprint and saves it to
   `fingerprint.txt`.
2. Send that fingerprint to your vendor.
3. They return a **`license.key`** file. Put it in this folder (next to `cbsapi.exe`).

Without a valid `license.key` for this machine, the app refuses to start and reprints the
fingerprint. A license issued for one machine will not work on another.

## Run

1. Copy `.env.example` to `.env` and set the database URL, user and password.
2. Make sure `license.key` is in this folder (see Licensing).
3. Start:

   | | With public link | Local only |
   |---|---|---|
   | Double-click / cmd | `start.bat` | `start.bat -NoTunnel` |
   | PowerShell | `powershell -ExecutionPolicy Bypass -File .\start.ps1` | add `-NoTunnel` |

   Another port: `start.bat -Port 9100`.

4. Open `http://localhost:9001` (or the printed `https://….trycloudflare.com` link, also saved in
   `public-url.txt`). Ctrl+C stops the app and the tunnel together.

## Stop

From another window (or Ctrl+C in the one running it):

| | Command |
|---|---|
| Double-click / cmd | `stop.bat` (or `stop.bat -Port 9100`) |
| PowerShell | `powershell -ExecutionPolicy Bypass -File .\stop.ps1` |

Stop touches only the coBank `cbsapi.exe` on that port and its Cloudflare tunnel; other programs
keep running.

## Troubleshooting

- **"No license.key in this folder"** — run `fingerprint.bat`, send the value to your vendor, and
  place the `license.key` they return in this folder.
- **"License is locked to a different machine"** — the license was issued for another machine’s
  fingerprint. Re-run `fingerprint.bat` here and request a license for that value.
- **Port already in use** — another copy is running; run `stop.bat`, or pick another port.
- **Database error at start** — check the three `SPRING_DATASOURCE_*` values in `.env` and that the
  database accepts connections from this machine.
- **A security prompt about cbsapi.exe** — it is an unsigned native build; allow it, or have your
  vendor code-sign the exe for smoother distribution.
