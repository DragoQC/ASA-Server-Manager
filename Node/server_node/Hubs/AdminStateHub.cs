using server_node.Constants;
using server_node.Services;
using Microsoft.AspNetCore.SignalR;

namespace server_node.Hubs;

public sealed class AdminStateHub(
    AdminHostMetricsMonitorService adminHostMetricsMonitorService,
    AuthService authService) : Hub
{
    private readonly AdminHostMetricsMonitorService _adminHostMetricsMonitorService = adminHostMetricsMonitorService;
    private readonly AuthService _authService = authService;

    public override async Task OnConnectedAsync()
    {
        HttpContext? httpContext = Context.GetHttpContext();
        string? apiKey = httpContext?.Request.Headers["X-Api-Key"].FirstOrDefault();
        bool isValid = await _authService.IsApiKeyValidAsync(apiKey, Context.ConnectionAborted);
        if (!isValid)
        {
            Context.Abort();
            return;
        }

        await Clients.Caller.SendAsync(
            AdminStateHubConstants.HostMetricsUpdatedMethod,
            _adminHostMetricsMonitorService.GetSnapshot(),
            Context.ConnectionAborted);

        await base.OnConnectedAsync();
    }
}
