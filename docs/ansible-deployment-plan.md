# IBM i MCP Server - Ansible Deployment Plan

## Overview

This document provides a complete Ansible deployment solution for the IBM i MCP Server in a standalone configuration with Node.js building from source.

## Architecture

```mermaid
graph TB
    A[Ansible Control Node] -->|SSH| B[Target Server]
    B --> C[Node.js Runtime]
    B --> D[Application Files]
    B --> E[Systemd Service]
    B --> F[Environment Config]
    D --> G[Built Artifacts]
    F --> H[.env File]
    F --> I[Tool Configs]
```

## Deployment Structure

```
ansible/
├── deploy.yml                    # Main playbook
├── inventory/
│   ├── production.ini           # Production inventory
│   ├── staging.ini              # Staging inventory
│   └── group_vars/
│       ├── all.yml              # Common variables
│       ├── production.yml       # Production-specific vars
│       └── staging.yml          # Staging-specific vars
├── roles/
│   ├── common/                  # System preparation
│   ├── nodejs/                  # Node.js installation
│   ├── ibmi-mcp-server/        # Application deployment
│   └── monitoring/              # Optional monitoring setup
├── templates/
│   ├── env.j2                   # Environment file template
│   ├── systemd.service.j2       # Systemd service template
│   └── nginx.conf.j2            # Optional reverse proxy
├── files/
│   └── health-check.sh          # Health check script
└── README.md                    # Deployment documentation
```

## File Contents

### 1. Main Playbook: `ansible/deploy.yml`

```yaml
---
# ============================================================================
# IBM i MCP Server - Ansible Deployment Playbook
# ============================================================================
# This playbook deploys the IBM i MCP Server on a standalone host with Node.js
# 
# Usage:
#   ansible-playbook -i inventory/production.ini deploy.yml
#   ansible-playbook -i inventory/staging.ini deploy.yml --tags update
#   ansible-playbook -i inventory/production.ini deploy.yml --check
#
# Tags:
#   - prepare: System preparation and dependencies
#   - nodejs: Node.js installation
#   - deploy: Application deployment
#   - config: Configuration management
#   - service: Service management
#   - update: Update existing deployment
# ============================================================================

- name: Deploy IBM i MCP Server
  hosts: ibmi_mcp_servers
  become: yes
  gather_facts: yes

  vars:
    # Application settings
    app_name: ibmi-mcp-server
    app_version: "1.9.1"
    app_user: mcpserver
    app_group: mcpserver
    app_home: "/opt/{{ app_name }}"
    app_repo: "https://github.com/IBM/ibmi-mcp-server.git"
    app_branch: main
    
    # Node.js settings
    nodejs_version: "20"
    npm_global_packages:
      - pm2
    
    # Service settings
    service_name: "{{ app_name }}"
    service_port: 3010
    service_host: "127.0.0.1"
    
    # Deployment settings
    deploy_strategy: git  # git or archive
    keep_releases: 3
    
    # Security settings
    firewall_enabled: true
    selinux_enabled: false

  pre_tasks:
    - name: Display deployment information
      debug:
        msg:
          - "Deploying {{ app_name }} version {{ app_version }}"
          - "Target host: {{ inventory_hostname }}"
          - "Environment: {{ deployment_environment | default('production') }}"
          - "Transport: {{ mcp_transport_type | default('http') }}"

  roles:
    - role: common
      tags: [prepare, always]
    
    - role: nodejs
      tags: [nodejs, prepare]
    
    - role: ibmi-mcp-server
      tags: [deploy, update]

  post_tasks:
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
          - "✅ Deployment completed successfully"
          - "Service: {{ service_name }}"
          - "Status: {{ health_check.json.status | default('unknown') }}"
          - "URL: http://{{ ansible_host }}:{{ service_port }}"
      tags: [deploy, verify]
```

### 2. Production Inventory: `ansible/inventory/production.ini`

```ini
# ============================================================================
# IBM i MCP Server - Production Inventory
# ============================================================================

[ibmi_mcp_servers]
mcp-prod-01 ansible_host=192.168.1.100 ansible_user=deploy
mcp-prod-02 ansible_host=192.168.1.101 ansible_user=deploy

[ibmi_mcp_servers:vars]
deployment_environment=production
mcp_log_level=warn
mcp_transport_type=http
node_env=production

# SSH Configuration
ansible_ssh_private_key_file=~/.ssh/id_rsa
ansible_python_interpreter=/usr/bin/python3

# Deployment settings
deploy_strategy=git
app_branch=main
```

### 3. Staging Inventory: `ansible/inventory/staging.ini`

```ini
# ============================================================================
# IBM i MCP Server - Staging Inventory
# ============================================================================

[ibmi_mcp_servers]
mcp-staging-01 ansible_host=192.168.1.200 ansible_user=deploy

[ibmi_mcp_servers:vars]
deployment_environment=staging
mcp_log_level=debug
mcp_transport_type=http
node_env=development

ansible_ssh_private_key_file=~/.ssh/id_rsa
ansible_python_interpreter=/usr/bin/python3

deploy_strategy=git
app_branch=develop
```

### 4. Common Variables: `ansible/inventory/group_vars/all.yml`

```yaml
---
# ============================================================================
# Common Variables - All Environments
# ============================================================================

# Application Configuration
app_name: ibmi-mcp-server
app_version: "1.9.1"
app_user: mcpserver
app_group: mcpserver
app_home: "/opt/{{ app_name }}"
app_repo: "https://github.com/IBM/ibmi-mcp-server.git"

# Node.js Configuration
nodejs_version: "20"
npm_registry: "https://registry.npmjs.org/"

# Service Configuration
service_name: "{{ app_name }}"
service_port: 3010
service_host: "127.0.0.1"
service_enabled: true
service_state: started

# Build Configuration
build_timeout: 600
npm_install_args: "--production=false"

# Logging Configuration
logs_dir: "{{ app_home }}/logs"
log_rotation_days: 30
log_max_size: "100M"

# Backup Configuration
backup_enabled: true
backup_dir: "/var/backups/{{ app_name }}"
backup_retention_days: 7

# Health Check Configuration
health_check_enabled: true
health_check_interval: 30
health_check_timeout: 10
health_check_retries: 3

# Security Configuration
firewall_enabled: true
firewall_allowed_ips: []  # Empty = allow all, or specify IPs
selinux_enabled: false
```

### 5. Production Variables: `ansible/inventory/group_vars/production.yml`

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
mcp_http_host: "127.0.0.1"

# Authentication (REQUIRED in production)
mcp_auth_mode: ibmi
ibmi_http_auth_enabled: true
ibmi_auth_allow_http: false
ibmi_auth_token_expiry_seconds: 3600

# IBM i Database Connection (use Ansible Vault for sensitive data)
db2i_host: "{{ vault_db2i_host }}"
db2i_user: "{{ vault_db2i_user }}"
db2i_pass: "{{ vault_db2i_pass }}"
db2i_port: 8076
db2i_ignore_unauthorized: false

# Tool Configuration
tools_yaml_path: "{{ app_home }}/tools"
selected_toolsets: "performance,sys-admin"
yaml_auto_reload: false

# OpenTelemetry Configuration
otel_enabled: true
otel_service_name: "{{ app_name }}-production"
otel_exporter_otlp_traces_endpoint: "https://otlp.example.com/v1/traces"

# Performance Tuning
pm2_instances: 2
pm2_max_memory_restart: "500M"

# Security
firewall_allowed_ips:
  - "10.0.0.0/8"
  - "192.168.0.0/16"
```

### 6. Staging Variables: `ansible/inventory/group_vars/staging.yml`

```yaml
---
# ============================================================================
# Staging Environment Variables
# ============================================================================

deployment_environment: staging
node_env: development

# MCP Server Configuration
mcp_transport_type: http
mcp_log_level: debug
mcp_session_mode: auto
mcp_http_port: 3010
mcp_http_host: "0.0.0.0"  # Allow external access in staging

# Authentication (relaxed for staging)
mcp_auth_mode: none
ibmi_http_auth_enabled: false
ibmi_auth_allow_http: true

# IBM i Database Connection
db2i_host: "{{ vault_db2i_staging_host }}"
db2i_user: "{{ vault_db2i_staging_user }}"
db2i_pass: "{{ vault_db2i_staging_pass }}"
db2i_port: 8076
db2i_ignore_unauthorized: true

# Tool Configuration
tools_yaml_path: "{{ app_home }}/tools"
selected_toolsets: ""  # Load all toolsets
yaml_auto_reload: true

# OpenTelemetry Configuration
otel_enabled: true
otel_service_name: "{{ app_name }}-staging"

# Performance Tuning
pm2_instances: 1
pm2_max_memory_restart: "300M"
```

### 7. Common Role Tasks: `ansible/roles/common/tasks/main.yml`

```yaml
---
# ============================================================================
# Common Role - System Preparation
# ============================================================================

- name: Update package cache (Debian/Ubuntu)
  apt:
    update_cache: yes
    cache_valid_time: 3600
  when: ansible_os_family == "Debian"

- name: Update package cache (RedHat/CentOS)
  yum:
    update_cache: yes
  when: ansible_os_family == "RedHat"

- name: Install required system packages
  package:
    name:
      - git
      - curl
      - wget
      - build-essential  # Debian
      - gcc-c++          # RedHat
      - make
      - python3
      - python3-pip
      - openssl
      - ca-certificates
    state: present
  ignore_errors: yes  # Some packages may not exist on all distros

- name: Install essential build tools (Debian/Ubuntu)
  apt:
    name:
      - build-essential
      - libssl-dev
    state: present
  when: ansible_os_family == "Debian"

- name: Install essential build tools (RedHat/CentOS)
  yum:
    name:
      - gcc-c++
      - make
      - openssl-devel
    state: present
  when: ansible_os_family == "RedHat"

- name: Create application user
  user:
    name: "{{ app_user }}"
    group: "{{ app_group }}"
    system: yes
    create_home: yes
    home: "{{ app_home }}"
    shell: /bin/bash
    comment: "IBM i MCP Server application user"

- name: Create application directories
  file:
    path: "{{ item }}"
    state: directory
    owner: "{{ app_user }}"
    group: "{{ app_group }}"
    mode: "0755"
  loop:
    - "{{ app_home }}"
    - "{{ app_home }}/releases"
    - "{{ app_home }}/shared"
    - "{{ app_home }}/shared/logs"
    - "{{ app_home }}/shared/secrets"
    - "{{ backup_dir }}"

- name: Configure firewall (UFW - Debian/Ubuntu)
  ufw:
    rule: allow
    port: "{{ service_port }}"
    proto: tcp
    src: "{{ item }}"
  loop: "{{ firewall_allowed_ips }}"
  when:
    - firewall_enabled
    - ansible_os_family == "Debian"
    - firewall_allowed_ips | length > 0

- name: Configure firewall (firewalld - RedHat/CentOS)
  firewalld:
    port: "{{ service_port }}/tcp"
    permanent: yes
    state: enabled
    immediate: yes
  when:
    - firewall_enabled
    - ansible_os_family == "RedHat"

- name: Set timezone
  timezone:
    name: "{{ system_timezone | default('UTC') }}"

- name: Configure system limits
  pam_limits:
    domain: "{{ app_user }}"
    limit_type: "{{ item.type }}"
    limit_item: "{{ item.item }}"
    value: "{{ item.value }}"
  loop:
    - { type: 'soft', item: 'nofile', value: '65536' }
    - { type: 'hard', item: 'nofile', value: '65536' }
    - { type: 'soft', item: 'nproc', value: '4096' }
    - { type: 'hard', item: 'nproc', value: '4096' }
```

### 8. Node.js Role Tasks: `ansible/roles/nodejs/tasks/main.yml`

```yaml
---
# ============================================================================
# Node.js Role - Install Node.js and npm
# ============================================================================

- name: Add NodeSource repository (Debian/Ubuntu)
  shell: |
    curl -fsSL https://deb.nodesource.com/setup_{{ nodejs_version }}.x | bash -
  args:
    creates: /etc/apt/sources.list.d/nodesource.list
  when: ansible_os_family == "Debian"

- name: Add NodeSource repository (RedHat/CentOS)
  shell: |
    curl -fsSL https://rpm.nodesource.com/setup_{{ nodejs_version }}.x | bash -
  args:
    creates: /etc/yum.repos.d/nodesource-el.repo
  when: ansible_os_family == "RedHat"

- name: Install Node.js
  package:
    name: nodejs
    state: present

- name: Verify Node.js installation
  command: node --version
  register: node_version
  changed_when: false

- name: Display Node.js version
  debug:
    msg: "Node.js version: {{ node_version.stdout }}"

- name: Verify npm installation
  command: npm --version
  register: npm_version
  changed_when: false

- name: Display npm version
  debug:
    msg: "npm version: {{ npm_version.stdout }}"

- name: Install global npm packages
  npm:
    name: "{{ item }}"
    global: yes
    state: present
  loop: "{{ npm_global_packages }}"
  when: npm_global_packages is defined

- name: Configure npm registry
  command: npm config set registry {{ npm_registry }}
  become: yes
  become_user: "{{ app_user }}"
  when: npm_registry is defined
```

### 9. Application Role Tasks: `ansible/roles/ibmi-mcp-server/tasks/main.yml`

```yaml
---
# ============================================================================
# IBM i MCP Server Role - Application Deployment
# ============================================================================

- name: Include deployment strategy tasks
  include_tasks: "deploy_{{ deploy_strategy }}.yml"

- name: Build application
  include_tasks: build.yml

- name: Configure application
  include_tasks: configure.yml

- name: Setup systemd service
  include_tasks: service.yml

- name: Setup log rotation
  include_tasks: logrotate.yml

- name: Create backup
  include_tasks: backup.yml
  when: backup_enabled
```

### 10. Git Deployment: `ansible/roles/ibmi-mcp-server/tasks/deploy_git.yml`

```yaml
---
# ============================================================================
# Git Deployment Strategy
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
  become: yes
  become_user: "{{ app_user }}"

- name: Create symlink to current release
  file:
    src: "{{ release_path }}"
    dest: "{{ app_home }}/current"
    state: link
    owner: "{{ app_user }}"
    group: "{{ app_group }}"

- name: Link shared directories
  file:
    src: "{{ app_home }}/shared/{{ item }}"
    dest: "{{ release_path }}/server/{{ item }}"
    state: link
    owner: "{{ app_user }}"
    group: "{{ app_group }}"
  loop:
    - logs
    - secrets

- name: Remove old releases
  shell: |
    cd {{ app_home }}/releases
    ls -t | tail -n +{{ keep_releases + 1 }} | xargs -r rm -rf
  args:
    executable: /bin/bash
  when: keep_releases is defined
```

### 11. Build Tasks: `ansible/roles/ibmi-mcp-server/tasks/build.yml`

```yaml
---
# ============================================================================
# Build Application
# ============================================================================

- name: Install npm dependencies
  npm:
    path: "{{ app_home }}/current/server"
    state: present
    production: no
  become: yes
  become_user: "{{ app_user }}"
  environment:
    NODE_ENV: "{{ node_env }}"
  async: "{{ build_timeout }}"
  poll: 10

- name: Build TypeScript application
  command: npm run build
  args:
    chdir: "{{ app_home }}/current/server"
  become: yes
  become_user: "{{ app_user }}"
  environment:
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

- name: Set executable permissions on entry point
  file:
    path: "{{ app_home }}/current/server/dist/index.js"
    mode: "0755"
    owner: "{{ app_user }}"
    group: "{{ app_group }}"
```

### 12. Configuration Tasks: `ansible/roles/ibmi-mcp-server/tasks/configure.yml`

```yaml
---
# ============================================================================
# Configure Application
# ============================================================================

- name: Create .env file from template
  template:
    src: env.j2
    dest: "{{ app_home }}/current/.env"
    owner: "{{ app_user }}"
    group: "{{ app_group }}"
    mode: "0600"
  notify: restart ibmi-mcp-server

- name: Copy tool configurations
  synchronize:
    src: "{{ app_home }}/current/tools/"
    dest: "{{ app_home }}/current/tools/"
    recursive: yes
  delegate_to: "{{ inventory_hostname }}"
  become: yes
  become_user: "{{ app_user }}"

- name: Generate RSA keys for IBM i authentication
  block:
    - name: Check if private key exists
      stat:
        path: "{{ app_home }}/shared/secrets/private.pem"
      register: private_key

    - name: Generate RSA private key
      command: >
        openssl genpkey -algorithm RSA
        -out {{ app_home }}/shared/secrets/private.pem
        -pkeyopt rsa_keygen_bits:2048
      when: not private_key.stat.exists

    - name: Generate RSA public key
      command: >
        openssl rsa -pubout
        -in {{ app_home }}/shared/secrets/private.pem
        -out {{ app_home }}/shared/secrets/public.pem
      when: not private_key.stat.exists

    - name: Set key permissions
      file:
        path: "{{ item }}"
        owner: "{{ app_user }}"
        group: "{{ app_group }}"
        mode: "0600"
      loop:
        - "{{ app_home }}/shared/secrets/private.pem"
        - "{{ app_home }}/shared/secrets/public.pem"
  when: mcp_auth_mode == "ibmi"
```

### 13. Service Tasks: `ansible/roles/ibmi-mcp-server/tasks/service.yml`

```yaml
---
# ============================================================================
# Setup Systemd Service
# ============================================================================

- name: Create systemd service file
  template:
    src: systemd.service.j2
    dest: "/etc/systemd/system/{{ service_name }}.service"
    owner: root
    group: root
    mode: "0644"
  notify:
    - reload systemd
    - restart ibmi-mcp-server

- name: Enable and start service
  systemd:
    name: "{{ service_name }}"
    enabled: "{{ service_enabled }}"
    state: "{{ service_state }}"
    daemon_reload: yes
```

### 14. Log Rotation: `ansible/roles/ibmi-mcp-server/tasks/logrotate.yml`

```yaml
---
# ============================================================================
# Setup Log Rotation
# ============================================================================

- name: Create logrotate configuration
  copy:
    content: |
      {{ logs_dir }}/*.log {
          daily
          rotate {{ log_rotation_days }}
          maxsize {{ log_max_size }}
          compress
          delaycompress
          notifempty
          missingok
          create 0640 {{ app_user }} {{ app_group }}
          sharedscripts
          postrotate
              systemctl reload {{ service_name }} > /dev/null 2>&1 || true
          endscript
      }
    dest: "/etc/logrotate.d/{{ app_name }}"
    owner: root
    group: root
    mode: "0644"
```

### 15. Backup Tasks: `ansible/roles/ibmi-mcp-server/tasks/backup.yml`

```yaml
---
# ============================================================================
# Backup Configuration and Data
# ============================================================================

- name: Create backup directory
  file:
    path: "{{ backup_dir }}/{{ ansible_date_time.date }}"
    state: directory
    owner: "{{ app_user }}"
    group: "{{ app_group }}"
    mode: "0750"

- name: Backup .env file
  copy:
    src: "{{ app_home }}/current/.env"
    dest: "{{ backup_dir }}/{{ ansible_date_time.date }}/.env"
    remote_src: yes
    owner: "{{ app_user }}"
    group: "{{ app_group }}"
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
    executable: /bin/bash
```

### 16. Environment Template: `ansible/templates/env.j2`

```jinja2
# =============================================================================
# IBM i MCP Server - Environment Configuration
# Generated by Ansible on {{ ansible_date_time.iso8601 }}
# =============================================================================

# -----------------------------------------------------------------------------
# 🗄️ IBM i Database Connection
# -----------------------------------------------------------------------------
DB2i_HOST={{ db2i_host }}
DB2i_USER={{ db2i_user }}
DB2i_PASS={{ db2i_pass }}
DB2i_PORT={{ db2i_port }}
DB2i_IGNORE_UNAUTHORIZED={{ db2i_ignore_unauthorized | lower }}

# -----------------------------------------------------------------------------
# 🧩 YAML Tool Configuration
# -----------------------------------------------------------------------------
TOOLS_YAML_PATH={{ tools_yaml_path }}
{% if selected_toolsets is defined and selected_toolsets %}
SELECTED_TOOLSETS={{ selected_toolsets }}
{% endif %}
YAML_AUTO_RELOAD={{ yaml_auto_reload | lower }}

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
MCP_SESSION_MODE={{ mcp_session_mode }}

# -----------------------------------------------------------------------------
# 🔐 Authentication & Authorization
# -----------------------------------------------------------------------------
MCP_AUTH_MODE={{ mcp_auth_mode }}

{% if mcp_auth_mode == 'ibmi' %}
# IBM i HTTP Authentication
IBMI_HTTP_AUTH_ENABLED={{ ibmi_http_auth_enabled | lower }}
IBMI_AUTH_ALLOW_HTTP={{ ibmi_auth_allow_http | lower }}
IBMI_AUTH_TOKEN_EXPIRY_SECONDS={{ ibmi_auth_token_expiry_seconds }}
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
```

### 17. Systemd Service Template: `ansible/templates/systemd.service.j2`

```jinja2
[Unit]
Description=IBM i MCP Server
Documentation=https://github.com/IBM/ibmi-mcp-server
After=network.target

[Service]
Type=simple
User={{ app_user }}
Group={{ app_group }}
WorkingDirectory={{ app_home }}/current/server
Environment="NODE_ENV={{ node_env }}"
Environment="PATH=/usr/bin:/usr/local/bin"
ExecStart=/usr/bin/node {{ app_home }}/current/server/dist/index.js
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier={{ service_name }}

# Security hardening
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths={{ app_home }} {{ logs_dir }}

# Resource limits
LimitNOFILE=65536
LimitNPROC=4096

[Install]
WantedBy=multi-user.target
```

### 18. Handlers: `ansible/roles/ibmi-mcp-server/handlers/main.yml`

```yaml
---
# ============================================================================
# Handlers
# ============================================================================

- name: reload systemd
  systemd:
    daemon_reload: yes

- name: restart ibmi-mcp-server
  systemd:
    name: "{{ service_name }}"
    state: restarted

- name: reload ibmi-mcp-server
  systemd:
    name: "{{ service_name }}"
    state: reloaded
```

### 19. Health Check Script: `ansible/files/health-check.sh`

```bash
#!/bin/bash
# =============================================================================
# IBM i MCP Server - Health Check Script
# =============================================================================

set -e

SERVICE_NAME="${SERVICE_NAME:-ibmi-mcp-server}"
SERVICE_PORT="${SERVICE_PORT:-3010}"
SERVICE_HOST="${SERVICE_HOST:-127.0.0.1}"
MAX_RETRIES="${MAX_RETRIES:-5}"
RETRY_DELAY="${RETRY_DELAY:-10}"

echo "🔍 Checking IBM i MCP Server health..."

# Check if service is running
if ! systemctl is-active --quiet "$SERVICE_NAME"; then
    echo "❌ Service $SERVICE_NAME is not running"
    exit 1
fi

echo "✅ Service is running"

# Check HTTP endpoint
for i in $(seq 1 $MAX_RETRIES); do
    if curl -sf "http://${SERVICE_HOST}:${SERVICE_PORT}/health" > /dev/null; then
        echo "✅ Health endpoint is responding"
        
        # Get health status
        HEALTH_STATUS=$(curl -s "http://${SERVICE_HOST}:${SERVICE_PORT}/health" | jq -r '.status')
        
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

### 20. Ansible Vault Setup

Create encrypted variables for sensitive data:

```bash
# Create vault password file
echo "your-vault-password" > .vault_pass
chmod 600 .vault_pass

# Create encrypted variables file
ansible-vault create ansible/inventory/group_vars/vault.yml --vault-password-file .vault_pass
```

Content for `vault.yml`:

```yaml
---
# Production credentials
vault_db2i_host: "ibmi-prod.example.com"
vault_db2i_user: "PRODUSER"
vault_db2i_pass: "secure-password-here"

# Staging credentials
vault_db2i_staging_host: "ibmi-staging.example.com"
vault_db2i_staging_user: "STAGINGUSER"
vault_db2i_staging_pass: "staging-password-here"
```

## Usage Guide

### Initial Deployment

```bash
# 1. Clone the repository
git clone https://github.com/IBM/ibmi-mcp-server.git
cd ibmi-mcp-server

# 2. Setup Ansible vault
echo "your-vault-password" > ansible/.vault_pass
chmod 600 ansible/.vault_pass

# 3. Create encrypted credentials
ansible-vault create ansible/inventory/group_vars/vault.yml \
  --vault-password-file ansible/.vault_pass

# 4. Test connectivity
ansible -i ansible/inventory/production.ini ibmi_mcp_servers -m ping

# 5. Run deployment (dry-run first)
ansible-playbook -i ansible/inventory/production.ini ansible/deploy.yml \
  --vault-password-file ansible/.vault_pass --check

# 6. Deploy for real
ansible-playbook -i ansible/inventory/production.ini ansible/deploy.yml \
  --vault-password-file ansible/.vault_pass
```

### Update Deployment

```bash
# Update application only
ansible-playbook -i ansible/inventory/production.ini ansible/deploy.yml \
  --vault-password-file ansible/.vault_pass --tags update

# Update configuration only
ansible-playbook -i ansible/inventory/production.ini ansible/deploy.yml \
  --vault-password-file ansible/.vault_pass --tags config
```

### Rollback

```bash
# List available releases
ssh deploy@mcp-prod-01 "ls -lt /opt/ibmi-mcp-server/releases"

# Rollback to previous release
ssh deploy@mcp-prod-01 "ln -sfn /opt/ibmi-mcp-server/releases/TIMESTAMP /opt/ibmi-mcp-server/current"
ssh deploy@mcp-prod-01 "sudo systemctl restart ibmi-mcp-server"
```

### Monitoring

```bash
# Check service status
ansible -i ansible/inventory/production.ini ibmi_mcp_servers \
  -m systemd -a "name=ibmi-mcp-server state=started" --become

# View logs
ansible -i ansible/inventory/production.ini ibmi_mcp_servers \
  -m shell -a "journalctl -u ibmi-mcp-server -n 100 --no-pager" --become

# Run health check
ansible -i ansible/inventory/production.ini ibmi_mcp_servers \
  -m script -a "files/health-check.sh"
```

## Security Best Practices

1. **Use Ansible Vault** for all sensitive data (passwords, API keys)
2. **SSH Key Authentication** - disable password authentication
3. **Firewall Configuration** - restrict access to known IPs
4. **Regular Updates** - keep Node.js and system packages updated
5. **Log Monitoring** - implement centralized logging
6. **Backup Strategy** - automated backups with retention policy
7. **SSL/TLS** - use reverse proxy (nginx/Apache) with valid certificates
8. **Least Privilege** - run service as non-root user
9. **Resource Limits** - configure systemd resource constraints
10. **Audit Trail** - enable audit logging for compliance

## Troubleshooting

### Common Issues

1. **Build Failures**
   ```bash
   # Check Node.js version
   node --version  # Should be >= 20.0.0
   
   # Clear npm cache
   npm cache clean --force
   
   # Rebuild
   cd /opt/ibmi-mcp-server/current/server
   rm -rf node_modules dist
   npm install
   npm run build
   ```

2. **Service Won't Start**
   ```bash
   # Check service status
   systemctl status ibmi-mcp-server
   
   # View logs
   journalctl -u ibmi-mcp-server -n 100
   
   # Check configuration
   cd /opt/ibmi-mcp-server/current
   cat .env
   
   # Test manually
   sudo -u mcpserver node /opt/ibmi-mcp-server/current/server/dist/index.js
   ```

3. **Connection Issues**
   ```bash
   # Test IBM i connectivity
   curl -v http://ibmi-host:8076
   
   # Check firewall
   sudo ufw status
   sudo firewall-cmd --list-all
   
   # Test health endpoint
   curl http://localhost:3010/health
   ```

4. **Permission Issues**
   ```bash
   # Fix ownership
   sudo chown -R mcpserver:mcpserver /opt/ibmi-mcp-server
   
   # Fix permissions
   sudo chmod -R 755 /opt/ibmi-mcp-server
   sudo chmod 600 /opt/ibmi-mcp-server/current/.env
   ```

## Performance Tuning

### System Level

```yaml
# Add to group_vars/production.yml
kernel_parameters:
  - { name: 'net.core.somaxconn', value: '4096' }
  - { name: 'net.ipv4.tcp_max_syn_backlog', value: '8192' }
  - { name: 'net.ipv4.ip_local_port_range', value: '1024 65535' }
  - { name: 'fs.file-max', value: '2097152' }
```

### Application Level

```yaml
# PM2 configuration for clustering
pm2_config:
  instances: 4  # Number of CPU cores
  exec_mode: cluster
  max_memory_restart: 500M
  min_uptime: 10s
  max_restarts: 10
  autorestart: true
  watch: false
```

## Maintenance Tasks

### Regular Maintenance

```bash
# Weekly: Update system packages
ansible-playbook -i ansible/inventory/production.ini \
  ansible/maintenance/update-packages.yml

# Monthly: Rotate logs manually
ansible-playbook -i ansible/inventory/production.ini \
  ansible/maintenance/rotate-logs.yml

# Quarterly: Security audit
ansible-playbook -i ansible/inventory/production.ini \
  ansible/maintenance/security-audit.yml
```

### Backup and Restore

```bash
# Manual backup
ansible-playbook -i ansible/inventory/production.ini \
  ansible/deploy.yml --tags backup

# Restore from backup
ansible-playbook -i ansible/inventory/production.ini \
  ansible/maintenance/restore.yml \
  -e "backup_date=2024-12-01"
```

## Next Steps

1. **Switch to Code Mode** to implement these files
2. **Test in staging** environment first
3. **Document custom configurations** for your environment
4. **Setup monitoring** and alerting
5. **Create runbooks** for common operations
6. **Implement CI/CD** pipeline integration

## Additional Resources

- [Ansible Best Practices](https://docs.ansible.com/ansible/latest/user_guide/playbooks_best_practices.html)
- [IBM i MCP Server Documentation](https://github.com/IBM/ibmi-mcp-server)
- [Systemd Service Management](https://www.freedesktop.org/software/systemd/man/systemd.service.html)
- [Node.js Production Best Practices](https://nodejs.org/en/docs/guides/nodejs-docker-webapp/)