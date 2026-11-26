using server_node.Models.Asa;

namespace server_node.Models.AsaLogs;

public sealed record AsaLogsSnapshot(
    AsaServiceStatus ServiceStatus,
    LogSectionSnapshot StatusSection,
    LogSectionSnapshot WebAppJournalSection,
    LogSectionSnapshot WireGuardJournalSection,
    LogSectionSnapshot NfsJournalSection,
    DateTimeOffset UpdatedAtUtc);
