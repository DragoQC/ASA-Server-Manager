using Microsoft.AspNetCore.Http;

namespace server_node.Contracts.Api.Admin;

public sealed class UploadConfigFileRequest
{
    public IFormFile? File { get; set; }
}
