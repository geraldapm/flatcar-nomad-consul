# flatcar-nomad-consul

Automated provisioning of multi-cluster **HashiCorp Nomad** and **Consul** nodes on **Flatcar Container Linux** using **Butane**, **Ignition**, and **KVM/libvirt**.

## Overview

This project provides shell scripts and Butane configuration templates to generate per-node Ignition configs and deploy one or more Nomad and Consul clusters on local KVM virtual machines:

- **Multi-cluster inventory support** via `hostlist/<clustername>.sh` (pre-configured with `apel` on `192.168.104.0/24` and `jeruk` on `192.168.105.0/24`, plus `hostlist.sh.example`)
- **Nomad & Consul Flatcar system extensions (`sysext`)** installed on all nodes (`nomad-2.1.1-x86-64.raw` and `consul-2.1.1-x86-64.raw` from `extensions.flatcar.org`), with `nomad.service` and `consul.service` enabled on boot
- **Automated TLS, gossip encryption, and ACL bootstrap** for both Consul and Nomad (`consul tls` / `nomad tls` CA & server certificates, gossip encryption keys, mTLS, and pre-seeded Consul ACL policies/tokens for Nomad)
- **High-Availability Virtual IP (VIP) with Keepalived** installed as a Flatcar `sysext` (`keepalived-v2.3.1-x86-64.raw`) on manager nodes using VRRP, providing a per-cluster Floating IP (`<subnet-prefix>.99` by default)
- **Declarative OS & networking configuration** using Butane/Ignition (static networking with `systemd-networkd`, `consul` system user/group, `.consul` DNS forwarding via `systemd-resolved` and Docker, CNI + `consul-cni` plugins, bridge sysctls, SSH keys, `/opt/bin` in `PATH`, and automatic OS & sysext updates via `systemd-sysupdate.timer`)

```mermaid
flowchart TB
    Host["Host CLI (export-auth-cluster.sh, nomad, consul)"] -->|"mTLS :4646 / :8501"| Mgr1["Primary Manager (.101) — Keepalived VIP (.99), Consul & Nomad Server, ACL Bootstrap"]
    Mgr1 <-->|"Raft / Serf / Gossip + TLS"| Mgr2["Managers (.102–.103) — Keepalived, Consul & Nomad Server"]
    Mgr1 <-->|"Consul & Nomad Client Join"| Workers["Workers (.104–.105) — Consul Agent, Nomad Client, Docker, CNI"]
    Mgr2 <-->|"Consul & Nomad Client Join"| Workers
```

## Project Structure

```text
.
├── butane-config/
│   ├── butane-common.yaml            # Common OS config (users, hostname, static network, sysupdate)
│   ├── butane-keepalived.yaml        # Keepalived sysext, VRRP config, and sysupdate drop-in (managers)
│   ├── butane-nomad-installer.yaml   # Nomad sysext (2.1.1), service link, and sysupdate drop-in
│   ├── butane-nomad-server.yaml      # Nomad server + client config, mTLS, and Consul integration
│   ├── butane-nomad-agent.yaml       # Nomad client (worker) config, mTLS, and Consul integration
│   ├── butane-nomad-bootstrap.yaml   # Systemd unit to bootstrap Nomad ACLs deterministically
│   ├── butane-consul-installer.yaml  # Consul sysext (2.1.1), service link, and sysupdate drop-in
│   ├── butane-consul-server.yaml     # Consul server config, gossip encryption, ACLs, and TLS
│   ├── butane-consul-agent.yaml      # Consul agent (worker) config, gossip encryption, ACLs, and TLS
│   └── butane-consul-bootstrap.yaml  # Systemd unit to pre-seed Nomad ACL policies/tokens in Consul
├── hostlist/
│   ├── apel.sh                       # Cluster "apel" inventory (virbr4, 192.168.104.0/24)
│   ├── jeruk.sh                      # Cluster "jeruk" inventory (virbr5, 192.168.105.0/24)
│   └── hostlist.sh.example           # Example template — copy to hostlist/<clustername>.sh for a new environment
├── scripts/
│   ├── ssh-generator.sh              # Generates Butane config to inject ~/.ssh/id_rsa(.pub) for root
│   ├── hosts-generator.sh            # Generates Butane /etc/hosts snippet from hostlist.sh
│   ├── consul-cert-generator.sh      # Generates Consul CA & server TLS certs into certs/ and butane-autogen/
│   └── nomad-cert-generator.sh       # Generates Nomad CA & server TLS certs into certs/ and butane-autogen/
├── example-jobs/
│   ├── count-dashboard.nomad         # Consul Connect service mesh demo with transparent proxy
│   ├── hashicups.nomad               # Single-group HashiCups stack using Nomad runtime env vars
│   └── hashicups_consul.nomad        # Multi-group HashiCups stack using Consul service discovery
├── provision-cluster.sh              # Generates Ignition configs and provisions VMs for <clustername>
├── export-auth-cluster.sh            # Exports Consul & Nomad TLS/ACL env vars for <clustername>
├── start-cluster.sh                  # Starts existing VMs for <clustername>
├── stop-cluster.sh                   # Stops VMs for <clustername>
├── cleanup-cluster.sh                # Destroys VMs and cleans up artifacts for <clustername>
├── generate-ignition.sh              # Compiles and merges Butane configs into ignition/<vm>.ign
├── reset-ignition.sh                 # Cleans up generated Ignition and Butane artifacts
├── start-vm.sh                       # Provisions QCOW2 disks & VMs via virt-install, or starts VMs
└── stop-vm.sh                        # Powers off VMs, strips fwcfg Ignition entry, or destroys VMs
```

## Prerequisites

- **Linux host with KVM/QEMU and libvirt** installed (`qemu-img`, `virt-install`, `virsh`, `virt-xml`) and configured libvirt bridge networks (e.g., `virbr4`, `virbr5`).
- **Butane** binary available in `$PATH` or in the project root directory. Download it from [coreos/butane releases](https://github.com/coreos/butane/releases):

  ```bash
  wget -c https://github.com/coreos/butane/releases/download/v0.25.1/butane-x86_64-unknown-linux-gnu -O butane
  chmod +x butane
  ```

- **Consul Binary installed on host** it is required to install consul binary to generate SSL cert and managing the cluster. Below are the installation procedure:

  ```bash
  CONSUL_VERSION="2.1.1"
  curl -LO "https://releases.hashicorp.com/consul/${CONSUL_VERSION}/consul_${CONSUL_VERSION}_linux_amd64.zip"
  unzip "consul_${CONSUL_VERSION}_linux_amd64.zip"
  sudo chmod +x consul
  sudo mv consul /usr/local/bin/
  rm -rf consul_${CONSUL_VERSION}_linux_amd64.zip LICENSE.txt consul
  ```

- **Nomad Binary installed on host** it is required to install nomad binary to generate SSL cert and managing the cluster. Below are the installation procedure:

  ```bash
  NOMAD_VERSION="2.1.1"
  curl -LO "https://releases.hashicorp.com/nomad/${NOMAD_VERSION}/nomad_${NOMAD_VERSION}_linux_amd64.zip"
  unzip "nomad_${NOMAD_VERSION}_linux_amd64.zip"
  sudo chmod +x nomad
  sudo mv nomad /usr/local/bin/
  rm -rf nomad_${NOMAD_VERSION}_linux_amd64.zip LICENSE.txt nomad
  ```

- **`uuidgen` utility** (from `util-linux`, used by `generate-ignition.sh` to generate Consul and Nomad ACL tokens).
- **SSH RSA key pair** at `~/.ssh/id_rsa` and `~/.ssh/id_rsa.pub` (used by `scripts/ssh-generator.sh` to configure passwordless SSH between nodes and from the host). If you do not have one yet:

  ```bash
  ssh-keygen -t rsa -b 4096
  ```

- **Allocatable static IP addresses** on your KVM bridge subnets for each VM.
- **Internet connection** on the host (to download the Flatcar QEMU UEFI image) and outbound internet access from the VMs on first boot (so Ignition can fetch the Keepalived, Nomad, and Consul sysext images and `systemd-sysupdate` configs from `extensions.flatcar.org`).

## Default Cluster Topology & VM Specs

Cluster inventories are defined under [`hostlist/`](./hostlist/), and VM specs are configured in [`start-vm.sh`](./start-vm.sh) (`2` vCPU, `4096` MB RAM, `20G` thin-provisioned QCOW2 disk, bridge from `IP_NETWORK_IFACE` defaulting to `virbr0`, guest interface `eth0`):

### Cluster `apel` ([`hostlist/apel.sh`](./hostlist/apel.sh))

- **Subnet:** `192.168.104.0/24` | **Gateway / DNS:** `192.168.104.1` | **Floating IP:** `192.168.104.99` | **Bridge:** `virbr4`

| Hostname | IP Address | Role | Keepalived Priority | Installed Extensions |
| :--- | :--- | :--- | :--- | :--- |
| `gpmapelmgr1` | `192.168.104.101` | Primary Manager | `200` | Keepalived, Nomad, Consul |
| `gpmapelmgr2` | `192.168.104.102` | Manager | `100` | Keepalived, Nomad, Consul |
| `gpmapelmgr3` | `192.168.104.103` | Manager | `100` | Keepalived, Nomad, Consul |
| `gpmapelworker1` | `192.168.105.104` | Worker | — | Nomad, Consul |
| `gpmapelworker2` | `192.168.105.105` | Worker | — | Nomad, Consul |

### Cluster `jeruk` ([`hostlist/jeruk.sh`](./hostlist/jeruk.sh))

- **Subnet:** `192.168.105.0/24` | **Gateway / DNS:** `192.168.105.1` | **Floating IP:** `192.168.105.99` | **Bridge:** `virbr5`

| Hostname | IP Address | Role | Keepalived Priority | Installed Extensions |
| :--- | :--- | :--- | :--- | :--- |
| `gpmjerukmgr1` | `192.168.105.101` | Primary Manager | `200` | Keepalived, Nomad, Consul |
| `gpmjerukmgr2` | `192.168.105.102` | Manager | `100` | Keepalived, Nomad, Consul |
| `gpmjerukmgr3` | `192.168.105.103` | Manager | `100` | Keepalived, Nomad, Consul |
| `gpmjerukworker1` | `192.168.105.104` | Worker | — | Nomad, Consul |
| `gpmjerukworker2` | `192.168.105.105` | Worker | — | Nomad, Consul |

> **Note on node role detection:** `generate-ignition.sh` assigns roles based on hostname and IP:
> - The node with IP `<subnet-prefix>.101` receives Keepalived with VRRP priority `200`, plus Nomad and Consul.
> - Other hostnames containing `mgr` receive Keepalived with VRRP priority `100`, plus Nomad and Consul.
> - All other hostnames (workers, as shown in [`hostlist/hostlist.sh.example`](./hostlist/hostlist.sh.example)) receive Nomad and Consul without Keepalived.

## How It Works

1. **Ignition & TLS Generation (`generate-ignition.sh`):**
   - Reads the inventory from `$HOSTLIST` (default: `./hostlist/hostlist.sh`) and uses `$CLUSTERNAME` (default: `dc1`) as the Consul/Nomad datacenter name.
   - When `--init` is supplied, runs [`scripts/hosts-generator.sh`](./scripts/hosts-generator.sh), [`scripts/ssh-generator.sh`](./scripts/ssh-generator.sh), [`scripts/consul-cert-generator.sh`](./scripts/consul-cert-generator.sh), and [`scripts/nomad-cert-generator.sh`](./scripts/nomad-cert-generator.sh) to generate SSH keys and separate server/client TLS certificates for Consul (`butane-autogen/butane-consul-server-tls.yaml`, `butane-autogen/butane-consul-client-tls.yaml`) and Nomad (`butane-autogen/butane-nomad-server-tls.yaml`, `butane-autogen/butane-nomad-client-tls.yaml`) under `certs/` with SANs for manager and worker hostnames and IPs.
   - Generates cluster-wide gossip encryption keys (`consul keygen`, `nomad operator gossip keyring generate`) and ACL tokens (`CONSUL_ACL_BOOTSTRAP_TOKEN`, `NOMAD_ACL_BOOTSTRAP_TOKEN`, `NOMAD_SERVER_TOKEN`, `NOMAD_CLIENT_TOKEN`), saving the Consul and Nomad bootstrap tokens to `certs/<cluster>-consul-bootstrap-token.txt` and `certs/<cluster>-nomad-bootstrap-token.txt` and printing the tokens to stdout.
   - Merges the base OS, SSH, installer, TLS, and role-specific Butane configs into `ignition/<vm>.ign`:
     - **Primary manager (`<subnet-prefix>.101`):** Keepalived (`200`), `butane-consul-server.yaml`, `butane-nomad-server.yaml`, `butane-consul-bootstrap.yaml`, and `butane-nomad-bootstrap.yaml`.
     - **Secondary managers (`mgr` in hostname):** Keepalived (`100`), `butane-consul-server.yaml`, and `butane-nomad-server.yaml`.
     - **Workers (other hostnames):** `butane-consul-agent.yaml` and `butane-nomad-agent.yaml` (no Keepalived).
2. **VM Provisioning (`start-vm.sh --provision`):** Creates a 20 GB copy-on-write QCOW2 overlay disk for each VM backed by `images/flatcar_production_qemu_uefi_image.img` and boots it with `virt-install`, passing the Ignition file via QEMU `fw_cfg` (`opt/com.coreos/config`). A 10-second delay is inserted between VM launches so the primary manager boots first.
3. **Keepalived VIP Setup (Managers):** Each manager downloads the Flatcar Keepalived sysext (`keepalived-v2.3.1-x86-64.raw`) from `extensions.flatcar.org`, symlinks it to `/etc/extensions/keepalived.raw`, configures `/etc/keepalived/keepalived.conf` for VRRP instance `VI_1` with `IP_FLOATING`, and registers a `systemd-sysupdate.service` drop-in. Because `.101` has the highest priority (`200`), it claims the Floating IP on boot and fails over to another manager (`100`) if unavailable.
4. **Nomad, Consul, DNS & CNI Installation:** Every node downloads `nomad-2.1.1-x86-64.raw` and `consul-2.1.1-x86-64.raw` from `extensions.flatcar.org`, enables `nomad.service` and `consul.service`, configures `systemd-resolved` (`127.0.0.1:8600` for `~consul`, stub listener on `172.17.0.1`) and Docker DNS (`/etc/docker/daemon.json`), applies bridge sysctls (`/etc/sysctl.d/bridge.conf`), installs CNI plugins (`v1.10.0`) + `consul-cni` (`2.1.1`) into `/opt/cni/bin` via `install-cni-plugins.service`, and configures `systemd-sysupdate.service` drop-ins to keep both extensions updated automatically.
5. **TLS, Gossip Encryption & ACL Bootstrap:**
   - Consul TLS certificates are installed in `/etc/consul.d/tls/` (owned by `consul:consul`) with `verify_incoming`, `verify_outgoing`, `verify_server_hostname`, and `auto_encrypt` enabled, alongside ACLs (`default_policy = "deny"`).
   - Nomad mTLS certificates are installed in `/etc/nomad.d/tls/` with `http = true`, `rpc = true`, `verify_server_hostname = true`, and `verify_https_client = true`, and Nomad connects to Consul over HTTPS (`127.0.0.1:8501`).
   - On the primary manager, `consul-nomad-acl-bootstrap.service` runs `/opt/bin/bootstrap-consul-nomad-acl.sh` once Consul ACLs are ready to pre-seed the `nomad-server`, `nomad-client`, and `dns-read` (anonymous DNS read) Consul ACL policies and tokens, then removes the script.
   - Also on the primary manager, `nomad-acl-bootstrap.service` waits for Nomad Raft quorum via `/v1/status/leader` and runs `nomad acl bootstrap /etc/nomad.d/bootstrap.token` to deterministically initialize Nomad ACLs, then removes the token file.

## Configuration

Before provisioning, customize the environment as needed:

- **Create a New Cluster Environment ([`hostlist/hostlist.sh.example`](./hostlist/hostlist.sh.example)):** [`hostlist/hostlist.sh.example`](./hostlist/hostlist.sh.example) is the example cluster configuration. Copy it to `hostlist/<clustername>.sh` to define a new environment:

  ```bash
  cp hostlist/hostlist.sh.example hostlist/<clustername>.sh
  ```

  Then edit `hostlist/<clustername>.sh` to set `IP_NETWORK_IFACE`, `IP_SUBNET`, `IP_GATEWAY`, `IP_FLOATING`, and the `hostlist` node entries (ensure manager hostnames include `mgr`).
- **Guest Interface ([`generate-ignition.sh`](./generate-ignition.sh)):** Update `INTERFACE_NAME` (default: `eth0`) if your Flatcar VMs use a different network interface name.
- **VM Resources & Bridge ([`start-vm.sh`](./start-vm.sh)):** Adjust `VCPU`, `MEMORY_MB`, `NETWORK_IFACE` (reads `IP_NETWORK_IFACE` from the cluster hostlist, defaulting to `virbr0`), or disk size (`20G`).
- **Keepalived ([`butane-config/butane-keepalived.yaml`](./butane-config/butane-keepalived.yaml)):** Change the default VRRP `auth_pass` (`keepalivedpassword`), `virtual_router_id` (`51`), or Keepalived sysext version (`v2.3.1`) as needed.
- **Nomad & Consul Versions ([`butane-config/butane-nomad-installer.yaml`](./butane-config/butane-nomad-installer.yaml), [`butane-config/butane-consul-installer.yaml`](./butane-config/butane-consul-installer.yaml)):** Update the sysext image version (default: `2.1.1`) if needed.
- **User Passwords ([`butane-config/butane-common.yaml`](./butane-config/butane-common.yaml)):** Replace the default `password_hash` values for the `root` and `swarm` users. Generate a new SHA-512 hash with:

  ```bash
  openssl passwd -6 -salt "yoursalt"
  ```

## Usage

### 1. Download the Flatcar Linux Image

Download the latest stable Flatcar QEMU UEFI image into the `images/` directory:

```bash
mkdir -p images
wget -c https://stable.release.flatcar-linux.net/amd64-usr/current/flatcar_production_qemu_uefi_image.img -O images/flatcar_production_qemu_uefi_image.img
```

### 2. Create a Cluster Inventory (Optional)

To create a new cluster environment, copy [`hostlist/hostlist.sh.example`](./hostlist/hostlist.sh.example) to `hostlist/<clustername>.sh` and customize its subnet, bridge, floating IP, and node list:

```bash
cp hostlist/hostlist.sh.example hostlist/mycluster.sh
```

You can also use the pre-configured [`apel`](./hostlist/apel.sh) or [`jeruk`](./hostlist/jeruk.sh) inventories directly.

### 3. Provision a Cluster

Use [`provision-cluster.sh`](./provision-cluster.sh) with a cluster name matching `hostlist/<clustername>.sh` (for example, `mycluster`, `apel`, or `jeruk`). This generates the Ignition configs (`generate-ignition.sh --init`) and provisions all VMs (`start-vm.sh --provision`):

```bash
bash provision-cluster.sh mycluster
```

Or provision the pre-configured clusters:

```bash
bash provision-cluster.sh apel
bash provision-cluster.sh jeruk
```

> **Note:** `start-vm.sh` truncates `$HOME/.ssh/known_hosts` at the end of each run to avoid SSH host key mismatch errors when VMs are re-provisioned. Back up `~/.ssh/known_hosts` beforehand if you store other host keys there.

Alternatively, you can run the steps manually with `HOSTLIST` and `CLUSTERNAME` exported:

```bash
export HOSTLIST="./hostlist/apel.sh"
export CLUSTERNAME="apel"
bash generate-ignition.sh --init
bash start-vm.sh --provision
```

> **Tip:** Save the `Consul Bootstrap token`, `Nomad Server token`, and `Nomad Client token` printed by `generate-ignition.sh` if you need to authenticate CLI or UI requests later.

### 4. Export CLI Authentication & Verify the Cluster

Use [`export-auth-cluster.sh`](./export-auth-cluster.sh) (sourced into your current shell) to derive the primary manager IP (`<subnet-prefix>.101`) from `hostlist/<clustername>.sh` and export the Consul and Nomad TLS/ACL environment variables (`CONSUL_HTTP_ADDR`, `CONSUL_CACERT`, `CONSUL_CLIENT_CERT`, `CONSUL_CLIENT_KEY`, `CONSUL_HTTP_TOKEN`, `NOMAD_ADDR`, `NOMAD_CACERT`, `NOMAD_CLIENT_CERT`, `NOMAD_CLIENT_KEY`, `NOMAD_TOKEN`) using the certificates and bootstrap tokens saved under `certs/`:

```bash
source export-auth-cluster.sh apel
```

Sourcing the script automatically verifies connectivity by running `consul acl token list` and `nomad acl token self`, after which you can run `consul` and `nomad` CLI commands directly from your host:

```bash
consul members
nomad server members
nomad node status
```

You can also SSH into a manager node (or the cluster Floating IP) to check services and logs:

```bash
ssh root@192.168.104.99 "systemctl status nomad consul keepalived"
ssh root@192.168.104.101 "nomad version && consul version"
ssh root@192.168.104.101 "ip addr show eth0"
```

Inspect service and ACL bootstrap logs on any node with:

```bash
journalctl -u nomad.service
journalctl -u consul.service
journalctl -u consul-nomad-acl-bootstrap.service   # On primary manager (.101)
journalctl -u nomad-acl-bootstrap.service          # On primary manager (.101)
journalctl -u keepalived.service                   # On manager nodes
```

## Example Jobs

The [`example-jobs/`](./example-jobs/) directory provides three Nomad job specifications demonstrating different networking and service-discovery patterns on the cluster. Make sure you have sourced [`export-auth-cluster.sh`](./export-auth-cluster.sh) before submitting jobs:

```bash
source export-auth-cluster.sh apel
```

### 1. Count Dashboard ([`example-jobs/count-dashboard.nomad`](./example-jobs/count-dashboard.nomad))

Demonstrates **Consul Connect Service Mesh** with CNI bridge networking (`mode = "bridge"`) and **transparent proxy**:

- **`api` group (`count-api`):** Runs `hashicorpdev/counter-api:v3` on port `9001` with an HTTP `/health` check exposed through the Connect sidecar.
- **`dashboard` group (`count-dashboard`):** Runs `hashicorpdev/counter-dashboard:v3` on static port `9002` and reaches the backend via `http://count-api.virtual.consul` without hardcoding IPs or ports.

```mermaid
flowchart LR
    User["Browser (:9002)"] --> Dash["count-dashboard (:9002)"]
    Dash -->|"http://count-api.virtual.consul"| DashProxy["Envoy Sidecar (Transparent Proxy)"]
    DashProxy -->|"mTLS (Consul Connect)"| ApiProxy["Envoy Sidecar (count-api)"]
    ApiProxy --> Api["count-api (:9001)"]
```

Run the job:

```bash
nomad job run example-jobs/count-dashboard.nomad
```

### 2. HashiCups — Single-Group Co-located ([`example-jobs/hashicups.nomad`](./example-jobs/hashicups.nomad))

Runs the full 6-tier **HashiCups** demo application (`db`, `product-api`, `payments-api`, `public-api`, `frontend`, `nginx`) inside a single Nomad task group (`group "hashicups"`):

- All tasks are co-located on the same node and discover each other via Nomad allocation environment variables (`NOMAD_IP_*`, `NOMAD_PORT_*`, `NOMAD_ADDR_*`).
- `nginx` (port `80`) proxies `/` to `frontend` (`3000`) and `/api` to `public-api` (`8081`).

Run the job:

```bash
nomad job run example-jobs/hashicups.nomad
```

### 3. HashiCups — Multi-Group with Consul Service Discovery ([`example-jobs/hashicups_consul.nomad`](./example-jobs/hashicups_consul.nomad))

Splits each HashiCups tier into its own independent Nomad task group (`hashicups-db`, `hashicups-product-api`, `hashicups-payments-api`, `hashicups-public-api`, `hashicups-frontend`, `hashicups-nginx`) so Nomad can schedule them across multiple worker nodes and wire them together via **Consul (`provider = "consul"`)**:

- Each task registers a Consul service (`hashicups-product-db`, `hashicups-product-api`, `hashicups-payments-api`, `hashicups-public-api`, `hashicups-frontend`, `hashicups-nginx`) with TCP health checks.
- `product-api` renders `local/db.env` using a Nomad `template` querying `service "hashicups-product-db"` in Consul.
- `nginx` dynamically renders `local/default.conf` upstreams for `hashicups-frontend` and `hashicups-public-api` via Consul service templates.

```mermaid
flowchart LR
    Client["Client (:80)"] --> Nginx["hashicups-nginx (:80)"]
    Nginx -->|"Consul template: hashicups-frontend"| FE["hashicups-frontend (:3000)"]
    Nginx -->|"Consul template: hashicups-public-api"| PubAPI["hashicups-public-api (:8081)"]
    PubAPI --> ProdAPI["hashicups-product-api (:9090)"]
    PubAPI --> PayAPI["hashicups-payments-api (:8080)"]
    ProdAPI -->|"Consul template: hashicups-product-db"| DB["hashicups-product-db (:5432)"]
    Consul[("Consul Service Catalog")] -.->|"Service Discovery"| Nginx
    Consul -.->|"Service Discovery"| ProdAPI
```

Run the job:

```bash
nomad job run example-jobs/hashicups_consul.nomad
```

## Managing VMs & Cleanup

- **Clean up an entire cluster** (destroys VMs, disks, and generated Ignition/Butane files for `<clustername>`):

  ```bash
  bash cleanup-cluster.sh apel
  ```

- **Start existing VMs for a cluster:**

  ```bash
  bash start-cluster.sh apel
  ```

- **Stop VMs for a cluster** (or run `stop-vm.sh` directly, which powers off VMs and removes the Ignition `fwcfg` sysinfo entry so Ignition does not re-run on subsequent starts):

  ```bash
  bash stop-cluster.sh apel
  # or:
  HOSTLIST="./hostlist/apel.sh" bash stop-vm.sh
  ```

- **Reset generated Ignition files:**

  ```bash
  HOSTLIST="./hostlist/apel.sh" bash reset-ignition.sh            # Removes ignition/<vm>.ign files only
  HOSTLIST="./hostlist/apel.sh" bash reset-ignition.sh --destroy  # Also deletes butane-autogen/, butane-generated/, ignition/, certs/, rootca/
  ```

- **Destroy all VMs and their disk storage:**

  ```bash
  HOSTLIST="./hostlist/apel.sh" bash stop-vm.sh --destroy
  ```

## License

This project is licensed under the GNU General Public License v3.0 — see the [LICENSE](./LICENSE) file for details.
