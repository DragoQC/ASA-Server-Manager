namespace server_node.Models.AsaLogs;

internal sealed record CommandResult(
    int ExitCode,
    string Output);
