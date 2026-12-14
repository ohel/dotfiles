#!/usr/bin/sh
# Set up networking for KVM virtual machines:
# - $1 should have: if=<filename|network interface>,tap=<tap device name>,mode=bridge
# - SNAT to first PCI network interface, or interface parsed from $1 if given. The parameter can also be a filename, with file contents being the name of the network device.
# - If mode is bridge, set up network bridge where bridged VM tap devices should be added.
# - Set up virtual machine bridge where routed VM tap devices should be added.
# - Set up virtual localhost for consistent host access.
# - If tap given in $1, set up tap device.
# - Specify iptables/nftables forward policy.
# Source $reset_script to undo everything.

reset_script=network_reset
echo "" > $reset_script

modprobe tun

if_param="" && [ "$#" != 0 ] && if_param=$(echo $1 | grep -o if=[^,]* | cut -f 2 -d '=')
tap_param="" && [ "$#" != 0 ] && tap_param=$(echo $1 | grep -o tap=[^,]* | cut -f 2 -d '=')
mode_param="" && [ "$#" != 0 ] && mode_param=$(echo $1 | grep -o mode=[^,]* | cut -f 2 -d '=')
bridge_mode=0 && [ "$mode_param" = "bridge" ] || [ "$mode_param" = "b" ] && bridge_mode=1

if [ "$if_param" ]
then
    nic=$if_param
    [ -f "$if_param" ] && nic=$(cat "$if_param")

    if [ "$(ls -l /sys/class/net | grep devices/pci | grep -o '-> [^ ]*' | grep -o $nic)" != "$nic" ]
    then
        echo "Network device not found: $nic"
        exit 1
    fi
else
    nic=$(ip route show default | awk '{print $5}')
fi
ip=$(ip -4 addr show "$nic" | awk '/inet / {print $2}' | cut -d '/' -f 1)

echo "Using adapter: $nic with IP: $ip"
echo "Setting up forward policies..."

forward=$(sysctl -q -e net.ipv4.conf.$nic.forwarding | cut -f 3 -d ' ')
sysctl -q -e -w net.ipv4.conf.$nic.forwarding=1
echo "sudo sysctl -q -e -w net.ipv4.conf.$nic.forwarding=$forward" >> $reset_script

# Network bridge using DHCP. Note: not all interfaces support bridging.
if [ $bridge_mode -eq 1 ]
then
    if [ "$(ip link show type bridge | grep ": netbridge:")" ]
    then
        echo "Network bridge already exists."
    else
        echo "Setting up network bridge..."

        ip link add name netbridge type bridge
        ip link set netbridge up
        ip addr flush dev $nic
        ip link set $nic master netbridge
        dhcpcd -n -w -4 --nohook resolv.conf netbridge
        sysctl -q -e -w net.ipv4.conf.netbridge.forwarding=1

        echo "sudo ip link set netbridge down" >> $reset_script
        echo "sudo ip link delete netbridge type bridge" >> $reset_script
        echo "sudo ip addr add $ip/24 dev $nic" >> $reset_script

        ip=$(ip address show netbridge | grep -o "inet [0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}" | cut -f 2 -d ' ')
        echo "Using netbridge with IP: $ip"
    fi
fi

# Virtual machine bridge.
if [ "$(ip link show type bridge | grep ": vmbridge:")" ]
then
    echo "Virtual machine bridge already exists."
else
    echo "Setting up virtual machine bridge..."

    ip link add name vmbridge type bridge
    ip link set vmbridge up
    ip address add 10.0.1.1/24 dev vmbridge
    [ "$(sysctl -n net.ipv6.conf.vmbridge.disable_ipv6 2>/dev/null)" != "1" ] && \
        ip address add fe80::1:1/64 dev vmbridge
    sysctl -q -e -w net.ipv4.conf.vmbridge.forwarding=1
    sysctl -q -e -w net.ipv6.conf.vmbridge.forwarding=1

    echo "sudo ip link set vmbridge down" >> $reset_script
    echo "sudo ip link delete vmbridge type bridge" >> $reset_script
fi

# Virtual machine bridge NAT.
nft list table ip vm_nat >/dev/null 2>&1 || nft add table ip vm_nat
nft list chain ip vm_nat postrouting >/dev/null 2>&1 || nft add chain ip vm_nat postrouting '{ type nat hook postrouting priority 100; }'
rule_expr="ip saddr 10.0.1.0/24 oif \"$nic\" snat to $ip"
if nft list chain ip vm_nat postrouting | grep -q "$rule_expr"
then
    echo "Virtual machine bridge NAT routing rule already exists."
else
    nft add rule ip vm_nat postrouting $rule_expr
    handle=$(nft -a list chain ip vm_nat postrouting | \
        grep "$rule_expr" | \
        sed -n 's/.*handle \([0-9]\+\)$/\1/p')
    echo "sudo nft delete rule ip vm_nat postrouting handle $handle" >> $reset_script
fi

# Packet forwarding so that access to other networks such as Internet works.
# Forwarding also depends on legacy iptables policies. By default: Chain FORWARD (policy ACCEPT)
# However, services such as Docker might override that and set policy DROP.
# That would prevent forwarding also via vmbridge. Therefore we need to set the ACCEPT policy.
if command -v iptables >/dev/null
then
    if command -v docker >/dev/null
    then
        echo "If you run Docker and VM network does not work, check: sudo iptables -L FORWARD"
        echo "If there is no ACCEPT policy, set it: sudo iptables -P FORWARD ACCEPT"
    fi
    if [ ! "$(iptables -L FORWARD | grep "policy ACCEPT")" ]
    then
        iptables -P FORWARD ACCEPT
        echo "sudo iptables -P FORWARD DROP" >> $reset_script
    fi
fi
# For nft, a similar setting might look something like this:
#
#    nft list table inet vm_filter >/dev/null 2>&1 || nft add table inet vm_filter
#    nft list chain inet vm_filter vm_forward >/dev/null 2>&1 || \
#        nft add chain inet vm_filter vm_forward '{ type filter hook forward priority 0; policy drop; }'
#    nft flush chain inet vm_filter vm_forward 2>/dev/null || true
#    # Outgoing accept rule for traffic.
#    nft add rule inet vm_filter vm_forward iif "vmbridge" oif "$nic" accept
#    # Incoming accept rule for traffic, needs NFT_CT.
#    nft add rule inet vm_filter vm_forward iif "$nic" oif "vmbridge" ct state established,related accept
#    echo "sudo nft delete chain inet vm_filter vm_forward 2>/dev/null" >> $reset_script
#    echo "sudo nft delete table inet vm_filter 2>/dev/null" >> $reset_script

if [ "$tap_param" ]
then
    if ip tuntap 2>/dev/null | cut -f 1 -d ':' | grep $tap_param\$ >/dev/null
    then
        echo "Tap $tap_param already exists."
    else
        echo "Setting up tap $tap_param..."

        ip tuntap add dev $tap_param mode tap user "${SUDO_USER:-$(id -un)}"
        bridge=vmbridge && [ $bridge_mode -eq 1 ] && bridge=netbridge
        ip link set $tap_param master $bridge
        ip link set $tap_param up

        echo "sudo ip link set $tap_param down" >> $reset_script
        echo "sudo ip tuntap del mode tap $tap_param" >> $reset_script
    fi
fi

# Virtual localhost. Use this IP within guests to use services running locally on the host.
vm_guest_host_ip="10.0.1.127/24"
if ip tuntap 2>/dev/null | cut -f 1 -d ':' | grep vlocalhost\$ >/dev/null
then
    echo "Virtual localhost already exists."
else
    echo "Setting up virtual localhost..."

    ip tuntap add mode tap vlocalhost
    ip link set vlocalhost up
    ip address add $vm_guest_host_ip dev vlocalhost

    nft add chain ip vm_nat prerouting '{ type nat hook prerouting priority -100; }'
    rule_expr="iif \"vlocalhost\" dnat to 127.0.0.1"
    nft add rule ip vm_nat prerouting $rule_expr
    handle=$(nft -a list chain ip vm_nat prerouting | \
        grep "vlocalhost" | \
        sed -n 's/.*handle \([0-9]\+\).*/\1/p')

    echo "sudo nft delete rule ip vm_nat prerouting handle $handle" >> $reset_script
    echo "sudo ip link set vlocalhost down" >> $reset_script
    echo "sudo ip tuntap del mode tap vlocalhost" >> $reset_script
fi
