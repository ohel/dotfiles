#!/usr/bin/sh
# Start whisrsd.
# The built-in hotkey toggle seems to:
# * let hotkey pass through
# * for some reason need whisrsd running in terminal
# Therefore, use some other application (e.g. xbindkeys) to bind the toggle key and call whisrs toggle.

killall -9 whisrsd 2>/dev/null

panel=0
tries=0
while [ $panel -eq 0 ]
do
    ps -e | grep "xfce4-panel$" >/dev/null && panel=1
    tries=$(expr $tries + 1)
    [ $tries -eq 3 ] && exit 1
    sleep 1
done

sleep 1

cd /opt/programs/whisrs
nohup ./whisrsd >/tmp/whisrsd.log 2>&1 &
