# Product direction

ASA Server Manager is a free, open-source, self-hosted manager for ARK: Survival Ascended. The goal is to let people get a server running and manage it from a web UI that explains what they're doing and why. People can use, modify, and fork the code. Stars and tips are welcome; neither is required.

## Choose the setup that fits

- **One server:** Install Node on the game server host. Its local web UI is the complete management experience for someone who doesn't want a central panel.
- **Central management:** Install Controller on a separate machine or container when you want to manage Nodes remotely, including changing their mod configuration. Controller should guide users through connecting Nodes and explain any network or host changes along the way.
- **Extra capabilities:** Set up integrations such as WireGuard and NFS cluster sharing only when the chosen workflow needs them and the user opts in. Installing Node for a single server should require no VPN, cluster configuration, or Controller account.

## What we're working toward now

The standalone server, central management, and multi-map cluster workflows already exist. The current focus is improving the application in place: fix rough edges, polish the Tailwind UI, and make existing workflows easier to understand and use. This is an ongoing project; improvements can land one workflow at a time.

For each improvement, check what the operator sees before, during, and after an action. They should be able to tell what will change, whether it worked, and what to do next. A standalone user should never have to set up an integration just to get past a screen.

See [Architecture](ARCHITECTURE.md) for how the two roles work today and where the current implementation still needs to catch up with these goals.
