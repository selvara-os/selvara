// Run by the host's KWin (gpu-session.sh): makes the window of the nested
// session full screen, or a normal window again. RAISE brings it to the
// front as well: the host draws a window that is covered only now and
// then, and the session inside it stalls, so recordings need it on top.
for (const w of workspace.windowList()) {
    if (w.caption.indexOf("KDE Wayland Compositor") === 0) {
        if (w.fullScreen !== FULLSCREEN) {
            w.fullScreen = FULLSCREEN;
        }
        if (RAISE) {
            w.minimized = false;
            workspace.activeWindow = w;
        }
    }
}
