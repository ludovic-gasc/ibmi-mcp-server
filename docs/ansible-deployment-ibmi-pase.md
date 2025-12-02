# IBM i MCP Server - Ansible Deployment for IBM i PASE

## Overview

This document provides a complete Ansible deployment solution for the IBM i MCP Server running **natively on IBM i using PASE (Portable Application Solutions Environment)**. This is specifically designed for deploying the MCP server directly on the IBM i system where it will access Db2 for i.

## IBM i PASE Environment

### What is PASE?

PASE (Portable Application Solutions Environment) is an integrated runtime environment on IBM i that allows AIX applications to run natively. It provides:

- **AIX Binary Compatibility**: Run AIX applications without modification
- **Native IBM i Integration**: Direct access to Db2 for i and IBM i resources
- **Open Source Ecosystem**: Access to yum/RPM packages via IBM's open source repository
- **Shell Environment**: bash, ssh, and standard UNIX utilities

### Key Differences from Linux Deployment

1. **Package Manager**: Uses `yum` (IBM i Open Source packages) instead of apt/dnf
2. **File System**: IFS (Integrated File System) with case-sensitive paths
3. **User Management**: IBM i user profiles (not traditional UNIX users)
4. **Service Management**: No systemd - uses IBM i subsystems or custom scripts
5. **Permissions**: Different permission model (IBM i authorities)
6. **Python**: Must use PASE Python from open source packages

## Architecture

```mermaid
graph TB
    A[Ansible Control Node] -->|SSH to PASE| B[IBM i System]
    B --> C[PASE Environment]
    C --> D[Node.js from OSS]
    C --> E[Application Files in IFS]
    C --> F[Service Script]
    E --> G[Built Artifacts]
    C --> H[Local Db2 for i]
    H --> I[QSYS2 Services]
    F --> J[IBM i Subsystem]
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
   # Install yum (if not already installed)
   # Download bootstrap from: https://public.dhe.ibm.com/software/ibmi/products/pase/rpms/
   
   # Verify yum is working
   yum --version
   ```

3. **User Profile with Authorities**
   ```bash
   # Create user profile for deployment
   CRTUSRPRF USRPRF(MCPSERVER) PASSWORD(*NONE) USRCLS(*USER) TEXT('MCP Server User')
   
   # Grant necessary authorities
   GRTOBJAUT OBJ(QSYS2) OBJTYPE(*LIB) USER(MCPSERVER) AUT(*USE)
   ```

4. **IFS Directory Structure**
   ```bash
   # Create base directories
   mkdir -p /opt/ibmi-mcp-server
   mkdir -p /var/log/ibmi-mcp-server
   mkdir -p /QOpenSys/etc/ibmi-mcp-server
   ```

### On Ansible Control Node

1. **Ansible 2.9+** installed
2. **SSH key-based authentication** configured
3. **Python 3.6+** on control node

## Deployment Structure

```
ansible/
├── deploy-ibmi.yml              # Main playbook for IBM i PASE
├── inventory/
│   ├── ibmi-production.ini      # IBM i production inventory
│   ├── ibmi-staging.ini         # IBM i staging inventory
│   └── group_vars/
│       ├── ibmi_all.yml         # Common IBM i variables
│       ├── ibmi_production.yml  # Production-specific
│       └── ibmi_staging.yml     # Staging-specific
├── roles/
│   ├── ibmi-common/             # IBM i system preparation
│   ├── ibmi-nodejs/             # Node.js installation via yum
│   ├── ibmi-mcp-server/         # Application deployment
│   └── ibmi-service/            # Service management (no systemd)
├── templates/
│   ├── env-ibmi.j2              # Environment file for IBM i
│   ├── start-server.sh.j2       # Startup script
│   └── stop-server.sh.j2        # Shutdown script
├── files/
│   ├── health-check-ibmi.sh     # IBM i-specific health check
│   └── logrotate-ibmi.sh        # Log rotation script
└── README-IBMI.md               # IBM i deployment guide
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
#   - User profile with appropriate authorities
# ============================================================================

- name: Deploy IBM i MCP Server on IBM i PASE
  hosts: ibmi_systems
  gather_facts: yes
  
  vars:
    # Application settings
    app_name: ibmi-mcp-server
    app_version: "1.9.1"
    app_user: MCPSERVER
    app_home: /opt/ibmi-mcp-server
    app_repo: "https://github.com/IBM/ibmi-mcp-server.git"
    app_branch: main
    
    # IBM i PASE specific paths
    pase_bin: /QOpenSys/pkgs/bin
    pase_lib: /QOpenSys/pkgs/lib
    ifs_root: /QOpenSys
    
    # Node.js settings (from IBM i OSS)
    nodejs_package: nodejs20
    
    # Service settings
    service_name: "{{ app_name }}"
    service_port: 3010
    service_host: "127.0.0.1"
    
    # Deployment settings
    deploy_strategy: git
    keep_releases: 3
    
    # IBM i specific
    subsystem: QUSRWRK  # Subsystem to run the job
    job_name: MCPSERVER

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
    - role: ibmi-common
      tags: [prepare, always]
    
    - role: ibmi-nodejs
      tags: [nodejs, prepare]
    
    - role: ibmi-mcp-server
      tags: [deploy, update]
    
    - role: ibmi-service
      tags: [service]

  post_tasks:
    - name: Wait for service to start
      wait_for:
        host: "{{ service_host }}"
        port: "{{ service_port }}"
        delay: 5
        timeout: 60
      tags: [deploy, verify]

    - name: Verify deployment
      uri:
        url: "http://{{ service_host }}:{{ service_port }}/health"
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
          - "Job: {{ job_name }}/{{ app_user }}"
      tags: [deploy, verify]
```

### 2. IBM i Production Inventory: `ansible/inventory/ibmi-production.ini`

```ini
# ============================================================================
# IBM i MCP Server - Production Inventory for IBM i Systems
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

### 3. IBM i Common Variables: `ansible/inventory/group_vars/ibmi_all.yml`

```yaml
---
# ============================================================================
# Common Variables - IBM i PASE Environment
# ============================================================================

# Application Configuration
app_name: ibmi-mcp-server
app_version: "1.9.1"
app_user: MCPSERVER
app_group: "0"  # IBM i doesn't use traditional groups
app_home: /opt/ibmi-mcp-server
app_repo: "https://github.com/IBM/ibmi-mcp-server.git"

# IBM i PASE Paths
pase_root: /QOpenSys/pkgs
pase_bin: "{{ pase_root }}/bin"
pase_lib: "{{ pase_root }}/lib"
ifs_root: /QOpenSys

# Node.js Configuration (from IBM i OSS)
nodejs_package: nodejs20
npm_bin: "{{ pase_bin }}/npm"
node_bin: "{{ pase_bin }}/node"

# Service Configuration
service_name: "{{ app_name }}"
service_port: 3010
service_host: "127.0.0.1"
subsystem: QUSRWRK
job_name: MCPSERVER

# Build Configuration
build_timeout: 900  # IBM i may be slower
npm_install_args: "--production=false"

# Logging Configuration
logs_dir: /var/log/ibmi-mcp-server
log_rotation_days: 30
log_max_size: "100M"

# Backup Configuration
backup_enabled: true
backup_dir: /QOpenSys/var/backups/ibmi-mcp-server
backup_retention_days: 7

# Health Check Configuration
health_check_enabled: true
health_check_interval: 30
health_check_timeout: 10
health_check_retries: 3

# IBM i Specific
db2i_local: true  # Using local Db2 for i
db2i_host: localhost
db2i_port: 8076  # Mapepire daemon port
```

### 4. IBM i Common Role: `ansible/roles/ibmi-common/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i Common Role - System Preparation for PASE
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
  register: package_install
  changed_when: "'Nothing to do' not in package_install.stdout"

- name: Verify user profile exists
  command: "system 'DSPUSRPRF USRPRF({{ app_user }})'"
  register: user_check
  changed_when: false
  failed_when: false

- name: Create user profile if needed
  command: >
    system 'CRTUSRPRF USRPRF({{ app_user }}) 
    PASSWORD(*NONE) 
    USRCLS(*USER) 
    TEXT(''MCP Server User'')
    HOMEDIR(''/home/{{ app_user }}'')'
  when: user_check.rc != 0

- name: Grant authorities to user profile
  command: >
    system 'GRTOBJAUT OBJ({{ item.obj }}) 
    OBJTYPE({{ item.type }}) 
    USER({{ app_user }}) 
    AUT({{ item.aut }})'
  loop:
    - { obj: 'QSYS2', type: '*LIB', aut: '*USE' }
    - { obj: 'QSYS2/*ALL', type: '*FILE', aut: '*USE' }
  ignore_errors: yes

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
    - /QOpenSys/etc/ibmi-mcp-server

- name: Set directory ownership
  file:
    path: "{{ item }}"
    owner: "{{ app_user }}"
    recurse: yes
  loop:
    - "{{ app_home }}"
    - "{{ logs_dir }}"
    - "{{ backup_dir }}"

- name: Configure PATH for user
  lineinfile:
    path: "/home/{{ app_user }}/.profile"
    line: "export PATH={{ pase_bin }}:$PATH"
    create: yes
    owner: "{{ app_user }}"

- name: Configure NODE_PATH
  lineinfile:
    path: "/home/{{ app_user }}/.profile"
    line: "export NODE_PATH={{ pase_lib }}/node_modules"
    create: yes
    owner: "{{ app_user }}"
```

### 5. IBM i Node.js Role: `ansible/roles/ibmi-nodejs/tasks/main.yml`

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
  register: nodejs_install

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

- name: Install global npm packages
  command: "{{ pase_bin }}/npm install -g {{ item }}"
  loop:
    - pm2
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
  when: npm_global_packages is defined
```

### 6. IBM i Application Role: `ansible/roles/ibmi-mcp-server/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i MCP Server Role - Application Deployment for PASE
# ============================================================================

- name: Include deployment strategy tasks
  include_tasks: "deploy_git.yml"

- name: Build application
  include_tasks: build.yml

- name: Configure application
  include_tasks: configure.yml

- name: Setup service scripts
  include_tasks: service-scripts.yml

- name: Create backup
  include_tasks: backup.yml
  when: backup_enabled
```

### 7. Git Deployment for IBM i: `ansible/roles/ibmi-mcp-server/tasks/deploy_git.yml`

```yaml
---
# ============================================================================
# Git Deployment Strategy for IBM i PASE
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
    GIT_SSL_NO_VERIFY: "true"  # May be needed for IBM i

- name: Set ownership of cloned files
  file:
    path: "{{ release_path }}"
    owner: "{{ app_user }}"
    recurse: yes

- name: Create symlink to current release
  file:
    src: "{{ release_path }}"
    dest: "{{ app_home }}/current"
    state: link
    owner: "{{ app_user }}"

- name: Link shared directories
  file:
    src: "{{ app_home }}/shared/{{ item }}"
    dest: "{{ release_path }}/server/{{ item }}"
    state: link
    owner: "{{ app_user }}"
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

### 8. Build for IBM i: `ansible/roles/ibmi-mcp-server/tasks/build.yml`

```yaml
---
# ============================================================================
# Build Application on IBM i PASE
# ============================================================================

- name: Clean npm cache
  command: "{{ npm_bin }} cache clean --force"
  args:
    chdir: "{{ app_home }}/current/server"
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
    HOME: "/home/{{ app_user }}"
  become: yes
  become_user: "{{ app_user }}"
  ignore_errors: yes

- name: Install npm dependencies
  command: "{{ npm_bin }} install {{ npm_install_args }}"
  args:
    chdir: "{{ app_home }}/current/server"
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
    NODE_ENV: "{{ node_env }}"
    HOME: "/home/{{ app_user }}"
  become: yes
  become_user: "{{ app_user }}"
  async: "{{ build_timeout }}"
  poll: 10

- name: Build TypeScript application
  command: "{{ npm_bin }} run build"
  args:
    chdir: "{{ app_home }}/current/server"
  environment:
    PATH: "{{ pase_bin }}:{{ ansible_env.PATH }}"
    NODE_ENV: "{{ node_env }}"
    HOME: "/home/{{ app_user }}"
  become: yes
  become_user: "{{ app_user }}"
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
    owner: "{{ app_user }}"
```

### 9. Configuration for IBM i: `ansible/roles/ibmi-mcp-server/tasks/configure.yml`

```yaml
---
# ============================================================================
# Configure Application for IBM i
# ============================================================================

- name: Create .env file from template
  template:
    src: env-ibmi.j2
    dest: "{{ app_home }}/current/.env"
    owner: "{{ app_user }}"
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
        owner: "{{ app_user }}"
        mode: "0600"
      loop:
        - "{{ app_home }}/shared/secrets/private.pem"
        - "{{ app_home }}/shared/secrets/public.pem"
  when: mcp_auth_mode == "ibmi"
```

### 10. Service Scripts: `ansible/roles/ibmi-mcp-server/tasks/service-scripts.yml`

```yaml
---
# ============================================================================
# Setup Service Scripts (No systemd on IBM i)
# ============================================================================

- name: Create start script
  template:
    src: start-server.sh.j2
    dest: "{{ app_home }}/start-server.sh"
    owner: "{{ app_user }}"
    mode: "0755"

- name: Create stop script
  template:
    src: stop-server.sh.j2
    dest: "{{ app_home }}/stop-server.sh"
    owner: "{{ app_user }}"
    mode: "0755"

- name: Create status script
  template:
    src: status-server.sh.j2
    dest: "{{ app_home }}/status-server.sh"
    owner: "{{ app_user }}"
    mode: "0755"

- name: Create restart script
  copy:
    content: |
      #!/QOpenSys/pkgs/bin/bash
      {{ app_home }}/stop-server.sh
      sleep 5
      {{ app_home }}/start-server.sh
    dest: "{{ app_home }}/restart-server.sh"
    owner: "{{ app_user }}"
    mode: "0755"

- name: Stop existing service if running
  command: "{{ app_home }}/stop-server.sh"
  become: yes
  become_user: "{{ app_user }}"
  ignore_errors: yes

- name: Start service
  command: "{{ app_home }}/start-server.sh"
  become: yes
  become_user: "{{ app_user }}"
```

### 11. Environment Template for IBM i: `ansible/templates/env-ibmi.j2`

```jinja2
# =============================================================================
# IBM i MCP Server - Environment Configuration for IBM i PASE
# Generated by Ansible on {{ ansible_date_time.iso8601 }}
# =============================================================================

# -----------------------------------------------------------------------------
# 🗄️ IBM i Database Connection (Local)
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
MCP_HTTP_PORT={{ service_port }}
MCP_HTTP_HOST={{ service_host }}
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

### 12. Start Script Template: `ansible/templates/start-server.sh.j2`

```bash
#!/QOpenSys/pkgs/bin/bash
# =============================================================================
# IBM i MCP Server - Start Script for IBM i PASE
# =============================================================================

set -e

APP_HOME="{{ app_home }}"
APP_USER="{{ app_user }}"
SERVICE_NAME="{{ service_name }}"
NODE_BIN="{{ node_bin }}"
PASE_BIN="{{ pase_bin }}"
LOGS_DIR="{{ logs_dir }}"
PID_FILE="${APP_HOME}/${SERVICE_NAME}.pid"

# Set environment
export PATH="${PASE_BIN}:$PATH"
export NODE_PATH="{{ pase_lib }}/node_modules"
export HOME="/home/${APP_USER}"

# Source .env file
if [ -f "${APP_HOME}/current/.env" ]; then
    set -a
    source "${APP_HOME}/current/.env"
    set +a
fi

# Check if already running
if [ -f "$PID_FILE" ]; then
    PID=$(cat "$PID_FILE")
    if ps -p "$PID" > /dev/null 2>&1; then
        echo "Service is already running (PID: $PID)"
        exit 0
    else
        echo "Removing stale PID file"
        rm -f "$PID_FILE"
    fi
fi

# Create log directory if needed
mkdir -p "$LOGS_DIR"

# Start the server in background
echo "Starting {{ service_name }}..."
cd "${APP_HOME}/current/server"

nohup "${NODE_BIN}" dist/index.js \
    >> "${LOGS_DIR}/server.log" 2>&1 &

PID=$!
echo $PID > "$PID_FILE"

# Wait a moment and check if it started
sleep 3
if ps -p "$PID" > /dev/null 2>&1; then
    echo "✅ Service started successfully (PID: $PID)"
    echo "Log file: ${LOGS_DIR}/server.log"
    exit 0
else
    echo "❌ Service failed to start"
    rm -f "$PID_FILE"
    exit 1
fi
```

### 13. Stop Script Template: `ansible/templates/stop-server.sh.j2`

```bash
#!/QOpenSys/pkgs/bin/bash
# =============================================================================
# IBM i MCP Server - Stop Script for IBM i PASE
# =============================================================================

APP_HOME="{{ app_home }}"
SERVICE_NAME="{{ service_name }}"
PID_FILE="${APP_HOME}/${SERVICE_NAME}.pid"

if [ ! -f "$PID_FILE" ]; then
    echo "Service is not running (no PID file)"
    exit 0
fi

PID=$(cat "$PID_FILE")

if ! ps -p "$PID" > /dev/null 2>&1; then
    echo "Service is not running (stale PID file)"
    rm -f "$PID_FILE"
    exit 0
fi

echo "Stopping {{ service_name }} (PID: $PID)..."

# Try graceful shutdown first
kill -TERM "$PID"

# Wait up to 30 seconds for graceful shutdown
for i in {1..30}; do
    if ! ps -p "$PID" > /dev/null 2>&1; then
        echo "✅ Service stopped gracefully"
        rm -f "$PID_FILE"
        exit 0
    fi
    sleep 1
done

# Force kill if still running
echo "⚠️  Forcing shutdown..."
kill -KILL "$PID" 2>/dev/null || true
rm -f "$PID_FILE"
echo "✅ Service stopped (forced)"
```

### 14. Status Script Template: `ansible/templates/status-server.sh.j2`

```bash
#!/QOpenSys/pkgs/bin/bash
# =============================================================================
# IBM i MCP Server - Status Script for IBM i PASE
# =============================================================================

APP_HOME="{{ app_home }}"
SERVICE_NAME="{{ service_name }}"
SERVICE_PORT="{{ service_port }}"
SERVICE_HOST="{{ service_host }}"
PID_FILE="${APP_HOME}/${SERVICE_NAME}.pid"

echo "=== {{ service_name }} Status ==="
echo

# Check PID file
if [ ! -f "$PID_FILE" ]; then
    echo "Status: ❌ Not running (no PID file)"
    exit 1
fi

PID=$(cat "$PID_FILE")

# Check if process is running
if ! ps -p "$PID" > /dev/null 2>&1; then
    echo "Status: ❌ Not running (stale PID file)"
    rm -f "$PID_FILE"
    exit 1
fi

echo "Status: ✅ Running"
echo "PID: $PID"
echo "Port: $SERVICE_PORT"

# Check health endpoint
if command -v curl > /dev/null 2>&1; then
    echo
    echo "Health Check:"
    if curl -sf "http://${SERVICE_HOST}:${SERVICE_PORT}/health" > /dev/null; then
        HEALTH=$(curl -s "http://${SERVICE_HOST}:${SERVICE_PORT}/health")
        echo "✅ Health endpoint responding"
        echo "$HEALTH" | {{ pase_bin }}/python3 -m json.tool 2>/dev/null || echo "$HEALTH"
    else
        echo "⚠️  Health endpoint not responding"
    fi
fi

# Show recent logs
echo
echo "Recent Logs (last 10 lines):"
tail -n 10 "{{ logs_dir }}/server.log" 2>/dev/null || echo "No logs available"
```

### 15. Health Check for IBM i: `ansible/files/health-check-ibmi.sh`

```bash
#!/QOpenSys/pkgs/bin/bash
# =============================================================================
# IBM i MCP Server - Health Check Script for IBM i PASE
# =============================================================================

set -e

SERVICE_PORT="${SERVICE_PORT:-3010}"
SERVICE_HOST="${SERVICE_HOST:-127.0.0.1}"
MAX_RETRIES="${MAX_RETRIES:-5}"
RETRY_DELAY="${RETRY_DELAY:-10}"
PASE_BIN="/QOpenSys/pkgs/bin"

echo "🔍 Checking IBM i MCP Server health..."

# Check if curl is available
if ! command -v "${PASE_BIN}/curl" > /dev/null 2>&1; then
    echo "❌ curl not found. Install with: yum install curl"
    exit 1
fi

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

## IBM i Specific Considerations

### 1. User Profiles and Authorities

```yaml
# Grant specific authorities
- name: Grant library authorities
  command: >
    system 'GRTOBJAUT OBJ(QSYS2) OBJTYPE(*LIB) 
    USER({{ app_user }}) AUT(*USE)'

- name: Grant file authorities
  command: >
    system 'GRTOBJAUT OBJ(QSYS2/*ALL) OBJTYPE(*FILE) 
    USER({{ app_user }}) AUT(*USE)'
```

### 2. Job Management

Since IBM i doesn't use systemd, manage jobs using IBM i commands:

```bash
# Submit job to subsystem
SBMJOB CMD(CALL PGM(QSHELL) PARM('/opt/ibmi-mcp-server/start-server.sh')) \
       JOB(MCPSERVER) JOBQ(QUSRNOMAX)

# Check job status
WRKACTJOB JOB(MCPSERVER)

# End job
ENDJOB JOB(MCPSERVER/USER/JOBNUM) OPTION(*IMMED)
```

### 3. Mapepire Configuration

For local Db2 for i access, ensure Mapepire daemon is running:

```bash
# Check if Mapepire is running
netstat -a | grep 8076

# Start Mapepire (if needed)
# Follow Mapepire installation guide for IBM i
```

### 4. IFS Permissions

```bash
# Set proper IFS permissions
chmod -R 755 /opt/ibmi-mcp-server
chown -R MCPSERVER /opt/ibmi-mcp-server

# Verify permissions
ls -la /opt/ibmi-mcp-server
```

### 5. Environment Variables

IBM i PASE uses different shell initialization:

```bash
# Add to user's .profile
cat >> /home/MCPSERVER/.profile << 'EOF'
export PATH=/QOpenSys/pkgs/bin:$PATH
export NODE_PATH=/QOpenSys/pkgs/lib/node_modules
export LANG=en_US.UTF-8
EOF
```

## Deployment Commands

### Initial Deployment

```bash
# 1. Test connectivity to IBM i
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems -m ping

# 2. Verify PASE environment
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems \
  -m command -a "uname -s"

# 3. Run deployment (dry-run)
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/deploy-ibmi.yml --check

# 4. Deploy
ansible-playbook -i ansible/inventory/ibmi-production.ini \
  ansible/deploy-ibmi.yml
```

### Service Management

```bash
# Start service
ssh MCPSERVER@ibmi.example.com "/opt/ibmi-mcp-server/start-server.sh"

# Stop service
ssh MCPSERVER@ibmi.example.com "/opt/ibmi-mcp-server/stop-server.sh"

# Check status
ssh MCPSERVER@ibmi.example.com "/opt/ibmi-mcp-server/status-server.sh"

# Restart service
ssh MCPSERVER@ibmi.example.com "/opt/ibmi-mcp-server/restart-server.sh"
```

### Monitoring

```bash
# View logs
ssh MCPSERVER@ibmi.example.com "tail -f /var/log/ibmi-mcp-server/server.log"

# Check health
ssh MCPSERVER@ibmi.example.com "/opt/ibmi-mcp-server/files/health-check-ibmi.sh"

# Monitor with Ansible
ansible -i ansible/inventory/ibmi-production.ini ibmi_systems \
  -m shell -a "/opt/ibmi-mcp-server/status-server.sh"
```

## Troubleshooting IBM i Specific Issues

### 1. PASE Package Issues

```bash
# Update yum
/QOpenSys/pkgs/bin/yum update

# List installed packages
/QOpenSys/pkgs/bin/yum list installed

# Reinstall Node.js
/QOpenSys/pkgs/bin/yum reinstall nodejs20
```

### 2. Permission Issues

```bash
# Check user authorities
system "DSPUSRPRF USRPRF(MCPSERVER)"

# Grant additional authorities
system "GRTOBJAUT OBJ(QSYS2) OBJTYPE(*LIB) USER(MCPSERVER) AUT(*USE)"

# Check IFS permissions
ls -la /opt/ibmi-mcp-server
```

### 3. Build Failures

```bash
# Check Node.js version
/QOpenSys/pkgs/bin/node --version

# Clear npm cache
/QOpenSys/pkgs/bin/npm cache clean --force

# Rebuild with verbose logging
cd /opt/ibmi-mcp-server/current/server
/QOpenSys/pkgs/bin/npm install --verbose
/QOpenSys/pkgs/bin/npm run build --verbose
```

### 4. Connection Issues

```bash
# Test local Db2 connection
system "PING SYSTEM(LOCALHOST)"

# Check Mapepire daemon
netstat -a | grep 8076

# Test HTTP endpoint
/QOpenSys/pkgs/bin/curl http://localhost:3010/health
```

### 5. Job Issues

```bash
# Find running jobs
system "WRKACTJOB JOB(MCPSERVER)"

# View job log
system "DSPJOBLOG JOB(MCPSERVER/USER/JOBNUM)"

# End hung job
system "ENDJOB JOB(MCPSERVER/USER/JOBNUM) OPTION(*IMMED)"
```

## Performance Tuning for IBM i

### 1. Memory Pool Configuration

```bash
# Check memory pool
system "WRKSYSSTS"

# Adjust memory pool (if needed)
system "CHGSHRPOOL POOL(*MACHINE) SIZE(*CALC)"
```

### 2. Job Queue Priority

```bash
# Create dedicated job queue
system "CRTJOBQ JOBQ(QGPL/MCPJOBQ) TEXT('MCP Server Job Queue')"

# Set job priority
system "CHGJOB JOB(MCPSERVER) RUNPTY(20)"
```

### 3. Node.js Optimization

```yaml
# Add to environment variables
NODE_OPTIONS: "--max-old-space-size=2048"
UV_THREADPOOL_SIZE: "8"
```

## Security Hardening for IBM i

### 1. User Profile Security

```bash
# Set password expiration
system "CHGUSRPRF USRPRF(MCPSERVER) PWDEXP(*YES) PWDEXPITV(90)"

# Limit special authorities
system "CHGUSRPRF USRPRF(MCPSERVER) SPCAUT(*NONE)"

# Set user class
system "CHGUSRPRF USRPRF(MCPSERVER) USRCLS(*USER)"
```

### 2. Object Authority

```bash
# Set private authority
system "CHGAUT OBJ('/opt/ibmi-mcp-server') USER(*PUBLIC) DTAAUT(*EXCLUDE)"

# Grant specific user access
system "CHGAUT OBJ('/opt/ibmi-mcp-server') USER(MCPSERVER) DTAAUT(*RWX)"
```

### 3. Network Security

```bash
# Configure firewall rules (if using)
# Restrict access to port 3010

# Use SSL/TLS
# Configure reverse proxy with valid certificates
```

## Backup and Recovery

### Automated Backup

```yaml
# Add to cron (via PASE)
- name: Setup backup cron job
  cron:
    name: "Backup IBM i MCP Server"
    minute: "0"
    hour: "2"
    job: "/opt/ibmi-mcp-server/backup.sh"
    user: "{{ app_user }}"
```

### Manual Backup

```bash
# Backup application
tar -czf /QOpenSys/var/backups/ibmi-mcp-server-$(date +%Y%m%d).tar.gz \
  /opt/ibmi-mcp-server/current

# Backup configuration
cp /opt/ibmi-mcp-server/current/.env \
  /QOpenSys/var/backups/env-$(date +%Y%m%d).backup
```

### Recovery

```bash
# Restore from backup
cd /opt/ibmi-mcp-server
tar -xzf /QOpenSys/var/backups/ibmi-mcp-server-20241201.tar.gz

# Restore configuration
cp /QOpenSys/var/backups/env-20241201.backup \
  /opt/ibmi-mcp-server/current/.env

# Restart service
/opt/ibmi-mcp-server/restart-server.sh
```

## Next Steps

1. **Switch to Code Mode** to implement these IBM i-specific files
2. **Test on IBM i development system** first
3. **Verify Mapepire connectivity** before deployment
4. **Document IBM i-specific configurations** for your environment
5. **Setup monitoring** using IBM i tools (Navigator, ACS)
6. **Create runbooks** for IBM i operations

## Additional IBM i Resources

- [IBM i Open Source](https://ibmi-oss-docs.readthedocs.io/)
- [PASE Documentation](https://www.ibm.com/docs/en/i/7.5?topic=environment-pase)
- [Mapepire Documentation](https://github.com/IBM/mapepire)
- [IBM i Node.js Guide](https://ibmi-oss-docs.readthedocs.io/en/latest/nodejs/)