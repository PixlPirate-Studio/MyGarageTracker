#!/bin/sh
# My Garage Tracker startup script.
#
# Started as root (the default): make /data belong to PUID:PGID, then run the
# app as that user. Unraid users set PUID=99 and PGID=100. With neither set it
# runs as 1000:1000, the image's built-in "mygarage" user, as before.
#
# Started as a non-root user (docker run --user 99:100): nothing to change, so
# the app just starts as that user.
set -e

DATA="${MYGARAGE_DATA_DIR:-/data}"

if [ "$(id -u)" = "0" ]; then
    PUID="${PUID:-1000}"
    PGID="${PGID:-1000}"
    case "$PUID$PGID" in
        *[!0-9]*) echo "PUID and PGID must be numbers (got PUID=$PUID PGID=$PGID)" >&2; exit 1 ;;
    esac
    mkdir -p "$DATA/attachments" "$DATA/photos"
    # Fix ownership only when something inside has the wrong owner (stops at
    # the first one it finds), so restarts stay fast.
    if [ -n "$(find "$DATA" \( ! -user "$PUID" -o ! -group "$PGID" \) -print -quit)" ]; then
        echo "Setting owner of $DATA to $PUID:$PGID"
        chown -R "$PUID:$PGID" "$DATA"
    fi
    export HOME=/tmp
    exec setpriv --reuid="$PUID" --regid="$PGID" --clear-groups -- "$@"
fi

exec "$@"
