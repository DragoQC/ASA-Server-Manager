namespace server_node.Models.Install;

public sealed record InstallFileStatusSnapshot(
    string Title,
    string Description,
    string Status,
    string StateLabel,
    string FilePath);
