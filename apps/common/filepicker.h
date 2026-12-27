#pragma once

#include <QObject>
#include <QString>

#include <functional>

/// Abstract native file/folder picker interface exposed to QML and injected in tests.
class FilePicker : public QObject {
    Q_OBJECT

public:
    using Callback = std::function<void(const QString &path, const QString &error)>;

    explicit FilePicker(QObject *parent = nullptr);
    ~FilePicker() override = default;

    virtual void openFile(const QString &title, const QString &startDir, Callback cb) = 0;
    virtual void openDirectory(const QString &title, const QString &startDir, Callback cb) = 0;
    virtual void saveFile(const QString &title, const QString &startDir, const QString &suggestedName, Callback cb) = 0;

    Q_INVOKABLE void pickFile(const QString &requestId, const QString &title, const QString &startDir = {});
    Q_INVOKABLE void pickDirectory(const QString &requestId, const QString &title, const QString &startDir = {});
    Q_INVOKABLE void pickSaveFile(const QString &requestId,
                                  const QString &title,
                                  const QString &startDir = {},
                                  const QString &suggestedName = {});

signals:
    void picked(const QString &requestId, const QString &path);
    void failed(const QString &requestId, const QString &error);
};
