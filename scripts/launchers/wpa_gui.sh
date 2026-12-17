#!/usr/bin/sh
# Start wpa_gui and minimize it to tray.
# There seems to be a race condition with xfce4-panel system tray area being available.
# The -t start minimized option does not seem to work reliably.

interface=wlp8s0

panel=0
tries=0
while [ $panel -eq 0 ]
do
    ps -e | grep "xfce4-panel$" >/dev/null && panel=1
    tries=$(expr $tries + 1)
    [ $tries -eq 3 ] && exit 1
    sleep 1
done

sleep 2

if ! ps -e | grep "wpa_gui$"
then
    wpa_gui -i $interface -p /run/wpa_supplicant -q -t &
    sleep 1
fi

tries=0
while [ $tries -lt 3 ]
do
    win=$(wmctrl -l | grep wpa_gui$ | cut -f 1 -d ' ')
    [ "$win" ] && wmctrl -i -c $win
    tries=$(expr $tries + 1)
    sleep 1
done
