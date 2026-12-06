# Architecture

ASA Server Manager is one repository with two independently built and deployed .NET 10 Blazor Web Apps using Interactive Server rendering. Each role manages its own SQLite database with EF Core. There is no shared database.

| Role | Owns | App directory | Default web port |
| --- | --- | --- | --- |
| Node | One game server: install and update its game files, manage its systemd service, edit configuration, handle saves and backups, serve logs and metrics, and execute RCON commands. | [`Node/server_node/`](../Node/server_node/) | `8000` |
| Controller | Enrollment, the Node registry, central views and remote actions, and coordination of VPN and cluster settings. | [`Controller/server_controller/`](../Controller/server_controller/) | `8010` |

## How the roles communicate

```text
Standalone: Browser ──> Node ──> local ARK server

Managed:    Browser ──> Controller ── HTTP / SignalR ──> Node A ──> ARK server A
                                   └─ HTTP / SignalR ──> Node B ──> ARK server B
```

Node's local panel remains available when Controller is absent or offline. In managed mode, Controller sends API requests to registered Nodes for actions and reads, and connects to their SignalR hubs for live state. Node applies local changes and owns the actual server state. Controller uses the Node API for changes to game configuration, including mod IDs; it does not write Node files or access the Node database directly.

The Node's `Controllers/`, `Contracts/`, and `Hubs/` define its API and live state. The Controller's clients and remote-operation services are in `Services/`. Keep public status separate from authenticated admin operations. When changing an integration, verify the API or hub on Node and the corresponding behavior in Controller.

## Installation and optional infrastructure

The [root installer](../install.sh) selects Node or Controller and delegates to the role's setup script. The current target is Debian 13. Default installs use one role per host or container because names such as the application systemd service, WireGuard interface, and `update` command overlap. See the [Node](../Node/README.md) and [Controller](../Controller/README.md) READMEs for their deployment details.

The existing VPN invitation flow uses WireGuard, and the cluster sharing flow uses NFS. These support managed setups; neither package is part of the base Node package list. Optional setup actions should explain their dependencies and effects before making system changes. Whether to support other Controller-to-Node enrollment paths is still open.

**Current gap:** The [base Node installer](../Node/setup-server-webapp.sh) still creates or replaces `/etc/wireguard/wg0.conf` with a symlink and enables the cluster mount timer before the user opts in. Review those side effects when working on optional setup, including preserving any existing host WireGuard config.

## Frontend assets

Both roles maintain Tailwind input under `Styles/app.css` and serve the generated, tracked `wwwroot/app.css`. The checked-in bundles report Tailwind `4.2.2`. Each project builds CSS only when `tools/tailwindcss` exists in that app directory, so verify the actual CLI and generated output for UI changes. Node currently uses cyan accents and Controller uses purple.
