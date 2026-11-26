namespace server_node.Models.Shell;

public sealed record ShellAutocompleteResult(
    string Command,
    IReadOnlyList<string> Suggestions);
