#!/bin/bash

CURRENT_DIR=$(pwd)

HOSTLIST_FILE="${HOSTLIST:-hostlist.sh}"

if [[ -f "$HOSTLIST_FILE" ]]; then
    echo "File found: $HOSTLIST_FILE"
    # Add your file processing logic here
else
    echo "Error: File '$HOSTLIST_FILE' not found." >&2
    exit 1
fi

source $HOSTLIST_FILE

# Define the VM names array
vms=($(echo "$hostlist" | awk '{print $2}'))

for vm in ${vms[*]}; do
    echo "Power Off VM $vm"
    virsh destroy $vm
    virt-xml $vm --edit --sysinfo remove_entry=all
    if [[ $1 == "--destroy" ]];
    then
    echo "Cleanup VM $vm"
    virsh undefine $vm --remove-all-storage

    fi
done