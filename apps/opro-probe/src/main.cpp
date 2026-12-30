// opro-probe: Zero-dependency C++20 fast system probe helper for Opro shell widgets.
// Uses direct /proc, /sys, /dev, and statvfs syscalls plus parallel bounded-timeout
// POSIX fork/pipe/poll subprocess execution so popups and drawers never stall.

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <poll.h>
#include <sstream>
#include <string>
#include <string_view>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

namespace fs = std::filesystem;

namespace {

constexpr int kDefaultTimeoutMs = 1200;
constexpr std::size_t kMaxCaptureBytes = 256 * 1024;

struct TaskSpec {
    std::string key;
    std::vector<std::string> argv;
    std::string output;
    int fd = -1;
    pid_t pid = -1;
    bool done = false;
    bool ok = false;
};

std::string envOr(const char *name, const std::string &fallback = {}) {
    const char *v = std::getenv(name);
    return (v && *v) ? std::string(v) : fallback;
}

std::string trim(std::string_view sv) {
    while (!sv.empty() && (sv.front() == ' ' || sv.front() == '\t' || sv.front() == '\r' || sv.front() == '\n'))
        sv.remove_prefix(1);
    while (!sv.empty() && (sv.back() == ' ' || sv.back() == '\t' || sv.back() == '\r' || sv.back() == '\n'))
        sv.remove_suffix(1);
    return std::string(sv);
}

std::string firstLine(const std::string &s) {
    const auto pos = s.find('\n');
    std::string out = (pos == std::string::npos) ? s : s.substr(0, pos);
    return trim(out);
}

std::string readFileText(const fs::path &p) {
    std::ifstream in(p);
    if (!in)
        return {};
    std::ostringstream ss;
    ss << in.rdbuf();
    return ss.str();
}

std::string readFirstLineOfFile(const fs::path &p) {
    std::ifstream in(p);
    if (!in)
        return {};
    std::string line;
    std::getline(in, line);
    return trim(line);
}

std::string findExecutable(const std::string &name) {
    if (name.empty())
        return {};
    if (name.find('/') != std::string::npos) {
        return (::access(name.c_str(), X_OK) == 0) ? name : std::string{};
    }
    const std::string pathEnv = envOr("PATH", "/usr/local/bin:/usr/bin:/bin");
    std::size_t start = 0;
    while (start <= pathEnv.size()) {
        const auto sep = pathEnv.find(':', start);
        const std::string dir = pathEnv.substr(start, (sep == std::string::npos) ? std::string::npos : (sep - start));
        if (!dir.empty()) {
            std::string cand = dir;
            if (cand.back() != '/')
                cand.push_back('/');
            cand += name;
            if (::access(cand.c_str(), X_OK) == 0)
                return cand;
        }
        if (sep == std::string::npos)
            break;
        start = sep + 1;
    }
    return {};
}

// Runs all tasks concurrently with a strict shared wall-clock deadline.
void runParallel(std::vector<TaskSpec> &tasks, int timeoutMs = kDefaultTimeoutMs) {
    if (tasks.empty())
        return;

    for (auto &t : tasks) {
        if (t.argv.empty()) {
            t.done = true;
            continue;
        }
        const std::string bin = findExecutable(t.argv[0]);
        if (bin.empty()) {
            t.done = true;
            continue;
        }
        t.argv[0] = bin;

        int pipefd[2];
        if (::pipe2(pipefd, O_CLOEXEC) != 0) {
            t.done = true;
            continue;
        }
        const pid_t pid = ::fork();
        if (pid < 0) {
            ::close(pipefd[0]);
            ::close(pipefd[1]);
            t.done = true;
            continue;
        }
        if (pid == 0) {
            ::dup2(pipefd[1], STDOUT_FILENO);
            const int devnull = ::open("/dev/null", O_WRONLY | O_CLOEXEC);
            if (devnull >= 0) {
                ::dup2(devnull, STDERR_FILENO);
                ::close(devnull);
            }
            ::close(pipefd[0]);
            ::close(pipefd[1]);

            std::vector<char *> cargv;
            cargv.reserve(t.argv.size() + 1);
            for (auto &a : t.argv)
                cargv.push_back(a.data());
            cargv.push_back(nullptr);
            ::execv(t.argv[0].c_str(), cargv.data());
            ::_exit(127);
        }

        ::close(pipefd[1]);
        const int flags = ::fcntl(pipefd[0], F_GETFL, 0);
        if (flags >= 0)
            ::fcntl(pipefd[0], F_SETFL, flags | O_NONBLOCK);
        t.pid = pid;
        t.fd = pipefd[0];
    }

    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeoutMs);
    std::array<char, 4096> buf{};

    while (true) {
        std::vector<struct pollfd> pfds;
        std::vector<std::size_t> indices;
        for (std::size_t i = 0; i < tasks.size(); ++i) {
            if (!tasks[i].done && tasks[i].fd >= 0) {
                pfds.push_back(pollfd{tasks[i].fd, POLLIN | POLLHUP | POLLERR, 0});
                indices.push_back(i);
            }
        }
        if (pfds.empty())
            break;

        const auto now = std::chrono::steady_clock::now();
        if (now >= deadline)
            break;
        const auto remMs = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now).count();
        const int pr = ::poll(pfds.data(), pfds.size(), static_cast<int>(std::max<long long>(1, remMs)));
        if (pr < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        if (pr == 0)
            break;

        for (std::size_t k = 0; k < pfds.size(); ++k) {
            if (pfds[k].revents == 0)
                continue;
            auto &t = tasks[indices[k]];
            while (true) {
                const ssize_t n = ::read(t.fd, buf.data(), buf.size());
                if (n > 0) {
                    if (t.output.size() < kMaxCaptureBytes) {
                        const std::size_t keep = std::min<std::size_t>(static_cast<std::size_t>(n), kMaxCaptureBytes - t.output.size());
                        t.output.append(buf.data(), keep);
                    }
                } else if (n == 0) {
                    ::close(t.fd);
                    t.fd = -1;
                    t.done = true;
                    break;
                } else {
                    if (errno == EAGAIN || errno == EWOULDBLOCK)
                        break;
                    ::close(t.fd);
                    t.fd = -1;
                    t.done = true;
                    break;
                }
            }
        }
    }

    for (auto &t : tasks) {
        if (t.fd >= 0) {
            ::close(t.fd);
            t.fd = -1;
        }
        if (t.pid > 0) {
            int status = 0;
            const pid_t w = ::waitpid(t.pid, &status, WNOHANG);
            if (w == 0) {
                ::kill(t.pid, SIGKILL);
                ::waitpid(t.pid, &status, 0);
                t.ok = false;
            } else if (w == t.pid && WIFEXITED(status) && WEXITSTATUS(status) == 0) {
                t.ok = true;
            }
            t.pid = -1;
            t.done = true;
        }
    }
}

const TaskSpec *findTask(const std::vector<TaskSpec> &tasks, std::string_view key) {
    for (const auto &t : tasks) {
        if (t.key == key)
            return &t;
    }
    return nullptr;
}

std::string readMeminfoFields(bool includeMemFree) {
    std::ifstream in("/proc/meminfo");
    if (!in)
        return {};
    std::string line;
    std::ostringstream out;
    while (std::getline(in, line)) {
        if (line.rfind("MemTotal:", 0) == 0 || line.rfind("MemAvailable:", 0) == 0
            || (includeMemFree && line.rfind("MemFree:", 0) == 0)) {
            out << line << '\n';
        }
    }
    return out.str();
}

int readRootDiskPercent() {
    struct statvfs st{};
    if (::statvfs("/", &st) != 0 || st.f_blocks == 0)
        return 0;
    const unsigned long long used = static_cast<unsigned long long>(st.f_blocks - st.f_bfree);
    const unsigned long long totalForUser = used + static_cast<unsigned long long>(st.f_bavail);
    if (totalForUser == 0)
        return 0;
    const double pct = (static_cast<double>(used) * 100.0) / static_cast<double>(totalForUser);
    return std::clamp(static_cast<int>(std::lround(pct)), 0, 100);
}

int readBacklightPercent() {
    const fs::path blRoot("/sys/class/backlight");
    std::error_code ec;
    if (!fs::exists(blRoot, ec))
        return -1;
    for (const auto &entry : fs::directory_iterator(blRoot, ec)) {
        const std::string curStr = readFirstLineOfFile(entry.path() / "brightness");
        const std::string maxStr = readFirstLineOfFile(entry.path() / "max_brightness");
        if (curStr.empty() || maxStr.empty())
            continue;
        const long long cur = std::strtoll(curStr.c_str(), nullptr, 10);
        const long long mx = std::strtoll(maxStr.c_str(), nullptr, 10);
        if (mx > 0 && cur >= 0) {
            return std::clamp(static_cast<int>(std::lround((static_cast<double>(cur) * 100.0) / static_cast<double>(mx))), 0, 100);
        }
    }
    return -1;
}

std::string readUfwSection() {
    std::ostringstream out;
    const bool installed = !findExecutable("ufw").empty();
    out << "installed=" << (installed ? "1" : "0") << '\n';
    std::ifstream in("/etc/ufw/ufw.conf");
    if (in) {
        std::string line;
        while (std::getline(in, line)) {
            if (line.rfind("ENABLED=", 0) == 0) {
                out << trim(line) << '\n';
                break;
            }
        }
    }
    return out.str();
}

std::string readStoreStatusJson() {
    const std::string home = envOr("HOME");
    const std::string xdgState = envOr("XDG_STATE_HOME", home + "/.local/state");
    std::vector<fs::path> candidates;
    const std::string oproState = envOr("OPRO_STATE_DIR");
    if (!oproState.empty())
        candidates.emplace_back(oproState + "/opro-store-status.json");
    candidates.emplace_back(xdgState + "/omarchy/opro-store-status.json");
    candidates.emplace_back(xdgState + "/opro/opro-store-status.json");

    for (const auto &p : candidates) {
        std::string txt = readFileText(p);
        if (!txt.empty()) {
            txt.erase(std::remove(txt.begin(), txt.end(), '\n'), txt.end());
            txt.erase(std::remove(txt.begin(), txt.end(), '\r'), txt.end());
            return txt;
        }
    }
    return "{}";
}

std::pair<long long, int> readBackupManifestSummary() {
    const std::string home = envOr("HOME");
    const std::string xdgData = envOr("XDG_DATA_HOME", home + "/.local/share");
    const fs::path dir(xdgData + "/opro/backups");
    std::error_code ec;
    if (!fs::is_directory(dir, ec))
        return {0, 0};

    long long maxMtime = 0;
    int count = 0;
    const std::string suffix = ".manifest.json";
    for (const auto &entry : fs::directory_iterator(dir, ec)) {
        if (!entry.is_regular_file(ec))
            continue;
        const std::string name = entry.path().filename().string();
        if (name.size() < suffix.size() || name.compare(name.size() - suffix.size(), suffix.size(), suffix) != 0)
            continue;
        ++count;
        struct stat st{};
        if (::stat(entry.path().c_str(), &st) == 0 && st.st_mtime > maxMtime)
            maxMtime = static_cast<long long>(st.st_mtime);
    }
    return {maxMtime, count};
}

int countSerialPorts() {
    const fs::path dev("/dev");
    std::error_code ec;
    if (!fs::is_directory(dev, ec))
        return 0;
    int count = 0;
    for (const auto &entry : fs::directory_iterator(dev, ec)) {
        const std::string name = entry.path().filename().string();
        if (name.rfind("ttyUSB", 0) == 0 || name.rfind("ttyACM", 0) == 0)
            ++count;
    }
    return count;
}

std::string parseActiveWifiSsid(const std::string &nmActiveOut) {
    std::istringstream iss(nmActiveOut);
    std::string line;
    while (std::getline(iss, line)) {
        if (line.empty())
            continue;
        // nmcli -t -f NAME,TYPE,UUID,DEVICE escapes literal colons as '\:'
        std::vector<std::string> fields;
        std::string cur;
        bool esc = false;
        for (char c : line) {
            if (esc) {
                cur.push_back(c);
                esc = false;
            } else if (c == '\\') {
                esc = true;
            } else if (c == ':') {
                fields.push_back(cur);
                cur.clear();
            } else {
                cur.push_back(c);
            }
        }
        fields.push_back(cur);
        if (fields.size() >= 2 && fields[1] == "802-11-wireless" && !fields[0].empty())
            return fields[0];
    }
    return {};
}

std::string parseBtPowered(const std::string &btShowOut) {
    std::istringstream iss(btShowOut);
    std::string line;
    while (std::getline(iss, line)) {
        const auto pos = line.find("Powered:");
        if (pos != std::string::npos)
            return trim(line.substr(pos + 8));
    }
    return {};
}

std::string parseBtConnectedDevice(const std::string &btConnOut) {
    const std::string first = firstLine(btConnOut);
    if (first.empty())
        return {};
    // Format: "Device AA:BB:CC:DD:EE:FF Friendly Name"
    const auto sp1 = first.find(' ');
    if (sp1 == std::string::npos)
        return {};
    const auto sp2 = first.find(' ', sp1 + 1);
    if (sp2 == std::string::npos)
        return {};
    return trim(first.substr(sp2 + 1));
}

std::string parseBrightnessctlMachine(const std::string &out) {
    const std::string first = firstLine(out);
    if (first.empty())
        return {};
    std::istringstream iss(first);
    std::string field;
    int idx = 0;
    while (std::getline(iss, field, ',')) {
        if (idx == 3) {
            field.erase(std::remove(field.begin(), field.end(), '%'), field.end());
            return trim(field);
        }
        ++idx;
    }
    return {};
}

int cmdDesktopVitals() {
    std::cout << readFirstLineOfFile("/proc/stat") << "\n---\n"
              << readMeminfoFields(false);
    return 0;
}

int cmdDrawerVitals(bool withSlow) {
    std::cout << readFirstLineOfFile("/proc/stat") << "\n";
    std::cout << "---MEM---\n" << readMeminfoFields(true);
    std::cout << "---DISK---\n" << readRootDiskPercent() << "\n";

    std::string remOut = "{}";
    std::string nmOut;
    std::string tsOut;
    std::string audioOut;

    if (withSlow) {
        const std::string home = envOr("HOME");
        const std::string oproExec = home + "/.local/bin/opro-exec";
        const bool hasOmarchy = !findExecutable("omarchy").empty();
        const bool hasOproExec = (::access(oproExec.c_str(), X_OK) == 0);

        std::vector<TaskSpec> tasks;
        if (hasOmarchy)
            tasks.push_back({"rem", {"omarchy", "reminder", "show", "--json"}, {}});
        else if (hasOproExec)
            tasks.push_back({"rem", {oproExec, "reminder", "show", "--json"}, {}});
        if (!findExecutable("nmcli").empty())
            tasks.push_back({"nm", {"nmcli", "-t", "-f", "NAME,TYPE,UUID,DEVICE", "connection", "show"}, {}});
        if (!findExecutable("tailscale").empty())
            tasks.push_back({"ts", {"tailscale", "status", "--json"}, {}});
        if (!findExecutable("wpctl").empty())
            tasks.push_back({"audio", {"wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"}, {}});

        runParallel(tasks, kDefaultTimeoutMs);

        if (const auto *t = findTask(tasks, "rem"); t && t->ok && !trim(t->output).empty())
            remOut = trim(t->output);
        if (const auto *t = findTask(tasks, "nm"); t && t->ok)
            nmOut = t->output;
        if (const auto *t = findTask(tasks, "ts"); t && t->ok)
            tsOut = t->output;
        if (const auto *t = findTask(tasks, "audio"); t && t->ok)
            audioOut = t->output;
    }

    const auto [bkMtime, bkCount] = readBackupManifestSummary();
    std::cout << "---REM---\n" << remOut << "\n";
    std::cout << "---SUITE---\n"
              << readStoreStatusJson() << "\n"
              << bkMtime << " " << bkCount << "\n"
              << countSerialPorts() << "\n";
    if (withSlow) {
        std::cout << "---VPN---\n" << nmOut;
        if (!nmOut.empty() && nmOut.back() != '\n')
            std::cout << '\n';
        std::cout << "---TS---\n" << tsOut;
        if (!tsOut.empty() && tsOut.back() != '\n')
            std::cout << '\n';
    }
    std::cout << "---UFW---\n" << readUfwSection();
    if (withSlow) {
        std::cout << "---AUDIO---\n" << audioOut;
        if (!audioOut.empty() && audioOut.back() != '\n')
            std::cout << '\n';
    }
    return 0;
}

int cmdControlCenter() {
    const std::string home = envOr("HOME");
    const std::string oproExec = home + "/.local/bin/opro-exec";
    const bool hasOmarchy = !findExecutable("omarchy").empty();
    const bool hasOproExec = (::access(oproExec.c_str(), X_OK) == 0);
    const int sysBri = readBacklightPercent();

    std::vector<TaskSpec> tasks;
    if (hasOmarchy) {
        tasks.push_back({"nl", {"omarchy", "toggle", "nightlight", "--status"}, {}});
        tasks.push_back({"sa", {"omarchy", "toggle", "idle", "status"}, {}});
        if (sysBri < 0)
            tasks.push_back({"bri", {"omarchy", "brightness", "display"}, {}});
    } else if (hasOproExec) {
        tasks.push_back({"nl", {oproExec, "nightlight", "status"}, {}});
        tasks.push_back({"sa", {oproExec, "idle", "status"}, {}});
    }
    if (hasOproExec) {
        tasks.push_back({"dnd", {oproExec, "dnd", "status"}, {}});
    } else if (!findExecutable("makoctl").empty()) {
        tasks.push_back({"mako", {"makoctl", "mode"}, {}});
    }
    if (sysBri < 0 && !hasOmarchy && !findExecutable("brightnessctl").empty()) {
        tasks.push_back({"bctl", {"brightnessctl", "-m"}, {}});
    }
    if (!findExecutable("wpctl").empty())
        tasks.push_back({"vol", {"wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"}, {}});
    if (!findExecutable("powerprofilesctl").empty())
        tasks.push_back({"prf", {"powerprofilesctl", "get"}, {}});
    if (!findExecutable("nmcli").empty()) {
        tasks.push_back({"wifie", {"nmcli", "-t", "-f", "WIFI", "g"}, {}});
        tasks.push_back({"nm_active", {"nmcli", "-t", "-f", "NAME,TYPE,UUID,DEVICE", "connection", "show", "--active"}, {}});
        tasks.push_back({"nm_all", {"nmcli", "-t", "-f", "NAME,TYPE,UUID,DEVICE", "connection", "show"}, {}});
    }
    if (!findExecutable("bluetoothctl").empty()) {
        tasks.push_back({"bte", {"bluetoothctl", "show"}, {}});
        tasks.push_back({"btd", {"bluetoothctl", "devices", "Connected"}, {}});
    }
    if (!findExecutable("tailscale").empty())
        tasks.push_back({"ts", {"tailscale", "status", "--json"}, {}});

    runParallel(tasks, kDefaultTimeoutMs);

    std::string nl = "off";
    if (const auto *t = findTask(tasks, "nl"); t && t->ok && !firstLine(t->output).empty())
        nl = firstLine(t->output);

    std::string sa = "allow-idle";
    if (const auto *t = findTask(tasks, "sa"); t && t->ok && !firstLine(t->output).empty())
        sa = firstLine(t->output);

    std::string dnd = "off";
    if (const auto *t = findTask(tasks, "dnd"); t && t->ok && !firstLine(t->output).empty()) {
        dnd = firstLine(t->output);
    } else if (const auto *m = findTask(tasks, "mako"); m && m->ok) {
        if (m->output.find("do-not-disturb") != std::string::npos)
            dnd = "on";
    }

    std::string vol = "Volume: 0.65";
    if (const auto *t = findTask(tasks, "vol"); t && t->ok && !firstLine(t->output).empty())
        vol = firstLine(t->output);

    std::string bri;
    if (sysBri >= 0) {
        bri = std::to_string(sysBri);
    } else if (const auto *t = findTask(tasks, "bri"); t && t->ok) {
        for (char c : t->output) {
            if (c >= '0' && c <= '9') {
                bri.push_back(c);
                if (bri.size() >= 3)
                    break;
            }
        }
    } else if (const auto *t = findTask(tasks, "bctl"); t && t->ok) {
        bri = parseBrightnessctlMachine(t->output);
    }

    std::string prf;
    if (const auto *t = findTask(tasks, "prf"); t && t->ok)
        prf = firstLine(t->output);

    std::string wifie;
    if (const auto *t = findTask(tasks, "wifie"); t && t->ok)
        wifie = firstLine(t->output);

    std::string wifis;
    if (const auto *t = findTask(tasks, "nm_active"); t && t->ok)
        wifis = parseActiveWifiSsid(t->output);

    std::string bte;
    if (const auto *t = findTask(tasks, "bte"); t && t->ok)
        bte = parseBtPowered(t->output);

    std::string btd;
    if (const auto *t = findTask(tasks, "btd"); t && t->ok)
        btd = parseBtConnectedDevice(t->output);

    std::string nmAll;
    if (const auto *t = findTask(tasks, "nm_all"); t && t->ok)
        nmAll = t->output;

    std::string tsOut;
    if (const auto *t = findTask(tasks, "ts"); t && t->ok)
        tsOut = t->output;

    std::cout << "nl=" << nl << '\n'
              << "sa=" << sa << '\n'
              << "dnd=" << dnd << '\n'
              << "vol=" << vol << '\n'
              << "bri=" << bri << '\n'
              << "prf=" << prf << '\n'
              << "wifie=" << wifie << '\n'
              << "wifis=" << wifis << '\n'
              << "bte=" << bte << '\n'
              << "btd=" << btd << '\n'
              << "---VPN---\n" << nmAll;
    if (!nmAll.empty() && nmAll.back() != '\n')
        std::cout << '\n';
    std::cout << "---TS---\n" << tsOut;
    if (!tsOut.empty() && tsOut.back() != '\n')
        std::cout << '\n';
    std::cout << "---UFW---\n" << readUfwSection();
    return 0;
}

int cmdSelfTest() {
    if (readFirstLineOfFile("/proc/stat").rfind("cpu", 0) != 0) {
        std::cerr << "FAIL: /proc/stat missing cpu line\n";
        return 1;
    }
    const std::string mem = readMeminfoFields(true);
    if (mem.find("MemTotal:") == std::string::npos || mem.find("MemAvailable:") == std::string::npos) {
        std::cerr << "FAIL: /proc/meminfo missing required fields\n";
        return 1;
    }
    const int disk = readRootDiskPercent();
    if (disk < 0 || disk > 100) {
        std::cerr << "FAIL: invalid disk percent: " << disk << "\n";
        return 1;
    }
    if (parseActiveWifiSsid("My\\:Wifi:802-11-wireless:uuid-1:wlan0\n") != "My:Wifi") {
        std::cerr << "FAIL: parseActiveWifiSsid colon unescaping\n";
        return 1;
    }
    if (parseBtPowered("Controller AA:BB\n\tPowered: yes\n") != "yes") {
        std::cerr << "FAIL: parseBtPowered\n";
        return 1;
    }
    if (parseBtConnectedDevice("Device AA:BB:CC:DD:EE:FF Sony XM5\n") != "Sony XM5") {
        std::cerr << "FAIL: parseBtConnectedDevice\n";
        return 1;
    }
    if (parseBrightnessctlMachine("intel_backlight,backlight,12000,60%,20000\n") != "60") {
        std::cerr << "FAIL: parseBrightnessctlMachine\n";
        return 1;
    }
    std::cout << "PASS: opro-probe self-test\n";
    return 0;
}

} // namespace

int main(int argc, char *argv[]) {
    if (argc < 2) {
        std::cerr << "Usage: opro-probe <desktop-vitals|drawer-vitals [--fast-only|--with-slow]|control-center|--self-test|--version>\n";
        return 1;
    }
    const std::string_view cmd = argv[1];
    if (cmd == "--version" || cmd == "-v") {
        std::cout << "opro-probe 1.0.0\n";
        return 0;
    }
    if (cmd == "--self-test")
        return cmdSelfTest();
    if (cmd == "desktop-vitals")
        return cmdDesktopVitals();
    if (cmd == "drawer-vitals") {
        bool withSlow = true;
        for (int i = 2; i < argc; ++i) {
            if (std::strcmp(argv[i], "--fast-only") == 0)
                withSlow = false;
            else if (std::strcmp(argv[i], "--with-slow") == 0)
                withSlow = true;
        }
        return cmdDrawerVitals(withSlow);
    }
    if (cmd == "control-center")
        return cmdControlCenter();

    std::cerr << "opro-probe: unknown subcommand '" << cmd << "'\n";
    return 1;
}
