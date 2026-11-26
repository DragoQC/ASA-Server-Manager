namespace server_node.Models.Ui;

public sealed record ToastItem(
    Guid Id,
    ToastLevel Level,
    string Tag,
    string Message,
    DateTimeOffset CreatedAtUtc);
