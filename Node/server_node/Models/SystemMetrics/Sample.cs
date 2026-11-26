namespace server_node.Models.SystemMetrics;

internal sealed record Sample(
    DateTimeOffset TimestampUtc,
    CpuTicks CpuTicks,
    long DiskTransferredBytes,
    long ReceivedBytes,
    long TransmittedBytes);
