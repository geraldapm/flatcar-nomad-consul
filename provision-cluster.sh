#!/bin/bash

if [[ "$#" -ne 1 ]]; then
    echo "Usage: $0 <clustername>"
    exit 1
fi

export HOSTLIST="./hostlist/$1.sh"

bash generate-ignition.sh --init
bash start-vm.sh --provision