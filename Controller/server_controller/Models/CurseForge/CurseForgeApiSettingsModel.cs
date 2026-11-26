using System.ComponentModel.DataAnnotations;

namespace server_controller.Models.CurseForge;

public sealed class CurseForgeApiSettingsModel
{
    [StringLength(512)]
    public string ApiKey { get; set; } = string.Empty;
}
