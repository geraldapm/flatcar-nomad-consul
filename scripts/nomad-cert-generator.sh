#!/bin/bash
set -e

mkdir -p butane-autogen certs
output_yaml="butane-autogen/butane-nomad-tls.yaml"
indent="          "

NOMAD_CLUSTERNAME=${CLUSTERNAME:-dc1}
HOSTLIST_FILE="${HOSTLIST:-./hostlist/hostlist.sh}"
source $HOSTLIST_FILE

hostlist_parsed=$(echo "$hostlist" | sed "s/^/${indent}/")

NODE_SERVER_STRING="mgr"
mgr_hostname_list=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "-additional-dnsname "$2".global.nomad "}' | tr -d '\n')
mgr_ip_list=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "-additional-ipaddress "$1" "}' | tr -d '\n' |  sed 's/,.$//')

cd certs

nomad tls ca create || true
nomad tls cert create -server \
  $mgr_hostname_list $mgr_ip_list || true
cd -


nomad_ca_cert_raw=$(cat certs/nomad-agent-ca.pem)
nomad_ca_cert=$(echo "$nomad_ca_cert_raw" | sed "s/^/${indent}/")
nomad_agent_cert_raw=$(cat certs/global-server-nomad.pem)
nomad_agent_cert=$(echo "$nomad_agent_cert_raw" | sed "s/^/${indent}/")
nomad_agent_key_raw=$(cat certs/global-server-nomad-key.pem)
nomad_agent_key=$(echo "$nomad_agent_key_raw" | sed "s/^/${indent}/")

# Write the header to the output YAML file
cat > "$output_yaml" <<-EOF
variant: fcos
version: 1.5.0
storage:
  directories:
    - path: /etc/nomad.d/tls
      mode: 0755
    - path: /var/lib/nomad
      mode: 0750
  files:
    - path: /etc/nomad.d/tls/nomad-agent-ca.pem
      mode: 0644
      contents:
        inline: |
$nomad_ca_cert
    - path: /etc/nomad.d/tls/global-server-nomad.pem
      mode: 0644
      contents:
        inline: |
$nomad_agent_cert
    - path: /etc/nomad.d/tls/global-server-nomad-key.pem
      mode: 0600
      contents:
        inline: |
$nomad_agent_key
EOF

echo "Nomad Certficates have been generated successfully!"
echo "YAML file '$output_yaml' has been successfully overwritten!"