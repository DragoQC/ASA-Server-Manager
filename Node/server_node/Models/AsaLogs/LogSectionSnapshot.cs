namespace server_node.Models.AsaLogs;

public sealed record LogSectionSnapshot(
    string Title,
    string Description,
    string Content,
    bool IsAvailable);
