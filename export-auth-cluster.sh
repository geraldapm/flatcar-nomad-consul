#!/bin/bash

if [[ "$#" -ne 1 ]]; then
    echo "Usage: $0 <clustername>"
    exit 1
fi

export HOSTLIST="./hostlist/$1.sh"
export CLUSTERNAME="$1"

HOSTLIST_FILE="${HOSTLIST:-./hostlist/hostlist.sh}"

if [[ -f "$HOSTLIST_FILE" ]]; then
    echo "File found: $HOSTLIST_FILE"
    # Add your file processing logic here
else
    echo "Error: File '$HOSTLIST_FILE' not found." >&2
    exit 1
fi

source $HOSTLIST_FILE


IP_RANGE_MANAGER1="$(echo $IP_SUBNET | cut -d. -f1-3).101"

### Export Consul Auth
CONSUL_CLUSTERNAME=${CLUSTERNAME:-dc1}
export CONSUL_HTTP_ADDR="https://$IP_RANGE_MANAGER1:8501"
export CONSUL_CACERT="./certs/consul-agent-ca.pem"
export CONSUL_CLIENT_CERT="./certs/$CONSUL_CLUSTERNAME-server-consul-0.pem"
export CONSUL_CLIENT_KEY="./certs/$CONSUL_CLUSTERNAME-server-consul-0-key.pem"
export CONSUL_HTTP_TOKEN="$(cat ./certs/$CONSUL_CLUSTERNAME-consul-bootstrap-token.txt)"
consul acl token list

### Export Nomad Auth
NOMAD_CLUSTERNAME=${CLUSTERNAME:-dc1}
export NOMAD_ADDR="https://$IP_RANGE_MANAGER1:4646"
export NOMAD_CACERT="./certs/nomad-agent-ca.pem"
export NOMAD_CLIENT_CERT="./certs/global-server-nomad.pem"
export NOMAD_CLIENT_KEY="./certs/global-server-nomad-key.pem"
export NOMAD_TOKEN="$(cat ./certs/$NOMAD_CLUSTERNAME-nomad-bootstrap-token.txt)"
nomad acl token self