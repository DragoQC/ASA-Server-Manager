namespace server_node.Contracts.Api.Admin;

public sealed record UploadFileResult(
    bool Success,
    string Message,
    string? Path);
