using Microsoft.JSInterop;

namespace server_node.Services;

public sealed class ConsoleLogService(IJSRuntime jsRuntime)
{
    private readonly IJSRuntime _jsRuntime = jsRuntime;

    public ValueTask LogAsync(params object?[] args)
    {
        return _jsRuntime.InvokeVoidAsync("console.log", args);
    }

    public ValueTask WarnAsync(params object?[] args)
    {
        return _jsRuntime.InvokeVoidAsync("console.warn", args);
    }

    public ValueTask ErrorAsync(params object?[] args)
    {
        return _jsRuntime.InvokeVoidAsync("console.error", args);
    }
}
