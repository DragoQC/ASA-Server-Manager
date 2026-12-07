using System.Net.Http.Json;
using System.Runtime.InteropServices;
using server_node.Constants;
using server_node.Models.Install;
using Microsoft.Extensions.Logging;

namespace server_node.Services;

public sealed class ProtonInstallService(
    IHttpClientFactory httpClientFactory,
    ILogger<ProtonInstallService> logger,
    ProtonConfigService protonConfigService)
{
    private const string ReleasesUrl = "https://api.github.com/repos/GloriousEggroll/proton-ge-custom/releases";

    private readonly IHttpClientFactory _httpClientFactory = httpClientFactory;
    private readonly ILogger<ProtonInstallService> _logger = logger;
    private readonly ProtonConfigService _protonConfigService = protonConfigService;

    public bool IsUpdating { get; private set; }

    public string? ActiveAction { get; private set; }

    public Task<InstallToolState> LoadStateAsync(CancellationToken cancellationToken = default)
    {
        return BuildStateAsync(cancellationToken);
    }

    public async Task<ProtonReleaseState> CheckReleaseAsync(CancellationToken cancellationToken = default)
    {
        ProtonRelease release = await GetReleaseAsync(null, cancellationToken);
        string? currentDirectoryPath = await GetInstalledDirectoryPathAsync(cancellationToken);
        string currentVersion = string.IsNullOrWhiteSpace(currentDirectoryPath)
            ? "Missing"
            : Path.GetFileName(currentDirectoryPath);

        bool updateAvailable = !string.Equals(currentVersion, release.Version, StringComparison.OrdinalIgnoreCase);

        return new ProtonReleaseState(
            currentVersion,
            release.Version,
            release.DownloadUrl,
            updateAvailable);
    }

    public async Task<IReadOnlyList<string>> GetVersionsAsync(CancellationToken cancellationToken = default)
    {
        string architecture = GetArchiveArchitecture();
        IReadOnlyList<GitHubReleaseResponse> releases = await GetReleasesAsync(cancellationToken);
        return releases
            .Where(release => !string.IsNullOrWhiteSpace(release.TagName) && FindArchive(release, architecture) is not null)
            .Select(release => release.TagName)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public Task<string> UpdateAsync(string? selectedVersion, CancellationToken cancellationToken = default) =>
        InstallAsync(selectedVersion, keepInstalled: false, cancellationToken);

    public Task<string> EnsureInstalledAsync(CancellationToken cancellationToken = default) =>
        InstallAsync(null, keepInstalled: true, cancellationToken);

    private async Task<string> InstallAsync(string? selectedVersion, bool keepInstalled, CancellationToken cancellationToken)
    {
        if (IsUpdating)
        {
            throw new InvalidOperationException("Proton install is already running.");
        }

        IsUpdating = true;
        ActiveAction = "install";

        try
        {
            if (keepInstalled && await GetInstalledDirectoryPathAsync(cancellationToken) is string installedDirectory)
            {
                string installedVersion = Path.GetFileName(installedDirectory);
                await _protonConfigService.SaveVersionAsync(installedVersion, cancellationToken);
                return $"Keeping installed Proton {installedVersion}.";
            }

            ProtonRelease release = await GetReleaseAsync(selectedVersion, cancellationToken);

            Directory.CreateDirectory(InstallStateConstants.ProtonRootPath);

            string targetDirectoryPath = Path.Combine(InstallStateConstants.ProtonRootPath, release.Version);
            if (HasProtonFiles(targetDirectoryPath))
            {
                await _protonConfigService.SaveVersionAsync(release.Version, cancellationToken);
                return $"Proton {release.Version} is already installed.";
            }

            try
            {
                Directory.CreateDirectory(targetDirectoryPath);

                string archivePath = Path.Combine(targetDirectoryPath, $"{release.Version}.tar.gz");
                await RunProcessAsync(
                    "/usr/bin/env",
                    ["wget", "--no-verbose", "-O", archivePath, release.DownloadUrl],
                    cancellationToken);

                await RunProcessAsync(
                    "/usr/bin/env",
                    ["tar", "-xzf", archivePath, "-C", targetDirectoryPath, "--strip-components=1"],
                    cancellationToken);

                File.Delete(archivePath);

                if (!HasProtonFiles(targetDirectoryPath))
                {
                    throw new InvalidOperationException($"The archive for {release.Version} did not contain the Proton launcher and files directory.");
                }

                await _protonConfigService.SaveVersionAsync(release.Version, cancellationToken);

                return $"Installed Proton {release.Version}.";
            }
            catch
            {
                if (Directory.Exists(targetDirectoryPath))
                {
                    Directory.Delete(targetDirectoryPath, recursive: true);
                }

                throw;
            }
        }
        finally
        {
            ActiveAction = null;
            IsUpdating = false;
        }
    }

    public async Task<string> UninstallAsync(CancellationToken cancellationToken = default)
    {
        if (IsUpdating)
        {
            throw new InvalidOperationException("Proton install is already running.");
        }

        IsUpdating = true;
        ActiveAction = "uninstall";

        try
        {
            if (!Directory.Exists(InstallStateConstants.ProtonRootPath))
            {
                return "Proton is already missing.";
            }

            string[] installedDirectoryPaths = Directory.GetDirectories(InstallStateConstants.ProtonRootPath, "*", SearchOption.TopDirectoryOnly)
                .Where(path => Directory.Exists(Path.Combine(path, "files")) || File.Exists(Path.Combine(path, "proton")))
                .ToArray();

            if (installedDirectoryPaths.Length == 0)
            {
                await _protonConfigService.DeleteAsync(cancellationToken);
                return "Proton is already missing.";
            }

            foreach (string installedDirectoryPath in installedDirectoryPaths)
            {
                Directory.Delete(installedDirectoryPath, recursive: true);
            }

            await _protonConfigService.DeleteAsync(cancellationToken);
            return installedDirectoryPaths.Length == 1
                ? $"Uninstalled Proton {Path.GetFileName(installedDirectoryPaths[0])}."
                : $"Uninstalled {installedDirectoryPaths.Length} Proton versions.";
        }
        finally
        {
            ActiveAction = null;
            IsUpdating = false;
        }
    }

    private async Task<InstallToolState> BuildStateAsync(CancellationToken cancellationToken)
    {
        string? currentDirectoryPath = await GetInstalledDirectoryPathAsync(cancellationToken);
        ProtonRelease? latestRelease = await TryGetLatestReleaseAsync(cancellationToken);

        if (string.IsNullOrWhiteSpace(currentDirectoryPath))
        {
            string missingStateLabel = "Missing";
            return new InstallToolState(
                "Proton",
                "Runs the Windows ASA dedicated server build on Linux.",
                "FAILED",
                missingStateLabel,
                "Missing",
                latestRelease is null ? null : $"V{ExtractVersionLabel(latestRelease.Version)}",
                InstallStateConstants.ProtonRootPath,
                latestRelease is not null,
                false);
        }

        string currentVersion = Path.GetFileName(currentDirectoryPath);
        string versionLabel = $"V{ExtractVersionLabel(currentVersion)}";
        string? latestVersionLabel = latestRelease is null ? null : $"V{ExtractVersionLabel(latestRelease.Version)}";
        bool updateAvailable = latestRelease is not null &&
                               !string.Equals(currentVersion, latestRelease.Version, StringComparison.OrdinalIgnoreCase);

        string stateLabel = updateAvailable ? "Update available" : "Ready";

        return new InstallToolState(
            "Proton",
            "Runs the Windows ASA dedicated server build on Linux.",
            "OK",
            stateLabel,
            versionLabel,
            latestVersionLabel,
            currentDirectoryPath,
            latestRelease is not null,
            false);
    }

    private async Task<ProtonRelease> GetReleaseAsync(string? selectedVersion, CancellationToken cancellationToken)
    {
        string releaseUrl = string.IsNullOrWhiteSpace(selectedVersion)
            ? $"{ReleasesUrl}/latest"
            : $"{ReleasesUrl}/tags/{Uri.EscapeDataString(selectedVersion)}";
        HttpClient client = _httpClientFactory.CreateClient("proton-ge");
        GitHubReleaseResponse? release = await client.GetFromJsonAsync<GitHubReleaseResponse>(
            releaseUrl,
            cancellationToken);

        if (release is null ||
            string.IsNullOrWhiteSpace(release.TagName) ||
            release.TagName is "." or ".." ||
            Path.GetFileName(release.TagName) != release.TagName)
        {
            throw new InvalidOperationException("GitHub did not return a valid Proton release.");
        }

        string architecture = GetArchiveArchitecture();
        GitHubReleaseAssetResponse? archive = FindArchive(release, architecture);
        if (archive is null)
        {
            throw new InvalidOperationException($"GE-Proton {release.TagName} has no downloadable archive for {architecture}.");
        }

        return new ProtonRelease(release.TagName, archive.BrowserDownloadUrl);
    }

    private static GitHubReleaseAssetResponse? FindArchive(GitHubReleaseResponse release, string architecture)
    {
        string archiveName = $"{release.TagName}-{architecture}.tar.gz";
        GitHubReleaseAssetResponse? archive = release.Assets?
            .FirstOrDefault(asset => IsDownloadableArchive(asset, archiveName));

        // Older releases used the unsuffixed name for the x86_64 archive.
        if (archive is null && architecture == "x86_64")
        {
            string legacyName = $"{release.TagName}.tar.gz";
            archive = release.Assets?
                .FirstOrDefault(asset => IsDownloadableArchive(asset, legacyName));
        }

        return archive;
    }

    private static bool IsDownloadableArchive(GitHubReleaseAssetResponse asset, string archiveName) =>
        string.Equals(asset.Name, archiveName, StringComparison.OrdinalIgnoreCase) &&
        !string.IsNullOrWhiteSpace(asset.BrowserDownloadUrl);

    private static string GetArchiveArchitecture() => RuntimeInformation.OSArchitecture switch
    {
        Architecture.X64 => "x86_64",
        Architecture.Arm64 => "aarch64",
        _ => throw new InvalidOperationException($"GE-Proton is not available for {RuntimeInformation.OSArchitecture}.")
    };

    private async Task<IReadOnlyList<GitHubReleaseResponse>> GetReleasesAsync(CancellationToken cancellationToken)
    {
        HttpClient client = _httpClientFactory.CreateClient("proton-ge");
        IReadOnlyList<GitHubReleaseResponse>? releases = await client.GetFromJsonAsync<IReadOnlyList<GitHubReleaseResponse>>(
            ReleasesUrl,
            cancellationToken);

        if (releases is null || releases.Count == 0)
        {
            throw new InvalidOperationException("GitHub did not return any Proton releases.");
        }

        return releases;
    }

    private async Task<ProtonRelease?> TryGetLatestReleaseAsync(CancellationToken cancellationToken)
    {
        try
        {
            return await GetReleaseAsync(null, cancellationToken);
        }
        catch (Exception exception)
        {
            _logger.LogWarning(exception, "Failed to query latest Proton release.");
            return null;
        }
    }

    private async Task<string?> GetInstalledDirectoryPathAsync(CancellationToken cancellationToken)
    {
        string configuredVersion = await _protonConfigService.LoadVersionAsync(cancellationToken);

        if (!string.IsNullOrWhiteSpace(configuredVersion))
        {
            string configuredDirectoryPath = Path.Combine(InstallStateConstants.ProtonRootPath, configuredVersion);
            if (HasProtonFiles(configuredDirectoryPath))
            {
                return configuredDirectoryPath;
            }
        }

        return GetCurrentDirectoryPath();
    }

    private static string? GetCurrentDirectoryPath()
    {
        if (!Directory.Exists(InstallStateConstants.ProtonRootPath))
        {
            return null;
        }

        return Directory.GetDirectories(InstallStateConstants.ProtonRootPath, "*", SearchOption.TopDirectoryOnly)
            .Where(path => !path.EndsWith(".old", StringComparison.OrdinalIgnoreCase))
            .Where(HasProtonFiles)
            .OrderByDescending(path => path, StringComparer.OrdinalIgnoreCase)
            .FirstOrDefault();
    }

    private static bool HasProtonFiles(string directoryPath) =>
        File.Exists(Path.Combine(directoryPath, "proton")) && Directory.Exists(Path.Combine(directoryPath, "files"));

    private static string ExtractVersionLabel(string directoryName)
    {
        string sanitized = directoryName.EndsWith(".old", StringComparison.OrdinalIgnoreCase)
            ? directoryName[..^4]
            : directoryName;

        if (sanitized.StartsWith("GE-Proton", StringComparison.OrdinalIgnoreCase))
        {
            return sanitized["GE-Proton".Length..];
        }

        return sanitized;
    }

    private static async Task RunProcessAsync(
        string fileName,
        IReadOnlyList<string> arguments,
        CancellationToken cancellationToken)
    {
        using System.Diagnostics.Process process = new()
        {
            StartInfo = new System.Diagnostics.ProcessStartInfo
            {
                FileName = fileName,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            }
        };

        foreach (string argument in arguments)
        {
            process.StartInfo.ArgumentList.Add(argument);
        }

        process.Start();
        Task<string> errorOutput = process.StandardError.ReadToEndAsync(cancellationToken);
        await process.WaitForExitAsync(cancellationToken);
        string error = await errorOutput;

        if (process.ExitCode != 0)
        {
            throw new InvalidOperationException(string.IsNullOrWhiteSpace(error)
                ? $"Command failed with exit code {process.ExitCode}."
                : error.Trim());
        }
    }
}
