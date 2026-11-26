using server_node.Models.SystemMetrics;
using server_node.Services;
using Microsoft.AspNetCore.Mvc;

namespace server_node.Controllers.Public;

[ApiController]
[Route("api/server")]
public sealed class ServerInfoController(SystemMetricsService systemMetricsService) : ControllerBase
{
	private readonly SystemMetricsService _systemMetricsService = systemMetricsService;

	[HttpGet("server-info")]
	public async Task<IActionResult> ServerInfo(CancellationToken cancellationToken)
	{
		ServerInfoSnapshot snapshot = await _systemMetricsService.LoadServerInfoAsync(cancellationToken);

		return Ok(new
		{
			success = true,
			serverName = snapshot.ServerName,
			mapName = snapshot.MapName,
			gamePort = snapshot.GamePort,
			maxPlayers = snapshot.MaxPlayers,
			modIds = snapshot.ModIds,
            isPasswordProtected = snapshot.IsPasswordProtected,
			checkedAtUtc = snapshot.CheckedAtUtc
		});
	}
}
