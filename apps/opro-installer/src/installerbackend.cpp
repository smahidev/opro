#include "installerbackend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <algorithm>

namespace {
QString readFirstLine(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    return QString::fromUtf8(f.readLine()).trimmed();
}

QString parseOsReleaseField(const QString &path, const QString &field) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    const QString prefix = field + QLatin1Char('=');
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (line.startsWith(prefix)) {
            QString val = line.mid(prefix.size()).trimmed();
            if (val.size() >= 2 && ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith('\'') && val.endsWith('\''))))
                val = val.mid(1, val.size() - 2);
            return val;
        }
    }
    return {};
}

QString providerDisplayName(const QString &id) {
    const QString clean = id.trimmed().toLower();
    if (clean == QLatin1String("antigravity")) return QStringLiteral("Google Antigravity");
    if (clean == QLatin1String("claude")) return QStringLiteral("Claude Code");
    if (clean == QLatin1String("codex")) return QStringLiteral("OpenAI Codex");
    if (clean == QLatin1String("gemini")) return QStringLiteral("Gemini CLI");
    if (clean == QLatin1String("opencode")) return QStringLiteral("OpenCode");
    if (clean == QLatin1String("copilot")) return QStringLiteral("GitHub Copilot");
    if (clean == QLatin1String("cursor")) return QStringLiteral("Cursor");
    if (clean == QLatin1String("aider")) return QStringLiteral("Aider");
    return clean.isEmpty() ? QStringLiteral("AI Provider") : clean;
}

QString quoteArg(const QString &arg) {
    if (arg.isEmpty())
        return QStringLiteral("\"\"");
    if (!arg.contains(' ') && !arg.contains('\'') && !arg.contains('"'))
        return arg;
    return QStringLiteral("'") + QString(arg).replace('\'', QStringLiteral("'\\''")) + QStringLiteral("'");
}
} // namespace

InstallerBackend::Dependencies InstallerBackend::defaultDependencies() {
    Dependencies d;
    d.osReleasePath = QStringLiteral("/etc/os-release");
    d.omarchyRootPath = QStringLiteral("/usr/share/omarchy");
    d.homeDir = QDir::homePath();
    d.xdgConfigHome = qEnvironmentVariable("XDG_CONFIG_HOME", d.homeDir + QStringLiteral("/.config"));
    d.xdgDataHome = qEnvironmentVariable("XDG_DATA_HOME", d.homeDir + QStringLiteral("/.local/share"));
    d.xdgDesktopEnv = qEnvironmentVariable("XDG_CURRENT_DESKTOP");
    d.hyprlandSig = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    d.waylandDisplay = qEnvironmentVariable("WAYLAND_DISPLAY");
    d.useAsyncPackageProbe = true;
    d.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };
    d.freeSpaceQuery = [](const QString &path) -> qint64 {
        const QStorageInfo info(QFileInfo::exists(path) ? path : QDir::homePath());
        return info.isValid() ? info.bytesAvailable() : 0;
    };
    d.runSync = [](const QString &program, const QStringList &args) -> CommandResult {
        QProcess proc;
        proc.start(program, args);
        if (!proc.waitForFinished(8000)) {
            proc.kill();
            proc.waitForFinished(1000);
            return {-1, {}, QStringLiteral("Timed out")};
        }
        return {proc.exitCode(),
                QString::fromUtf8(proc.readAllStandardOutput()),
                QString::fromUtf8(proc.readAllStandardError())};
    };
    d.startDetached = [](const QString &program, const QStringList &args) {
        return QProcess::startDetached(program, args);
    };
    return d;
}

QString InstallerBackend::detectDistroId(const QString &osReleasePath, const QString &omarchyRootPath) {
    if (!omarchyRootPath.isEmpty() && QFileInfo::exists(omarchyRootPath)
        && qEnvironmentVariable("OPRO_FORCE_NO_OMARCHY") != QLatin1String("1")) {
        return QStringLiteral("omarchy");
    }
    const QString id = parseOsReleaseField(osReleasePath, QStringLiteral("ID")).toLower();
    const QString idLike = parseOsReleaseField(osReleasePath, QStringLiteral("ID_LIKE")).toLower();

    static const QStringList archIds{
        QStringLiteral("arch"), QStringLiteral("cachyos"), QStringLiteral("endeavouros"),
        QStringLiteral("garuda"), QStringLiteral("manjaro"), QStringLiteral("arcolinux"),
        QStringLiteral("artix"), QStringLiteral("rebornos"), QStringLiteral("xerolinux"),
        QStringLiteral("archcraft")
    };
    if (archIds.contains(id))
        return QStringLiteral("arch");
    static const QStringList fedoraIds{QStringLiteral("fedora"), QStringLiteral("nobara"), QStringLiteral("bazzite"), QStringLiteral("silverblue"), QStringLiteral("kinoite")};
    if (fedoraIds.contains(id))
        return QStringLiteral("fedora");
    static const QStringList debianIds{QStringLiteral("ubuntu"), QStringLiteral("debian"), QStringLiteral("pop"), QStringLiteral("linuxmint"), QStringLiteral("elementary"), QStringLiteral("zorin"), QStringLiteral("kali"), QStringLiteral("neon")};
    if (debianIds.contains(id))
        return QStringLiteral("debian");
    if (id.startsWith(QLatin1String("opensuse")) || id.startsWith(QLatin1String("suse")))
        return QStringLiteral("opensuse");

    const QString padded = QLatin1Char(' ') + idLike + QLatin1Char(' ');
    if (padded.contains(QLatin1String(" arch ")))
        return QStringLiteral("arch");
    if (padded.contains(QLatin1String(" fedora ")) || padded.contains(QLatin1String(" rhel ")))
        return QStringLiteral("fedora");
    if (padded.contains(QLatin1String(" debian ")) || padded.contains(QLatin1String(" ubuntu ")))
        return QStringLiteral("debian");
    if (padded.contains(QLatin1String(" suse ")) || padded.contains(QLatin1String(" opensuse ")))
        return QStringLiteral("opensuse");
    return QStringLiteral("unknown");
}

QString InstallerBackend::detectDistroPretty(const QString &osReleasePath, const QString &fallbackId) {
    const QString pretty = parseOsReleaseField(osReleasePath, QStringLiteral("PRETTY_NAME"));
    if (!pretty.isEmpty())
        return pretty;
    if (fallbackId == QLatin1String("omarchy"))
        return QStringLiteral("Omarchy Linux");
    if (fallbackId == QLatin1String("arch"))
        return QStringLiteral("Arch Linux");
    if (fallbackId == QLatin1String("fedora"))
        return QStringLiteral("Fedora Linux");
    if (fallbackId == QLatin1String("debian"))
        return QStringLiteral("Debian / Ubuntu");
    if (fallbackId == QLatin1String("opensuse"))
        return QStringLiteral("openSUSE");
    return QStringLiteral("Linux");
}

QString InstallerBackend::packageManagerForDistro(const QString &distroId) {
    if (distroId == QLatin1String("omarchy") || distroId == QLatin1String("arch"))
        return QStringLiteral("pacman");
    if (distroId == QLatin1String("fedora"))
        return QStringLiteral("dnf");
    if (distroId == QLatin1String("debian"))
        return QStringLiteral("apt");
    if (distroId == QLatin1String("opensuse"))
        return QStringLiteral("zypper");
    return {};
}

QString InstallerBackend::detectSessionName(const QString &xdgDesktop, const QString &hyprSig, const QString &waylandDisplay) {
    const QString lower = xdgDesktop.toLower();
    if (!hyprSig.isEmpty() || lower.contains(QLatin1String("hyprland")))
        return QStringLiteral("hyprland");
    if (lower.contains(QLatin1String("kde")) || lower.contains(QLatin1String("plasma")))
        return QStringLiteral("kde");
    if (lower.contains(QLatin1String("gnome")))
        return QStringLiteral("gnome");
    if (lower.contains(QLatin1String("sway")))
        return QStringLiteral("sway");
    if (lower.contains(QLatin1String("niri")))
        return QStringLiteral("niri");
    if (lower.contains(QLatin1String("xfce")))
        return QStringLiteral("xfce");
    if (!waylandDisplay.isEmpty())
        return QStringLiteral("wayland");
    return QStringLiteral("x11");
}

QString InstallerBackend::recommendedModeFor(const QString &distroId, const QString &session, bool hasHyprland) {
    Q_UNUSED(session);
    Q_UNUSED(hasHyprland);
    if (distroId == QLatin1String("omarchy"))
        return QStringLiteral("omarchy");
    return QStringLiteral("standalone");
}

QString InstallerBackend::setupTitle() const {
    if (m_selectedMode == QLatin1String("omarchy"))
        return tr("Opro Desktop");
    if (m_selectedMode == QLatin1String("apps-only"))
        return tr("Opro Apps Suite");
    return tr("Opro Full Desktop");
}

QString InstallerBackend::setupSummary() const {
    if (m_selectedMode == QLatin1String("omarchy"))
        return tr("Installs 28 frosted-glass plugins, 8 flagship themes, presets, unified system updates, and 10 native Qt 6 apps.");
    if (m_selectedMode == QLatin1String("apps-only"))
        return tr("Installs the 10 native Qt 6 apps and 8 Opro themes without changing your current desktop bar or window manager.");
    return tr("Installs Hyprland, opro-shell, frosted login screen, 28 plugins, 8 flagship themes, and 10 native Qt 6 apps.");
}

QStringList InstallerBackend::requiredPackagesFor(const QString &distroId, const QString &mode) {
    if (distroId == QLatin1String("arch") || distroId == QLatin1String("omarchy")) {
        QStringList pkgs{
            QStringLiteral("qt6-base"), QStringLiteral("qt6-declarative"),
            QStringLiteral("qt6-svg"), QStringLiteral("qt6-imageformats"),
            QStringLiteral("qt6-5compat"), QStringLiteral("qt6-wayland"),
            QStringLiteral("jq"), QStringLiteral("python"),
            QStringLiteral("cmake"), QStringLiteral("ninja"),
            QStringLiteral("make"), QStringLiteral("gcc")
        };
        if (mode == QLatin1String("standalone")) {
            pkgs << QStringLiteral("hyprland") << QStringLiteral("quickshell")
                 << QStringLiteral("hyprpaper") << QStringLiteral("swaybg")
                 << QStringLiteral("foot") << QStringLiteral("ghostty")
                 << QStringLiteral("starship") << QStringLiteral("fastfetch")
                 << QStringLiteral("nautilus") << QStringLiteral("hypridle")
                 << QStringLiteral("greetd") << QStringLiteral("brightnessctl")
                 << QStringLiteral("wireplumber") << QStringLiteral("pipewire")
                 << QStringLiteral("pipewire-pulse") << QStringLiteral("pipewire-alsa")
                 << QStringLiteral("playerctl") << QStringLiteral("upower")
                 << QStringLiteral("xdg-desktop-portal-hyprland") << QStringLiteral("xdg-desktop-portal-gtk")
                 << QStringLiteral("hyprpolkitagent") << QStringLiteral("grim")
                 << QStringLiteral("slurp") << QStringLiteral("wl-clipboard")
                 << QStringLiteral("hyprlock") << QStringLiteral("libnotify")
                 << QStringLiteral("mako") << QStringLiteral("adwaita-icon-theme")
                 << QStringLiteral("papirus-icon-theme") << QStringLiteral("noto-fonts")
                 << QStringLiteral("noto-fonts-emoji") << QStringLiteral("ttf-jetbrains-mono-nerd");
        }
        return pkgs;
    }
    if (distroId == QLatin1String("fedora")) {
        QStringList pkgs{
            QStringLiteral("qt6-qtbase-devel"), QStringLiteral("qt6-qtdeclarative-devel"),
            QStringLiteral("qt6-qtsvg-devel"), QStringLiteral("qt6-qtimageformats"),
            QStringLiteral("qt6-qt5compat-devel"), QStringLiteral("qt6-qtwayland"),
            QStringLiteral("jq"), QStringLiteral("python3"),
            QStringLiteral("cmake"), QStringLiteral("ninja-build"),
            QStringLiteral("gcc-c++")
        };
        if (mode == QLatin1String("standalone")) {
            pkgs << QStringLiteral("dnf-plugins-core") << QStringLiteral("hyprland")
                 << QStringLiteral("quickshell") << QStringLiteral("hyprpaper")
                 << QStringLiteral("swaybg") << QStringLiteral("foot")
                 << QStringLiteral("starship") << QStringLiteral("fastfetch")
                 << QStringLiteral("nautilus") << QStringLiteral("hypridle")
                 << QStringLiteral("greetd") << QStringLiteral("brightnessctl")
                 << QStringLiteral("wireplumber") << QStringLiteral("pipewire")
                 << QStringLiteral("pipewire-pulseaudio") << QStringLiteral("playerctl")
                 << QStringLiteral("upower") << QStringLiteral("xdg-desktop-portal-hyprland")
                 << QStringLiteral("xdg-desktop-portal-gtk") << QStringLiteral("grim")
                 << QStringLiteral("slurp") << QStringLiteral("wl-clipboard")
                 << QStringLiteral("hyprlock") << QStringLiteral("libnotify")
                 << QStringLiteral("adwaita-icon-theme") << QStringLiteral("papirus-icon-theme")
                 << QStringLiteral("google-noto-sans-fonts") << QStringLiteral("google-noto-emoji-fonts")
                 << QStringLiteral("jetbrains-mono-fonts");
        }
        return pkgs;
    }
    if (distroId == QLatin1String("debian")) {
        QStringList pkgs{
            QStringLiteral("qt6-base-dev"), QStringLiteral("qt6-declarative-dev"),
            QStringLiteral("qt6-svg-dev"), QStringLiteral("qt6-image-formats-plugins"),
            QStringLiteral("qt6-5compat-dev"), QStringLiteral("qt6-wayland"),
            QStringLiteral("qml6-module-qtquick-controls"), QStringLiteral("qml6-module-qtquick-layouts"),
            QStringLiteral("qml6-module-qtquick-templates"), QStringLiteral("qml6-module-qtquick-window"),
            QStringLiteral("qml6-module-qtqml-workerscript"), QStringLiteral("fonts-dejavu-core"),
            QStringLiteral("jq"), QStringLiteral("python3"),
            QStringLiteral("cmake"), QStringLiteral("ninja-build"),
            QStringLiteral("g++")
        };
        if (mode == QLatin1String("standalone")) {
            pkgs << QStringLiteral("software-properties-common") << QStringLiteral("ca-certificates")
                 << QStringLiteral("gnupg") << QStringLiteral("curl")
                 << QStringLiteral("hyprland") << QStringLiteral("quickshell")
                 << QStringLiteral("swaybg") << QStringLiteral("foot")
                 << QStringLiteral("nautilus") << QStringLiteral("brightnessctl")
                 << QStringLiteral("wireplumber") << QStringLiteral("pipewire")
                 << QStringLiteral("pipewire-pulse") << QStringLiteral("playerctl")
                 << QStringLiteral("upower") << QStringLiteral("xdg-desktop-portal-hyprland")
                 << QStringLiteral("xdg-desktop-portal-gtk") << QStringLiteral("grim")
                 << QStringLiteral("slurp") << QStringLiteral("wl-clipboard")
                 << QStringLiteral("libnotify-bin") << QStringLiteral("greetd")
                 << QStringLiteral("hyprpaper") << QStringLiteral("hypridle")
                 << QStringLiteral("hyprlock") << QStringLiteral("fastfetch")
                 << QStringLiteral("adwaita-icon-theme") << QStringLiteral("papirus-icon-theme")
                 << QStringLiteral("fonts-noto-core") << QStringLiteral("fonts-noto-color-emoji")
                 << QStringLiteral("fonts-jetbrains-mono");
        }
        return pkgs;
    }
    if (distroId == QLatin1String("opensuse")) {
        QStringList pkgs{
            QStringLiteral("qt6-base-devel"), QStringLiteral("qt6-declarative-devel"),
            QStringLiteral("qt6-svg-devel"), QStringLiteral("qt6-imageformats"),
            QStringLiteral("qt6-qt5compat-devel"), QStringLiteral("qt6-wayland"),
            QStringLiteral("jq"), QStringLiteral("python3"),
            QStringLiteral("cmake"), QStringLiteral("ninja"),
            QStringLiteral("gcc-c++")
        };
        if (mode == QLatin1String("standalone")) {
            pkgs << QStringLiteral("hyprland") << QStringLiteral("quickshell")
                 << QStringLiteral("hyprpaper") << QStringLiteral("swaybg")
                 << QStringLiteral("foot") << QStringLiteral("starship")
                 << QStringLiteral("fastfetch") << QStringLiteral("nautilus")
                 << QStringLiteral("hypridle") << QStringLiteral("greetd")
                 << QStringLiteral("brightnessctl") << QStringLiteral("wireplumber")
                 << QStringLiteral("pipewire") << QStringLiteral("pipewire-pulseaudio-compat")
                 << QStringLiteral("playerctl") << QStringLiteral("upower")
                 << QStringLiteral("xdg-desktop-portal-hyprland") << QStringLiteral("xdg-desktop-portal-gtk")
                 << QStringLiteral("grim") << QStringLiteral("slurp")
                 << QStringLiteral("wl-clipboard") << QStringLiteral("hyprlock")
                 << QStringLiteral("libnotify-tools") << QStringLiteral("adwaita-icon-theme")
                 << QStringLiteral("papirus-icon-theme") << QStringLiteral("noto-sans-fonts")
                 << QStringLiteral("noto-coloremoji-fonts") << QStringLiteral("jetbrains-mono-fonts");
        }
        return pkgs;
    }
    return {};
}

double InstallerBackend::parseInstallProgressLine(const QString &line, QString *labelOut) {
    static const QRegularExpression re(R"(^\s*\[(\d+)\s*/\s*(\d+)\]\s*(.+)$)");
    const auto m = re.match(line);
    if (!m.hasMatch())
        return -1.0;
    const int cur = m.captured(1).toInt();
    const int total = m.captured(2).toInt();
    if (total <= 0)
        return -1.0;
    if (labelOut)
        *labelOut = m.captured(3).trimmed();
    return qBound(0.0, static_cast<double>(cur) / static_cast<double>(total), 1.0);
}

bool InstallerBackend::parseProgressEventLine(const QString &line, double *progressOut, QString *phaseOut, QString *labelOut) {
    static const QRegularExpression re(R"(^\s*@@OPRO_PROGRESS\s+(\d{1,3})\s+(\S+)\s+(.+)$)");
    const auto m = re.match(line);
    if (!m.hasMatch())
        return false;
    const int pct = qBound(0, m.captured(1).toInt(), 100);
    if (progressOut)
        *progressOut = static_cast<double>(pct) / 100.0;
    if (phaseOut)
        *phaseOut = m.captured(2).trimmed();
    if (labelOut)
        *labelOut = m.captured(3).trimmed();
    return true;
}

bool InstallerBackend::isVersionNewer(const QString &candidate, const QString &current) {
    auto parseTuple = [](const QString &ver) {
        static const QRegularExpression numRe(QStringLiteral("\\d+"));
        QList<int> parts;
        auto it = numRe.globalMatch(ver);
        while (it.hasNext() && parts.size() < 3)
            parts << it.next().captured(0).toInt();
        while (parts.size() < 3)
            parts << 0;
        return parts;
    };
    if (candidate.trimmed().isEmpty())
        return false;
    if (current.trimmed().isEmpty())
        return true;
    const QList<int> a = parseTuple(candidate);
    const QList<int> b = parseTuple(current);
    for (int i = 0; i < 3; ++i) {
        if (a[i] != b[i])
            return a[i] > b[i];
    }
    return false;
}

bool InstallerBackend::hasUpdateAvailable() const {
    if (!m_installed)
        return false;
    return m_onlineUpdateAvailable || isVersionNewer(suiteVersion(), m_installedVersion);
}

QString InstallerBackend::updateTargetVersion() const {
    if (m_onlineUpdateAvailable && !m_onlineLatestVersion.isEmpty()
        && isVersionNewer(m_onlineLatestVersion, suiteVersion())) {
        return m_onlineLatestVersion;
    }
    if (isVersionNewer(suiteVersion(), m_installedVersion))
        return suiteVersion();
    if (!m_onlineLatestVersion.isEmpty())
        return m_onlineLatestVersion;
    return suiteVersion();
}

InstallerBackend::InstallerBackend(QObject *parent)
    : InstallerBackend(defaultDependencies(), parent) {}

InstallerBackend::InstallerBackend(const Dependencies &deps, QObject *parent)
    : QObject(parent), m_deps(deps) {
    if (m_deps.homeDir.isEmpty())
        m_deps.homeDir = QDir::homePath();
    if (m_deps.xdgConfigHome.isEmpty())
        m_deps.xdgConfigHome = m_deps.homeDir + QStringLiteral("/.config");
    if (m_deps.xdgDataHome.isEmpty())
        m_deps.xdgDataHome = m_deps.homeDir + QStringLiteral("/.local/share");
    if (!m_deps.findExecutable)
        m_deps.findExecutable = [](const QString &name) { return QStandardPaths::findExecutable(name); };
    if (!m_deps.freeSpaceQuery)
        m_deps.freeSpaceQuery = [](const QString &) { return qint64(0); };

    m_elapsedTimer.setInterval(1000);
    connect(&m_elapsedTimer, &QTimer::timeout, this, [this] {
        m_elapsedSeconds += 1;
        emit operationChanged();
    });

    initCatalogs();
    m_repoDir = !m_deps.repoDir.isEmpty() ? m_deps.repoDir : detectRepoDir();
    if (m_deps.autoProbe)
        probeSystem();
}

InstallerBackend::~InstallerBackend() {
    if (m_pkgProbeProcess) {
        m_pkgProbeProcess->disconnect(this);
        m_pkgProbeProcess->kill();
        m_pkgProbeProcess->waitForFinished(300);
        m_pkgProbeProcess = nullptr;
    }
    cancelOperation();
}

void InstallerBackend::initCatalogs() {
    m_availablePresets = {
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("hybrid")},
            {QStringLiteral("title"), tr("Hybrid")},
            {QStringLiteral("subtitle"), tr("Top frosted bar + auto-hide dock")},
            {QStringLiteral("badge"), tr("Default")},
            {QStringLiteral("layout"), QStringLiteral("hybrid")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("macos")},
            {QStringLiteral("title"), tr("macOS")},
            {QStringLiteral("subtitle"), tr("Top menu bar + always-visible dock")},
            {QStringLiteral("badge"), tr("Familiar")},
            {QStringLiteral("layout"), QStringLiteral("macos")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("windows")},
            {QStringLiteral("title"), tr("Windows 11")},
            {QStringLiteral("subtitle"), tr("Unified bottom taskbar & Start menu")},
            {QStringLiteral("badge"), tr("Classic")},
            {QStringLiteral("layout"), QStringLiteral("windows")}
        }
    };

    m_availableThemes = {
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-glass-dark")}, {QStringLiteral("name"), QStringLiteral("Opro Glass Dark")}, {QStringLiteral("family"), QStringLiteral("Glass")}, {QStringLiteral("mode"), QStringLiteral("dark")}, {QStringLiteral("accent"), QStringLiteral("#5e9eff")}, {QStringLiteral("bg"), QStringLiteral("#0f121a")}, {QStringLiteral("surface"), QStringLiteral("#181e2b")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-glass-light")}, {QStringLiteral("name"), QStringLiteral("Opro Glass Light")}, {QStringLiteral("family"), QStringLiteral("Glass")}, {QStringLiteral("mode"), QStringLiteral("light")}, {QStringLiteral("accent"), QStringLiteral("#2563eb")}, {QStringLiteral("bg"), QStringLiteral("#f3f6fc")}, {QStringLiteral("surface"), QStringLiteral("#ffffff")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-aurora")}, {QStringLiteral("name"), QStringLiteral("Opro Aurora Dark")}, {QStringLiteral("family"), QStringLiteral("Aurora")}, {QStringLiteral("mode"), QStringLiteral("dark")}, {QStringLiteral("accent"), QStringLiteral("#2ee6a6")}, {QStringLiteral("bg"), QStringLiteral("#0b1214")}, {QStringLiteral("surface"), QStringLiteral("#132024")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-aurora-light")}, {QStringLiteral("name"), QStringLiteral("Opro Aurora Light")}, {QStringLiteral("family"), QStringLiteral("Aurora")}, {QStringLiteral("mode"), QStringLiteral("light")}, {QStringLiteral("accent"), QStringLiteral("#0d9468")}, {QStringLiteral("bg"), QStringLiteral("#f2faf7")}, {QStringLiteral("surface"), QStringLiteral("#ffffff")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-sunset")}, {QStringLiteral("name"), QStringLiteral("Opro Sunset Dark")}, {QStringLiteral("family"), QStringLiteral("Sunset")}, {QStringLiteral("mode"), QStringLiteral("dark")}, {QStringLiteral("accent"), QStringLiteral("#ff8c61")}, {QStringLiteral("bg"), QStringLiteral("#161113")}, {QStringLiteral("surface"), QStringLiteral("#231a1d")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-sunset-light")}, {QStringLiteral("name"), QStringLiteral("Opro Sunset Light")}, {QStringLiteral("family"), QStringLiteral("Sunset")}, {QStringLiteral("mode"), QStringLiteral("light")}, {QStringLiteral("accent"), QStringLiteral("#d9532b")}, {QStringLiteral("bg"), QStringLiteral("#fcf6f2")}, {QStringLiteral("surface"), QStringLiteral("#ffffff")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-minimal-dark")}, {QStringLiteral("name"), QStringLiteral("Opro Minimal Dark")}, {QStringLiteral("family"), QStringLiteral("Minimal")}, {QStringLiteral("mode"), QStringLiteral("dark")}, {QStringLiteral("accent"), QStringLiteral("#8b85ff")}, {QStringLiteral("bg"), QStringLiteral("#111216")}, {QStringLiteral("surface"), QStringLiteral("#1a1c22")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("opro-minimal-light")}, {QStringLiteral("name"), QStringLiteral("Opro Minimal Light")}, {QStringLiteral("family"), QStringLiteral("Minimal")}, {QStringLiteral("mode"), QStringLiteral("light")}, {QStringLiteral("accent"), QStringLiteral("#635bff")}, {QStringLiteral("bg"), QStringLiteral("#f6f7f9")}, {QStringLiteral("surface"), QStringLiteral("#ffffff")}}
    };

    m_availableLanguages = {
        QVariantMap{{QStringLiteral("id"), QStringLiteral("en")}, {QStringLiteral("label"), QStringLiteral("English")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("fr")}, {QStringLiteral("label"), QStringLiteral("Français")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("es")}, {QStringLiteral("label"), QStringLiteral("Español")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("da")}, {QStringLiteral("label"), QStringLiteral("Dansk")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("ar")}, {QStringLiteral("label"), QStringLiteral("العربية")}}
    };
}

QString InstallerBackend::detectRepoDir() const {
    const QString shareDir = m_deps.xdgDataHome + QStringLiteral("/opro");
    const QString savedRepo = readFirstLine(shareDir + QStringLiteral("/repo-dir"));
    const QString appDir = QCoreApplication::instance() ? QCoreApplication::applicationDirPath() : QString();
    QStringList candidates;
    if (!appDir.isEmpty()) {
        candidates << QDir::cleanPath(appDir + QStringLiteral("/../../.."))
                   << QDir::cleanPath(appDir + QStringLiteral("/.."));
    }
    if (!savedRepo.isEmpty())
        candidates << savedRepo;
    candidates << QStringLiteral("/usr/share/opro") << QDir::currentPath();

    for (const QString &cand : std::as_const(candidates)) {
        if (QFileInfo::exists(cand + QStringLiteral("/install.sh")))
            return QDir::cleanPath(cand);
    }
    return savedRepo;
}

QString InstallerBackend::suiteVersion() const {
    return QStringLiteral(OPRO_SUITE_VERSION);
}

QString InstallerBackend::configTargetPath() const {
    if (m_selectedMode == QLatin1String("omarchy"))
        return m_deps.xdgConfigHome + QStringLiteral("/omarchy");
    return m_deps.xdgConfigHome + QStringLiteral("/opro");
}

void InstallerBackend::probeSystem() {
    m_distroId = detectDistroId(m_deps.osReleasePath, m_deps.omarchyRootPath);
    m_distroPretty = detectDistroPretty(m_deps.osReleasePath, m_distroId);
    m_packageManager = packageManagerForDistro(m_distroId);
    m_session = detectSessionName(m_deps.xdgDesktopEnv, m_deps.hyprlandSig, m_deps.waylandDisplay);
    m_hasOmarchy = (m_distroId == QLatin1String("omarchy"));
    m_hasHyprland = !m_deps.findExecutable(QStringLiteral("hyprctl")).isEmpty()
                 || !m_deps.findExecutable(QStringLiteral("Hyprland")).isEmpty();
    m_hasQuickshell = !m_deps.findExecutable(QStringLiteral("qs")).isEmpty()
                   || !m_deps.findExecutable(QStringLiteral("quickshell")).isEmpty();
    m_freeSpaceBytes = m_deps.freeSpaceQuery(m_deps.homeDir);

    const QString shareDir = m_deps.xdgDataHome + QStringLiteral("/opro");
    m_installedMode = readFirstLine(shareDir + QStringLiteral("/mode"));
    m_installedVersion = readFirstLine(shareDir + QStringLiteral("/VERSION"));
    m_installed = !m_installedVersion.isEmpty() || QFileInfo::exists(shareDir + QStringLiteral("/uninstall.sh"));
    m_recommendedMode = recommendedModeFor(m_distroId, m_session, m_hasHyprland);
    if (m_selectedMode.isEmpty() || !m_installed)
        m_selectedMode = m_recommendedMode;
    else if (m_installedMode == QLatin1String("omarchy") || m_installedMode == QLatin1String("standalone") || m_installedMode == QLatin1String("apps-only"))
        m_selectedMode = m_installedMode;

    const QString cfgDir = configTargetPath();
    const QString stateHome = qEnvironmentVariable("XDG_STATE_HOME", m_deps.homeDir + QStringLiteral("/.local/state"));
    const QString stateDir = (m_selectedMode == QLatin1String("omarchy"))
        ? (stateHome + QStringLiteral("/omarchy"))
        : (stateHome + QStringLiteral("/opro"));
    m_appliedLanguage = readFirstLine(cfgDir + QStringLiteral("/language"));
    m_appliedPreset = readFirstLine(cfgDir + QStringLiteral("/opro-preset"));
    m_appliedTheme = readFirstLine(stateDir + QStringLiteral("/current/theme.name"));
    static const QStringList kSupportedLangs{
        QStringLiteral("en"), QStringLiteral("fr"), QStringLiteral("es"),
        QStringLiteral("da"), QStringLiteral("ar")
    };
    if (!m_languageUserPicked && kSupportedLangs.contains(m_appliedLanguage))
        m_selectedLanguage = m_appliedLanguage;

    refreshMissingPackages();
    emit stateChanged();

    if (m_installed && !m_onlineUpdateCheckedOnce && !m_deps.runStreaming) {
        m_onlineUpdateCheckedOnce = true;
        checkOnlineUpdate();
    }
}

QStringList InstallerBackend::computeMissingFromBatchOutput(const QString &packageManager, const QStringList &required, const QString &stdoutText) {
    QSet<QString> installed;
    const QStringList lines = stdoutText.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    if (packageManager == QLatin1String("apt")) {
        for (const QString &line : lines) {
            const int tab = line.indexOf(QLatin1Char('\t'));
            if (tab <= 0)
                continue;
            const QString status = line.left(tab).trimmed();
            const QString pkg = line.mid(tab + 1).trimmed();
            if (!pkg.isEmpty() && status.endsWith(QLatin1String("installed"))
                && !status.contains(QLatin1String("not-installed"))
                && !status.contains(QLatin1String("deinstall"))) {
                installed.insert(pkg);
            }
        }
    } else {
        for (const QString &line : lines) {
            const QString pkg = line.trimmed();
            if (!pkg.isEmpty())
                installed.insert(pkg);
        }
    }

    QStringList missing;
    for (const QString &pkg : required) {
        if (!installed.contains(pkg))
            missing << pkg;
    }
    return missing;
}

void InstallerBackend::refreshMissingPackages() {
    if (m_pkgProbeProcess) {
        m_pkgProbeProcess->disconnect(this);
        m_pkgProbeProcess->kill();
        m_pkgProbeProcess->deleteLater();
        m_pkgProbeProcess = nullptr;
    }
    m_missingPackages.clear();
    const QStringList required = requiredPackagesFor(m_distroId, m_selectedMode);
    if (required.isEmpty() || m_packageManager.isEmpty())
        return;

    if (m_deps.useAsyncPackageProbe) {
        QString batchTool;
        QStringList batchArgs;
        if (m_packageManager == QLatin1String("pacman")) {
            batchTool = QStringLiteral("pacman");
            batchArgs = {QStringLiteral("-Qq")};
        } else if (m_packageManager == QLatin1String("dnf") || m_packageManager == QLatin1String("zypper")) {
            batchTool = QStringLiteral("rpm");
            batchArgs = {QStringLiteral("-qa"), QStringLiteral("--qf"), QStringLiteral("%{NAME}\n")};
        } else if (m_packageManager == QLatin1String("apt")) {
            batchTool = QStringLiteral("dpkg-query");
            batchArgs = {QStringLiteral("-W"), QStringLiteral("-f=${Status}\t${Package}\n")};
        } else {
            return;
        }

        const QString resolvedTool = m_deps.findExecutable(batchTool);
        if (resolvedTool.isEmpty())
            return;

        auto *proc = new QProcess(this);
        m_pkgProbeProcess = proc;
        const QString pm = m_packageManager;
        connect(proc, &QProcess::finished, this,
                [this, proc, pm, required](int exitCode, QProcess::ExitStatus exitStatus) {
                    if (m_pkgProbeProcess != proc) {
                        proc->deleteLater();
                        return;
                    }
                    const QString out = QString::fromUtf8(proc->readAllStandardOutput());
                    m_pkgProbeProcess = nullptr;
                    proc->deleteLater();
                    if (exitStatus == QProcess::NormalExit && exitCode == 0 && !out.trimmed().isEmpty()) {
                        m_missingPackages = computeMissingFromBatchOutput(pm, required, out);
                        m_installDeps = !m_missingPackages.isEmpty();
                        emit stateChanged();
                    }
                });
        connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError) {
            if (m_pkgProbeProcess == proc)
                m_pkgProbeProcess = nullptr;
            proc->deleteLater();
        });
        proc->start(resolvedTool, batchArgs);
        return;
    }

    if (!m_deps.runSync)
        return;

    QString queryTool;
    QStringList queryPrefix;
    if (m_packageManager == QLatin1String("pacman")) {
        queryTool = QStringLiteral("pacman");
        queryPrefix = {QStringLiteral("-Qi")};
    } else if (m_packageManager == QLatin1String("dnf") || m_packageManager == QLatin1String("zypper")) {
        queryTool = QStringLiteral("rpm");
        queryPrefix = {QStringLiteral("-q")};
    } else if (m_packageManager == QLatin1String("apt")) {
        queryTool = QStringLiteral("dpkg");
        queryPrefix = {QStringLiteral("-s")};
    } else {
        return;
    }

    if (m_deps.findExecutable(queryTool).isEmpty())
        return;
    for (const QString &pkg : required) {
        QStringList args = queryPrefix;
        args << pkg;
        const CommandResult res = m_deps.runSync(queryTool, args);
        if (res.exitCode != 0)
            m_missingPackages << pkg;
    }
    m_installDeps = !m_missingPackages.isEmpty();
}

void InstallerBackend::setStep(int s) {
    const int clamped = qBound(0, s, 3);
    if (m_step == clamped)
        return;
    m_step = clamped;
    emit stateChanged();
}

void InstallerBackend::setMaintenanceMode(bool on) {
    if (m_maintenanceMode == on)
        return;
    m_maintenanceMode = on;
    emit stateChanged();
}

void InstallerBackend::setRepoDir(const QString &dir) {
    const QString clean = dir.trimmed();
    if (m_repoDir == clean)
        return;
    m_repoDir = clean;
    emit stateChanged();
}

void InstallerBackend::setSelectedMode(const QString &mode) {
    if (mode != QLatin1String("omarchy") && mode != QLatin1String("standalone") && mode != QLatin1String("apps-only"))
        return;
    const QString effective = mode;
    if (m_selectedMode == effective)
        return;
    m_selectedMode = effective;
    refreshMissingPackages();
    emit stateChanged();

    if (m_installed && !m_onlineUpdateCheckedOnce && !m_deps.runStreaming) {
        m_onlineUpdateCheckedOnce = true;
        checkOnlineUpdate();
    }
}

void InstallerBackend::setSelectedPreset(const QString &preset) {
    if (preset != QLatin1String("hybrid") && preset != QLatin1String("macos") && preset != QLatin1String("windows"))
        return;
    if (m_selectedPreset == preset)
        return;
    m_selectedPreset = preset;
    emit stateChanged();
}

void InstallerBackend::setSelectedTheme(const QString &theme) {
    const QString clean = theme.trimmed();
    if (clean.isEmpty() || m_selectedTheme == clean)
        return;
    m_selectedTheme = clean;
    emit stateChanged();
}

void InstallerBackend::setSelectedLanguage(const QString &lang) {
    const QString clean = lang.trimmed().toLower();
    static const QStringList kSupported{
        QStringLiteral("en"), QStringLiteral("fr"), QStringLiteral("es"),
        QStringLiteral("da"), QStringLiteral("ar")
    };
    if (!kSupported.contains(clean))
        return;
    m_languageUserPicked = true;
    m_selectedLanguage = clean;
    const QString cfgDir = configTargetPath();
    QDir().mkpath(cfgDir);
    const QString targetPath = cfgDir + QStringLiteral("/language");
    const QString tmpPath = targetPath + QStringLiteral(".tmp");
    QFile f(tmpPath);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        f.write((clean + QLatin1Char('\n')).toUtf8());
        f.close();
        QFile::remove(targetPath);
        QFile::rename(tmpPath, targetPath);
        m_appliedLanguage = clean;
    }
    emit languageChanged();
    emit stateChanged();
}

void InstallerBackend::setInstallDeps(bool on) {
    if (m_installDeps == on)
        return;
    m_installDeps = on;
    emit stateChanged();
}

void InstallerBackend::setBuildApps(bool on) {
    if (m_buildApps == on)
        return;
    m_buildApps = on;
    emit stateChanged();
}

void InstallerBackend::setLaunchWelcomeAfter(bool on) {
    if (m_launchWelcomeAfter == on)
        return;
    m_launchWelcomeAfter = on;
    emit stateChanged();
}

void InstallerBackend::setRestoreBackupOnUninstall(bool on) {
    if (m_restoreBackupOnUninstall == on)
        return;
    m_restoreBackupOnUninstall = on;
    emit stateChanged();
}

void InstallerBackend::nextStep() {
    if (m_step == 0 && (m_maintenanceMode || isUpdateFlow())) {
        setStep(2);
        return;
    }
    setStep(m_step + 1);
}

void InstallerBackend::prevStep() {
    if (m_step == 2 && (m_maintenanceMode || isUpdateFlow())) {
        setStep(0);
        return;
    }
    setStep(m_step - 1);
}

void InstallerBackend::enterUninstallFlow() {
    m_maintenanceMode = true;
    m_step = 2;
    emit stateChanged();
}

void InstallerBackend::enterUpdateFlow() {
    m_maintenanceMode = false;
    m_systemUpdateMode = false;
    m_step = 1;
    emit stateChanged();
}

void InstallerBackend::enterSystemUpdateFlow() {
    m_maintenanceMode = false;
    m_aiInstallMode = false;
    m_systemUpdateMode = true;
    m_installed = true;
    m_lastAction = QStringLiteral("system-update");
    m_step = 2;
    m_progress = 0.05;
    m_currentStepLabel = tr("Preparing system & Opro update…");
    initPhases(QStringLiteral("system-update"));
    emit stateChanged();
    emit operationChanged();
}

void InstallerBackend::enterAiInstallFlow(const QString &providerId) {
    m_maintenanceMode = false;
    m_systemUpdateMode = false;
    m_aiInstallMode = true;
    m_aiProviderId = providerId.trimmed().toLower();
    m_aiProviderName = providerDisplayName(m_aiProviderId);
    m_lastAction = QStringLiteral("ai-install");
    m_step = 2;
    m_progress = 0.05;
    m_currentStepLabel = tr("Preparing %1 installation…").arg(m_aiProviderName);
    initPhases(QStringLiteral("ai-install"));
    emit stateChanged();
    emit operationChanged();
}

void InstallerBackend::startAiInstall() {
    if (m_busy || m_aiProviderId.isEmpty())
        return;

    QString quotaBin;
    const QString localBin = m_deps.homeDir + QStringLiteral("/.local/bin/opro-ai-quota");
    const QString repoBin = m_repoDir.isEmpty() ? QString() : (m_repoDir + QStringLiteral("/bin/opro-ai-quota"));
    if (QFileInfo::exists(localBin))
        quotaBin = localBin;
    else if (!m_deps.findExecutable(QStringLiteral("opro-ai-quota")).isEmpty())
        quotaBin = m_deps.findExecutable(QStringLiteral("opro-ai-quota"));
    else if (!repoBin.isEmpty() && QFileInfo::exists(repoBin))
        quotaBin = repoBin;
    else
        quotaBin = QStringLiteral("opro-ai-quota");

    const QStringList args{QStringLiteral("--install-stream"), m_aiProviderId};

    m_maintenanceMode = false;
    m_systemUpdateMode = false;
    m_aiInstallMode = true;
    m_cancelled = false;
    m_busy = true;
    m_operationFinished = false;
    m_operationSuccess = false;
    m_authPromptVisible = false;
    m_authPromptError = false;
    m_rebootRequired = false;
    m_lastAction = QStringLiteral("ai-install");
    m_progress = 0.08;
    m_currentStepLabel = tr("Installing %1…").arg(m_aiProviderName);
    m_currentSubstep.clear();
    initPhases(QStringLiteral("ai-install"));
    startElapsedTimer();
    m_liveLogText.clear();
    emit logCleared();
    m_statusBanner.clear();
    m_statusBannerError = false;
    m_step = 2;
    emit stateChanged();
    emit operationChanged();

    auto finish = [this](int exitCode) {
        stopElapsedTimer();
        m_busy = false;
        m_authPromptVisible = false;
        m_operationFinished = true;
        if (m_cancelled) {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Installation cancelled");
            setBanner(tr("Installation was cancelled."), true);
            return;
        }
        if (exitCode == 0) {
            finishPhases(true);
            m_progress = 1.0;
            m_operationSuccess = true;
            m_currentStepLabel = tr("%1 installed").arg(m_aiProviderName);
            m_currentSubstep.clear();
            setBanner(tr("%1 is ready to use.").arg(m_aiProviderName), false);
            setStep(3);
        } else {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Installation failed");
            if (exitCode == 126 || exitCode == 127)
                setBanner(tr("Administrator permission was cancelled. No changes were completed."), true);
            else
                setBanner(tr("Could not finish installing %1. Open the details log below.").arg(m_aiProviderName), true);
        }
    };

    if (m_deps.runStreaming) {
        m_deps.runStreaming(quotaBin, args, [this](const QString &line) { appendLogLine(line); }, finish);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        while (proc->canReadLine())
            appendLogLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, &QProcess::finished, this, [this, proc, finish](int exitCode, QProcess::ExitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            for (const QString &line : tail.split('\n', Qt::SkipEmptyParts))
                appendLogLine(line);
        }
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(exitCode);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, finish](QProcess::ProcessError) {
        if (m_activeProcess != proc)
            return;
        appendLogLine(proc->errorString());
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(-1);
    });
    proc->start(quotaBin, args);
}

void InstallerBackend::submitAuthPassword(const QString &password) {
    m_authPromptVisible = false;
    m_authPromptError = false;
    emit operationChanged();
    if (!m_activeProcess)
        return;
    const QByteArray payload = password.toUtf8() + '\n';
    m_activeProcess->write(payload);
}

void InstallerBackend::cancelAuthPrompt() {
    m_authPromptVisible = false;
    m_authPromptError = false;
    emit operationChanged();
    if (m_activeProcess) {
        m_activeProcess->write("@@OPRO_AUTH_CANCEL\n");
    }
    cancelOperation();
}

void InstallerBackend::rebootSystem() {
    if (!m_deps.startDetached)
        return;
    if (m_hasOmarchy && !m_deps.findExecutable(QStringLiteral("omarchy-system")).isEmpty()) {
        m_deps.startDetached(QStringLiteral("omarchy-system"), {QStringLiteral("reboot")});
        return;
    }
    m_deps.startDetached(QStringLiteral("systemctl"), {QStringLiteral("reboot")});
}

void InstallerBackend::startSystemUpdate() {
    if (m_busy)
        return;

    const QString localUp = m_deps.homeDir + QStringLiteral("/.local/bin/opro-updates");
    const QString upBin = QFileInfo::exists(localUp)
        ? localUp
        : (m_deps.findExecutable(QStringLiteral("opro-updates")).isEmpty()
               ? QStringLiteral("opro-updates")
               : m_deps.findExecutable(QStringLiteral("opro-updates")));
    const QStringList args{QStringLiteral("--run-all"), QStringLiteral("--gui-stream")};

    m_maintenanceMode = false;
    m_systemUpdateMode = true;
    m_installed = true;
    m_cancelled = false;
    m_busy = true;
    m_operationFinished = false;
    m_operationSuccess = false;
    m_authPromptVisible = false;
    m_authPromptError = false;
    m_rebootRequired = false;
    m_lastAction = QStringLiteral("system-update");
    m_progress = 0.05;
    m_currentStepLabel = tr("Updating System & Opro…");
    m_currentSubstep.clear();
    initPhases(QStringLiteral("system-update"));
    startElapsedTimer();
    m_liveLogText.clear();
    emit logCleared();
    m_statusBanner.clear();
    m_statusBannerError = false;
    m_step = 2;
    emit stateChanged();
    emit operationChanged();

    auto finish = [this](int exitCode) {
        stopElapsedTimer();
        m_busy = false;
        m_authPromptVisible = false;
        m_operationFinished = true;
        if (m_cancelled) {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Update cancelled");
            setBanner(tr("Update was cancelled."), true);
            return;
        }
        if (exitCode == 0) {
            finishPhases(true);
            m_progress = 1.0;
            m_operationSuccess = true;
            m_onlineUpdateAvailable = false;
            m_currentStepLabel = tr("Update complete");
            m_currentSubstep.clear();
            setBanner(tr("System and Opro updated cleanly."), false);
            probeSystem();
            setStep(3);
        } else {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Update failed");
            if (exitCode == 126 || exitCode == 127)
                setBanner(tr("Administrator permission was cancelled. No changes were completed."), true);
            else
                setBanner(tr("Update could not finish. Open the details log below."), true);
        }
    };

    if (m_deps.runStreaming) {
        m_deps.runStreaming(upBin, args, [this](const QString &line) { appendLogLine(line); }, finish);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        while (proc->canReadLine())
            appendLogLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, &QProcess::finished, this, [this, proc, finish](int exitCode, QProcess::ExitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            for (const QString &line : tail.split('\n', Qt::SkipEmptyParts))
                appendLogLine(line);
        }
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(exitCode);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, finish](QProcess::ProcessError) {
        if (m_activeProcess != proc)
            return;
        appendLogLine(proc->errorString());
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(-1);
    });
    proc->start(upBin, args);
}

void InstallerBackend::checkOnlineUpdate() {
    if (m_checkingOnlineUpdate || m_deps.runStreaming)
        return;

    const QString localBin = m_deps.homeDir + QStringLiteral("/.local/bin/opro");
    const QString oproBin = QFileInfo::exists(localBin) ? localBin : m_deps.findExecutable(QStringLiteral("opro"));
    if (oproBin.isEmpty())
        return;

    m_checkingOnlineUpdate = true;
    emit stateChanged();

    auto *proc = new QProcess(this);
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, proc](int code, QProcess::ExitStatus status) {
                const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
                proc->deleteLater();
                m_checkingOnlineUpdate = false;
                if (status == QProcess::NormalExit && code == 0) {
                    const QJsonDocument doc = QJsonDocument::fromJson(out.toUtf8());
                    if (doc.isObject()) {
                        const QJsonObject obj = doc.object();
                        m_onlineUpdateAvailable = obj.value(QStringLiteral("updateAvailable")).toBool(false);
                        m_onlineLatestVersion = obj.value(QStringLiteral("latestVersion")).toString().trimmed();
                    }
                }
                emit stateChanged();
            });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            proc->deleteLater();
            m_checkingOnlineUpdate = false;
            emit stateChanged();
        }
    });
    proc->start(oproBin, {QStringLiteral("update"), QStringLiteral("--check"), QStringLiteral("--json")});
}

void InstallerBackend::initPhases(const QString &action) {
    m_progressPhases.clear();
    auto makePhase = [](const QString &id, const QString &label, const QString &state) {
        return QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("label"), label},
            {QStringLiteral("state"), state}
        };
    };
    if (action == QLatin1String("ai-install")) {
        m_progressPhases << makePhase(QStringLiteral("prepare"), tr("Prepare"), QStringLiteral("active"))
                         << makePhase(QStringLiteral("install"), tr("Install"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("done"), tr("Verify"), QStringLiteral("pending"));
    } else if (action == QLatin1String("system-update")) {
        m_progressPhases << makePhase(QStringLiteral("system"), tr("System packages"), QStringLiteral("active"))
                         << makePhase(QStringLiteral("opro"), tr("Opro Suite"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("refresh"), tr("Refresh shell"), QStringLiteral("pending"));
    } else if (action == QLatin1String("update")) {
        m_progressPhases << makePhase(QStringLiteral("download"), tr("Download release"), QStringLiteral("active"))
                         << makePhase(QStringLiteral("verify"), tr("Verify checksum"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("install"), tr("Install update"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("refresh"), tr("Refresh shell"), QStringLiteral("pending"));
    } else if (action == QLatin1String("uninstall")) {
        m_progressPhases << makePhase(QStringLiteral("remove"), tr("Remove Opro files"), QStringLiteral("active"))
                         << makePhase(QStringLiteral("restore"), tr("Restore backups"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("finish"), tr("Clean up"), QStringLiteral("pending"));
    } else if (m_selectedMode == QLatin1String("apps-only")) {
        m_progressPhases << makePhase(QStringLiteral("deps"), tr("Dependencies"), m_missingPackages.isEmpty() ? QStringLiteral("done") : QStringLiteral("pending"))
                         << makePhase(QStringLiteral("themes"), tr("Themes"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("apps"), tr("Native apps"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("apply"), tr("Apply theme"), QStringLiteral("pending"));
    } else {
        m_progressPhases << makePhase(QStringLiteral("deps"), tr("Dependencies"), m_missingPackages.isEmpty() ? QStringLiteral("done") : QStringLiteral("pending"))
                         << makePhase(QStringLiteral("backup"), tr("Backup configs"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("themes"), tr("Themes"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("shell"), tr("Desktop shell"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("apps"), tr("Native apps"), QStringLiteral("pending"))
                         << makePhase(QStringLiteral("apply"), tr("Apply setup"), QStringLiteral("pending"));
    }
}

void InstallerBackend::setActivePhase(const QString &phaseId) {
    int targetIdx = -1;
    for (int i = 0; i < m_progressPhases.size(); ++i) {
        if (m_progressPhases[i].toMap().value(QStringLiteral("id")).toString() == phaseId) {
            targetIdx = i;
            break;
        }
    }
    if (targetIdx < 0)
        return;
    for (int i = 0; i < m_progressPhases.size(); ++i) {
        QVariantMap m = m_progressPhases[i].toMap();
        if (i < targetIdx)
            m[QStringLiteral("state")] = QStringLiteral("done");
        else if (i == targetIdx)
            m[QStringLiteral("state")] = QStringLiteral("active");
        else
            m[QStringLiteral("state")] = QStringLiteral("pending");
        m_progressPhases[i] = m;
    }
}

void InstallerBackend::finishPhases(bool success) {
    for (int i = 0; i < m_progressPhases.size(); ++i) {
        QVariantMap m = m_progressPhases[i].toMap();
        const QString st = m.value(QStringLiteral("state")).toString();
        if (success)
            m[QStringLiteral("state")] = QStringLiteral("done");
        else if (st == QLatin1String("active"))
            m[QStringLiteral("state")] = QStringLiteral("error");
        m_progressPhases[i] = m;
    }
}

void InstallerBackend::startElapsedTimer() {
    m_elapsedSeconds = 0;
    if (!m_deps.runStreaming)
        m_elapsedTimer.start();
}

void InstallerBackend::stopElapsedTimer() {
    m_elapsedTimer.stop();
}

void InstallerBackend::startOnlineUpdate() {
    if (m_busy)
        return;

    const QString localBin = m_deps.homeDir + QStringLiteral("/.local/bin/opro");
    const QString oproBin = QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro");
    const QStringList args{QStringLiteral("update"), QStringLiteral("--from-release"), QStringLiteral("--yes")};

    m_cancelled = false;
    m_busy = true;
    m_operationFinished = false;
    m_operationSuccess = false;
    m_lastAction = QStringLiteral("update");
    m_progress = 0.06;
    m_currentStepLabel = tr("Checking for latest Opro release…");
    m_currentSubstep.clear();
    initPhases(QStringLiteral("update"));
    startElapsedTimer();
    m_liveLogText.clear();
    emit logCleared();
    m_statusBanner.clear();
    m_statusBannerError = false;
    m_step = 2;
    emit stateChanged();
    emit operationChanged();

    appendLogLine(QStringLiteral("$ ") + oproBin + QLatin1Char(' ') + args.join(QLatin1Char(' ')));

    auto finish = [this](int exitCode) {
        stopElapsedTimer();
        m_busy = false;
        m_operationFinished = true;
        if (m_cancelled) {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Update cancelled");
            setBanner(tr("Update was cancelled."), true);
            return;
        }
        if (exitCode == 0) {
            finishPhases(true);
            m_progress = 1.0;
            m_operationSuccess = true;
            m_onlineUpdateAvailable = false;
            m_currentStepLabel = tr("Update complete");
            m_currentSubstep.clear();
            setBanner(m_onlineLatestVersion.isEmpty()
                          ? tr("Opro updated successfully.")
                          : tr("Opro updated to v%1 successfully.").arg(m_onlineLatestVersion),
                      false);
            probeSystem();
            setStep(3);
        } else {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Update failed");
            if (exitCode == 126 || exitCode == 127)
                setBanner(tr("Administrator permission was cancelled. No changes were completed."), true);
            else
                setBanner(tr("Update could not finish. Open the details log below."), true);
        }
    };

    if (m_deps.runStreaming) {
        m_deps.runStreaming(oproBin, args, [this](const QString &line) { appendLogLine(line); }, finish);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("OPRO_PROGRESS_EVENTS"), QStringLiteral("1"));
    proc->setProcessEnvironment(env);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        while (proc->canReadLine())
            appendLogLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, &QProcess::finished, this, [this, proc, finish](int exitCode, QProcess::ExitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            for (const QString &line : tail.split('\n', Qt::SkipEmptyParts))
                appendLogLine(line);
        }
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(exitCode);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, finish](QProcess::ProcessError) {
        if (m_activeProcess != proc)
            return;
        appendLogLine(proc->errorString());
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(-1);
    });
    proc->start(oproBin, args);
}

void InstallerBackend::startSmartUpdate() {
    if (m_busy)
        return;

    const QString localInstall = m_repoDir.isEmpty() ? QString() : (m_repoDir + QStringLiteral("/install.sh"));
    const bool hasLocalScript = !localInstall.isEmpty() && QFileInfo::exists(localInstall);
    const bool onlineIsNewer = m_onlineUpdateAvailable && !m_onlineLatestVersion.isEmpty()
        && isVersionNewer(m_onlineLatestVersion, suiteVersion());

    if (onlineIsNewer || !hasLocalScript) {
        startOnlineUpdate();
        return;
    }

    QStringList args{localInstall};
    if (m_installDeps && !m_missingPackages.isEmpty())
        args << QStringLiteral("--install-deps");
    if (!m_buildApps)
        args << QStringLiteral("--no-build");
    args << QStringLiteral("--yes");

    const QString program = QStringLiteral("bash");
    m_cancelled = false;
    m_busy = true;
    m_operationFinished = false;
    m_operationSuccess = false;
    m_lastAction = QStringLiteral("update");
    m_progress = 0.06;
    m_currentStepLabel = tr("Updating Opro…");
    m_currentSubstep.clear();
    initPhases(QStringLiteral("install"));
    startElapsedTimer();
    m_liveLogText.clear();
    emit logCleared();
    m_statusBanner.clear();
    m_statusBannerError = false;
    m_step = 2;
    emit stateChanged();
    emit operationChanged();

    appendLogLine(QStringLiteral("$ bash ") + args.join(QLatin1Char(' ')));

    auto finish = [this](int exitCode) {
        stopElapsedTimer();
        m_busy = false;
        m_operationFinished = true;
        if (m_cancelled) {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Update cancelled");
            setBanner(tr("Update was cancelled."), true);
            return;
        }
        if (exitCode == 0) {
            finishPhases(true);
            m_progress = 1.0;
            m_operationSuccess = true;
            m_onlineUpdateAvailable = false;
            m_currentStepLabel = tr("Update complete");
            m_currentSubstep.clear();
            const QString targetVer = updateTargetVersion();
            setBanner(targetVer.isEmpty()
                          ? tr("Opro updated successfully.")
                          : tr("Opro updated to v%1 successfully.").arg(targetVer),
                      false);
            probeSystem();
            setStep(3);
        } else {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Update failed");
            if (exitCode == 126 || exitCode == 127)
                setBanner(tr("Administrator permission was cancelled. No changes were completed."), true);
            else
                setBanner(tr("Update could not finish. Open the details log below."), true);
        }
    };

    if (m_deps.runStreaming) {
        m_deps.runStreaming(program, args, [this](const QString &line) { appendLogLine(line); }, finish);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("OPRO_PROGRESS_EVENTS"), QStringLiteral("1"));
    proc->setProcessEnvironment(env);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        while (proc->canReadLine())
            appendLogLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, &QProcess::finished, this, [this, proc, finish](int exitCode, QProcess::ExitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            for (const QString &line : tail.split('\n', Qt::SkipEmptyParts))
                appendLogLine(line);
        }
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(exitCode);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, finish](QProcess::ProcessError) {
        if (m_activeProcess != proc)
            return;
        appendLogLine(proc->errorString());
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(-1);
    });
    proc->start(program, args);
}

QString InstallerBackend::findUninstallScript() const {
    const QString installedScript = m_deps.xdgDataHome + QStringLiteral("/opro/uninstall.sh");
    if (QFileInfo::exists(installedScript))
        return installedScript;
    if (!m_repoDir.isEmpty() && QFileInfo::exists(m_repoDir + QStringLiteral("/uninstall.sh")))
        return m_repoDir + QStringLiteral("/uninstall.sh");
    return installedScript;
}

QStringList InstallerBackend::buildInstallCommand() const {
    const QString script = m_repoDir.isEmpty()
        ? QStringLiteral("./install.sh")
        : (m_repoDir + QStringLiteral("/install.sh"));
    QStringList cmd{QStringLiteral("bash"), script};
    if (m_selectedMode != QLatin1String("apps-only"))
        cmd << QStringLiteral("--preset") << m_selectedPreset;
    cmd << QStringLiteral("--theme") << m_selectedTheme;
    if (!m_selectedLanguage.isEmpty())
        cmd << QStringLiteral("--language") << m_selectedLanguage;
    if (m_installDeps && !m_missingPackages.isEmpty())
        cmd << QStringLiteral("--install-deps");
    if (!m_buildApps)
        cmd << QStringLiteral("--no-build");
    if (m_launchWelcomeAfter && m_buildApps && m_selectedMode != QLatin1String("apps-only"))
        cmd << QStringLiteral("--welcome");
    cmd << QStringLiteral("--yes");
    return cmd;
}

QStringList InstallerBackend::buildUninstallCommand() const {
    QStringList cmd{QStringLiteral("bash"), findUninstallScript(), QStringLiteral("--yes")};
    if (m_restoreBackupOnUninstall)
        cmd << QStringLiteral("--restore-backup");
    return cmd;
}

QString InstallerBackend::installCommandPreview() const {
    QStringList parts;
    for (const QString &arg : buildInstallCommand())
        parts << quoteArg(arg);
    return parts.join(QLatin1Char(' '));
}

QString InstallerBackend::uninstallCommandPreview() const {
    QStringList parts;
    for (const QString &arg : buildUninstallCommand())
        parts << quoteArg(arg);
    return parts.join(QLatin1Char(' '));
}

void InstallerBackend::appendLogLine(const QString &line) {
    const QString clean = line.trimmed();
    if (clean.isEmpty())
        return;

    if (clean.startsWith(QLatin1String("@@OPRO_AUTH_PROMPT"))) {
        m_authPromptVisible = true;
        m_authPromptError = false;
        m_authPromptMessage = clean.mid(18).trimmed();
        if (m_authPromptMessage.isEmpty())
            m_authPromptMessage = tr("Administrator password required");
        emit operationChanged();
        return;
    }
    if (clean.startsWith(QLatin1String("@@OPRO_AUTH_RETRY"))) {
        m_authPromptVisible = true;
        m_authPromptError = true;
        m_authPromptMessage = clean.mid(17).trimmed();
        if (m_authPromptMessage.isEmpty())
            m_authPromptMessage = tr("Incorrect password. Please try again.");
        emit operationChanged();
        return;
    }
    if (clean == QLatin1String("@@OPRO_REBOOT_REQUIRED")) {
        m_rebootRequired = true;
        emit operationChanged();
        return;
    }

    double evProg = -1.0;
    QString evPhase;
    QString evLabel;
    if (parseProgressEventLine(clean, &evProg, &evPhase, &evLabel)) {
        m_progress = qMax(m_progress, evProg);
        if (!evPhase.isEmpty())
            setActivePhase(evPhase);
        if (!evLabel.isEmpty()) {
            m_currentSubstep = evLabel;
            if (!evLabel.contains(QLatin1Char('(')))
                m_currentStepLabel = evLabel;
        }
        emit operationChanged();
        return;
    }

    if (!m_liveLogText.isEmpty())
        m_liveLogText.append(QLatin1Char('\n'));
    m_liveLogText.append(clean);
    emit logLineAppended(clean);
    QString stepLabel;
    const double p = parseInstallProgressLine(clean, &stepLabel);
    if (p >= 0.0) {
        m_progress = qMax(m_progress, p);
        m_currentStepLabel = stepLabel;
    }
    emit operationChanged();
}

void InstallerBackend::setBanner(const QString &msg, bool error) {
    m_statusBanner = msg;
    m_statusBannerError = error;
    emit operationChanged();
}

void InstallerBackend::startInstall() {
    if (m_busy)
        return;
    const QStringList cmd = buildInstallCommand();
    if (cmd.size() < 2)
        return;

    m_cancelled = false;
    m_busy = true;
    m_operationFinished = false;
    m_operationSuccess = false;
    m_rebootRequired = false;
    m_lastAction = QStringLiteral("install");
    m_progress = 0.04;
    m_currentStepLabel = tr("Starting Opro installation…");
    m_currentSubstep.clear();
    initPhases(QStringLiteral("install"));
    startElapsedTimer();
    m_liveLogText.clear();
    emit logCleared();
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit operationChanged();

    const QString program = cmd.first();
    const QStringList args = cmd.mid(1);
    appendLogLine(QStringLiteral("$ ") + installCommandPreview());

    auto finish = [this](int exitCode) {
        stopElapsedTimer();
        m_busy = false;
        m_operationFinished = true;
        if (m_cancelled) {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Installation cancelled");
            setBanner(tr("Installation was cancelled."), true);
            return;
        }
        if (exitCode == 0) {
            finishPhases(true);
            m_progress = 1.0;
            m_operationSuccess = true;
            m_currentStepLabel = tr("Installation complete");
            m_currentSubstep.clear();
            const bool needRebootForStandalone = (m_selectedMode == QLatin1String("standalone")
                                                  && m_session != QLatin1String("hyprland"));
            m_rebootRequired = needRebootForStandalone;
            setBanner(tr("Opro installed successfully."), false);
            probeSystem();
            if (needRebootForStandalone)
                m_rebootRequired = true;
            emit operationChanged();
            setStep(3);
        } else {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Installation failed");
            if (exitCode == 126 || exitCode == 127)
                setBanner(tr("Administrator permission was cancelled. No changes were completed."), true);
            else
                setBanner(tr("Installation could not finish. Open the details log below."), true);
        }
    };

    if (m_deps.runStreaming) {
        m_deps.runStreaming(program, args, [this](const QString &line) { appendLogLine(line); }, finish);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("OPRO_PROGRESS_EVENTS"), QStringLiteral("1"));
    proc->setProcessEnvironment(env);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        while (proc->canReadLine())
            appendLogLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, &QProcess::finished, this, [this, proc, finish](int exitCode, QProcess::ExitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            for (const QString &line : tail.split('\n', Qt::SkipEmptyParts))
                appendLogLine(line);
        }
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(exitCode);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, finish](QProcess::ProcessError) {
        if (m_activeProcess != proc)
            return;
        appendLogLine(proc->errorString());
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(-1);
    });
    proc->start(program, args);
}

void InstallerBackend::startUninstall() {
    if (m_busy)
        return;
    const QStringList cmd = buildUninstallCommand();
    m_cancelled = false;
    m_busy = true;
    m_operationFinished = false;
    m_operationSuccess = false;
    m_lastAction = QStringLiteral("uninstall");
    m_progress = 0.1;
    m_currentStepLabel = tr("Removing Opro…");
    m_currentSubstep.clear();
    initPhases(QStringLiteral("uninstall"));
    startElapsedTimer();
    m_liveLogText.clear();
    emit logCleared();
    m_statusBanner.clear();
    m_statusBannerError = false;
    emit operationChanged();

    const QString program = cmd.first();
    const QStringList args = cmd.mid(1);
    appendLogLine(QStringLiteral("$ ") + uninstallCommandPreview());

    auto finish = [this](int exitCode) {
        stopElapsedTimer();
        m_busy = false;
        m_operationFinished = true;
        if (m_cancelled) {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Uninstall cancelled");
            setBanner(tr("Uninstall was cancelled."), true);
            return;
        }
        if (exitCode == 0) {
            finishPhases(true);
            m_progress = 1.0;
            m_operationSuccess = true;
            m_currentStepLabel = tr("Uninstall complete");
            m_currentSubstep.clear();
            setBanner(tr("Opro has been removed cleanly."), false);
            probeSystem();
            setStep(3);
        } else {
            finishPhases(false);
            m_operationSuccess = false;
            m_currentStepLabel = tr("Uninstall failed");
            if (exitCode == 126 || exitCode == 127)
                setBanner(tr("Administrator permission was cancelled. No changes were completed."), true);
            else
                setBanner(tr("Uninstall could not finish. Open the details log below."), true);
        }
    };

    if (m_deps.runStreaming) {
        m_deps.runStreaming(program, args, [this](const QString &line) { appendLogLine(line); }, finish);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeProcess = proc;
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        while (proc->canReadLine())
            appendLogLine(QString::fromUtf8(proc->readLine()));
    });
    connect(proc, &QProcess::finished, this, [this, proc, finish](int exitCode, QProcess::ExitStatus) {
        const QString tail = QString::fromUtf8(proc->readAllStandardOutput());
        if (!tail.isEmpty()) {
            for (const QString &line : tail.split('\n', Qt::SkipEmptyParts))
                appendLogLine(line);
        }
        proc->deleteLater();
        m_activeProcess = nullptr;
        finish(exitCode);
    });
    proc->start(program, args);
}

void InstallerBackend::cancelOperation() {
    if (!m_busy || !m_activeProcess)
        return;
    m_cancelled = true;
    m_activeProcess->terminate();
    if (!m_activeProcess->waitForFinished(1200))
        m_activeProcess->kill();
}

void InstallerBackend::launchSettings() {
    const QString localBin = m_deps.homeDir + QStringLiteral("/.local/bin/opro-settings");
    const QString prog = QFileInfo::exists(localBin) ? localBin : QStringLiteral("opro-settings");
    if (m_deps.startDetached)
        m_deps.startDetached(prog, {});
}

void InstallerBackend::copyLogToClipboard() {
    if (auto *cb = QGuiApplication::clipboard())
        cb->setText(m_liveLogText);
}

void InstallerBackend::clearLog() {
    m_liveLogText.clear();
    emit logCleared();
    emit operationChanged();
}

void InstallerBackend::loadDemoData() {
    m_distroId = QStringLiteral("arch");
    m_distroPretty = QStringLiteral("Arch Linux (CachyOS)");
    m_packageManager = QStringLiteral("pacman");
    m_session = QStringLiteral("hyprland");
    m_hasOmarchy = false;
    m_hasHyprland = true;
    m_hasQuickshell = false;
    m_freeSpaceBytes = 128LL * 1024 * 1024 * 1024;
    m_installed = false;
    m_installedVersion.clear();
    m_installedMode.clear();
    m_onlineUpdateAvailable = false;
    m_onlineLatestVersion.clear();
    m_recommendedMode = QStringLiteral("standalone");
    m_selectedMode = QStringLiteral("standalone");
    m_selectedPreset = QStringLiteral("hybrid");
    m_selectedTheme = QStringLiteral("opro-glass-dark");
    m_missingPackages = {QStringLiteral("quickshell"), QStringLiteral("swaybg"), QStringLiteral("hyprlock")};
    m_installDeps = true;
    m_buildApps = true;
    m_launchWelcomeAfter = true;
    m_repoDir = QStringLiteral("/home/user/opro");
    emit stateChanged();
}

void InstallerBackend::loadDemoUpdateData() {
    m_distroId = QStringLiteral("omarchy");
    m_distroPretty = QStringLiteral("Omarchy 4.6.3");
    m_packageManager = QStringLiteral("pacman");
    m_session = QStringLiteral("hyprland");
    m_hasOmarchy = true;
    m_hasHyprland = true;
    m_hasQuickshell = true;
    m_freeSpaceBytes = 94LL * 1024 * 1024 * 1024;
    m_installed = true;
    m_installedVersion = QStringLiteral("2.0.0");
    m_installedMode = QStringLiteral("omarchy");
    m_onlineUpdateAvailable = true;
    m_onlineLatestVersion = suiteVersion();
    m_recommendedMode = QStringLiteral("omarchy");
    m_selectedMode = QStringLiteral("omarchy");
    m_selectedPreset = QStringLiteral("hybrid");
    m_selectedTheme = QStringLiteral("opro-glass-dark");
    m_missingPackages.clear();
    m_installDeps = false;
    m_buildApps = true;
    m_launchWelcomeAfter = false;
    m_repoDir = QStringLiteral("/home/user/opro");
    emit stateChanged();
}
