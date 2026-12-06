namespace server_controller.Constants;

public static class GlobalConstants
{
    public const string BaseDirectoryPath = "/opt/asa-controller";
    public const string SudoPath = "/usr/bin/sudo";
    public const string IptablesPath = "/usr/sbin/iptables";
    public const string SysctlPath = "/usr/sbin/sysctl";
    public const string SystemctlPath = "/usr/bin/systemctl";
    public const string JournalctlPath = "/usr/bin/journalctl";
    public const string ControlWebAppServiceName = "asa-webapp";
    public const string PrepareClusterServerScriptPath = VpnConstants.VpnDirectoryPath + "/prepare-cluster-server.sh";
}
