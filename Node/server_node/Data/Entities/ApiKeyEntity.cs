namespace server_node.Data.Entities;

public sealed class ApiKeyEntity : BaseEntity
{
    public required string Type { get; set; }
    public required string ApiKey { get; set; }
}
