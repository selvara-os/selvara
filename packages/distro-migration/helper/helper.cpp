// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// Reads the saved Wi-Fi connections of another system, which only the
// administrator can read, and puts copies in a folder of the person who
// asked (PolicyKit sets PKEXEC_UID). It never writes to the other system.
//
//   migration-helper wifi-export SYSTEM_ROOT STAGE_DIR
//
// SYSTEM_ROOT must be below /run/media or /media (where the disk service
// opens disks) and nothing may lead out of it through a link; STAGE_DIR
// must be a folder owned by the person. Prints the number of files copied.

#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace
{

bool startsWith(const std::string &text, const std::string &prefix)
{
    return text.compare(0, prefix.size(), prefix) == 0;
}

int fail(const char *message)
{
    std::fprintf(stderr, "migration-helper: %s\n", message);
    return 1;
}

}

int main(int argc, char **argv)
{
    if (argc != 4 || std::strcmp(argv[1], "wifi-export") != 0) {
        return fail("usage: migration-helper wifi-export SYSTEM_ROOT STAGE_DIR");
    }
    const char *uidText = std::getenv("PKEXEC_UID");
    if (!uidText) {
        return fail("must be started through pkexec");
    }
    const uid_t uid = static_cast<uid_t>(std::strtoul(uidText, nullptr, 10));
    const passwd *user = getpwuid(uid);
    if (uid == 0 || !user) {
        return fail("unknown user");
    }

    char resolved[PATH_MAX];
    if (!realpath(argv[2], resolved)) {
        return fail("system folder not found");
    }
    const std::string root = resolved;
    if (!startsWith(root, "/run/media/") && !startsWith(root, "/media/")) {
        return fail("the folder is not an opened disk");
    }
    const std::string folder = root + "/etc/NetworkManager/system-connections";
    if (!realpath(folder.c_str(), resolved) || !startsWith(resolved, root + "/")) {
        return fail("no saved Wi-Fi connections");
    }

    const int stage = open(argv[3], O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    struct stat stageStat;
    if (stage < 0 || fstat(stage, &stageStat) != 0 || stageStat.st_uid != uid || (stageStat.st_mode & (S_IWGRP | S_IWOTH))) {
        return fail("the destination is not a private folder of the user");
    }

    const int source = open(resolved, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    DIR *dir = source >= 0 ? fdopendir(source) : nullptr;
    if (!dir) {
        return fail("cannot read the connections");
    }
    int copied = 0;
    while (const dirent *entry = readdir(dir)) {
        const std::string name = entry->d_name;
        if (name.size() < 13 || name.compare(name.size() - 13, 13, ".nmconnection") != 0 || name.find('/') != std::string::npos) {
            continue;
        }
        const int in = openat(source, name.c_str(), O_RDONLY | O_NOFOLLOW);
        struct stat st;
        if (in < 0 || fstat(in, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size > 1024 * 1024) {
            if (in >= 0) {
                close(in);
            }
            continue;
        }
        std::vector<char> data(static_cast<size_t>(st.st_size));
        size_t done = 0;
        while (done < data.size()) {
            const ssize_t n = read(in, data.data() + done, data.size() - done);
            if (n <= 0) {
                break;
            }
            done += static_cast<size_t>(n);
        }
        close(in);
        const int out = openat(stage, name.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
        if (out < 0) {
            continue;
        }
        const bool ok = done == data.size() && write(out, data.data(), done) == static_cast<ssize_t>(done) && fchown(out, uid, user->pw_gid) == 0;
        close(out);
        if (ok) {
            ++copied;
        } else {
            unlinkat(stage, name.c_str(), 0);
        }
    }
    closedir(dir);
    close(stage);
    std::printf("%d\n", copied);
    return 0;
}
