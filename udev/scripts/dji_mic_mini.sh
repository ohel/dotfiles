#!/usr/bin/sh
# Dynamically add/remove a microphone (DJI Mic Mini) as default for user in PipeWire when plugging it in.
# Use with a udev rule such as:
#
#    ACTION=="add", SUBSYSTEM=="sound", KERNEL=="pcmC*D*c", ATTRS{idVendor}=="2ca3", ATTRS{idProduct}=="4011", RUN+="/usr/bin/sh dji_mic_mini.sh"
#    ACTION=="remove", SUBSYSTEM=="sound", ENV{ID_USB_VENDOR_ID}=="2ca3", ENV{ID_USB_MODEL_ID}=="4011", ENV{ALSA_CARD_NUMBER}=="?*", RUN+="/usr/bin/sh dji_mic_mini.sh remove"

NODE_NAME="dji_mic_mini"
PW_UID=1000
PW_RUNTIME="/run/user/$PW_UID"

export XDG_RUNTIME_DIR="$PW_RUNTIME"

run_pw_cli()
{
    runuser -u "$PW_UID" -- env \
        XDG_RUNTIME_DIR="$PW_RUNTIME" \
        pw-cli "$@"
}

run_wpctl()
{
    runuser -u "$PW_UID" -- env \
        XDG_RUNTIME_DIR="$PW_RUNTIME" \
        wpctl "$@"
}

find_node_id()
{
    runuser -u "$PW_UID" -- env \
        XDG_RUNTIME_DIR="$PW_RUNTIME" \
        pw-dump |
    awk -v name="$NODE_NAME" '
        /"id":[[:space:]]*[0-9]+/ {
            id=$0
            sub(/^.*"id":[[:space:]]*/, "", id)
            sub(/[,}].*$/, "", id)
        }
        /"node.name":[[:space:]]*"/ {
            line=$0
            sub(/^.*"node.name":[[:space:]]*"/, "", line)
            sub(/".*$/, "", line)
            if (line == name) {
                print id
                exit
            }
        }
    '
}

case "${1:-add}" in
    add)
        [ -n "$(find_node_id)" ] && exit 0

        run_pw_cli create-node adapter \
            factory.name=api.alsa.pcm.source \
            node.name=$NODE_NAME \
            node.description=\"DJI Mic Mini\" \
            media.class=Audio/Source \
            api.alsa.path=\"hw:Rx,0\" \
            object.linger=true
        ID=$(find_node_id)
        [ -n "$ID" ] && run_wpctl set-default $ID
        ;;

    remove)
        ID=$(find_node_id)

        if [ -n "$ID" ]
        then
            run_pw_cli destroy "$ID"
            run_wpctl clear-default 1
        fi
        ;;

    *)
        echo "Usage: $0 [add|remove]" >&2
        exit 2
        ;;
esac
