using server_node.Models.ServerConfig;

namespace server_node.Contracts.Api.Admin;

public sealed record InstallAllResponse(
    string ProtonMessage,
    string SteamMessage,
    string StartScriptMessage,
    string ServiceFileMessage,
    ServerConfigSettings ServerConfig);
