namespace server_node.Models.SystemMetrics;

internal sealed record CpuTicks(
    long TotalTicks,
    long IdleTicks);
