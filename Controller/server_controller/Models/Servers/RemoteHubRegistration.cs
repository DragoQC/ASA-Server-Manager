using Microsoft.AspNetCore.SignalR.Client;

namespace server_controller.Models.Servers;

public sealed record RemoteHubRegistration(
    HubConnection Connection,
    string BaseUrl,
    string ApiKey);
