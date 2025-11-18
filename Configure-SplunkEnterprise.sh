#!/bin/bash
#
# Splunk Enterprise Configuration Script
# Configures indexes, inputs, user roles, and essential settings for receiving forwarder data
# Run this on your Oracle Linux 9 Splunk Enterprise server
#

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

print_info() { echo -e "${CYAN}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
print_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Check if running as splunk user or root
if [[ $EUID -ne 0 ]] && [[ $(whoami) != "splunk" ]]; then
   print_error "This script must be run as root or splunk user"
   exit 1
fi

SPLUNK_HOME="${SPLUNK_HOME:-/opt/splunk}"
SPLUNK_USER="${SPLUNK_USER:-sysadmin}"
SPLUNK_PASS="${1:-}"

if [[ -z "$SPLUNK_PASS" ]]; then
    print_error "Usage: $0 <admin_password>"
    print_info "Example: $0 MyAdminPassword123"
    exit 1
fi

print_info "=== Splunk Enterprise Configuration Script ==="
print_info "Splunk Home: $SPLUNK_HOME"

# Verify Splunk is installed
if [[ ! -d "$SPLUNK_HOME" ]]; then
    print_error "Splunk not found at $SPLUNK_HOME"
    exit 1
fi

# Check if Splunk is running
if ! $SPLUNK_HOME/bin/splunk status | grep -q "splunkd is running"; then
    print_warning "Splunk is not running. Starting Splunk..."
    $SPLUNK_HOME/bin/splunk start
    sleep 10
fi

print_success "Splunk is running"

# Function to run Splunk CLI commands
splunk_cmd() {
    $SPLUNK_HOME/bin/splunk "$@" -auth $SPLUNK_USER:$SPLUNK_PASS
}

print_info ""
print_info "=== Creating Indexes ==="

# Create indexes with appropriate settings
# Retention and size can be adjusted based on your requirements

print_info "Creating 'windows' index for Windows event logs..."
splunk_cmd add index windows \
    -maxTotalDataSizeMB 102400 \
    -frozenTimePeriodInSecs 2592000 \
    -maxHotBuckets 10 \
    -maxDataSize auto_high_volume \
    -homePath \$SPLUNK_DB/windows/db \
    -coldPath \$SPLUNK_DB/windows/colddb \
    -thawedPath \$SPLUNK_DB/windows/thaweddb || print_warning "Windows index may already exist"

print_info "Creating 'sysmon' index for Sysmon events..."
splunk_cmd add index sysmon \
    -maxTotalDataSizeMB 51200 \
    -frozenTimePeriodInSecs 2592000 \
    -maxHotBuckets 10 \
    -maxDataSize auto_high_volume \
    -homePath \$SPLUNK_DB/sysmon/db \
    -coldPath \$SPLUNK_DB/sysmon/colddb \
    -thawedPath \$SPLUNK_DB/sysmon/thaweddb || print_warning "Sysmon index may already exist"

print_info "Creating 'linux' index for Linux system logs..."
splunk_cmd add index linux \
    -maxTotalDataSizeMB 51200 \
    -frozenTimePeriodInSecs 2592000 \
    -maxHotBuckets 10 \
    -maxDataSize auto_high_volume \
    -homePath \$SPLUNK_DB/linux/db \
    -coldPath \$SPLUNK_DB/linux/colddb \
    -thawedPath \$SPLUNK_DB/linux/thaweddb || print_warning "Linux index may already exist"

print_info "Creating 'network' index for network device logs..."
splunk_cmd add index network \
    -maxTotalDataSizeMB 20480 \
    -frozenTimePeriodInSecs 2592000 \
    -maxHotBuckets 6 \
    -maxDataSize auto \
    -homePath \$SPLUNK_DB/network/db \
    -coldPath \$SPLUNK_DB/network/colddb \
    -thawedPath \$SPLUNK_DB/network/thaweddb || print_warning "Network index may already exist"

print_info "Creating 'web' index for web server logs..."
splunk_cmd add index web \
    -maxTotalDataSizeMB 20480 \
    -frozenTimePeriodInSecs 2592000 \
    -maxHotBuckets 6 \
    -maxDataSize auto_high_volume \
    -homePath \$SPLUNK_DB/web/db \
    -coldPath \$SPLUNK_DB/web/colddb \
    -thawedPath \$SPLUNK_DB/web/thaweddb || print_warning "Web index may already exist"

print_info "Creating 'iis' index for IIS logs..."
splunk_cmd add index iis \
    -maxTotalDataSizeMB 20480 \
    -frozenTimePeriodInSecs 2592000 \
    -maxHotBuckets 6 \
    -maxDataSize auto_high_volume \
    -homePath \$SPLUNK_DB/iis/db \
    -coldPath \$SPLUNK_DB/iis/colddb \
    -thawedPath \$SPLUNK_DB/iis/thaweddb || print_warning "IIS index may already exist"

print_info "Creating 'security' index for consolidated security events..."
splunk_cmd add index security \
    -maxTotalDataSizeMB 51200 \
    -frozenTimePeriodInSecs 7776000 \
    -maxHotBuckets 10 \
    -maxDataSize auto_high_volume \
    -homePath \$SPLUNK_DB/security/db \
    -coldPath \$SPLUNK_DB/security/colddb \
    -thawedPath \$SPLUNK_DB/security/thaweddb || print_warning "Security index may already exist"

print_success "Indexes created/verified"

print_info ""
print_info "=== Enabling Data Receiving ==="

# Enable receiving on port 9997 for forwarders
print_info "Enabling receiving on port 9997..."
splunk_cmd enable listen 9997 -auth $SPLUNK_USER:$SPLUNK_PASS || print_warning "Port 9997 may already be enabled"

print_success "Receiving enabled on port 9997"

print_info ""
print_info "=== Configuring Syslog Input ==="

# Create inputs.conf for syslog receiving
mkdir -p $SPLUNK_HOME/etc/system/local

# Check if syslog inputs already exist in inputs.conf
if ! grep -q "\[udp://514\]" $SPLUNK_HOME/etc/system/local/inputs.conf 2>/dev/null; then
    print_info "Configuring UDP syslog input on port 514..."
    cat >> $SPLUNK_HOME/etc/system/local/inputs.conf << 'EOF'

# UDP Syslog input for network devices (VyOS, firewalls)
[udp://514]
disabled = false
sourcetype = syslog
index = network
connection_host = ip
no_appending_timestamp = true

EOF
fi

if ! grep -q "\[tcp://514\]" $SPLUNK_HOME/etc/system/local/inputs.conf 2>/dev/null; then
    print_info "Configuring TCP syslog input on port 514..."
    cat >> $SPLUNK_HOME/etc/system/local/inputs.conf << 'EOF'

# TCP Syslog input for network devices (more reliable)
[tcp://514]
disabled = false
sourcetype = syslog
index = network
connection_host = ip
no_appending_timestamp = true

EOF
fi

# Set proper permissions
chown splunk:splunk $SPLUNK_HOME/etc/system/local/inputs.conf 2>/dev/null || true

print_success "Syslog inputs configured"

print_info ""
print_info "=== Configuring Firewall ==="

# Configure firewalld
if command -v firewall-cmd &> /dev/null && systemctl is-active --quiet firewalld; then
    print_info "Configuring firewalld rules..."
    
    # Splunk web (8000)
    firewall-cmd --permanent --add-port=8000/tcp
    
    # Splunk management (8089)
    firewall-cmd --permanent --add-port=8089/tcp
    
    # Splunk receiving from forwarders (9997)
    firewall-cmd --permanent --add-port=9997/tcp
    
    # Syslog (514 UDP and TCP)
    firewall-cmd --permanent --add-port=514/tcp
    firewall-cmd --permanent --add-port=514/udp
    
    # Deployment server (8089 already added above)
    
    # KV Store (8191) - for distributed search
    firewall-cmd --permanent --add-port=8191/tcp
    
    # Reload firewall
    firewall-cmd --reload
    
    print_success "Firewall rules configured"
else
    print_warning "firewalld not active. Please configure firewall manually:"
    print_info "  Required ports: 8000/tcp, 8089/tcp, 9997/tcp, 514/tcp, 514/udp"
fi

print_info ""
print_info "=== Configuring SELinux (if enabled) ==="

if command -v getenforce &> /dev/null && [[ $(getenforce) != "Disabled" ]]; then
    print_info "SELinux is enabled. Configuring ports..."
    
    # Allow Splunk to bind to privileged ports (514)
    semanage port -a -t splunkd_port_t -p tcp 514 2>/dev/null || \
    semanage port -m -t splunkd_port_t -p tcp 514 2>/dev/null || \
    print_warning "Could not configure SELinux for TCP/514"
    
    semanage port -a -t splunkd_port_t -p udp 514 2>/dev/null || \
    semanage port -m -t splunkd_port_t -p udp 514 2>/dev/null || \
    print_warning "Could not configure SELinux for UDP/514"
    
    print_success "SELinux configured"
else
    print_info "SELinux is disabled or not present"
fi

print_info ""
print_info "=== Setting Index Permissions ==="

# Set appropriate permissions for index directories
chown -R splunk:splunk $SPLUNK_HOME/var/lib/splunk 2>/dev/null || true
chmod -R 755 $SPLUNK_HOME/var/lib/splunk 2>/dev/null || true

print_success "Permissions set"

print_info ""
print_info "=== Configuring Global Settings ==="

# Create/update server.conf with useful defaults
cat > $SPLUNK_HOME/etc/system/local/server.conf << EOF
[general]
serverName = $(hostname -f)
site = site1

[diskUsage]
# Alert when disk usage exceeds 95%
minFreeSpace = 5000

[license]
# License settings

[clustering]
# Clustering settings if needed in the future

[replication_port://9887]
# Replication port for clustering

EOF

chown splunk:splunk $SPLUNK_HOME/etc/system/local/server.conf

print_success "Server configuration updated"

print_info ""
print_info "=== Creating Useful Search Macros ==="

# Create macros.conf with useful search macros
mkdir -p $SPLUNK_HOME/etc/system/local
cat > $SPLUNK_HOME/etc/system/local/macros.conf << 'EOF'
# Security-focused search macros

[windows_security]
definition = index=windows sourcetype=WinEventLog:Security
iseval = 0

[windows_authentication]
definition = index=windows EventCode IN (4624, 4625, 4634, 4647, 4648, 4768, 4769, 4771, 4776)
iseval = 0

[windows_failed_logins]
definition = index=windows EventCode=4625
iseval = 0

[windows_successful_logins]
definition = index=windows EventCode=4624
iseval = 0

[sysmon_process_creation]
definition = index=sysmon EventCode=1
iseval = 0

[sysmon_network_connection]
definition = index=sysmon EventCode=3
iseval = 0

[linux_authentication]
definition = index=linux sourcetype=linux_secure
iseval = 0

[linux_failed_ssh]
definition = index=linux sourcetype=linux_secure "Failed password"
iseval = 0

[linux_successful_ssh]
definition = index=linux sourcetype=linux_secure "Accepted password" OR "Accepted publickey"
iseval = 0

[all_security_events]
definition = index=windows OR index=sysmon OR index=linux OR index=security
iseval = 0

EOF

chown splunk:splunk $SPLUNK_HOME/etc/system/local/macros.conf

print_success "Search macros created"

print_info ""
print_info "=== Restarting Splunk to Apply Changes ==="

splunk_cmd restart

print_info "Waiting for Splunk to restart..."
sleep 15

# Wait for Splunk to be fully up
TIMEOUT=60
COUNTER=0
until $SPLUNK_HOME/bin/splunk status | grep -q "splunkd is running"; do
    sleep 2
    COUNTER=$((COUNTER + 2))
    if [[ $COUNTER -gt $TIMEOUT ]]; then
        print_error "Splunk failed to start within $TIMEOUT seconds"
        exit 1
    fi
done

print_success "Splunk restarted successfully"

print_info ""
print_info "=== Verifying Configuration ==="

# List indexes
print_info "Verifying indexes..."
splunk_cmd list index | grep -E "windows|sysmon|linux|network|web|iis|security" || print_warning "Could not verify indexes"

# Check listening ports
print_info "Verifying listening ports..."
splunk_cmd list inputstatus -auth $SPLUNK_USER:$SPLUNK_PASS | grep -E "9997|514" || print_warning "Could not verify ports"

print_info ""
print_info "=== Configuration Summary ==="
print_success "Splunk Enterprise is configured and ready!"
print_info ""
print_info "Indexes Created:"
print_info "  - windows    : Windows Event Logs (100GB retention)"
print_info "  - sysmon     : Sysmon Events (50GB retention)"
print_info "  - linux      : Linux System Logs (50GB retention)"
print_info "  - network    : Network Device Logs (20GB retention)"
print_info "  - web        : Web Server Logs (20GB retention)"
print_info "  - iis        : IIS Logs (20GB retention)"
print_info "  - security   : Security Events (50GB retention)"
print_info ""
print_info "Listening Ports:"
print_info "  - 8000/tcp   : Splunk Web Interface"
print_info "  - 8089/tcp   : Management/API Port"
print_info "  - 9997/tcp   : Forwarder Data Receiving"
print_info "  - 514/tcp    : Syslog (TCP)"
print_info "  - 514/udp    : Syslog (UDP)"
print_info ""
print_info "Data Retention:"
print_info "  - Most indexes: 30 days (2,592,000 seconds)"
print_info "  - Security index: 90 days (7,776,000 seconds)"
print_info ""
print_info "Next Steps:"
print_info "  1. Access Splunk Web: http://$(hostname -f):8000"
print_info "  2. Deploy forwarders using: .\Deploy-SplunkForwarders.ps1 -SplunkIndexer $(hostname -I | awk '{print $1}')"
print_info "  3. Verify data ingestion: index=* | stats count by host, index"
print_info "  4. Configure users and roles in Splunk Web"
print_info "  5. Set up alerts and dashboards"
print_info ""
print_warning "Security Recommendations:"
print_info "  - Change the admin password immediately via Splunk Web"
print_info "  - Enable SSL/TLS for Splunk Web (Settings > Server settings > General settings)"
print_info "  - Configure LDAP/AD authentication if available"
print_info "  - Review and adjust index retention policies based on compliance requirements"
print_info "  - Set up email alert actions"
print_info ""
print_success "Configuration completed successfully!"
