#!/bin/bash
set -e

mkdir -p butane-autogen certs
server_output_yaml="butane-autogen/butane-consul-server-tls.yaml"
client_output_yaml="butane-autogen/butane-consul-client-tls.yaml"
indent="          "

CONSUL_CLUSTERNAME=${CLUSTERNAME:-dc1}
HOSTLIST_FILE="${HOSTLIST:-./hostlist/hostlist.sh}"
source $HOSTLIST_FILE

hostlist_parsed=$(echo "$hostlist" | sed "s/^/${indent}/")

NODE_SERVER_STRING="mgr"
mgr_hostname_list=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "-additional-dnsname "$2".clustername.consul "}' | sed "s/clustername/$CONSUL_CLUSTERNAME/" | tr -d '\n')
mgr_ip_list=$(echo "$hostlist" | grep $NODE_SERVER_STRING | awk '{print "-additional-ipaddress "$1" "}' | tr -d '\n' |  sed 's/,.$//')
client_hostname_list=$(echo "$hostlist" | grep -v $NODE_SERVER_STRING | awk '{print "-additional-dnsname "$2".clustername.consul "}' | sed "s/clustername/$CONSUL_CLUSTERNAME/" | tr -d '\n')
client_ip_list=$(echo "$hostlist" | grep -v $NODE_SERVER_STRING | awk '{print "-additional-ipaddress "$1" "}' | tr -d '\n' |  sed 's/,.$//')

cd certs
rm -rf $CONSUL_CLUSTERNAME-*.pem
consul tls ca create || true
consul tls cert create -server -dc $CONSUL_CLUSTERNAME \
  $mgr_hostname_list $mgr_ip_list -additional-ipaddress $IP_FLOATING || true
consul tls cert create -client -dc $CONSUL_CLUSTERNAME \
  $client_hostname_list $client_ip_list || true
cd -

consul_ca_cert_raw=$(cat certs/consul-agent-ca.pem)
consul_ca_cert=$(echo "$consul_ca_cert_raw" | sed "s/^/${indent}/")
consul_server_cert_raw=$(cat certs/$CONSUL_CLUSTERNAME-server-consul-0.pem)
consul_server_cert=$(echo "$consul_server_cert_raw" | sed "s/^/${indent}/")
consul_server_key_raw=$(cat certs/$CONSUL_CLUSTERNAME-server-consul-0-key.pem)
consul_server_key=$(echo "$consul_server_key_raw" | sed "s/^/${indent}/")
consul_agent_cert_raw=$(cat certs/$CONSUL_CLUSTERNAME-client-consul-0.pem)
consul_agent_cert=$(echo "$consul_agent_cert_raw" | sed "s/^/${indent}/")
consul_agent_key_raw=$(cat certs/$CONSUL_CLUSTERNAME-client-consul-0-key.pem)
consul_agent_key=$(echo "$consul_agent_key_raw" | sed "s/^/${indent}/")


# Write the header to the output YAML file
cat > "$server_output_yaml" <<-EOF
variant: fcos
version: 1.5.0
storage:
  directories:
    - path: /etc/consul.d/tls
      mode: 0755
      user:
        name: consul
      group:
        name: consul
    - path: /var/lib/consul
      mode: 0750
      user:
        name: consul
      group:
        name: consul
  files:
    - path: /etc/consul.d/tls/consul-agent-ca.pem
      mode: 0644
      user:
        name: consul
      group:
        name: consul
      contents:
        inline: |
$consul_ca_cert
    - path: /etc/consul.d/tls/$CONSUL_CLUSTERNAME-server-consul-0.pem
      mode: 0644
      user:
        name: consul
      group:
        name: consul
      contents:
        inline: |
$consul_server_cert
    - path: /etc/consul.d/tls/$CONSUL_CLUSTERNAME-server-consul-0-key.pem
      mode: 0600
      user:
        name: consul
      group:
        name: consul
      contents:
        inline: |
$consul_server_key
EOF

echo "Consul Server Certficates have been generated successfully!"
echo "YAML file '$server_output_yaml' has been successfully overwritten!"


cat > "$client_output_yaml" <<-EOF
variant: fcos
version: 1.5.0
storage:
  directories:
    - path: /etc/consul.d/tls
      mode: 0755
      user:
        name: consul
      group:
        name: consul
    - path: /var/lib/consul
      mode: 0750
      user:
        name: consul
      group:
        name: consul
  files:
    - path: /etc/consul.d/tls/consul-agent-ca.pem
      mode: 0644
      user:
        name: consul
      group:
        name: consul
      contents:
        inline: |
$consul_ca_cert
    - path: /etc/consul.d/tls/$CONSUL_CLUSTERNAME-client-consul-0.pem
      mode: 0644
      user:
        name: consul
      group:
        name: consul
      contents:
        inline: |
$consul_agent_cert
    - path: /etc/consul.d/tls/$CONSUL_CLUSTERNAME-client-consul-0-key.pem
      mode: 0600
      user:
        name: consul
      group:
        name: consul
      contents:
        inline: |
$consul_agent_key
EOF

echo "Consul Client Certficates have been generated successfully!"
echo "YAML file '$client_output_yaml' has been successfully overwritten!"
