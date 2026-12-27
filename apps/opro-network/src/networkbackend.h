#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class NetworkBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString activeTab READ activeTab WRITE setActiveTab NOTIFY navigationChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool logDrawerOpen READ logDrawerOpen WRITE setLogDrawerOpen NOTIFY logChanged)
    Q_PROPERTY(QString liveLogText READ liveLogText NOTIFY logChanged)
    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY bannerChanged)
    Q_PROPERTY(bool statusBannerError READ statusBannerError NOTIFY bannerChanged)

    Q_PROPERTY(bool nmcliAvailable READ nmcliAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool ufwAvailable READ ufwAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool tailscaleAvailable READ tailscaleAvailable NOTIFY stateChanged)
    Q_PROPERTY(QString connectivityState READ connectivityState NOTIFY stateChanged)
    Q_PROPERTY(QString primaryInterface READ primaryInterface NOTIFY stateChanged)
    Q_PROPERTY(QString primaryIpv4 READ primaryIpv4 NOTIFY stateChanged)

    Q_PROPERTY(bool wifiEnabled READ wifiEnabled NOTIFY wifiChanged)
    Q_PROPERTY(QString wifiDevice READ wifiDevice NOTIFY wifiChanged)
    Q_PROPERTY(QString connectedSsid READ connectedSsid NOTIFY wifiChanged)
    Q_PROPERTY(int connectedSignal READ connectedSignal NOTIFY wifiChanged)
    Q_PROPERTY(QString wifiFilter READ wifiFilter WRITE setWifiFilter NOTIFY wifiFilterChanged)
    Q_PROPERTY(QVariantList wifiNetworks READ wifiNetworks NOTIFY wifiChanged)
    Q_PROPERTY(int totalWifiCount READ totalWifiCount NOTIFY wifiChanged)
    Q_PROPERTY(QVariantList savedWifiProfiles READ savedWifiProfiles NOTIFY wifiChanged)
    Q_PROPERTY(bool hotspotActive READ hotspotActive NOTIFY wifiChanged)
    Q_PROPERTY(QString hotspotSsid READ hotspotSsid NOTIFY wifiChanged)

    Q_PROPERTY(QVariantList interfaces READ interfaces NOTIFY interfacesChanged)
    Q_PROPERTY(int interfaceCount READ interfaceCount NOTIFY interfacesChanged)
    Q_PROPERTY(QString selectedInterface READ selectedInterface WRITE selectInterface NOTIFY selectedInterfaceChanged)
    Q_PROPERTY(QString selectedConnectionUuid READ selectedConnectionUuid NOTIFY selectedInterfaceChanged)
    Q_PROPERTY(QString selectedDnsServers READ selectedDnsServers NOTIFY selectedInterfaceChanged)
    Q_PROPERTY(QString selectedIpv4Method READ selectedIpv4Method NOTIFY selectedInterfaceChanged)
    Q_PROPERTY(QString selectedIpv4Address READ selectedIpv4Address NOTIFY selectedInterfaceChanged)
    Q_PROPERTY(QString selectedIpv4Gateway READ selectedIpv4Gateway NOTIFY selectedInterfaceChanged)

    Q_PROPERTY(QVariantList vpnProfiles READ vpnProfiles NOTIFY vpnChanged)
    Q_PROPERTY(int vpnProfileCount READ vpnProfileCount NOTIFY vpnChanged)
    Q_PROPERTY(QString activeVpnName READ activeVpnName NOTIFY vpnChanged)
    Q_PROPERTY(bool tailscaleConnected READ tailscaleConnected NOTIFY vpnChanged)
    Q_PROPERTY(QString tailscaleIp READ tailscaleIp NOTIFY vpnChanged)
    Q_PROPERTY(QString tailscaleTailnet READ tailscaleTailnet NOTIFY vpnChanged)
    Q_PROPERTY(QString tailscaleExitNode READ tailscaleExitNode NOTIFY vpnChanged)
    Q_PROPERTY(QVariantList tailscalePeers READ tailscalePeers NOTIFY vpnChanged)

    Q_PROPERTY(bool firewallLocked READ firewallLocked NOTIFY firewallChanged)
    Q_PROPERTY(bool firewallActive READ firewallActive NOTIFY firewallChanged)
    Q_PROPERTY(QString firewallNotice READ firewallNotice NOTIFY firewallChanged)
    Q_PROPERTY(QString firewallDefaultIn READ firewallDefaultIn NOTIFY firewallChanged)
    Q_PROPERTY(QString firewallDefaultOut READ firewallDefaultOut NOTIFY firewallChanged)
    Q_PROPERTY(QVariantList firewallRules READ firewallRules NOTIFY firewallChanged)
    Q_PROPERTY(int totalFirewallRuleCount READ totalFirewallRuleCount NOTIFY firewallChanged)
    Q_PROPERTY(QString firewallFilter READ firewallFilter WRITE setFirewallFilter NOTIFY firewallFilterChanged)

public:
    struct CommandResult {
        int exitCode = 0;
        QString stdOut;
        QString stdErr;
        QString errorString;
    };

    using AsyncCommandRunner = std::function<void(
        const QString &program,
        const QStringList &args,
        std::function<void(const QString &chunk)> onOutput,
        std::function<void(const CommandResult &)> onFinished)>;

    struct Dependencies {
        std::function<QString(const QString &)> findExecutable;
        AsyncCommandRunner runAsync;
        bool autoLoad = true;
    };

    explicit NetworkBackend(QObject *parent = nullptr);
    NetworkBackend(const Dependencies &deps, QObject *parent);
    ~NetworkBackend() override;

    static Dependencies defaultDependencies();

    QString activeTab() const { return m_activeTab; }
    void setActiveTab(const QString &tab);

    bool busy() const { return m_busyCount > 0; }
    bool logDrawerOpen() const { return m_logDrawerOpen; }
    void setLogDrawerOpen(bool open);
    QString liveLogText() const { return m_liveLogText; }
    QString statusBanner() const { return m_statusBanner; }
    bool statusBannerError() const { return m_statusBannerError; }

    bool nmcliAvailable() const { return m_nmcliAvailable; }
    bool ufwAvailable() const { return m_ufwAvailable; }
    bool tailscaleAvailable() const { return m_tailscaleAvailable; }
    QString connectivityState() const { return m_connectivityState; }
    QString primaryInterface() const { return m_primaryInterface; }
    QString primaryIpv4() const { return m_primaryIpv4; }

    bool wifiEnabled() const { return m_wifiEnabled; }
    QString wifiDevice() const { return m_wifiDevice; }
    QString connectedSsid() const { return m_connectedSsid; }
    int connectedSignal() const { return m_connectedSignal; }
    QString wifiFilter() const { return m_wifiFilter; }
    void setWifiFilter(const QString &filter);
    QVariantList wifiNetworks() const { return m_filteredWifi; }
    int totalWifiCount() const { return m_allWifi.size(); }
    QVariantList savedWifiProfiles() const { return m_savedWifiProfiles; }
    bool hotspotActive() const { return m_hotspotActive; }
    QString hotspotSsid() const { return m_hotspotSsid; }

    QVariantList interfaces() const { return m_interfaces; }
    int interfaceCount() const { return m_interfaces.size(); }
    QString selectedInterface() const { return m_selectedInterface; }
    QString selectedConnectionUuid() const { return m_selectedConnectionUuid; }
    QString selectedDnsServers() const { return m_selectedDnsServers; }
    QString selectedIpv4Method() const { return m_selectedIpv4Method; }
    QString selectedIpv4Address() const { return m_selectedIpv4Address; }
    QString selectedIpv4Gateway() const { return m_selectedIpv4Gateway; }

    QVariantList vpnProfiles() const { return m_vpnProfiles; }
    int vpnProfileCount() const { return m_vpnProfiles.size() + (m_tailscaleAvailable ? 1 : 0); }
    QString activeVpnName() const { return m_activeVpnName; }
    bool tailscaleConnected() const { return m_tailscaleConnected; }
    QString tailscaleIp() const { return m_tailscaleIp; }
    QString tailscaleTailnet() const { return m_tailscaleTailnet; }
    QString tailscaleExitNode() const { return m_tailscaleExitNode; }
    QVariantList tailscalePeers() const { return m_tailscalePeers; }

    bool firewallLocked() const { return m_firewallLocked; }
    bool firewallActive() const { return m_firewallActive; }
    QString firewallNotice() const { return m_firewallNotice; }
    QString firewallDefaultIn() const { return m_firewallDefaultIn; }
    QString firewallDefaultOut() const { return m_firewallDefaultOut; }
    QVariantList firewallRules() const { return m_filteredRules; }
    int totalFirewallRuleCount() const { return m_allRules.size(); }
    QString firewallFilter() const { return m_firewallFilter; }
    void setFirewallFilter(const QString &filter);

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void loadDemoData();
    Q_INVOKABLE void clearLiveLog();
    Q_INVOKABLE void clearBanner();
    Q_INVOKABLE void showNotice(const QString &message, bool isError = false);

    // Wi-Fi & Hotspot
    Q_INVOKABLE void setWifiEnabled(bool enabled);
    Q_INVOKABLE void rescanWifi();
    Q_INVOKABLE void connectWifi(const QString &ssid, const QString &password, bool isHidden = false);
    Q_INVOKABLE void disconnectDevice(const QString &device);
    Q_INVOKABLE void connectProfile(const QString &uuid);
    Q_INVOKABLE void forgetProfile(const QString &uuid);
    Q_INVOKABLE void startHotspot(const QString &ssid, const QString &password);
    Q_INVOKABLE void stopHotspot();

    // Interfaces, DNS & Static IPv4
    Q_INVOKABLE void selectInterface(const QString &device);
    Q_INVOKABLE void applyDnsPreset(const QString &connUuid, const QString &presetOrCsv);
    Q_INVOKABLE void applyIpv4Config(const QString &connUuid,
                                     bool manual,
                                     const QString &cidr,
                                     const QString &gateway,
                                     const QString &dnsCsv);

    // VPN & Tailscale
    Q_INVOKABLE void importVpnProfile(const QString &type, const QString &filePath);
    Q_INVOKABLE void toggleVpn(const QString &uuid, bool activate);
    Q_INVOKABLE void deleteVpnProfile(const QString &uuid);
    Q_INVOKABLE void setTailscaleConnected(bool connected);
    Q_INVOKABLE void openOproStoreForTailscale();

    // Firewall (UFW)
    Q_INVOKABLE void unlockFirewall();
    Q_INVOKABLE void setFirewallEnabled(bool enabled);
    Q_INVOKABLE void applyFirewallPreset(const QString &preset);
    Q_INVOKABLE void addFirewallRule(const QString &action,
                                     const QString &portSpec,
                                     const QString &proto,
                                     const QString &sourceCidr = QString());
    Q_INVOKABLE void deleteFirewallRule(int ruleNumber);

    // Pure testable validators & parsers.
    static bool isValidSsid(const QString &ssid);
    static bool isValidInterfaceName(const QString &name);
    static bool isValidConnectionId(const QString &id);
    static bool isValidIpv4(const QString &ip);
    static bool isValidIpv4Cidr(const QString &cidr);
    static bool isValidDnsList(const QString &csv, QStringList *normalizedOut = nullptr);
    static bool isValidPortSpec(const QString &spec);
    static bool isValidFirewallAction(const QString &action);
    static bool isValidFirewallProto(const QString &proto);
    static bool isValidVpnType(const QString &type);
    static bool isValidVpnFile(const QString &path, const QString &type);
    static bool isValidUfwRuleNumber(int num);

    static QStringList splitNmcliTerseLine(const QString &line);
    static QString frequencyBandLabel(int mhz);
    static QVariantList parseNmcliWifiList(const QString &text);
    static QVariantList parseNmcliDevices(const QString &text);
    static QVariantMap parseIpAddrJson(const QByteArray &json);
    static QVariantList mergeInterfaces(const QVariantList &nmDevs, const QVariantMap &ipMap);
    static void parseNmcliConnections(const QString &text,
                                      QVariantList *wifiSavedOut,
                                      QVariantList *vpnOut,
                                      QVariantMap *devToConnUuidOut);
    static QVariantMap parseNmcliConnectionDetail(const QString &text);
    static QVariantMap parseTailscaleStatusJson(const QByteArray &json);
    static QVariantMap parseUfwStatusNumbered(const QString &text);
    static QStringList redactSensitiveArgs(const QStringList &args);

signals:
    void navigationChanged();
    void busyChanged();
    void logChanged();
    void bannerChanged();
    void stateChanged();
    void wifiChanged();
    void wifiFilterChanged();
    void interfacesChanged();
    void selectedInterfaceChanged();
    void vpnChanged();
    void firewallChanged();
    void firewallFilterChanged();

private:
    void setBusy(bool value);
    void appendLog(const QString &text);
    void setBanner(const QString &text, bool isError = false);
    void runCommand(const QString &program,
                    const QStringList &args,
                    bool keepAlive,
                    std::function<void(const QString &)> onOutput,
                    std::function<void(const CommandResult &)> onFinished);
    void queryConnectivity();
    void queryWifiState();
    void queryWifiScanList();
    void queryConnections();
    void queryDevicesAndIps();
    void querySelectedConnectionDetails();
    void queryTailscale();
    void queryFirewall(bool elevated);
    void rebuildFilteredWifi();
    void rebuildFilteredRules();
    void syncPrimarySummary();

    Dependencies m_deps;
    bool m_demoMode = false;
    QString m_activeTab = QStringLiteral("overview");
    int m_busyCount = 0;
    bool m_logDrawerOpen = false;
    QString m_liveLogText;
    QString m_statusBanner;
    bool m_statusBannerError = false;

    bool m_nmcliAvailable = false;
    bool m_ufwAvailable = false;
    bool m_tailscaleAvailable = false;
    QString m_connectivityState = QStringLiteral("offline");
    QString m_primaryInterface;
    QString m_primaryIpv4;

    bool m_wifiEnabled = false;
    QString m_wifiDevice;
    QString m_connectedSsid;
    int m_connectedSignal = 0;
    QString m_wifiFilter;
    QVariantList m_allWifi;
    QVariantList m_filteredWifi;
    QVariantList m_savedWifiProfiles;
    bool m_hotspotActive = false;
    QString m_hotspotSsid;

    QVariantList m_nmDevices;
    QVariantMap m_ipByDevice;
    QVariantMap m_ifaceToConnUuid;
    QVariantList m_interfaces;
    QString m_selectedInterface;
    QString m_selectedConnectionUuid;
    QString m_selectedDnsServers;
    QString m_selectedIpv4Method = QStringLiteral("auto");
    QString m_selectedIpv4Address;
    QString m_selectedIpv4Gateway;

    QVariantList m_vpnProfiles;
    QString m_activeVpnName;
    bool m_tailscaleConnected = false;
    QString m_tailscaleIp;
    QString m_tailscaleTailnet;
    QString m_tailscaleExitNode;
    QVariantList m_tailscalePeers;

    bool m_firewallLocked = true;
    bool m_firewallActive = false;
    QString m_firewallNotice;
    QString m_firewallDefaultIn = QStringLiteral("deny");
    QString m_firewallDefaultOut = QStringLiteral("allow");
    QVariantList m_allRules;
    QVariantList m_filteredRules;
    QString m_firewallFilter;
};
