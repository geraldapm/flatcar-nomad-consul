#!/bin/bash

PATH=$PATH:$(pwd)

HOSTLIST_FILE="${HOSTLIST:-./hostlist/hostlist.sh}"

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

### Define the first manager IP to init the cluster
IP_RANGE_MANAGER1="$(echo $IP_SUBNET | cut -d. -f1-3).101"

### Define the default directory gen
CURRENT_DIR=$(pwd)

BUTANE_AUTOGEN_DIR=$CURRENT_DIR/butane-autogen
BUTANE_STATIC_DIR=$CURRENT_DIR/butane-config
BUTANE_GENERATED_DIR=$CURRENT_DIR/butane-generated
IGNITION_DIR=$CURRENT_DIR/ignition

INTERFACE_NAME=eth0


### NOTE: it will generate a new tls and its encryption key when --init is supplied.
if [[ $1 == "--init" ]];
then
# create the generated butane directory
mkdir -p $BUTANE_GENERATED_DIR $IGNITION_DIR

### Generate /etc/hosts seed config
bash ./scripts/hosts-generator.sh

### Generate ssh butane config
bash ./scripts/ssh-generator.sh

### Generate consul tls cert
bash ./scripts/consul-cert-generator.sh

### Generate nomad tls cert
bash ./scripts/nomad-cert-generator.sh

### Generate consul config cert
bash ./scripts/consul-cert-generator.sh
fi

# Set node role to manager/worker
NODE_SERVER_STRING="mgr"

### Consul Generator Block
CONSUL_CLUSTERNAME=${CLUSTERNAME:-dc1}
CONSUL_ACL_BOOTSTRAP_TOKEN=$(uuidgen)
CONSUL_CLUSTERLIST=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "\""$1 "\", "}' | tr -d '\n' |  sed 's/,.$//')
CONSUL_KEYGEN=$(consul keygen)

### Nomad Generator Block
NOMAD_CLUSTERNAME=${CLUSTERNAME:-dc1}
NOMAD_ACL_BOOTSTRAP_TOKEN=$(uuidgen)
NOMAD_SERVER_TOKEN=$(uuidgen)
NOMAD_CLIENT_TOKEN=$(uuidgen)
NOMAD_SERVER_CLUSTERLIST=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "\""$1 ":4648\", "}' | tr -d '\n' |  sed 's/,.$//')
NOMAD_CLIENT_CLUSTERLIST=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "\""$1 ":4647\", "}' | tr -d '\n' |  sed 's/,.$//')
NOMAD_GOSSIP_KEY=$(nomad operator gossip keyring generate)

### Print Current state of Token:
echo ""
echo "Consul Bootstrap token: $CONSUL_ACL_BOOTSTRAP_TOKEN"
echo "Nomad Bootstrap token: $CONSUL_ACL_BOOTSTRAP_TOKEN"
echo "Nomad Server token: $NOMAD_SERVER_TOKEN"
echo "Nomad Client token: $NOMAD_CLIENT_TOKEN"
echo ""

echo $CONSUL_ACL_BOOTSTRAP_TOKEN > certs/$CONSUL_CLUSTERNAME-consul-bootstrap-token.txt
echo $NOMAD_ACL_BOOTSTRAP_TOKEN > certs/$NOMAD_CLUSTERNAME-nomad-bootstrap-token.txt

### Ignition per-vm generate
for vm in ${vms[*]}; do 
    IP_ADDR="$(echo "$hostlist" | grep $vm | awk '{print $1}')"
    CIDR="$(echo $IP_SUBNET | cut -d'/' -f2)"

    echo "Generating ignition config for VM $vm with IP Address $IP_ADDR/$CIDR gateway $IP_GATEWAY"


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
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-nomad-server-tls.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-consul-server-tls.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-server.yaml \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | sed "s+###CONSUL_ACL_BOOTSTRAP_TOKEN###+$CONSUL_ACL_BOOTSTRAP_TOKEN+g" \
                        | sed "s+###CONSUL_CLUSTER###+$CONSUL_CLUSTERNAME+g" \
                        | sed "s+###CONSUL_CLUSTER_LIST###+$CONSUL_CLUSTERLIST+g" \
                        | sed "s|###CONSUL_ENCRYPT###|$CONSUL_KEYGEN|g" \
                        | butane)

                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-server.yaml \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | sed "s+###CONSUL_TOKEN###+$NOMAD_SERVER_TOKEN+g" \
                        | sed "s+###CONSUL_CLUSTER###+$CONSUL_CLUSTERNAME+g" \
                        | sed "s+###NOMAD_CLUSTER###+$NOMAD_CLUSTERNAME+g" \
                        | sed "s|###NOMAD_GOSSIP###|$NOMAD_GOSSIP_KEY|g" \
                        | sed "s+###NOMAD_SERVER_CLUSTER_LIST###+$NOMAD_SERVER_CLUSTERLIST+g" \
                        | sed "s+###NOMAD_CLIENT_CLUSTER_LIST###+$NOMAD_CLIENT_CLUSTERLIST+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-bootstrap.yaml \
                        | sed "s+###SERVER_TOKEN###+$NOMAD_SERVER_TOKEN+g" \
                        | sed "s+###CLIENT_TOKEN###+$NOMAD_CLIENT_TOKEN+g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-bootstrap.yaml \
                        | sed "s+###NOMAD_ACL_TOKEN_BOOTSTRAP###+$NOMAD_ACL_BOOTSTRAP_TOKEN+g" \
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
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-nomad-server-tls.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-consul-server-tls.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-server.yaml \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | sed "s+###CONSUL_ACL_BOOTSTRAP_TOKEN###+$CONSUL_ACL_BOOTSTRAP_TOKEN+g" \
                        | sed "s+###CONSUL_CLUSTER###+$CONSUL_CLUSTERNAME+g" \
                        | sed "s+###CONSUL_CLUSTER_LIST###+$CONSUL_CLUSTERLIST+g" \
                        | sed "s|###CONSUL_ENCRYPT###|$CONSUL_KEYGEN|g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-server.yaml \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | sed "s+###CONSUL_TOKEN###+$NOMAD_SERVER_TOKEN+g" \
                        | sed "s+###CONSUL_CLUSTER###+$CONSUL_CLUSTERNAME+g" \
                        | sed "s+###NOMAD_CLUSTER###+$NOMAD_CLUSTERNAME+g" \
                        | sed "s|###NOMAD_GOSSIP###|$NOMAD_GOSSIP_KEY|g" \
                        | sed "s+###NOMAD_SERVER_CLUSTER_LIST###+$NOMAD_SERVER_CLUSTERLIST+g" \
                        | sed "s+###NOMAD_CLIENT_CLUSTER_LIST###+$NOMAD_CLIENT_CLUSTERLIST+g" \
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
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-nomad-client-tls.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_AUTOGEN_DIR/butane-consul-client-tls.yaml \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-consul-agent.yaml \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | sed "s+###CONSUL_ACL_BOOTSTRAP_TOKEN###+$CONSUL_ACL_BOOTSTRAP_TOKEN+g" \
                        | sed "s+###CONSUL_CLUSTER###+$CONSUL_CLUSTERNAME+g" \
                        | sed "s+###CONSUL_CLUSTER_LIST###+$CONSUL_CLUSTERLIST+g" \
                        | sed "s|###CONSUL_ENCRYPT###|$CONSUL_KEYGEN|g" \
                        | butane)
                - inline: |-
                    $(cat $BUTANE_STATIC_DIR/butane-nomad-agent.yaml \
                        | sed "s+###HOSTNAME###+$vm+g" \
                        | sed "s+###IP_ADDRESS###+$IP_ADDR+g" \
                        | sed "s+###CONSUL_TOKEN###+$NOMAD_SERVER_TOKEN+g" \
                        | sed "s+###CONSUL_CLUSTER###+$CONSUL_CLUSTERNAME+g" \
                        | sed "s+###NOMAD_CLUSTER###+$NOMAD_CLUSTERNAME+g" \
                        | sed "s|###NOMAD_GOSSIP###|$NOMAD_GOSSIP_KEY|g" \
                        | sed "s+###NOMAD_SERVER_CLUSTER_LIST###+$NOMAD_SERVER_CLUSTERLIST+g" \
                        | sed "s+###NOMAD_CLIENT_CLUSTER_LIST###+$NOMAD_CLIENT_CLUSTERLIST+g" \
                        | butane)
EOF
    fi

    # Generate ignition file from compiled butane files
    butane --pretty $BUTANE_GENERATED_DIR/butane-$vm.yaml > $IGNITION_DIR/$vm.ign

    # #Remove unused butane generated file
    rm -f $BUTANE_GENERATED_DIR/butane-$vm.yaml
done