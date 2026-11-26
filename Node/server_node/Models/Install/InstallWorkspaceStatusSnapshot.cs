namespace server_node.Models.Install;

public sealed record InstallWorkspaceStatusSnapshot(
    InstallToolState Proton,
    InstallToolState Steam,
    InstallFileStatusSnapshot StartScript,
    InstallFileStatusSnapshot ServiceFile,
    DateTimeOffset CheckedAtUtc);
