namespace server_node.Models.SystemMetrics;

public sealed record ServerInfoSnapshot(
    string ServerName,
    string MapName,
    int GamePort,
    int MaxPlayers,
    int CpuCount,
    IReadOnlyList<string> ModIds,
    bool IsPasswordProtected,
    string ServerPassword,
    DateTimeOffset CheckedAtUtc);
