// KWin script of tests/files/test-showitems-focus.sh: reports every change of
// the active window, with the time, to the log of the compositor.
function report(window) {
    print("SI-ACTIVE " + Date.now() + " " + (window ? window.caption : "none"));
}
workspace.windowActivated.connect(report);
report(workspace.activeWindow);
workspace.windowAdded.connect(function (window) {
    print("SI-ADDED " + window.caption + " class=" + window.resourceClass + " desktop=" + window.desktopFileName);
});
