# Working on ASA Server Manager

Read [the project direction](docs/PRODUCT.md) and [the architecture](docs/ARCHITECTURE.md) before changing a workflow, a deployment default, or the boundary between the two apps.

## Where to work

- `Node/server_node/` is the standalone web panel and API for one ARK: Survival Ascended server.
- `Controller/server_controller/` is the optional central panel for managing multiple Nodes.
- `install.sh` selects a role and delegates to the setup script under `Node/` or `Controller/`. Each role also has its own updater.

## Defaults and boundaries

- Keep setup and operation simple. Add only what the operator needs. Use the standalone `ASA_Server_Manager_Server` and `ASA_Server_Manager_Control` repos as references for working behavior. Before changing an inherited workflow, compare its UI and help text, scripts, service accounts, commands, and permissions.
- Keep Node useful on its own. A standalone install must work without Controller, WireGuard, NFS, or other integrations the user hasn't chosen. Make optional setup explicit and explain what it changes and what it unlocks.
- Keep game-server operations on Node. Controller requests changes over the Node API and subscribes to live state over SignalR. When changing a route, payload, auth requirement, or hub event, check both the producer and its consumers.
- Preserve existing configuration, SQLite data, and game saves through updates. Follow the existing migration flow for schema changes and check behavior with existing data as well as a fresh database. Keep credentials and runtime state out of Git.
- Reuse existing Razor components and services. Fix the affected workflow in place; keep unrelated rewrites and dependency upgrades separate.

## Installation and privileges

- Administer the Proxmox host and guest as root. A VM created by `install_on_host.sh` opens a root shell on the Proxmox console. Enable root SSH on port 22 in the guest with a random eight-character password. Print it at the end of the installer on the Proxmox host; keep the plaintext out of files and logs. Do not configure host SSH, port forwarding, or public exposure.
- Run the Node panel and ARK as `asa_web_app` and the Controller panel as `asa_manager_web_app`. Follow the existing pattern for NFS, WireGuard, systemd, and journal reads: grant only the required commands with `NOPASSWD`, call them with `sudo -n`, and match the installed paths and arguments exactly. Keep privileged helpers in root-owned locations.
- Keep useful logs for install, updates, game startup, and opted-in integrations. Show the error from a failed command in the panel. If a fix changes an installed helper, unit, or sudo rule, make sure it can reach existing guests.

## Tailwind and UI

- Keep setup and management screens clear: say what an action does, what it needs, and what the user gets afterward. Show useful progress and actionable errors for long-running or failed work.
- Load `tailwind-admin-ui` when available for UI implementation or review. Work in the role's Razor components and `Styles/app.css`; regenerate the tracked `wwwroot/app.css` rather than editing it by hand. Confirm the Tailwind CLI version and make sure new classes are generated. A successful .NET build can still be using stale CSS if the CLI is missing.
- Keep layout and spacing consistent with the role's shared components on a 4px rhythm: page layout owns gutters, panels own insets, and controls own their internal spacing. Preserve the role's existing visual identity unless a redesign is agreed.

## Verification

Build the affected role from the repository root with the .NET 10 SDK. Build both for changes that touch their integration:

```bash
dotnet build Node/server_node/server_node.sln
dotnet build Controller/server_controller/server_controller.sln
```

- Check changed Bash scripts with `bash -n`. Run installers and live VM checks only over SSH on Proxmox NODE1, using the designated test VM. Keep Git in the guest and leave unrelated VMs alone. For permission changes, verify the exact command as the service account.
- For UI changes, capture before and after in a browser. Check affected states, keyboard/focus, contrast, responsive widths from 320 to 1440px, short landscape, and zoom/reflow. Check the affected locales and themes that the role supports; report unavailable coverage.
