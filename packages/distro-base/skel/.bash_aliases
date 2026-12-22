# Installed by @DISTRO_ID@-base for new users (ADR-0253): a new terminal
# window greets with the system summary. Remove these lines to turn it off.
if [ -t 1 ] && [ -z "${SYSTEM_SUMMARY_SHOWN:-}" ] && command -v fastfetch >/dev/null; then
    export SYSTEM_SUMMARY_SHOWN=1
    # kitty answers the question about its version from the program that runs
    # it, and a terminal that is still starting can answer after fastfetch
    # has stopped waiting and leave the answer on the prompt: in kitty the
    # versions of the terminal and the shell are left out.
    fastfetch ${KITTY_WINDOW_ID:+--detect-version false}
fi
