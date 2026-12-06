<p align="center">
  <img alt="ASA Server Manager green banner" src="https://capsule-render.vercel.app/api?type=waving&amp;height=220&amp;color=0:052e16,35:14532d,68:15803d,100:22c55e&amp;text=ASA%20Server%20Manager&amp;fontColor=ffffff&amp;fontSize=34&amp;fontAlignY=38&amp;desc=Manage%20ARK%3A%20Survival%20Ascended%20servers&amp;descAlignY=58" />
</p>

<p align="center">
  <img alt="Debian 13" src="https://img.shields.io/badge/Debian-13-15803d?style=for-the-badge&amp;logo=debian&amp;logoColor=white&amp;labelColor=14532d" />
  <img alt=".NET 10" src="https://img.shields.io/badge/.NET-10-15803d?style=for-the-badge&amp;logo=dotnet&amp;logoColor=white&amp;labelColor=14532d" />
  <img alt="Blazor" src="https://img.shields.io/badge/Blazor-Web_Panel-15803d?style=for-the-badge&amp;logo=blazor&amp;logoColor=white&amp;labelColor=14532d" />
  <img alt="SQLite" src="https://img.shields.io/badge/SQLite-Local_Storage-15803d?style=for-the-badge&amp;logo=sqlite&amp;logoColor=white&amp;labelColor=14532d" />
</p>

<h1 align="center">🦖 ASA Server Manager 🦕</h1>
<p align="center">Self-hosted web management for ARK: Survival Ascended servers.</p>

## Quick Install

Run these commands as **root** on Debian 13:

```bash
apt update && apt upgrade -y && apt install -y curl git ca-certificates
repo=DragoQC/ASA_Server_Manager; installer="$(curl -fsSL "https://raw.githubusercontent.com/${repo}/main/install.sh")" && REPO_URL="https://github.com/${repo}.git" bash -c "$installer"
```

The download command will work once this repository is published as `DragoQC/ASA_Server_Manager` on `main`. From an existing checkout, run `sudo bash install.sh`.

The installer prompts you to choose what to install. Use one role per host or container. Once installed, run `sudo update` to update that installation.

## Install Options

| Role | What it does | Default web port |
| --- | --- | --- |
| [Node](Node/) | Runs on a game server host and manages one ARK server. | `8000` |
| [Controller](Controller/) | Provides a central panel for managing multiple Nodes. | `8010` |

The application projects are in `Node/server_node/` and `Controller/server_controller/`.

Node can be used on its own. Add Controller on a separate host or container when you want to manage Nodes from one panel.

See the [product direction](docs/PRODUCT.md), [architecture](docs/ARCHITECTURE.md), and [contributor instructions](AGENTS.md).
