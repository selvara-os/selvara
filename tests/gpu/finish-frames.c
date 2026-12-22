// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Preloaded into the KWin of the nested test session only (gpu-session.sh).
// KWin 6.3 nested in another compositor hands each frame over after
// glFlush(); the NVIDIA driver has no implicit synchronisation, so the
// host can show a frame that is still being drawn, and the surfaces drawn
// last (the dock, the Activity Island) are missing or half blended in it.
// On a real screen KWin waits with glFinish() on NVIDIA. This makes the
// nested KWin do the same: its glFlush() becomes glFinish().
//
// An experiment, off by default: the windowed session still flickered with
// it, and the full-screen one never does.

extern void (*epoxy_glFinish)(void);

static void finish(void)
{
    epoxy_glFinish();
}

void (*epoxy_glFlush)(void) = finish;
