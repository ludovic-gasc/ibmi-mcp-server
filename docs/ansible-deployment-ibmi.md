# IBM i MCP Server - Ansible Deployment for IBM i PASE

## Overview

This document provides a complete Ansible deployment solution for the IBM i MCP Server running **natively on IBM i using PASE (Portable Application Solutions Environment)**. The server runs directly on IBM i and accesses local Db2 for i through Mapepire.

## IBM i PASE Environment

### What is PASE?

PASE (Portable Application Solutions Environment) is an integrated runtime environment on IBM i that allows AIX applications to run natively. It provides:

- **AIX Binary Compatibility**: Run AIX applications without modification
- **Native IBM i Integration**: Direct access to Db2 for i and IBM i resources
- **Open Source Ecosystem**: Access to yum/RPM packages via IBM's open source repository
- **Shell Environment**: bash, ssh, and standard UNIX utilities

### Key Characteristics

1. **Package Manager**: Uses `yum` (IBM i Open Source packages)
2. **File System**: IFS (Integrated File System) with case-sensitive paths
3. **User Management**: IBM i user profiles
4. **Service Management**: Uses `service-commander` (not systemd)
5. **Python**: PASE Python from open source packages

## Architecture

```mermaid
graph TB
    A[Ansible Control Node] -->|SSH to PASE| B[IBM i System]
    B --> C[PASE Environment]
    C --> D[Node.js from OSS]
    C --> E[Application in IFS]
    C --> F[Service Commander]
    E --> G[Built Artifacts]
    C --> H[Local Db2 for i]
    H --> I[QSYS2 Services]
    F --> J[Managed Service]
    J --> K[Mapepire Daemon]
```

## Prerequisites

### On IBM i System

1. **SSH Access Configured**
   ```bash
   # Start SSH server
   STRTCPSVR SERVER(*SSHD)
   
   # Verify SSH is running
   NETSTAT *CNN
   ```

2. **IBM i Open Source Packages**
   ```bash
   # Verify yum is installed and working
   yum --version
   
   # If not installed, download bootstrap from:
   # https://public.dhe.ibm.com/software/ibmi/products/pase/rpms/
   ```

3. **Mapepire Server Installed**
   ```bash
   # Install Mapepire
   yum install mapepire-server
   
   # Install Service Commander
   yum install service-commander
   
   # Start Mapepire service
   sc start mapepire
   
   # Verify Mapepire is running
   sc status mapepire
   ```

4. **User Profile with Authorities**
   ```bash
   # User profile should have:
   # - *USE authority to QSYS2 library
   # - Access to IFS directories
   # - Ability to run PASE commands
   ```

### On Ansible Control Node

1. **Ansible 2.9+** installed
2. **SSH key-based authentication** configured
3. **Python 3.6+** on control node

## Deployment Structure

```
ansible/
├── deploy-ibmi.yml              # Main playbook for IBM i
├── inventory/
│   ├── ibmi-production.ini      # Production inventory
│   ├── ibmi-staging.ini         # Staging inventory
│   └── group_vars/
│       ├── ibmi_all.yml         # Common variables
│       ├── ibmi_production.yml  # Production-specific
│       ├── ibmi_staging.yml     # Staging-specific
│       └── vault.yml            # Encrypted credentials
├── roles/
│   ├── ibmi-prerequisites/      # System preparation
│   ├── ibmi-nodejs/             # Node.js installation
│   ├── ibmi-mapepire/           # Mapepire setup
│   ├── ibmi-mcp-server/         # Application deployment
│   └── ibmi-service/            # Service Commander setup
├── templates/
│   ├── env-ibmi.j2              # Environment file
│   └── service-config.j2        # Service Commander config
├── files/
│   └── health-check.sh          # Health check script
└── README.md                    # Deployment guide
```

## File Contents

### 1. Main Playbook: `ansible/deploy-ibmi.yml`

```yaml
---
# ============================================================================
# IBM i MCP Server - Ansible Deployment Playbook for IBM i PASE
# ============================================================================
# This playbook deploys the IBM i MCP Server natively on IBM i using PASE
# 
# Usage:
#   ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml
#   ansible-playbook -i inventory/ibmi-staging.ini deploy-ibmi.yml --tags update
#
# Prerequisites:
#   - SSH access to IBM i system
#   - IBM i Open Source packages (yum) installed
#   - Mapepire server installed and running
#   - User profile with appropriate authorities
# ============================================================================

- name: Deploy IBM i MCP Server on IBM i PASE
  hosts: ibmi_systems
  gather_facts: yes
  
  vars:
    # Application settings
    app_name: ibmi-mcp-server
    app_version: "1.9.1"
    app_user: "{{ ansible_user }}"
    app_home: /opt/ibmi-mcp-server
    app_repo: "https://github.com/IBM/ibmi-mcp-server.git"
    app_branch: main
    
    # IBM i PASE specific paths
    pase_bin: /QOpenSys/pkgs/bin
    pase_lib: /QOpenSys/pkgs/lib
    
    # Node.js settings
    nodejs_package: nodejs20
    
    # Service settings
    service_name: ibmi-mcp-server
    service_port: 3010
    service_host: "0.0.0.0"
    
    # Deployment settings
    deploy_strategy: git
    keep_releases: 3
    
    # Mapepire settings
    mapepire_port: 8076

  pre_tasks:
    - name: Verify IBM i system
      command: uname -s
      register: system_type
      changed_when: false
      failed_when: "'OS400' not in system_type.stdout"

    - name: Display deployment information
      debug:
        msg:
          - "Deploying {{ app_name }} version {{ app_version }}"
          - "Target IBM i: {{ inventory_hostname }}"
          - "PASE Environment: {{ system_type.stdout }}"
          - "Environment: {{ deployment_environment | default('production') }}"

  roles:
    - role: ibmi-prerequisites
      tags: [prepare, always]
    
    - role: ibmi-nodejs
      tags: [nodejs, prepare]
    
    - role: ibmi-mapepire
      tags: [mapepire, prepare]
    
    - role: ibmi-mcp-server
      tags: [deploy, update]
    
    - role: ibmi-service
      tags: [service]

  post_tasks:
    - name: Wait for service to start
      wait_for:
        host: "{{ service_host }}"
        port: "{{ service_port }}"
        delay: 10
        timeout: 120
      tags: [deploy, verify]

    - name: Verify deployment
      uri:
        url: "http://{{ ansible_host }}:{{ service_port }}/health"
        method: GET
        status_code: 200
        timeout: 30
      register: health_check
      retries: 5
      delay: 10
      until: health_check.status == 200
      tags: [deploy, verify]

    - name: Display deployment summary
      debug:
        msg:
          - "✅ Deployment completed successfully on IBM i"
          - "Service: {{ service_name }}"
          - "Status: {{ health_check.json.status | default('unknown') }}"
          - "URL: http://{{ ansible_host }}:{{ service_port }}"
          - "Manage with: sc start/stop/status {{ service_name }}"
      tags: [deploy, verify]
```

### 2. IBM i Production Inventory: `ansible/inventory/ibmi-production.ini`

```ini
# ============================================================================
# IBM i MCP Server - Production Inventory
# ============================================================================

[ibmi_systems]
ibmi-prod ansible_host=ibmi.example.com ansible_user=MCPSERVER

[ibmi_systems:vars]
deployment_environment=production
mcp_log_level=warn
mcp_transport_type=http
node_env=production

# IBM i PASE specific
ansible_python_interpreter=/QOpenSys/pkgs/bin/python3
ansible_shell_type=sh
ansible_shell_executable=/QOpenSys/pkgs/bin/bash

# SSH Configuration
ansible_ssh_private_key_file=~/.ssh/id_rsa
ansible_port=22

# Deployment settings
deploy_strategy=git
app_branch=main
```

### 3. Common Variables: `ansible/inventory/group_vars/ibmi_all.yml`

```yaml
---
# ============================================================================
# Common Variables - IBM i PASE Environment
# ============================================================================

# Application Configuration
app_name: ibmi-mcp-server
app_version: "1.9.1"
app_home: /opt/ibmi-mcp-server
app_repo: "https://github.com/IBM/ibmi-mcp-server.git"

# IBM i PASE Paths
pase_root: /QOpenSys/pkgs
pase_bin: "{{ pase_root }}/bin"
pase_lib: "{{ pase_root }}/lib"

# Node.js Configuration
nodejs_package: nodejs20
npm_bin: "{{ pase_bin }}/npm"
node_bin: "{{ pase_bin }}/node"

# Service Configuration
service_name: ibmi-mcp-server
service_port: 3010
service_host: "0.0.0.0"

# Build Configuration
build_timeout: 900
npm_install_args: "--production=false"

# Logging Configuration
logs_dir: "{{ app_home }}/logs"
log_rotation_days: 30

# Backup Configuration
backup_enabled: true
backup_dir: /QOpenSys/var/backups/ibmi-mcp-server
backup_retention_days: 7

# Mapepire Configuration
mapepire_port: 8076
db2i_local: true
db2i_host: localhost
```

### 4. Production Variables: `ansible/inventory/group_vars/ibmi_production.yml`

```yaml
---
# ============================================================================
# Production Environment Variables
# ============================================================================

deployment_environment: production
node_env: production

# MCP Server Configuration
mcp_transport_type: http
mcp_log_level: warn
mcp_session_mode: auto
mcp_http_port: 3010
mcp_http_host: "0.0.0.0"

# Authentication (use vault for credentials)
mcp_auth_mode: ibmi
ibmi_http_auth_enabled: true
ibmi_auth_allow_http: false
ibmi_auth_token_expiry_seconds: 3600

# IBM i Database Connection (local)
db2i_host: localhost
db2i_user: "{{ vault_db2i_user }}"
db2i_pass: "{{ vault_db2i_pass }}"
db2i_port: 8076
db2i_ignore_unauthorized: false

# Tool Configuration
tools_yaml_path: "{{ app_home }}/current/tools"
selected_toolsets: "performance,sys-admin"
yaml_auto_reload: false

# OpenTelemetry Configuration
otel_enabled: true
otel_service_name: "{{ app_name }}-production"
```

### 5. Prerequisites Role: `ansible/roles/ibmi-prerequisites/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i Prerequisites - System Preparation
# ============================================================================

- name: Verify IBM i Open Source is installed
  command: "{{ pase_bin }}/yum --version"
  register: yum_check
  changed_when: false
  failed_when: yum_check.rc != 0

- name: Update yum package cache
  command: "{{ pase_bin }}/yum makecache"
  changed_when: false

- name: Install required PASE packages
  command: "{{ pase_bin }}/yum install -y {{ item }}"
  loop:
    - git
    - curl
    - wget
    - bash
    - coreutils-gnu
    - findutils
    - grep
    - sed
    - tar
    - gzip
    - openssl
    - ca-certificates-mozilla
    - service-commander
  register: package_install
  changed_when: "'Nothing to do' not in package_install.stdout"

- name: Create application directories in IFS
  file:
    path: "{{ item }}"
    state: directory
    mode: "0755"
  loop:
    - "{{ app_home }}"
    - "{{ app_home }}/releases"
    - "{{ app_home }}/shared"
    - "{{ app_home }}/shared/logs"
    - "{{ app_home }}/shared/secrets"
    - "{{ logs_dir }}"
    - "{{ backup_dir }}"

- name: Configure PATH for user
  lineinfile:
    path: "~/.profile"
    line: "export PATH={{ pase_bin }}:$PATH"
    create: yes

- name: Configure NODE_PATH
  lineinfile:
    path: "~/.profile"
    line: "export NODE_PATH={{ pase_lib }}/node_modules"
    create: yes
```

### 6. Node.js Role: `ansible/roles/ibmi-nodejs/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i Node.js Role - Install Node.js from IBM i OSS
# ============================================================================

- name: Check if Node.js is already installed
  command: "{{ pase_bin }}/node --version"
  register: node_check
  changed_when: false
  failed_when: false

- name: Install Node.js from IBM i OSS
  command: "{{ pase_bin }}/yum install -y {{ nodejs_package }}"
  when: node_check.rc != 0

- name: Verify Node.js installation
  command: "{{ pase_bin }}/node --version"
  register: node_version
  changed_when: false

- name: Display Node.js version
  debug:
    msg: "Node.js version: {{ node_version.stdout }}"

- name: Verify npm installation
  command: "{{ pase_bin }}/npm --version"
  register: npm_version
  changed_when: false

- name: Display npm version
  debug:
    msg: "npm version: {{ npm_version.stdout }}"
```

### 7. Mapepire Role: `ansible/roles/ibmi-mapepire/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i Mapepire Role - Ensure Mapepire is installed and running
# ============================================================================

- name: Check if Mapepire is installed
  command: "{{ pase_bin }}/yum list installed mapepire-server"
  register: mapepire_check
  changed_when: false
  failed_when: false

- name: Install Mapepire server
  command: "{{ pase_bin }}/yum install -y mapepire-server"
  when: mapepire_check.rc != 0

- name: Check if Service Commander is installed
  command: "{{ pase_bin }}/yum list installed service-commander"
  register: sc_check
  changed_when: false
  failed_when: false

- name: Install Service Commander
  command: "{{ pase_bin }}/yum install -y service-commander"
  when: sc_check.rc != 0

- name: Check Mapepire service status
  command: "{{ pase_bin }}/sc status mapepire"
  register: mapepire_status
  changed_when: false
  failed_when: false

- name: Start Mapepire service
  command: "{{ pase_bin }}/sc start mapepire"
  when: "'running' not in mapepire_status.stdout"

- name: Verify Mapepire is running
  command: "{{ pase_bin }}/sc status mapepire"
  register: mapepire_verify
  changed_when: false
  failed_when: "'running' not in mapepire_verify.stdout"

- name: Display Mapepire status
  debug:
    msg: "Mapepire service is running on port {{ mapepire_port }}"
```

### 8. Application Role: `ansible/roles/ibmi-mcp-server/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i MCP Server Role - Application Deployment
# ============================================================================

- name: Include deployment tasks
  include_tasks: deploy.yml

- name: Include build tasks
  include_tasks: build.yml

- name: Include configuration tasks
  include_tasks: configure.yml

- name: Include backup tasks
  include_tasks: backup.yml
  when: backup_enabled
```

### 9. Deployment Tasks: `ansible/roles/ibmi-mcp-server/tasks/deploy.yml`

```yaml
---
# ============================================================================
# Git Deployment for IBM i
# ============================================================================

- name: Generate release timestamp
  set_fact:
    release_timestamp: "{{ ansible_date_time.epoch }}"
    release_path: "{{ app_home }}/releases/{{ ansible_date_time.epoch }}"

- name: Clone repository
  git:
    repo: "{{ app_repo }}"
    dest: "{{ release_path }}"
    version: "{{ app_branch }}"
    force: yes
    depth: 1
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
    GIT_SSL_NO_VERIFY: "true"

- name: Create symlink to current release
  file:
    src: "{{ release_path }}"
    dest: "{{ app_home }}/current"
    state: link

- name: Link shared directories
  file:
    src: "{{ app_home }}/shared/{{ item }}"
    dest: "{{ release_path }}/server/{{ item }}"
    state: link
  loop:
    - logs
    - secrets

- name: Remove old releases
  shell: |
    cd {{ app_home }}/releases
    ls -t | tail -n +{{ keep_releases + 1 }} | xargs -r rm -rf
  args:
    executable: "{{ pase_bin }}/bash"
  when: keep_releases is defined
```

### 10. Build Tasks: `ansible/roles/ibmi-mcp-server/tasks/build.yml`

```yaml
---
# ============================================================================
# Build Application on IBM i
# ============================================================================

- name: Clean npm cache
  command: "{{ npm_bin }} cache clean --force"
  args:
    chdir: "{{ app_home }}/current/server"
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
  ignore_errors: yes

- name: Install npm dependencies
  command: "{{ npm_bin }} install {{ npm_install_args }}"
  args:
    chdir: "{{ app_home }}/current/server"
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
    NODE_ENV: "{{ node_env }}"
  async: "{{ build_timeout }}"
  poll: 10

- name: Build TypeScript application
  command: "{{ npm_bin }} run build"
  args:
    chdir: "{{ app_home }}/current/server"
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
    NODE_ENV: "{{ node_env }}"
  async: "{{ build_timeout }}"
  poll: 10

- name: Verify build output
  stat:
    path: "{{ app_home }}/current/server/dist/index.js"
  register: build_output

- name: Fail if build output not found
  fail:
    msg: "Build failed - dist/index.js not found"
  when: not build_output.stat.exists

- name: Set executable permissions
  file:
    path: "{{ app_home }}/current/server/dist/index.js"
    mode: "0755"
```

### 11. Configuration Tasks: `ansible/roles/ibmi-mcp-server/tasks/configure.yml`

```yaml
---
# ============================================================================
# Configure Application
# ============================================================================

- name: Create .env file from template
  template:
    src: env-ibmi.j2
    dest: "{{ app_home }}/current/.env"
    mode: "0600"

- name: Generate RSA keys for authentication
  block:
    - name: Check if private key exists
      stat:
        path: "{{ app_home }}/shared/secrets/private.pem"
      register: private_key

    - name: Generate RSA private key
      command: >
        {{ pase_bin }}/openssl genpkey -algorithm RSA
        -out {{ app_home }}/shared/secrets/private.pem
        -pkeyopt rsa_keygen_bits:2048
      when: not private_key.stat.exists

    - name: Generate RSA public key
      command: >
        {{ pase_bin }}/openssl rsa -pubout
        -in {{ app_home }}/shared/secrets/private.pem
        -out {{ app_home }}/shared/secrets/public.pem
      when: not private_key.stat.exists

    - name: Set key permissions
      file:
        path: "{{ item }}"
        mode: "0600"
      loop:
        - "{{ app_home }}/shared/secrets/private.pem"
        - "{{ app_home }}/shared/secrets/public.pem"
  when: mcp_auth_mode == "ibmi"
```

### 12. Service Role: `ansible/roles/ibmi-service/tasks/main.yml`

```yaml
---
# ============================================================================
# Service Commander Setup
# ============================================================================

- name: Create Service Commander configuration
  template:
    src: service-config.j2
    dest: "/QOpenSys/etc/ibmi-mcp-server/service.json"
    mode: "0644"

- name: Stop existing service if running
  command: "{{ pase_bin }}/sc stop {{ service_name }}"
  ignore_errors: yes

- name: Register service with Service Commander
  command: "{{ pase_bin }}/sc register {{ service_name }} /QOpenSys/etc/ibmi-mcp-server/service.json"
  ignore_errors: yes

- name: Enable service autostart
  command: "{{ pase_bin }}/sc enable {{ service_name }}"

- name: Start service
  command: "{{ pase_bin }}/sc start {{ service_name }}"

- name: Wait for service to be ready
  pause:
    seconds: 10

- name: Verify service is running
  command: "{{ pase_bin }}/sc status {{ service_name }}"
  register: service_status
  changed_when: false
  failed_when: "'running' not in service_status.stdout"
```

### 13. Environment Template: `ansible/templates/env-ibmi.j2`

```jinja2
# =============================================================================
# IBM i MCP Server - Environment Configuration for IBM i PASE
# Generated by Ansible on {{ ansible_date_time.iso8601 }}
# =============================================================================

# -----------------------------------------------------------------------------
# 🗄️ IBM i Database Connection (Local via Mapepire)
# -----------------------------------------------------------------------------
DB2i_HOST={{ db2i_host }}
DB2i_USER={{ db2i_user }}
DB2i_PASS={{ db2i_pass }}
DB2i_PORT={{ db2i_port }}
DB2i_IGNORE_UNAUTHORIZED={{ db2i_ignore_unauthorized | default(true) | lower }}

# -----------------------------------------------------------------------------
# 🧩 YAML Tool Configuration
# -----------------------------------------------------------------------------
TOOLS_YAML_PATH={{ app_home }}/current/tools
{% if selected_toolsets is defined and selected_toolsets %}
SELECTED_TOOLSETS={{ selected_toolsets }}
{% endif %}
YAML_AUTO_RELOAD={{ yaml_auto_reload | default(true) | lower }}

# -----------------------------------------------------------------------------
# 🖥️ MCP Server Settings
# -----------------------------------------------------------------------------
MCP_TRANSPORT_TYPE={{ mcp_transport_type }}
MCP_LOG_LEVEL={{ mcp_log_level }}
LOGS_DIR={{ logs_dir }}
NODE_ENV={{ node_env }}

# -----------------------------------------------------------------------------
# 🌐 HTTP Transport Settings
# -----------------------------------------------------------------------------
MCP_HTTP_PORT={{ mcp_http_port }}
MCP_HTTP_HOST={{ mcp_http_host }}
MCP_SESSION_MODE={{ mcp_session_mode | default('auto') }}

# -----------------------------------------------------------------------------
# 🔐 Authentication & Authorization
# -----------------------------------------------------------------------------
MCP_AUTH_MODE={{ mcp_auth_mode | default('none') }}

{% if mcp_auth_mode == 'ibmi' %}
# IBM i HTTP Authentication
IBMI_HTTP_AUTH_ENABLED={{ ibmi_http_auth_enabled | default(false) | lower }}
IBMI_AUTH_ALLOW_HTTP={{ ibmi_auth_allow_http | default(true) | lower }}
IBMI_AUTH_TOKEN_EXPIRY_SECONDS={{ ibmi_auth_token_expiry_seconds | default(3600) }}
IBMI_AUTH_KEY_ID={{ deployment_environment }}
IBMI_AUTH_PRIVATE_KEY_PATH={{ app_home }}/shared/secrets/private.pem
IBMI_AUTH_PUBLIC_KEY_PATH={{ app_home }}/shared/secrets/public.pem
{% endif %}

# -----------------------------------------------------------------------------
# 📊 OpenTelemetry (Observability)
# -----------------------------------------------------------------------------
{% if otel_enabled is defined and otel_enabled %}
OTEL_ENABLED=true
OTEL_SERVICE_NAME={{ otel_service_name }}
{% if otel_exporter_otlp_traces_endpoint is defined %}
OTEL_EXPORTER_OTLP_TRACES_ENDPOINT={{ otel_exporter_otlp_traces_endpoint }}
{% endif %}
{% else %}
OTEL_ENABLED=false
{% endif %}

# -----------------------------------------------------------------------------
# IBM i PASE Specific
# -----------------------------------------------------------------------------
PATH={{ pase_bin }}:$PATH
NODE_PATH={{ pase_lib }}/node_modules
```

### 14. Service Commander Config: `ansible/templates/service-config.j2`

```json
{
  "name": "{{ service_name }}",
  "description": "IBM i MCP Server - Model Context Protocol server for IBM i",
  "version": "{{ app_version }}",
  "author": "IBM",
  "working_directory": "{{ app_home }}/current/server",
  "startup": {
    "command": "{{ node_bin }}",
    "args": ["dist/index.js"],
    "environment": {
      "PATH": "{{ pase_bin }}:$PATH",
      "NODE_ENV": "{{ node_env }}",
      "NODE_PATH": "{{ pase_lib }}/node_modules"
    }
  },
  "shutdown": {
    "method": "soft",
    "timeout_seconds": 30
  },
  "logging": {
    "stdout": "{{ logs_dir }}/stdout.log",
    "stderr": "{{ logs_dir }}/stderr.log"
  },
  "autostart": true,
  "restart_on_failure": true,
  "max_restarts": 5,
  "restart_delay_seconds": 10
}
```

### 15. Health Check Script: `ansible/files/health-check.sh`

```bash
#!/QOpenSys/pkgs/bin/bash
# =============================================================================
# IBM i MCP Server - Health Check Script
# =============================================================================

set -e

SERVICE_NAME="${SERVICE_NAME:-ibmi-mcp-server}"
SERVICE_PORT="${SERVICE_PORT:-3010}"
SERVICE_HOST="${SERVICE_HOST:-localhost}"
MAX_RETRIES="${MAX_RETRIES:-5}"
RETRY_DELAY="${RETRY_DELAY:-10}"
PASE_BIN="/QOpenSys/pkgs/bin"

echo "🔍 Checking IBM i MCP Server health..."

# Check if service is running via Service Commander
if ! "${PASE_BIN}/sc" status "$SERVICE_NAME" | grep -q "running"; then
    echo "❌ Service $SERVICE_NAME is not running"
    exit 1
fi

echo "✅ Service is running"

# Check HTTP endpoint
for i in $(seq 1 $MAX_RETRIES); do
    if "${PASE_BIN}/curl" -sf "http://${SERVICE_HOST}:${SERVICE_PORT}/health" > /dev/null; then
        echo "✅ Health endpoint is responding"
        
        # Get health status
        HEALTH_STATUS=$("${PASE_BIN}/curl" -s "http://${SERVICE_HOST}:${SERVICE_PORT}/health" | \
            "${PASE_BIN}/python3" -c "import sys, json; print(json.load(sys.stdin).get('status', 'unknown'))")
        
        if [ "$HEALTH_STATUS" = "healthy" ]; then
            echo "✅ Service is healthy"
            exit 0
        else
            echo "⚠️  Service status: $HEALTH_STATUS"
        fi
    fi
    
    if [ $i -lt $MAX_RETRIES ]; then
        echo "⏳ Retry $i/$MAX_RETRIES - waiting ${RETRY_DELAY}s..."
        sleep $RETRY_DELAY
    fi
done

echo "❌ Health check failed after $MAX_RETRIES attempts"
exit 1
```

### 16. Backup Tasks: `ansible/roles/ibmi-mcp-server/tasks/backup.yml`

```yaml
---
# ============================================================================
# Backup Configuration and Data
# ============================================================================

- name: Create backup directory
  file:
    path: "{{ backup_dir }}/{{ ansible_date_time.date }}"
    state: directory
    mode: "0750"

- name: Backup .env file
  copy:
    src: "{{ app_home }}/current/.env"
    dest: "{{ backup_dir }}/{{ ansible_date_time.date }}/.env"
    remote_src: yes
    mode: "0600"

- name: Backup secrets
  synchronize:
    src: "{{ app_home }}/shared/secrets/"
    dest: "{{ backup_dir }}/{{ ansible_date_time.date }}/secrets/"
  delegate_to: "{{ inventory_hostname }}"

- name: Remove old backups
  shell: |
    find {{ backup_dir }} -type d -mtime +{{ backup_retention_days }} -exec rm -rf {} +
  args:
    executable: "{{ pase_bin }}/bash"
```

## Usage Guide

### Initial Deployment

```bash
# 1. Clone the repository
git clone https://github.com/IBM/ibmi-mcp-server.git
cd ibmi-mcp-server

# 2. Setup Ansible vault for credentials
echo "your-vault-password" > ansible/.vault_pass
chmod 600 ansible/.vault_pass

# 3. Create encrypted credentials
ansible-vault create ansible/inventory/group_vars/vault.yml \
  --vault-password-file ansible/.vault_pass

# Add content:
# ---
# vault_db2i_user: "YOURUSER"
# vault_db2i_pass: "yourpassword"

# 4. Test connectivity to IBM i
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems -m ping

# 5. Verify PASE environment
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems \
  -m command -a "uname -s"

# 6. Run deployment (dry-run first)
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/deploy-ibmi.yml --vault-password-file ansible/.vault_pass --check

# 7. Deploy
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/deploy-ibmi.yml --vault-password-file ansible/.vault_pass
```

### Service Management

```bash
# Using Service Commander directly on IBM i
ssh user@ibmi.example.com

# Start service
sc start ibmi-mcp-server

# Stop service
sc stop ibmi-mcp-server

# Check status
sc status ibmi-mcp-server

# Restart service
sc restart ibmi-mcp-server

# View logs
sc logs ibmi-mcp-server

# Enable autostart
sc enable ibmi-mcp-server

# Disable autostart
sc disable ibmi-mcp-server
```

### Using Ansible for Service Management

```bash
# Check service status
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems \
  -m command -a "/QOpenSys/pkgs/bin/sc status ibmi-mcp-server"

# Restart service
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems \
  -m command -a "/QOpenSys/pkgs/bin/sc restart ibmi-mcp-server"

# View logs
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems \
  -m command -a "tail -n 100 /opt/ibmi-mcp-server/logs/stdout.log"
```

### Update Deployment

```bash
# Update application only
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/deploy-ibmi.yml --vault-password-file ansible/.vault_pass \
  --tags update

# Update configuration only
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/deploy-ibmi.yml --vault-password-file ansible/.vault_pass \
  --tags config
```

### Rollback

```bash
# List available releases
ssh user@ibmi.example.com "ls -lt /opt/ibmi-mcp-server/releases"

# Rollback to previous release
ssh user@ibmi.example.com "ln -sfn /opt/ibmi-mcp-server/releases/TIMESTAMP /opt/ibmi-mcp-server/current"

# Restart service
ssh user@ibmi.example.com "sc restart ibmi-mcp-server"
```

## Troubleshooting

### 1. Service Won't Start

```bash
# Check service status
sc status ibmi-mcp-server

# View service logs
sc logs ibmi-mcp-server

# Check stdout/stderr logs
tail -f /opt/ibmi-mcp-server/logs/stdout.log
tail -f /opt/ibmi-mcp-server/logs/stderr.log

# Test manually
cd /opt/ibmi-mcp-server/current/server
/QOpenSys/pkgs/bin/node dist/index.js
```

### 2. Mapepire Connection Issues

```bash
# Check if Mapepire is running
sc status mapepire

# Start Mapepire if needed
sc start mapepire

# Test Mapepire connectivity
curl http://localhost:8076

# Check Mapepire logs
sc logs mapepire
```

### 3. Build Failures

```bash
# Check Node.js version
/QOpenSys/pkgs/bin/node --version

# Clear npm cache
/QOpenSys/pkgs/bin/npm cache clean --force

# Rebuild manually
cd /opt/ibmi-mcp-server/current/server
/QOpenSys/pkgs/bin/npm install
/QOpenSys/pkgs/bin/npm run build
```

### 4. Permission Issues

```bash
# Check IFS permissions
ls -la /opt/ibmi-mcp-server

# Fix ownership if needed
chown -R YOURUSER /opt/ibmi-mcp-server

# Check user authorities
system "DSPUSRPRF USRPRF(YOURUSER)"
```

### 5. Port Already in Use

```bash
# Check what's using port 3010
netstat -an | grep 3010

# Find process using the port
lsof -i :3010

# Change port in .env file
vi /opt/ibmi-mcp-server/current/.env
# Update MCP_HTTP_PORT=3011

# Restart service
sc restart ibmi-mcp-server
```

## Security Best Practices

### 1. User Profile Security

- Use dedicated user profile for the service
- Grant only necessary authorities
- Enable password expiration
- Limit special authorities

### 2. Network Security

- Use firewall rules to restrict access
- Enable HTTPS in production
- Use strong authentication (IBM i auth mode)
- Restrict CORS origins

### 3. File System Security

- Set appropriate IFS permissions (755 for directories, 644 for files)
- Protect .env file (600 permissions)
- Secure RSA keys (600 permissions)
- Regular backups

### 4. Service Security

- Run service as non-privileged user
- Enable autostart for reliability
- Configure restart on failure
- Monitor service logs

## Performance Tuning

### 1. Node.js Optimization

```yaml
# Add to service configuration environment
NODE_OPTIONS: "--max-old-space-size=2048"
UV_THREADPOOL_SIZE: "8"
```

### 2. Mapepire Configuration

- Adjust connection pool size
- Configure timeout settings
- Enable connection reuse

### 3. IBM i System

- Allocate sufficient memory pool
- Monitor CPU usage
- Optimize job queue priority

## Monitoring and Maintenance

### Regular Maintenance Tasks

```bash
# Weekly: Check service health
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/maintenance/health-check.yml

# Monthly: Update packages
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/maintenance/update-packages.yml

# Quarterly: Security audit
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/maintenance/security-audit.yml
```

### Monitoring Commands

```bash
# Service status
sc status ibmi-mcp-server

# View recent logs
sc logs ibmi-mcp-server --tail 100

# Check health endpoint
curl http://localhost:3010/health

# Monitor resource usage
top -u YOURUSER
```

## Next Steps

1. **Switch to Code Mode** to implement these files
2. **Test on IBM i development system** first
3. **Verify Mapepire connectivity** before deployment
4. **Document environment-specific configurations**
5. **Setup monitoring and alerting**
6. **Create runbooks for operations**

## Additional Resources

- [IBM i Open Source](https://ibmi-oss-docs.readthedocs.io/)
- [PASE Documentation](https://www.ibm.com/docs/en/i/7.5?topic=environment-pase)
- [Mapepire Documentation](https://mapepire-ibmi.github.io/)
- [Service Commander Guide](https://github.com/ThePrez/ServiceCommander-IBMi)
- [IBM i Node.js Guide](https://ibmi-oss-docs.readthedocs.io/en/latest/nodejs/)