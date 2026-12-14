# coBank — deployable package

One folder runs the whole application: the Spring Boot API and the web frontend are served
together on one port (default **9001**), and an optional Cloudflare quick tunnel gives a public
`https://….trycloudflare.com` link.

```
app.jar        backend (API) — also serves the frontend
static/        built web frontend
start.sh       start on Linux / macOS (or Git Bash on Windows)
start.ps1      start on Windows PowerShell
start.bat      start on Windows (double-click or cmd)
stop.*         stop the app and its tunnel   (stop.sh / stop.ps1 / stop.bat)
restart.*      stop, then start again        (restart.sh / restart.ps1 / restart.bat)
.env.example   settings template → copy to .env
Dockerfile     optional: run as a container
```

## Requirements on the target machine

| Needed | For | Install |
|---|---|---|
| **Java 21+** (JRE is enough) | always | Windows: `winget install EclipseAdoptium.Temurin.21.JRE` · Ubuntu/Debian: `sudo apt install openjdk-21-jre-headless` · macOS: `brew install --cask temurin@21` |
| **PostgreSQL** reachable from the machine | always | local or hosted (e.g. Neon); an empty database is fine |
| **cloudflared** | only for the public link | Windows: `winget install Cloudflare.cloudflared` · Linux: see https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/ · macOS: `brew install cloudflared` |

Node, Maven and the source code are **not** needed.

## Run

1. Unzip anywhere.
2. Copy `.env.example` to `.env` and set the database URL, user and password.
3. Start:

   | Platform | With public link | Local only |
   |---|---|---|
   | Linux / macOS | `bash start.sh` | `bash start.sh --no-tunnel` |
   | Windows (cmd / double-click) | `start.bat` | `start.bat -NoTunnel` |
   | Windows PowerShell | `powershell -ExecutionPolicy Bypass -File .\start.ps1` | add `-NoTunnel` |

   Another port: `bash start.sh --port 9100` or `start.bat -Port 9100`.

4. Open `http://localhost:9001` (or the printed `https://….trycloudflare.com` link, also saved in
   `public-url.txt`). Ctrl+C stops the app and the tunnel together.

## Stop and restart

Run these from **another** window than the one running the app (or press Ctrl+C there to stop):

| Platform | Stop | Restart |
|---|---|---|
| Linux / macOS | `bash stop.sh` | `bash restart.sh` |
| Windows (cmd / double-click) | `stop.bat` | `restart.bat` |
| Windows PowerShell | `powershell -ExecutionPolicy Bypass -File .\stop.ps1` | `… -File .\restart.ps1` |

Both take the same port option as start (`--port 9100` / `-Port 9100`); restart also takes
`--no-tunnel` / `-NoTunnel`. Stop touches only the coBank java process and the Cloudflare tunnel
for that port; other Java programs and tunnels keep running. Restart starts the app again in the
window you ran it from.

The public link is new on every start (Cloudflare quick tunnels are temporary). For a fixed
address, use a named Cloudflare tunnel on your own domain, or put the app behind your own
reverse proxy on port 9001.

## Run with Docker (optional)

```
docker build -t cobank .
docker run -d --name cobank -p 9001:9001 --env-file .env cobank
```

Inside a container, a database on the host is `host.docker.internal`, not `localhost`.
For a public link from the host: `cloudflared tunnel --url http://localhost:9001`.

## Troubleshooting

- **`java` not found / version below 21** — install Java 21 (table above) and open a new terminal.
- **Port already in use** — another copy is running; run `stop.bat` / `bash stop.sh`, or pick another port.
- **Cloudflare "Error 1016" right after start** — the new link is still propagating; retry in a minute.
- **App stops at start with a database error** — check the three `SPRING_DATASOURCE_*` values in `.env`
  and that the database accepts connections from this machine.
