using server_controller.Models.Servers;

namespace server_controller.Models.Home;

public sealed record HomeServerModel(
    int RemoteServerId,
    string DisplayServerName,
    string StateLabel,
    int CurrentPlayers,
    int MaxPlayers,
    string FormattedMapName,
    bool IsPasswordProtected,
    IReadOnlyList<PublicServerModItem> Mods);
