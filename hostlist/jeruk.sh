#!/bin/bash

### Define IP Network Interface on Libvirt
IP_NETWORK_IFACE=virbr5

### Define IP Subnet for CIDR assignment including floating IP and gateway IP
IP_SUBNET=192.168.105.0/24

### Set IP Subnet Gateway
IP_GATEWAY="$(echo $IP_SUBNET | cut -d. -f1-3).1"

### Define the Virtual IP or Floating IP
IP_FLOATING="$(echo $IP_SUBNET | cut -d. -f1-3).99"

### Define cluster member list
### Ensure that the hostname has "manager" and "worker" inside for node role filtering
hostlist=$(cat <<EOF
192.168.105.101     gpmjerukmgr1
192.168.105.102     gpmjerukmgr2
192.168.105.103     gpmjerukmgr3
192.168.105.104     gpmjerukworker1
192.168.105.105     gpmjerukworker2
EOF
)
