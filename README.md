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
bash -c "$(curl -fsSL https://raw.githubusercontent.com/DragoQC/ASA-Server-Manager/main/install.sh)"
```

The installer prompts you to choose what to install. From an existing checkout, run `bash install.sh` as root.

## Install from a Proxmox Host

Run this in the **Proxmox node's root shell**:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/DragoQC/ASA-Server-Manager/main/install_on_host.sh)"
```

The wizard asks for Node or Controller, then shows how much space is free on each eligible storage. The recommended disk size is prefilled and can be changed. DHCP is the default; **Advanced** lets you set the VM ID, hostname, CPU, RAM, VLAN, and static IPv4 address, gateway, and DNS.

Press **Enter** to accept a choice, or press **Tab** to move between **OK**, **Back**, and **Cancel**. Back keeps your entries. On the final review screen, select **OK** to create the VM.

After you confirm, the wizard reuses the verified Debian 13 disk image, `debian-13-genericcloud-amd64.qcow2`. It prefers the `local` ISO storage for the cache, then another active ISO storage, then `/var/cache/asa-server-manager` if none is available. It adds the first-boot configuration to a temporary copy of the disk and imports that disk into the VM. No per-VM ISO or CD drive is needed. Select your map and finish the ARK game setup in the Node panel.

The host needs `virt-customize` (`apt install libguestfs-tools`) to prepare the disk. The Debian VM needs internet access and installs Git inside the guest to download and update ASA Server Manager.

The Proxmox VM console opens a root shell automatically. To connect directly to the VM over SSH on port 22, use `root` and the eight-character password printed in the Proxmox shell at the end of setup. To also give the `debian` user key-based SSH access, set `ASA_SSH_PUBLIC_KEY_FILE` before running the wizard. If setup fails, the VM is kept and the installer log is at `/var/log/asa-provision.log` in the guest.

### How much disk space?

The [Steam dedicated server manifest](https://api.steamcmd.net/v1/info/2430930) for build `27074209` (December 2, 2026) reported **11.5 GiB installed**, including the Windows redistributables. The official maps share this download; their saves and any extra mods grow separately. The project's current published panels use about **42 MiB for Node** and **39 MiB for Controller**, before Debian, .NET, and Proton.

| Setup | Suggested VM disk | What it covers |
| --- | ---: | --- |
| Node | **40 GiB** | 12 GiB game files, 8 GiB Debian and tools, 12 GiB update staging, and 8 GiB saves and logs |
| Controller | **12 GiB** | Debian, the panel, updates, and data |

You can choose less than the suggested size as long as the Debian image fits. Add more space if you plan to keep backups or run substantial mods.

## Update

Run `update` inside the VM as root or a member of the `sudo` group. It pulls the installed role's Git source and rebuilds that panel. It doesn't update the other role or reinstall ARK.

If your Node was installed before the cluster retry fix, run the following once inside the Node VM as root. This refreshes the installed cluster units, helpers, and sudo policy, then updates the panel:

```bash
checkout="$(mktemp -d)"
git clone --depth 1 https://github.com/DragoQC/ASA-Server-Manager.git "$checkout" \
  && bash "$checkout/Node/setup-server-webapp.sh" --repair-cluster \
  && update
rm -rf -- "$checkout"
```

## Install Options

| Role | What it does | Install directory | Default web port |
| --- | --- | --- | --- |
| [Node](Node/) | Runs on a game server host and manages one ARK server. | `/opt/asa-node` | `8000` |
| [Controller](Controller/) | Provides a central panel for managing multiple Nodes. | `/opt/asa-controller` | `8010` |

The application projects are in `Node/server_node/` and `Controller/server_controller/`.

Node can be used on its own. Add Controller on a separate host or container when you want to manage Nodes from one panel.

See the [product direction](docs/PRODUCT.md), [architecture](docs/ARCHITECTURE.md), and [contributor instructions](AGENTS.md).
