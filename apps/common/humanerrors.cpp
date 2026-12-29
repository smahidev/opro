#include "humanerrors.h"

#include <QFileInfo>
#include <QRegularExpression>

namespace OproErrors {

QString friendlyToolHint(const QString &toolName) {
    const QString base = QFileInfo(toolName.trimmed()).fileName().toLower();
    if (base == QLatin1String("nmcli"))
        return QStringLiteral("NetworkManager (nmcli)");
    if (base == QLatin1String("bluetoothctl"))
        return QStringLiteral("BlueZ Bluetooth tools (bluetoothctl)");
    if (base == QLatin1String("ufw"))
        return QStringLiteral("UFW firewall");
    if (base == QLatin1String("smartctl"))
        return QStringLiteral("smartmontools (smartctl)");
    if (base == QLatin1String("rsync"))
        return QStringLiteral("rsync");
    if (base == QLatin1String("snapper"))
        return QStringLiteral("Snapper");
    if (base == QLatin1String("pactl") || base == QLatin1String("wpctl"))
        return QStringLiteral("PipeWire audio tools");
    if (base == QLatin1String("brightnessctl"))
        return QStringLiteral("brightnessctl");
    if (base == QLatin1String("powerprofilesctl"))
        return QStringLiteral("power-profiles-daemon (powerprofilesctl)");
    if (base == QLatin1String("pkexec"))
        return QStringLiteral("Polkit (pkexec)");
    if (base == QLatin1String("tar"))
        return QStringLiteral("tar");
    if (base == QLatin1String("pacman"))
        return QStringLiteral("pacman");
    if (base == QLatin1String("flatpak"))
        return QStringLiteral("Flatpak");
    if (base == QLatin1String("snap"))
        return QStringLiteral("Snap (snapd)");
    if (base == QLatin1String("mise"))
        return QStringLiteral("Mise runtime manager");
    if (base == QLatin1String("yay") || base == QLatin1String("paru"))
        return QStringLiteral("AUR helper (%1)").arg(base);
    if (base == QLatin1String("fwupdmgr"))
        return QStringLiteral("fwupd firmware manager");
    if (base == QLatin1String("wf-recorder"))
        return QStringLiteral("wf-recorder");
    if (base == QLatin1String("hyprsunset"))
        return QStringLiteral("hyprsunset");
    if (base == QLatin1String("xdg-open"))
        return QStringLiteral("xdg-utils (xdg-open)");
    if (base == QLatin1String("lsof") || base == QLatin1String("fuser"))
        return QStringLiteral("Process lookup tool (%1)").arg(base);
    if (base == QLatin1String("btrfs"))
        return QStringLiteral("btrfs-progs");
    return base.isEmpty() ? QStringLiteral("Required system tool") : base;
}

QString humanizeCommandError(int exitCode,
                               const QString &stdErr,
                               const QString &stdOut,
                               const QString &startError,
                               bool timedOut,
                               const QString &programHint) {
    if (timedOut)
        return QStringLiteral("The operation timed out. Please try again.");

    const QString cleanHint = QFileInfo(programHint.trimmed()).fileName().toLower();
    const QString errTrim = stdErr.trimmed();
    const QString outTrim = stdOut.trimmed();
    const QString startTrim = startError.trimmed();
    const QString combined = QStringList{startTrim, errTrim, (exitCode != 0 ? outTrim : QString())}.join(QLatin1Char('\n'));

    // 1. Polkit / pkexec cancellation
    static const QRegularExpression polkitCancelRe(
        QStringLiteral("(Not authorized|Request dismissed|Dismissed|authentication dialog was dismissed|"
                       "Authorization could not be obtained|Error executing command as another user)"),
        QRegularExpression::CaseInsensitiveOption);
    if (((exitCode == 126 || exitCode == 127) && cleanHint == QLatin1String("pkexec"))
        || polkitCancelRe.match(combined).hasMatch()) {
        return QStringLiteral("Action cancelled — administrator permission is required.");
    }

    // 2. Missing executable
    static const QRegularExpression missingRe(
        QStringLiteral("(No such file or directory|FailedToStart|command not found|not found in PATH|executable not found)"),
        QRegularExpression::CaseInsensitiveOption);
    if ((!startTrim.isEmpty() && missingRe.match(startTrim).hasMatch())
        || (!errTrim.isEmpty() && missingRe.match(errTrim).hasMatch())
        || (exitCode == 127 && !cleanHint.isEmpty() && cleanHint != QLatin1String("pkexec"))) {
        if (!cleanHint.isEmpty())
            return QStringLiteral("%1 is not installed on this system.").arg(friendlyToolHint(cleanHint));
        return QStringLiteral("A required system tool is not installed.");
    }

    // 3. Bluetooth / NetworkManager / systemd / D-Bus unavailable
    if (combined.contains(QLatin1String("AuthenticationCanceled"), Qt::CaseInsensitive))
        return QStringLiteral("Bluetooth pairing was cancelled.");
    static const QRegularExpression btFailRe(
        QStringLiteral("(AuthenticationFailed|AuthenticationRejected)"),
        QRegularExpression::CaseInsensitiveOption);
    if (btFailRe.match(combined).hasMatch())
        return QStringLiteral("Bluetooth pairing failed — check the PIN and try again.");
    if (combined.contains(QLatin1String("AuthenticationTimeout"), Qt::CaseInsensitive))
        return QStringLiteral("Bluetooth pairing timed out. Make sure the device is in pairing mode and try again.");
    if (combined.contains(QLatin1String("bluez"), Qt::CaseInsensitive)) {
        if (combined.contains(QLatin1String("AlreadyExists"), Qt::CaseInsensitive))
            return QStringLiteral("This Bluetooth device is already paired.");
        if (combined.contains(QLatin1String("InProgress"), Qt::CaseInsensitive))
            return QStringLiteral("A Bluetooth operation is already in progress. Wait a moment and try again.");
    }

    static const QRegularExpression btRe(
        QStringLiteral("(No default controller|org\\.bluez\\.Error\\.NotReady|The name org\\.bluez was not provided)"),
        QRegularExpression::CaseInsensitiveOption);
    if (btRe.match(combined).hasMatch())
        return QStringLiteral("No Bluetooth adapter was found, or the Bluetooth service is not running.");

    static const QRegularExpression nmRe(
        QStringLiteral("(NetworkManager is not running|org\\.freedesktop\\.NetworkManager)"),
        QRegularExpression::CaseInsensitiveOption);
    if (nmRe.match(combined).hasMatch())
        return QStringLiteral("NetworkManager service is not running.");

    static const QRegularExpression busRe(
        QStringLiteral("(Failed to connect to bus|System has not been booted with systemd)"),
        QRegularExpression::CaseInsensitiveOption);
    if (busRe.match(combined).hasMatch())
        return QStringLiteral("Could not connect to the system service manager.");

    static const QRegularExpression unitMissingRe(
        QStringLiteral("Unit\\s+.+\\s+(could not be found|not found)"),
        QRegularExpression::CaseInsensitiveOption);
    if (unitMissingRe.match(combined).hasMatch())
        return QStringLiteral("That system service is not installed on this machine.");

    // 4. Permission denied
    static const QRegularExpression permRe(
        QStringLiteral("(Permission denied|Operation not permitted|Access denied|must be root)"),
        QRegularExpression::CaseInsensitiveOption);
    if (permRe.match(combined).hasMatch())
        return QStringLiteral("Permission denied — administrator privileges are required for this action.");

    // 5. Busy device/mount
    static const QRegularExpression busyRe(
        QStringLiteral("(target is busy|Device or resource busy|currently mounted|\\bin use\\b)"),
        QRegularExpression::CaseInsensitiveOption);
    if (busyRe.match(combined).hasMatch())
        return QStringLiteral("This device is currently in use. Close any apps or folders using it and try again.");

    // 6. Wrong password / passphrase
    static const QRegularExpression authRe(
        QStringLiteral("(No key available with this passphrase|Secrets were required|wrong password|bad password|Authentication failed)"),
        QRegularExpression::CaseInsensitiveOption);
    if (authRe.match(combined).hasMatch())
        return QStringLiteral("Incorrect password or passphrase. Please double-check and try again.");

    // 7. Network / DNS failure
    static const QRegularExpression netRe(
        QStringLiteral("(Could not resolve host|Temporary failure in name resolution|Network is unreachable|Connection timed out)"),
        QRegularExpression::CaseInsensitiveOption);
    if (netRe.match(combined).hasMatch())
        return QStringLiteral("Could not reach the network. Check your internet connection and try again.");

    // 8. Non-empty stderr / stdout / startError -> clean first meaningful line
    const QString source = !errTrim.isEmpty() ? errTrim
        : (!startTrim.isEmpty() ? startTrim
        : (exitCode != 0 ? outTrim : QString()));
    if (!source.isEmpty()) {
        static const QRegularExpression prefixRe(
            QStringLiteral("^\\s*(?:Error|error|Failed|GDBus\\.Error:[^:]+|org\\.freedesktop\\.[^:]+|pkexec|nmcli|udisksctl|pactl|snapper):\\s*"));
        const QStringList lines = source.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &rawLine : lines) {
            QString line = rawLine.trimmed();
            if (line.isEmpty())
                continue;
            // Strip stacked technical prefixes
            for (int i = 0; i < 4; ++i) {
                const QString next = line.replace(prefixRe, QString()).trimmed();
                if (next == line)
                    break;
                line = next;
            }
            line.replace(QRegularExpression(QStringLiteral("\\s+")), QStringLiteral(" "));
            if (line.isEmpty())
                continue;
            if (line.size() > 160)
                line = line.left(157).trimmed() + QStringLiteral("…");
            if (line.at(0).unicode() >= 'a' && line.at(0).unicode() <= 'z')
                line[0] = line.at(0).toUpper();
            return line;
        }
    }

    return QStringLiteral("The action could not be completed. Open the log for details.");
}

} // namespace OproErrors
