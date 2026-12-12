# ASA Server Manager architecture

[Product direction](PRODUCT.md) · [Project standards](../AGENTS.md) · [Install and update commands](../README.md)

## Roles and ownership

| Role | What it owns | Source | Default install |
| --- | --- | --- | --- |
| **Node** | One ARK: Survival Ascended instance. Runs the local panel, manages the game service and configuration, and handles saves, backups, logs, and RCON. | [`Node/server_node`](../Node/server_node/) | `/opt/asa-node`, port `8000`, user `asa_web_app` |
| **Controller** | The registered Node list, invitations, central management, and optional shared cluster infrastructure. | [`Controller/server_controller`](../Controller/server_controller/) | `/opt/asa-controller`, port `8010`, user `asa_manager_web_app` |

Both are .NET 10 Blazor Web Apps using Interactive Server rendering and EF Core with separate SQLite databases. A browser can use a Node directly. In a managed setup the browser can use Controller instead; Controller talks to each Node's HTTP API and SignalR hubs. Each Node still runs and owns its game server.

```text
Browser → Node panel → local files, systemd and RCON → ARK
Browser → Controller panel → Node HTTP API / SignalR → same Node services
Node → Controller invitation endpoints → VPN or NFS configuration
```

Use separate guests or hosts for the roles by default: both panels install a unit named `asa-webapp.service`, both register `update`, and their optional VPN setup uses `wg0`.

## Provision the guest, install the panel, run the game

| Step | Entry point | What happens |
| --- | --- | --- |
| Provision a VM | [`install_on_host.sh`](../install_on_host.sh), on Proxmox | The wizard selects a role, storage, and network (DHCP by default). It copies a checksum-verified Debian 13 disk image, writes the NoCloud configuration into the copy using `virt-customize`, and imports it as the boot disk without a separate ISO. Cloud-init runs the role installer inside the VM. Git runs in the guest. The wizard sets up root console autologin and guest SSH on port `22`, prints the generated password on the host at completion, and records provisioning output in the guest at `/var/log/asa-provision.log`. |
| Install the panel | [`install.sh`](../install.sh) → [Node setup](../Node/setup-server-webapp.sh) or [Controller setup](../Controller/setup-asa-server-controller.sh), as root on Debian | The role script reads its `requirements/system-packages.txt`, prepares the service account and runtime, checks out the configured repository, publishes the panel, and starts `asa-webapp.service`. Node setup prepares the ARK unit and its symlink. |
| Configure and start ARK | Node's **Install**, **Server Config**, and **Game Shell** pages | [Install All](../Node/server_node/Services/InstallStateService.cs) keeps an existing usable Proton installation, installs SteamCMD, applies the start script and game unit, and ensures `asa.env` exists. Map and launch settings belong in the Node panel. Enabling the game unit registers it for boot; starting the game is a separate action. |

The game unit lives at `/opt/asa-node/systemd/asa.service` and is linked from `/etc/systemd/system/asa.service`. The [unit template](../Node/server_node/Templates/Install/asa.service) runs SteamCMD as `ExecStartPre` to install or validate app `2430930` under `/opt/asa-node/server`. Then [start-asa.sh](../Node/server_node/Templates/Install/start-asa.sh) reads `server/asa.env` and `proton/proton.env` and runs `ArkAscendedServer.exe` through the selected GE-Proton version. SteamCMD, Proton, and ARK all run as `asa_web_app` under this unit.

[ProtonInstallService](../Node/server_node/Services/ProtonInstallService.cs) resolves archives from GitHub release metadata and keeps the release tag as the installed version. OS libraries needed by Proton belong in the [Node package manifest](../Node/requirements/system-packages.txt).

## What persists and what `update` replaces

| State | Location on an installed guest |
| --- | --- |
| Node users, API keys, and RCON action mappings | `/opt/asa-node/data/asa-manager.db` |
| Node game files, saves, and settings | `/opt/asa-node/server/`; launch settings in `asa.env`, game INIs under `ShooterGame/Saved/Config/WindowsServer/` |
| Node tools, backup archives, and cluster state | Under `/opt/asa-node/`: `steam/`, `proton/`, `backup/`, `vpn/`, `nfs/`, and `cluster/` |
| Controller users, registered Nodes, invitations, cluster settings, and mod metadata | `/opt/asa-controller/data/managerwebapp.db` |
| Controller VPN and NFS files | Under `/opt/asa-controller/`: `vpn/`, `nfs/`, and `cluster/` |
| Replaceable panel checkout and build | `webapp/src/` and `webapp/publish/` under the role's `/opt` directory |

Each panel runs EF migrations on startup. The installed [`update`](../update.sh) command has the role, repo, and branch set by setup. It runs the [Node](../Node/update-asa-server-webapp.sh) or [Controller](../Controller/update-asa-server-controller.sh) updater, which fetches and stages that panel, swaps the publish directory, and restarts `asa-webapp.service`. The wrapper checks the local web response and retains `publish-prev` when the check fails. ARK's Steam update happens separately on game service startup.

Setup also installs root-owned updater scripts and a package-list copy under `/usr/local/lib/asa-server-manager/<role>/`. A Git update refreshes the app source, so edits to the repo's package list, sudoers generation, or OS helpers need an explicit way to reach existing guests. For example, Node's `--repair-cluster` refreshes the installed cluster helpers, units, and sudoers; it is separate from the normal panel rebuild.

## Managed requests and live state

- **Local browser login:** Each panel has its own cookie session and user database. Node uses ASP.NET Core Identity; Controller has its own login service and user model.
- **Remote actions:** Controller's [RemoteAdminHttpClient](../Controller/server_controller/Services/RemoteAdminHttpClient.cs) sends `X-Api-Key` to [Node admin controllers](../Node/server_node/Controllers/Admin/). The standard enrolled Node is reached by HTTP on its management port over WireGuard. For example, [RemoteServerConfigService](../Controller/server_controller/Services/RemoteServerConfigService.cs) sends `PATCH /api/admin/server-config` to the Node service that owns `asa.env`. Controller's mod catalog and per-server mod records represent metadata and observed configuration; ARK launch mod IDs come from the Node's configuration.
- **Live reads:** Node publishes public status separately from admin host metrics and install progress. `/hubs/asa-state` is public; `/hubs/admin-state` and `/hubs/admin-install-state` validate `X-Api-Key` on connection. Controller's server-side clients consume [Node hub](../Node/server_node/Hubs/) events separately from the browser's Blazor session. Events can carry a snapshot or trigger a fresh HTTP read, as `ServerInfoUpdated` does in [RemoteServerInfoService](../Controller/server_controller/Services/RemoteServerInfoService.cs).

For a payload or route change, check the Node endpoint and its callers together. Node HTTP request models live in [`Contracts/`](../Node/server_node/Contracts/); Controller has its own client-side models. An accepted invite, a reachable Node, and a running ARK process are separate states.

## Optional VPN and shared storage

1. **Prepare tools.** Controller has an optional cluster server setup; Node has an optional cluster client setup. A standalone Node needs neither. Installing the Node tools supplies the packages for WireGuard and NFS; invitations apply the configuration.
2. **Claim a VPN invite.** Controller's [InvitationService](../Controller/server_controller/Services/InvitationService.cs) generates the peer configuration and Node API key. The Node operator pastes the one-time invite URL. [VpnConfigService](../Node/server_node/Services/VpnConfigService.cs) fetches it, saves `vpn/wg0.conf` and the API key, saves the cluster ID, and applies WireGuard using the system `wg0.conf` link. The invite is marked used when fetched; this alone does not confirm that the tunnel works.
3. **Claim an NFS invite if shared storage is needed.** Controller's [NfsService](../Controller/server_controller/Services/NfsService.cs) prepares the export of `/opt/asa-controller/cluster` and supplies the client configuration. Node's [NfsConfigService](../Node/server_node/Services/NfsConfigService.cs) saves `nfs/client.mount.conf` and uses the [apply helper](../Node/server_node/Templates/Cluster/apply-nfs-client-config.sh) to update `/etc/fstab` and enable the retry timer. The [mount helper](../Node/server_node/Templates/Cluster/mount-cluster-share.sh) checks for a route through `wg0` before trying the mount. Node stores `/opt/asa-node/cluster` from the standard invite as its ARK cluster directory; an applied invite is not proof that the share mounted.

The Node claims each invite with the one-time token in the URL. This is separate from both a browser login and the persistent Node API key. Controller marks the invite used when it serves the configuration, before the Node finishes applying it.

## Permissions and troubleshooting

Root provisions and administers the machine. The panels and game have their own service accounts. When a panel needs a system action, its command and arguments must match the `NOPASSWD` entry written by its role's setup script. Compare the app call (`sudo -n`), installed helper or binary, and `/etc/sudoers.d/` policy as one unit.

| Symptom | Start here |
| --- | --- |
| VM boots but the panel never comes up | Guest `/var/log/asa-provision.log`, then the `asa-webapp.service` journal. |
| Game is still starting or repeatedly restarting | `asa.service` journal: identify whether SteamCMD (`ExecStartPre`) or the Proton/ARK launch (`ExecStart`) failed. SteamCMD success confirms game files, not game startup. |
| VPN or shared storage fails | Node **Cluster** page for invite/apply errors; `wg-quick@wg0` for the tunnel, `asa-cluster-mount.service` and the mount unit for NFS. Node [LogsService](../Node/server_node/Services/LogsService.cs) reads these journals. Check the actual mount with `findmnt` before assuming the directory is shared. |
| Panel shows a sudo error | Check the exact command as `asa_web_app` or `asa_manager_web_app`. In particular, `systemd-escape --path --suffix=mount /opt/asa-node/cluster` supplies the mount unit name; sudoers must match the literal backslash in it. |

## Where to work

In each app, `Program.cs` wires up authentication, database, endpoints, and services. `Components/Pages/` contains the operator workflows and their help text; `Services/` implements operations; `Data/` owns the SQLite model and migrations; `Templates/` contains integration files applied by setup or the panel. For inherited behavior, compare the sibling standalone repos `ASA_Server_Manager_Server` and `ASA_Server_Manager_Control`, including their UI text, scripts, and sudo rules. Use the combined repo's paths and role boundaries when making changes.

Make CSS changes in the affected app's `Styles/app.css` and Razor components. The tracked `wwwroot/app.css` is generated; both bundles currently report Tailwind `4.2.2`. The build regenerates it only if that app has `tools/tailwindcss`.
