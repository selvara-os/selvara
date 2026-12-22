// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// A stand-in for a browser engine's helper process, for the crash filter
// check: built as WebKitWebProcess it aborts in the destructor of a static
// WTF::RunLoop::TimerBase while the process exits (the frame of the tester's
// crash, mangled _ZN3WTF7RunLoop9TimerBaseD2Ev), or, with the argument
// "main", in main while it runs.
#include <cstdlib>
#include <cstring>
#include <unistd.h>

namespace WTF
{
class RunLoop
{
public:
    class TimerBase
    {
    public:
        ~TimerBase();
    };
};
__attribute__((noinline)) RunLoop::TimerBase::~TimerBase()
{
    std::abort();
}
}

WTF::RunLoop::TimerBase timer;

int main(int argc, char **argv)
{
    if (argc > 1 && std::strcmp(argv[1], "main") == 0) {
        std::abort();
    }
    usleep(200000);
    return 0;
}
