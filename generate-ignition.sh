#!/bin/bash

PATH=$PATH:$(pwd)

HOSTLIST_FILE="${HOSTLIST:-./hostlist/hostlist.sh}"
NOMAD_CLUSTERNAME=${CLUSTERNAME:-dc1}
CONSUL_CLUSTERNAME=${CLUSTERNAME:-dc1}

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

### Define the first manager IP to init the kubeadm cluster
IP_RANGE_MANAGER1="$(echo $IP_SUBNET | cut -d. -f1-3).101"

### Define the default directory gen
CURRENT_DIR=$(pwd)

BUTANE_AUTOGEN_DIR=$CURRENT_DIR/butane-autogen
BUTANE_STATIC_DIR=$CURRENT_DIR/butane-config
BUTANE_GENERATED_DIR=$CURRENT_DIR/butane-generated
IGNITION_DIR=$CURRENT_DIR/ignition

INTERFACE_NAME=eth0

if [[ $1 == "--init" ]];
then
# create the generated butane directory
mkdir -p $BUTANE_GENERATED_DIR $IGNITION_DIR

### Generate /etc/hosts seed config
bash ./scripts/hosts-generator.sh

### Generate ssh butane config
bash ./scripts/ssh-generator.sh

fi

mgr_cluster_list=$(echo "$hostlist" | grep "mgr" | awk '{print "\""$1 "\", "}' | tr -d '\n' |  sed 's/,.$//')

for vm in ${vms[*]}; do 
    IP_ADDR="$(echo "$hostlist" | grep $vm | awk '{print $1}')"
    CIDR="$(echo $IP_SUBNET | cut -d'/' -f2)"

    echo "Generating ignition config for VM $vm with IP Address $IP_ADDR/$CIDR gateway $IP_GATEWAY"

    # Set node role to manager/worker
    NODE_SERVER_STRING="mgr"
    NODE_MODE="manager"

    if [[ "$vm" == *"$NODE_SERVER_STRING"*  ]]; then
    echo "Generating ignition config for $vm as node $NODE_MODE node"
    else
    NODE_MODE="worker"
    echo "Generating ignition config for $vm as node $NODE_MODE node"
    fi

    if [[ "$IP_ADDR" == "$IP_RANGE_MANAGER1" ]]; then
        cat << EOF > $BUTANE_GENERATED_DIR/butane-$vm.yaml
        variant: fcos
        version: 1.5.0
        ignition:
            config:
                merge:
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-common.yaml \
                        | sed "s+###INTERFACE###+$INTERFACE_NAME+g" \
                        | sed "s+###IP_GATEWAY###+$IP_GATEWAY+g" \
                        | sed "s+/###CIDR###+/$CIDR+g" \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-ssh.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-keepalived.yaml \
                        | sed "s+###INTERFACE###+$INTERFACE_NAME+g" \
                        | sed "s+###FLOATINGIP###+$IP_FLOATING+g" \
                        | sed "s+###KEEPALIVED_PRIORITY###+200+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-installer.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-installer.yaml \
                        | butane)
EOF

     elif [[ "$NODE_MODE" == "manager"  ]]; then
        cat << EOF > $BUTANE_GENERATED_DIR/butane-$vm.yaml
        variant: fcos
        version: 1.5.0
        ignition:
            config:
                merge:
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-common.yaml \
                        | sed "s+###INTERFACE###+$INTERFACE_NAME+g" \
                        | sed "s+###IP_GATEWAY###+$IP_GATEWAY+g" \
                        | sed "s+/###CIDR###+/$CIDR+g" \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-ssh.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-keepalived.yaml \
                        | sed "s+###INTERFACE###+$INTERFACE_NAME+g" \
                        | sed "s+###FLOATINGIP###+$IP_FLOATING+g" \
                        | sed "s+###KEEPALIVED_PRIORITY###+100+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-installer.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-installer.yaml \
                        | butane)
EOF
    else
        cat << EOF > $BUTANE_GENERATED_DIR/butane-$vm.yaml
        variant: fcos
        version: 1.5.0
        ignition:
            config:
                merge:
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-common.yaml \
                        | sed "s+###INTERFACE###+$INTERFACE_NAME+g" \
                        | sed "s+###IP_GATEWAY###+$IP_GATEWAY+g" \
                        | sed "s+/###CIDR###+/$CIDR+g" \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-ssh.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-installer.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-installer.yaml \
                        | butane)
EOF
    fi

    # Generate ignition file from compiled butane files
    butane --pretty $BUTANE_GENERATED_DIR/butane-$vm.yaml > $IGNITION_DIR/$vm.ign

    #Remove unused butane generated file
    rm -f $BUTANE_GENERATED_DIR/butane-$vm.yaml
done