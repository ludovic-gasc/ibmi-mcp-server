# IBM i MCP Server - Ansible Deployment

This directory contains Ansible playbooks and roles for deploying the IBM i MCP Server on IBM i systems using PASE (Portable Application Solutions Environment).

## Prerequisites

### On IBM i System

1. **SSH Access**: SSH server must be running
   ```bash
   STRTCPSVR SERVER(*SSHD)
   ```

2. **IBM i Open Source**: yum package manager installed
   - Download from: https://public.dhe.ibm.com/software/ibmi/products/pase/rpms/

3. **Mapepire Server**: Installed and running
   ```bash
   yum install mapepire-server service-commander
   sc start mapepire
   ```

4. **User Profile**: With appropriate authorities to QSYS2 and IFS

### On Ansible Control Node

1. Ansible 2.9 or higher
2. SSH key-based authentication configured
3. Python 3.6 or higher

## Quick Start

### 1. Setup Credentials

```bash
# Create vault password file
echo "your-vault-password" > .vault_pass
chmod 600 .vault_pass

# Create encrypted credentials
ansible-vault create inventory/group_vars/vault.yml --vault-password-file .vault_pass
```

Add your credentials to `vault.yml`:
```yaml
---
vault_db2i_user: "YOURUSER"
vault_db2i_pass: "yourpassword"
vault_db2i_staging_user: "STAGINGUSER"
vault_db2i_staging_pass: "stagingpassword"
```

### 2. Configure Inventory

Edit `inventory/ibmi-production.ini` with your IBM i system details:
```ini
[ibmi_systems]
ibmi-prod ansible_host=your-ibmi-hostname.com ansible_user=YOURUSER
```

### 3. Test Connectivity

```bash
ansible -i inventory/ibmi-production.ini ibmi_systems -m ping
```

### 4. Deploy

```bash
# Dry run first
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass --check

# Actual deployment
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass
```

## Directory Structure

```
ansible/
├── deploy-ibmi.yml              # Main deployment playbook
├── inventory/
│   ├── ibmi-production.ini      # Production inventory
│   ├── ibmi-staging.ini         # Staging inventory
│   └── group_vars/
│       ├── ibmi_all.yml         # Common variables
│       ├── ibmi_production.yml  # Production variables
│       ├── ibmi_staging.yml     # Staging variables
│       └── vault.yml.example    # Credentials template
├── roles/
│   ├── ibmi-prerequisites/      # System preparation
│   ├── ibmi-nodejs/             # Node.js installation
│   ├── ibmi-mapepire/           # Mapepire setup
│   ├── ibmi-mcp-server/         # Application deployment
│   └── ibmi-service/            # Service Commander setup
├── files/
│   └── health-check.sh          # Health check script
└── README.md                    # This file
```

## Usage

### Deploy to Production

```bash
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass
```

### Deploy to Staging

```bash
ansible-playbook -i inventory/ibmi-staging.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass
```

### Update Existing Deployment

```bash
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass --tags update
```

### Deploy Specific Components

```bash
# Only prepare system
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass --tags prepare

# Only deploy application
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass --tags deploy

# Only configure service
ansible-playbook -i inventory/ibmi-production.ini deploy-ibmi.yml \
  --vault-password-file .vault_pass --tags service
```

## Service Management

### Using Service Commander on IBM i

```bash
# SSH to IBM i
ssh user@ibmi-hostname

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

### Using Ansible

```bash
# Check service status
ansible -i inventory/ibmi-production.ini ibmi_systems \
  -m command -a "/QOpenSys/pkgs/bin/sc status ibmi-mcp-server"

# Restart service
ansible -i inventory/ibmi-production.ini ibmi_systems \
  -m command -a "/QOpenSys/pkgs/bin/sc restart ibmi-mcp-server"

# View logs
ansible -i inventory/ibmi-production.ini ibmi_systems \
  -m command -a "tail -n 100 /opt/ibmi-mcp-server/logs/stdout.log"
```

## Configuration

### Environment Variables

Edit `inventory/group_vars/ibmi_production.yml` or `ibmi_staging.yml` to customize:

- `mcp_log_level`: Logging level (debug, info, warn, error)
- `mcp_auth_mode`: Authentication mode (none, ibmi)
- `service_port`: HTTP port (default: 3010)
- `selected_toolsets`: Comma-separated list of toolsets to load
- `otel_enabled`: Enable OpenTelemetry observability

### Application Settings

Common settings in `inventory/group_vars/ibmi_all.yml`:

- `app_home`: Installation directory (default: /opt/ibmi-mcp-server)
- `nodejs_package`: Node.js version (default: nodejs20)
- `build_timeout`: Build timeout in seconds (default: 900)
- `keep_releases`: Number of releases to keep (default: 3)

## Troubleshooting

### Check Deployment Status

```bash
# Verify service is running
ansible -i inventory/ibmi-production.ini ibmi_systems \
  -m command -a "/QOpenSys/pkgs/bin/sc status ibmi-mcp-server"

# Check health endpoint
ansible -i inventory/ibmi-production.ini ibmi_systems \
  -m command -a "curl -s http://localhost:3010/health"

# Run health check script
ansible -i inventory/ibmi-production.ini ibmi_systems \
  -m script -a "files/health-check.sh"
```

### View Logs

```bash
# Service logs
ssh user@ibmi-hostname "tail -f /opt/ibmi-mcp-server/logs/stdout.log"

# Error logs
ssh user@ibmi-hostname "tail -f /opt/ibmi-mcp-server/logs/stderr.log"

# Service Commander logs
ssh user@ibmi-hostname "sc logs ibmi-mcp-server"
```

### Common Issues

1. **Build Failures**
   - Check Node.js version: `/QOpenSys/pkgs/bin/node --version`
   - Clear npm cache: `/QOpenSys/pkgs/bin/npm cache clean --force`
   - Check disk space: `df -h /opt`

2. **Service Won't Start**
   - Check service status: `sc status ibmi-mcp-server`
   - View error logs: `sc logs ibmi-mcp-server`
   - Test manually: `cd /opt/ibmi-mcp-server/current/server && /QOpenSys/pkgs/bin/node dist/index.js`

3. **Mapepire Connection Issues**
   - Check Mapepire status: `sc status mapepire`
   - Start Mapepire: `sc start mapepire`
   - Test connectivity: `curl http://localhost:8076`

4. **Permission Issues**
   - Check IFS permissions: `ls -la /opt/ibmi-mcp-server`
   - Fix ownership: `chown -R YOURUSER /opt/ibmi-mcp-server`

## Rollback

To rollback to a previous release:

```bash
# SSH to IBM i
ssh user@ibmi-hostname

# List available releases
ls -lt /opt/ibmi-mcp-server/releases

# Switch to previous release
ln -sfn /opt/ibmi-mcp-server/releases/TIMESTAMP /opt/ibmi-mcp-server/current

# Restart service
sc restart ibmi-mcp-server
```

## Security

### Best Practices

1. **Use Ansible Vault** for all sensitive data
2. **SSH Key Authentication** - disable password authentication
3. **Firewall Rules** - restrict access to known IPs
4. **HTTPS/TLS** - use reverse proxy with valid certificates in production
5. **Regular Updates** - keep Node.js and system packages updated
6. **Audit Logging** - enable and monitor service logs

### Vault Management

```bash
# Edit encrypted file
ansible-vault edit inventory/group_vars/vault.yml --vault-password-file .vault_pass

# View encrypted file
ansible-vault view inventory/group_vars/vault.yml --vault-password-file .vault_pass

# Rekey (change password)
ansible-vault rekey inventory/group_vars/vault.yml --vault-password-file .vault_pass
```

## Backup and Recovery

### Manual Backup

```bash
# Backup application
ssh user@ibmi-hostname "tar -czf /QOpenSys/var/backups/ibmi-mcp-server-$(date +%Y%m%d).tar.gz /opt/ibmi-mcp-server/current"

# Backup configuration
ssh user@ibmi-hostname "cp /opt/ibmi-mcp-server/current/.env /QOpenSys/var/backups/env-$(date +%Y%m%d).backup"
```

### Restore

```bash
# Restore from backup
ssh user@ibmi-hostname "cd /opt/ibmi-mcp-server && tar -xzf /QOpenSys/var/backups/ibmi-mcp-server-20241201.tar.gz"

# Restore configuration
ssh user@ibmi-hostname "cp /QOpenSys/var/backups/env-20241201.backup /opt/ibmi-mcp-server/current/.env"

# Restart service
ssh user@ibmi-hostname "sc restart ibmi-mcp-server"
```

## Additional Resources

- [IBM i MCP Server Documentation](../README.md)
- [IBM i Open Source](https://ibmi-oss-docs.readthedocs.io/)
- [Mapepire Documentation](https://mapepire-ibmi.github.io/)
- [Service Commander](https://github.com/ThePrez/ServiceCommander-IBMi)
- [Ansible Documentation](https://docs.ansible.com/)

## Support

For issues and questions:
- GitHub Issues: https://github.com/IBM/ibmi-mcp-server/issues
- Documentation: https://ibm-d95bab6e.mintlify.app/