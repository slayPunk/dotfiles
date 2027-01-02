#!/bin/sh
# Quickshell identifies an instance by the resolved path, not the current symlink.
shell=$(realpath -e "$HOME/.local/share/serpantinum/current/src/quickshell/Shell.qml")
if [ -n "$shell" ] && timeout 3s qs -p "$shell" ipc call lock activate; then
    # The IPC returns before the compositor grants the session lock.
    tries=0
    while [ "$tries" -lt 20 ]; do
        if hyprctl -j locked | jq -e '.locked == true' >/dev/null; then
            exit 0
        fi
        sleep 0.1
        tries=$((tries + 1))
    done
fi
exec hyprlock --grace 0 --immediate-render
