#include "serialmonitor.h"

#include <QRegularExpression>
#include <QTime>
#include <QTimer>

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>
#include <utility>

namespace {

speed_t posixBaud(int baud) {
    switch (baud) {
    case 9600:
        return B9600;
    case 19200:
        return B19200;
    case 38400:
        return B38400;
    case 57600:
        return B57600;
    case 115200:
        return B115200;
    case 230400:
        return B230400;
    case 460800:
        return B460800;
    case 921600:
        return B921600;
    default:
        return B115200;
    }
}

QString sanitizeAsciiForLog(const QByteArray &data) {
    QString out;
    out.reserve(data.size());
    for (uchar byte : data) {
        if (byte == '\n')
            out += '\n';
        else if (byte == '\r')
            continue;
        else if (byte == '\t')
            out += '\t';
        else if (byte >= 0x20 && byte < 0x7f)
            out += QChar::fromLatin1(static_cast<char>(byte));
        else if (byte >= 0x80)
            out += QString::fromLatin1(QByteArray(1, static_cast<char>(byte)).toHex());
        else
            out += QChar('.');
    }
    return out;
}

} // namespace

SerialMonitor::SerialMonitor(QObject *parent) : QObject(parent), m_transport(defaultTransport()) {}

SerialMonitor::SerialMonitor(Transport transport, QObject *parent)
    : QObject(parent), m_transport(std::move(transport)) {
    const Transport def = defaultTransport();
    if (!m_transport.openPort)
        m_transport.openPort = def.openPort;
    if (!m_transport.closePort)
        m_transport.closePort = def.closePort;
    if (!m_transport.writeBytes)
        m_transport.writeBytes = def.writeBytes;
    if (!m_transport.readBytes)
        m_transport.readBytes = def.readBytes;
    if (!m_transport.setModemLines)
        m_transport.setModemLines = def.setModemLines;
}

SerialMonitor::~SerialMonitor() {
    disconnectPort();
}

SerialMonitor::Transport SerialMonitor::defaultTransport() {
    Transport t;

    t.openPort = [](const QString &path, int baudRate, const QString &frame, QString *errCode, QString *errDetail) {
        const QByteArray pathBytes = path.toLocal8Bit();
        const int fd = ::open(pathBytes.constData(), O_RDWR | O_NOCTTY | O_NONBLOCK);
        if (fd < 0) {
            const int err = errno;
            if (errDetail)
                *errDetail = QString::fromLocal8Bit(std::strerror(err));
            if (errCode) {
                if (err == EACCES || err == EPERM)
                    *errCode = "permDenied";
                else if (err == EBUSY)
                    *errCode = "portBusy";
                else if (err == ENOENT || err == ENODEV)
                    *errCode = "notFound";
                else
                    *errCode = "openFailed";
            }
            return -1;
        }

        struct termios tty;
        std::memset(&tty, 0, sizeof(tty));
        if (::tcgetattr(fd, &tty) != 0) {
            const int err = errno;
            if (errDetail)
                *errDetail = QString::fromLocal8Bit(std::strerror(err));
            if (errCode)
                *errCode = "openFailed";
            ::close(fd);
            return -1;
        }

        ::cfmakeraw(&tty);
        const speed_t spd = posixBaud(baudRate);
        ::cfsetispeed(&tty, spd);
        ::cfsetospeed(&tty, spd);

        tty.c_cflag &= ~static_cast<tcflag_t>(CSIZE | PARENB | PARODD | CSTOPB | CRTSCTS);
        tty.c_cflag |= CLOCAL | CREAD;

        if (frame.startsWith('7'))
            tty.c_cflag |= CS7;
        else
            tty.c_cflag |= CS8;

        if (frame.size() >= 2 && frame.at(1) == 'E')
            tty.c_cflag |= PARENB;
        else if (frame.size() >= 2 && frame.at(1) == 'O')
            tty.c_cflag |= PARENB | PARODD;

        if (frame.endsWith('2'))
            tty.c_cflag |= CSTOPB;

        tty.c_cc[VMIN] = 0;
        tty.c_cc[VTIME] = 0;

        if (::tcsetattr(fd, TCSANOW, &tty) != 0) {
            const int err = errno;
            if (errDetail)
                *errDetail = QString::fromLocal8Bit(std::strerror(err));
            if (errCode)
                *errCode = "openFailed";
            ::close(fd);
            return -1;
        }

        ::tcflush(fd, TCIOFLUSH);
        return fd;
    };

    t.closePort = [](int fd) {
        if (fd >= 0)
            ::close(fd);
    };

    t.writeBytes = [](int fd, const QByteArray &data, QString *errDetail) {
        qint64 total = 0;
        while (total < data.size()) {
            const ssize_t wrote = ::write(fd, data.constData() + total, static_cast<size_t>(data.size() - total));
            if (wrote < 0) {
                if (errno == EINTR)
                    continue;
                if (errno == EAGAIN || errno == EWOULDBLOCK)
                    break;
                if (errDetail)
                    *errDetail = QString::fromLocal8Bit(std::strerror(errno));
                return static_cast<qint64>(-1);
            }
            total += wrote;
        }
        return total;
    };

    t.readBytes = [](int fd, bool *eofOrError, QString *errDetail) {
        if (eofOrError)
            *eofOrError = false;
        QByteArray buf;
        char chunk[4096];
        for (;;) {
            const ssize_t n = ::read(fd, chunk, sizeof(chunk));
            if (n > 0) {
                buf.append(chunk, static_cast<int>(n));
                if (buf.size() >= 65536)
                    break;
                continue;
            }
            if (n == 0) {
                if (eofOrError)
                    *eofOrError = true;
                break;
            }
            if (errno == EINTR)
                continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK)
                break;
            if (eofOrError)
                *eofOrError = true;
            if (errDetail)
                *errDetail = QString::fromLocal8Bit(std::strerror(errno));
            break;
        }
        return buf;
    };

    t.setModemLines = [](int fd, bool dtr, bool rts) {
        int status = 0;
        if (::ioctl(fd, TIOCMGET, &status) != 0)
            return errno == ENOTTY;
        if (dtr)
            status |= TIOCM_DTR;
        else
            status &= ~TIOCM_DTR;
        if (rts)
            status |= TIOCM_RTS;
        else
            status &= ~TIOCM_RTS;
        return ::ioctl(fd, TIOCMSET, &status) == 0 || errno == ENOTTY;
    };

    return t;
}

bool SerialMonitor::isValidSerialPath(const QString &path) {
    if (path.isEmpty() || path.contains(".."))
        return false;
    static const QRegularExpression devRe("^/dev/(ttyUSB|ttyACM|ttyS|ttyAMA|ttyGS|rfcomm)[0-9]{1,4}$");
    static const QRegularExpression byIdRe("^/dev/serial/by-id/[A-Za-z0-9._+-]{1,200}$");
    return devRe.match(path).hasMatch() || byIdRe.match(path).hasMatch();
}

QByteArray SerialMonitor::encodeTextPayload(const QString &text, const QString &lineEnding) {
    QByteArray payload = text.toUtf8();
    if (lineEnding == "crlf")
        payload += "\r\n";
    else if (lineEnding == "cr")
        payload += '\r';
    else if (lineEnding == "lf")
        payload += '\n';
    return payload;
}

bool SerialMonitor::parseHexString(const QString &hexText, QByteArray *out) {
    QString stripped = hexText;
    stripped.remove("0x", Qt::CaseInsensitive);
    stripped.remove(QRegularExpression("[\\s,;:-]+"));
    if (stripped.isEmpty() || stripped.size() % 2 != 0)
        return false;
    static const QRegularExpression hexRe("^[0-9a-fA-F]+$");
    if (!hexRe.match(stripped).hasMatch())
        return false;
    QByteArray parsed = QByteArray::fromHex(stripped.toLatin1());
    if (out)
        *out = parsed;
    return true;
}

QString SerialMonitor::formatHexDump(const QByteArray &data) {
    QStringList lines;
    for (int offset = 0; offset < data.size(); offset += 16) {
        const QByteArray slice = data.mid(offset, 16);
        QStringList hexParts;
        QString ascii;
        for (int i = 0; i < 16; ++i) {
            if (i < slice.size()) {
                const uchar b = static_cast<uchar>(slice.at(i));
                hexParts << QString("%1").arg(b, 2, 16, QChar('0')).toUpper();
                ascii += (b >= 0x20 && b < 0x7f) ? QChar::fromLatin1(static_cast<char>(b)) : QChar('.');
            } else {
                hexParts << "  ";
            }
        }
        lines << hexParts.join(' ') + "  |" + ascii + "|";
    }
    return lines.join('\n');
}

void SerialMonitor::setBaudRate(int baud) {
    if (baud <= 0 || m_baudRate == baud)
        return;
    m_baudRate = baud;
    emit stateChanged();
    if (m_connected) {
        const QString p = m_portPath;
        connectPort(p, m_baudRate, m_frameFormat);
    }
}

void SerialMonitor::setFrameFormat(const QString &frame) {
    const QString clean = frame.isEmpty() ? QString("8N1") : frame;
    if (m_frameFormat == clean)
        return;
    m_frameFormat = clean;
    emit stateChanged();
    if (m_connected) {
        const QString p = m_portPath;
        connectPort(p, m_baudRate, m_frameFormat);
    }
}

void SerialMonitor::setLineEnding(const QString &ending) {
    const QString clean = ending.isEmpty() ? QString("lf") : ending;
    if (m_lineEnding == clean)
        return;
    m_lineEnding = clean;
    emit stateChanged();
}

void SerialMonitor::setHexView(bool hex) {
    if (m_hexView == hex)
        return;
    m_hexView = hex;
    emit stateChanged();
}

void SerialMonitor::setShowTimestamps(bool show) {
    if (m_showTimestamps == show)
        return;
    m_showTimestamps = show;
    emit stateChanged();
}

void SerialMonitor::setLocalEcho(bool echo) {
    if (m_localEcho == echo)
        return;
    m_localEcho = echo;
    emit stateChanged();
}

void SerialMonitor::connectPort(const QString &path, int baudRate, const QString &frameFormat) {
    disconnectPort();

    if (baudRate > 0)
        m_baudRate = baudRate;
    if (!frameFormat.isEmpty())
        m_frameFormat = frameFormat;

    if (!isValidSerialPath(path)) {
        m_errorCode = "invalidPath";
        m_errorDetail = path;
        emit stateChanged();
        return;
    }

    QString errCode;
    QString errDetail;
    const int fd = m_transport.openPort(path, m_baudRate, m_frameFormat, &errCode, &errDetail);
    if (fd < 0) {
        m_errorCode = errCode.isEmpty() ? QString("openFailed") : errCode;
        m_errorDetail = errDetail;
        emit stateChanged();
        return;
    }

    m_fd = fd;
    m_portPath = path;
    m_connected = true;
    m_errorCode.clear();
    m_errorDetail.clear();
    ++m_connectGen;
    m_transport.setModemLines(m_fd, m_dtr, m_rts);

    if (m_transport.useSocketNotifier) {
        m_notifier = new QSocketNotifier(m_fd, QSocketNotifier::Read, this);
        connect(m_notifier, &QSocketNotifier::activated, this, [this] { handleReadyRead(); });
    }

    appendLogLine(QString("--- Connected %1 (%2 %3) ---").arg(m_portPath).arg(m_baudRate).arg(m_frameFormat));
    emit stateChanged();
}

void SerialMonitor::disconnectPort() {
    const bool wasConnected = m_connected || m_fd >= 0;
    ++m_connectGen;
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_fd >= 0) {
        m_transport.closePort(m_fd);
        m_fd = -1;
    }
    m_connected = false;
    if (wasConnected) {
        appendLogLine("--- Disconnected ---");
        emit stateChanged();
    }
}

void SerialMonitor::sendText(const QString &text, const QString &lineEnding) {
    if (!m_connected || m_fd < 0) {
        m_errorCode = "notConnected";
        m_errorDetail.clear();
        emit stateChanged();
        return;
    }
    const QString ending = lineEnding.isEmpty() ? m_lineEnding : lineEnding;
    const QByteArray payload = encodeTextPayload(text, ending);
    if (payload.isEmpty())
        return;

    QString errDetail;
    const qint64 wrote = m_transport.writeBytes(m_fd, payload, &errDetail);
    if (wrote < 0) {
        m_errorCode = "writeFailed";
        m_errorDetail = errDetail;
        emit stateChanged();
        return;
    }

    m_txBytes += wrote;
    m_errorCode.clear();
    m_errorDetail.clear();
    if (m_localEcho)
        appendDataChunk("TX", payload);
    else
        emit logChanged();
    emit stateChanged();
}

void SerialMonitor::sendHex(const QString &hexText) {
    if (!m_connected || m_fd < 0) {
        m_errorCode = "notConnected";
        m_errorDetail.clear();
        emit stateChanged();
        return;
    }

    QByteArray payload;
    if (!parseHexString(hexText, &payload)) {
        m_errorCode = "invalidHex";
        m_errorDetail = hexText;
        emit stateChanged();
        return;
    }

    QString errDetail;
    const qint64 wrote = m_transport.writeBytes(m_fd, payload, &errDetail);
    if (wrote < 0) {
        m_errorCode = "writeFailed";
        m_errorDetail = errDetail;
        emit stateChanged();
        return;
    }

    m_txBytes += wrote;
    m_errorCode.clear();
    m_errorDetail.clear();
    if (m_localEcho)
        appendDataChunk("TX", payload);
    else
        emit logChanged();
    emit stateChanged();
}

void SerialMonitor::setDtr(bool enabled) {
    if (m_dtr == enabled)
        return;
    m_dtr = enabled;
    if (m_connected && m_fd >= 0)
        m_transport.setModemLines(m_fd, m_dtr, m_rts);
    emit stateChanged();
}

void SerialMonitor::setRts(bool enabled) {
    if (m_rts == enabled)
        return;
    m_rts = enabled;
    if (m_connected && m_fd >= 0)
        m_transport.setModemLines(m_fd, m_dtr, m_rts);
    emit stateChanged();
}

void SerialMonitor::pulseReset() {
    if (!m_connected || m_fd < 0)
        return;
    const int gen = m_connectGen;
    m_dtr = false;
    m_rts = false;
    m_transport.setModemLines(m_fd, false, false);
    emit stateChanged();

    QTimer::singleShot(100, this, [this, gen] {
        if (!m_connected || m_fd < 0 || m_connectGen != gen)
            return;
        m_dtr = true;
        m_rts = true;
        m_transport.setModemLines(m_fd, true, true);
        emit stateChanged();
    });
}

void SerialMonitor::clearLog() {
    m_logText.clear();
    m_rxBytes = 0;
    m_txBytes = 0;
    emit logChanged();
}

void SerialMonitor::clearError() {
    if (m_errorCode.isEmpty() && m_errorDetail.isEmpty())
        return;
    m_errorCode.clear();
    m_errorDetail.clear();
    emit stateChanged();
}

void SerialMonitor::injectIncomingBytes(const QByteArray &data) {
    if (data.isEmpty())
        return;
    m_rxBytes += data.size();
    appendDataChunk("RX", data);
}

void SerialMonitor::handleReadyRead() {
    if (!m_connected || m_fd < 0)
        return;
    bool eofOrErr = false;
    QString errDetail;
    const QByteArray chunk = m_transport.readBytes(m_fd, &eofOrErr, &errDetail);
    if (!chunk.isEmpty())
        injectIncomingBytes(chunk);
    if (eofOrErr) {
        m_errorCode = "disconnected";
        m_errorDetail = errDetail;
        disconnectPort();
    }
}

void SerialMonitor::appendDataChunk(const QString &prefix, const QByteArray &data) {
    const QString ts = m_showTimestamps ? "[" + QTime::currentTime().toString("HH:mm:ss.zzz") + "] " : QString();
    QString rendered;
    if (m_hexView) {
        rendered = ts + prefix + ":\n" + formatHexDump(data);
    } else {
        QString text = sanitizeAsciiForLog(data);
        if (text.endsWith('\n'))
            text.chop(1);
        rendered = ts + prefix + " " + text;
    }
    appendLogLine(rendered);
}

void SerialMonitor::appendLogLine(const QString &line) {
    if (!m_logText.isEmpty())
        m_logText += '\n';
    m_logText += line;
    if (m_logText.size() > 200000)
        m_logText = m_logText.right(150000);
    emit logChanged();
}
