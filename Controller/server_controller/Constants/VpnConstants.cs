namespace server_controller.Constants;

public static class VpnConstants
{
    public const string WireGuardInterfaceName = "wg0";
    public const string WgPath = "/usr/bin/wg";
    public const string WgQuickPath = "/usr/bin/wg-quick";
    public const string VpnDirectoryPath = GlobalConstants.BaseDirectoryPath + "/vpn";
    public const string InvitationDirectoryPath = VpnDirectoryPath + "/invitation";
    public const string VpnConfigFilePath = VpnDirectoryPath + "/wg0.conf";
    public const string ClientPrivateKeyFilePath = VpnDirectoryPath + "/client.key";
    public const string ClientPublicKeyFilePath = VpnDirectoryPath + "/client.pub";
    public const string ServerPrivateKeyFilePath = VpnDirectoryPath + "/server.key";
    public const string ServerPublicKeyFilePath = VpnDirectoryPath + "/server.pub";
    public const string WireGuardServiceName = "wg-quick@wg0";

    public const string DefaultAddress = "10.10.10.2/32";
    public const string DefaultListenPort = "51820";
    public const string DefaultAllowedIps = "10.10.10.0/24";
    public const string DefaultPersistentKeepalive = "25";
}
