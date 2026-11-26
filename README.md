# ASA Server Manager

Manage ARK: Survival Ascended servers from one repository with two install options:

| Role | What it does | Default web port |
| --- | --- | --- |
| [Node](Node/) | Runs on a game server host and manages one ARK server. | `8000` |
| [Controller](Controller/) | Provides a central panel for managing multiple Nodes. | `8010` |

The application projects are in `Node/server_node/` and `Controller/server_controller/`.

## Install

On a Debian 13 host, run this from the root of a Git checkout:

```bash
sudo bash install.sh
```

Choose **1** for Node or **2** for Controller. Install one role per host or container. The default installs share the same systemd service name, WireGuard interface, and `update` command.

To select a role without the menu, run `sudo bash install.sh node` or `sudo bash install.sh controller`. Add `--verbose` for detailed installer output.

The installer uses the checkout's `origin` by default. For a local-only checkout with no `origin`, keep a committed `main` branch in a location the service account can read and traverse, such as a readable checkout under `/srv`. The installer clones that source into the role's runtime directory. You can override the source or branch with `REPO_URL` or `REPO_BRANCH`.

Once installed, run `sudo update` on the host to update its role from the installed checkout's `origin`.
