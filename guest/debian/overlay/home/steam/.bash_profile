# tty1 autologin: start the Steam Big Picture session under gamescope.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ "$(tty 2>/dev/null)" = /dev/tty1 ]; then
    exec /usr/local/bin/steamac-session
fi
