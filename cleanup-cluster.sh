#!/bin/bash

if [[ "$#" -ne 1 ]]; then
    echo "Usage: $0 <clustername>"
    exit 1
fi

export HOSTLIST="./hostlist/$1.sh"

bash stop-vm.sh --destroy
bash reset-ignition.sh --destroy