namespace server_node.Models.Shell;

internal sealed record ShellAutocompleteCandidate(
    string Name,
    string Completion,
    string Suggestion);
