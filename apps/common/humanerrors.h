#pragma once

#include <QString>

namespace OproErrors {

QString friendlyToolHint(const QString &toolName);

QString humanizeCommandError(int exitCode,
                               const QString &stdErr,
                               const QString &stdOut = {},
                               const QString &startError = {},
                               bool timedOut = false,
                               const QString &programHint = {});

} // namespace OproErrors
