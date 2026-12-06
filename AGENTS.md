# Working on ASA Server Manager

Read [the project direction](docs/PRODUCT.md) and [the architecture](docs/ARCHITECTURE.md) before changing a workflow, a deployment default, or the boundary between the two apps.

## Where to work

- `Node/server_node/` is the standalone web panel and API for one ARK: Survival Ascended server.
- `Controller/server_controller/` is the optional central panel for managing multiple Nodes.
- `install.sh` selects a role and delegates to the setup script under `Node/` or `Controller/`. Each role also has its own updater.

## Defaults and boundaries

- Keep Node useful on its own. A standalone install must work without Controller, WireGuard, NFS, or other integrations the user hasn't chosen. Make optional setup explicit and explain what it changes and what it unlocks.
- Keep game-server operations on Node. Controller requests changes over the Node API and subscribes to live state over SignalR. When changing a route, payload, auth requirement, or hub event, check both the producer and its consumers.
- Preserve existing configuration, SQLite data, and game saves through updates. Follow the existing migration flow for schema changes and check behavior with existing data as well as a fresh database. Keep credentials and runtime state out of Git.
- Reuse existing Razor components and services. Fix the affected workflow in place; keep unrelated rewrites and dependency upgrades separate.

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

- Check changed Bash scripts with `bash -n`. Exercise install or update behavior on a disposable Debian 13 host or container when the change requires it.
- For UI changes, capture before and after in a browser. Check affected states, keyboard/focus, contrast, responsive widths from 320 to 1440px, short landscape, and zoom/reflow. Check the affected locales and themes that the role supports; report unavailable coverage.
