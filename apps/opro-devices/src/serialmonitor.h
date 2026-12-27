#pragma once

#include <QByteArray>
#include <QObject>
#include <QSocketNotifier>
#include <QString>

#include <functional>

class SerialMonitor : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool connected READ connected NOTIFY stateChanged)
    Q_PROPERTY(QString portPath READ portPath NOTIFY stateChanged)
    Q_PROPERTY(int baudRate READ baudRate WRITE setBaudRate NOTIFY stateChanged)
    Q_PROPERTY(QString frameFormat READ frameFormat WRITE setFrameFormat NOTIFY stateChanged)
    Q_PROPERTY(QString lineEnding READ lineEnding WRITE setLineEnding NOTIFY stateChanged)
    Q_PROPERTY(bool hexView READ hexView WRITE setHexView NOTIFY stateChanged)
    Q_PROPERTY(bool showTimestamps READ showTimestamps WRITE setShowTimestamps NOTIFY stateChanged)
    Q_PROPERTY(bool localEcho READ localEcho WRITE setLocalEcho NOTIFY stateChanged)
    Q_PROPERTY(bool dtr READ dtr NOTIFY stateChanged)
    Q_PROPERTY(bool rts READ rts NOTIFY stateChanged)
    Q_PROPERTY(qint64 rxBytes READ rxBytes NOTIFY logChanged)
    Q_PROPERTY(qint64 txBytes READ txBytes NOTIFY logChanged)
    Q_PROPERTY(QString logText READ logText NOTIFY logChanged)
    Q_PROPERTY(QString errorCode READ errorCode NOTIFY stateChanged)
    Q_PROPERTY(QString errorDetail READ errorDetail NOTIFY stateChanged)

public:
    struct Transport {
        std::function<int(const QString &path, int baudRate, const QString &frame, QString *errCode, QString *errDetail)>
            openPort;
        std::function<void(int fd)> closePort;
        std::function<qint64(int fd, const QByteArray &data, QString *errDetail)> writeBytes;
        std::function<QByteArray(int fd, bool *eofOrError, QString *errDetail)> readBytes;
        std::function<bool(int fd, bool dtr, bool rts)> setModemLines;
        bool useSocketNotifier = true;
    };

    explicit SerialMonitor(QObject *parent = nullptr);
    explicit SerialMonitor(Transport transport, QObject *parent = nullptr);
    ~SerialMonitor() override;

    bool connected() const { return m_connected; }
    QString portPath() const { return m_portPath; }
    int baudRate() const { return m_baudRate; }
    void setBaudRate(int baud);
    QString frameFormat() const { return m_frameFormat; }
    void setFrameFormat(const QString &frame);
    QString lineEnding() const { return m_lineEnding; }
    void setLineEnding(const QString &ending);
    bool hexView() const { return m_hexView; }
    void setHexView(bool hex);
    bool showTimestamps() const { return m_showTimestamps; }
    void setShowTimestamps(bool show);
    bool localEcho() const { return m_localEcho; }
    void setLocalEcho(bool echo);
    bool dtr() const { return m_dtr; }
    bool rts() const { return m_rts; }
    qint64 rxBytes() const { return m_rxBytes; }
    qint64 txBytes() const { return m_txBytes; }
    QString logText() const { return m_logText; }
    QString errorCode() const { return m_errorCode; }
    QString errorDetail() const { return m_errorDetail; }

    // Pure helpers (unit-tested).
    static bool isValidSerialPath(const QString &path);
    static QByteArray encodeTextPayload(const QString &text, const QString &lineEnding);
    static bool parseHexString(const QString &hexText, QByteArray *out);
    static QString formatHexDump(const QByteArray &data);

    void injectIncomingBytes(const QByteArray &data);

    Q_INVOKABLE void connectPort(const QString &path, int baudRate = 0, const QString &frameFormat = QString());
    Q_INVOKABLE void disconnectPort();
    Q_INVOKABLE void sendText(const QString &text, const QString &lineEnding = QString());
    Q_INVOKABLE void sendHex(const QString &hexText);
    Q_INVOKABLE void setDtr(bool enabled);
    Q_INVOKABLE void setRts(bool enabled);
    Q_INVOKABLE void pulseReset();
    Q_INVOKABLE void clearLog();
    Q_INVOKABLE void clearError();

signals:
    void stateChanged();
    void logChanged();

private:
    static Transport defaultTransport();
    void appendDataChunk(const QString &prefix, const QByteArray &data);
    void appendLogLine(const QString &line);
    void handleReadyRead();

    Transport m_transport;
    int m_fd = -1;
    QSocketNotifier *m_notifier = nullptr;
    bool m_connected = false;
    QString m_portPath;
    int m_baudRate = 115200;
    QString m_frameFormat = "8N1";
    QString m_lineEnding = "lf";
    bool m_hexView = false;
    bool m_showTimestamps = true;
    bool m_localEcho = true;
    bool m_dtr = true;
    bool m_rts = true;
    qint64 m_rxBytes = 0;
    qint64 m_txBytes = 0;
    QString m_logText;
    QString m_errorCode;
    QString m_errorDetail;
    int m_connectGen = 0;
};
