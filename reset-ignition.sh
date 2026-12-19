#!/bin/bash

PATH=$PATH:$(pwd)

HOSTLIST_FILE="${HOSTLIST:-./hostlist/hostlist.sh}"

### Define the default directory gen
CURRENT_DIR=$(pwd)
IGNITION_DIR=$CURRENT_DIR/ignition


if [[ -f "$HOSTLIST_FILE" ]]; then
    echo "File found: $HOSTLIST_FILE"
    source $HOSTLIST_FILE

    # Define the VM names array
    vms=($(echo "$hostlist" | awk '{print $2}'))
    for vm in ${vms[*]}; do
        echo "Reset ignition config for VM $vm"
        rm -f $IGNITION_DIR/$vm.ign
    done
else
    echo "Error: File '$HOSTLIST_FILE' not found." >&2
fi


if [[ $1 == "--destroy" ]]; then
    echo "Resetting All Configuration..."
    rm -rf $CURRENT_DIR/{certs,butane-autogen,rootca,butane-generated,ignition};
fi
