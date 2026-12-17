#!/usr/bin/sh
# Set up network and egress firewall, start a microVM and SSH to it.
# The microVM and its launcher script should be in a directory called microvm.

hostname=$(getent hosts microvm >/dev/null && echo microvm || echo 10.0.1.42)

tap_dev=tap-microvm
if ! ip tuntap 2>/dev/null | cut -f 1 -d ':' | grep $tap_dev\$ >/dev/null
then
    echo Setting up network...
    sudo ./vmnetwork.sh "tap=$tap_dev"
fi

echo Setting up firewall...
cd vmfw
pid=$(ps -ef | grep vmfw_dns.py$ | grep python3 | tr -s ' ' | cut -f 2 -d ' ')
[ "$pid" ] && sudo kill $pid && sleep 0.25
sudo ./vmfw.py
sudo ./vmfw_dns.py >/tmp/vmfw.log 2>&1 &
cd ..

if ! ps -ef | grep qemu-system-x86_64.*microvm | grep -v grep >/dev/null
then
    echo Launching microVM...
    cd microvm
    setsid ./microvm.sh >/tmp/microvm.out 2>&1 &
    counter=0
    while [ ! "$(ping $hostname -c 1 | grep "1 received")" ]
    do
        sleep 0.5
        counter=$(expr $counter + 1)
        [ $counter -eq 20 ] && exit 1
    done
    echo Got ping response.
    cd ..
fi

counter=0
while [ $counter -lt 5 ]
do
    ssh-keyscan -T 1 $hostname >/dev/null 2>&1 && break
    counter=$(expr $counter + 1)
    sleep 1
done
echo Got SSH scan response.

setsid /usr/bin/xfce4-terminal -x ssh $hostname
