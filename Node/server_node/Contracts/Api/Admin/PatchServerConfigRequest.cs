namespace server_node.Contracts.Api.Admin;

public sealed record PatchServerConfigRequest(
    string? ServerName,
    string? MapName,
    int? MaxPlayers,
    int? GamePort,
    IReadOnlyList<string>? ModIds,
    string? ClusterId,
    string? CustomExtraArgs);
