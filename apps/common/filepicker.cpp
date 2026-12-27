#include "filepicker.h"

FilePicker::FilePicker(QObject *parent)
    : QObject(parent) {
}

void FilePicker::pickFile(const QString &requestId, const QString &title, const QString &startDir) {
    openFile(title, startDir, [this, requestId](const QString &path, const QString &error) {
        if (!error.isEmpty())
            emit failed(requestId, error);
        else if (!path.isEmpty())
            emit picked(requestId, path);
    });
}

void FilePicker::pickDirectory(const QString &requestId, const QString &title, const QString &startDir) {
    openDirectory(title, startDir, [this, requestId](const QString &path, const QString &error) {
        if (!error.isEmpty())
            emit failed(requestId, error);
        else if (!path.isEmpty())
            emit picked(requestId, path);
    });
}

void FilePicker::pickSaveFile(const QString &requestId,
                              const QString &title,
                              const QString &startDir,
                              const QString &suggestedName) {
    saveFile(title, startDir, suggestedName, [this, requestId](const QString &path, const QString &error) {
        if (!error.isEmpty())
            emit failed(requestId, error);
        else if (!path.isEmpty())
            emit picked(requestId, path);
    });
}
