#!/bin/bash
# Virtual screen + window manager + VNC/noVNC + Chrome. Chrome is started again if it is closed
# or crashes; on container stop it gets SIGTERM so it shuts down cleanly (no "restore pages?").
export DISPLAY=:1
SIZE=${SCREEN_SIZE:-1920x1080}

Xvfb :1 -screen 0 "${SIZE}x24" -nolisten tcp &
for _ in $(seq 100); do [ -e /tmp/.X11-unix/X1 ] && break; sleep 0.1; done
openbox &
# VNC only on the pod's loopback; noVNC (websockify) serves the viewer page on 6080.
x11vnc -display :1 -localhost -rfbport 5900 -forever -shared -nopw -quiet -noxdamage &
websockify --web /usr/share/novnc 6080 127.0.0.1:5900 >/dev/null 2>&1 &

chrome_pid=
stopping=
stop() {
    stopping=1
    [ -n "$chrome_pid" ] && kill -TERM "$chrome_pid" 2>/dev/null && wait "$chrome_pid"
    exit 0
}
trap stop TERM INT

# Chrome's own sandbox needs user namespaces, which the container doesn't allow; the container
# is the sandbox (rootless, no capabilities), so it runs with --no-sandbox.
while [ -z "$stopping" ]; do
    google-chrome \
        --user-data-dir=/home/chrome/profile \
        --remote-debugging-port=9222 \
        --no-sandbox --test-type \
        --no-first-run --no-default-browser-check \
        --disable-dev-shm-usage \
        --start-maximized \
        "${START_URL:-about:blank}" >/dev/null 2>&1 &
    chrome_pid=$!
    wait "$chrome_pid"
    chrome_pid=
    [ -z "$stopping" ] && sleep 2
done
