namespace server_node.Models.Rcon;

internal sealed record RconPacket(
    int Id,
    int Type,
    string Body);
