#!/usr/bin/sh
# A single script that will:
# - open Chromium browser if it is not running
# - focus an existing Chromium instance
# - open the new tab page if no URL is given
# - if $1 = "ifrunning", only open page if Chromium is already running
# - if $1 = "newwindow", open URL in new window
# - if $1 = "app", open URL in app mode
# Give the URL as the last parameter to the script.

# Since version 91 the scale is computed automatically.
scale="env GDK_DPI_SCALE=1 GDK_SCALE=1"

# Chromium executable name varies between systems.
if [ -e ~/.var/app/org.chromium.Chromium ]
then
    executable="/usr/bin/flatpak run --file-forwarding org.chromium.Chromium"
    use_flatpak=1
elif command -v chromium-browser >/dev/null
then
    executable="chromium-browser"
elif command -v chromium >/dev/null
then
    executable="chromium"
else
    echo "Chromium not found." && exit 1
fi

focuswin=$(wmctrl -l | grep -e "Chromium" | tail -n 1 | cut -f 1 -d ' ')
[ "$focuswin" ] && wmctrl -i -a $focuswin

if_running=""
[ "$1" = "ifrunning" ] && if_running=1 && shift
[ "$1" = "newwindow" ] && new_window=1 && shift
[ "$1" = "app" ] && app=1 && shift

url="$1"
incog=""
[ "$url" = "--incognito" ] && incog="--incognito" && url="$2"

file_url_invalid=""
if [ "$(echo "$url" | cut -c -7)" = "file://" ]
then
    # Check if file exists.
    userhome=$(echo $HOME | sed "s/\\//\\\\\//g")
    filename=$(echo "$url" | cut -c 8- | sed "s/^~/$userhome/")
    [ ! -e "$filename" ] && file_url_invalid=1 || url="file://$filename"
fi

if [ "$new_window" ]
then
    $scale $executable $incog --new-window "$url" &
    exit 0
fi

if [ "$app" ]
then
    $scale $executable $incog --app="$url" &
    exit 0
fi

if [ "$use_flatpak" ]
then
    running_exe=$(ps -ef | grep .var/app/org.chromium.Chromium | grep -v grep)
else
    running_exe=$(ps -ef | grep $executable | grep -v grep)
fi

if [ "$if_running" ] && [ "$running_exe" ] && [ ! "$file_url_invalid" ]
then
    $scale $executable $incog "$url" &
elif [ ! "$if_running" ] && [ "$url" ] && [ ! "$file_url_invalid" ]
then
    $scale $executable $incog "$url" &
elif [ ! "$running_exe" ]
then
    $scale $executable $incog &
else
    # To open a blank page: $executable about:blank
    # Instead of opening a blank page, use Ctrl+t to open "new tab" page, which may be for example a speed dial extension page.
    # Assuming Win+w (Mod4+w) is the shortcut for this script, keyup w first.
    # We first have to sleep for a tiny bit for the window to get focus.
    sleep 0.15 || sleep 1
    xdotool keyup w && xdotool keyup super && xdotool key ctrl+t
fi
