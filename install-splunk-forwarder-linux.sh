#!/bin/bash
#
# Splunk Universal Forwarder Installation Script for Linux
# Supports Ubuntu, Fedora, and Oracle Linux
# Configures auditd, PAM, syslog, and other critical logs
#

set -e

# Configuration Variables
SPLUNK_VERSION="9.1.1"
SPLUNK_BUILD="64e843ea36b1"
SPLUNK_INDEXER="${1:-}"
INDEXER_PORT="${2:-9997}"
DEPLOYMENT_SERVER="${3:-}"
SPLUNK_PASSWORD="${SPLUNK_PASSWORD:-ChangeMeNow!123}"
SPLUNK_HOME="/opt/splunkforwarder"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Function to print colored output
print_info() {
    echo -e "${CYAN}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check if running as root
if [[ $EUID -ne 0 ]]; then
   print_error "This script must be run as root"
   exit 1
fi

# Check if indexer is provided
if [[ -z "$SPLUNK_INDEXER" ]]; then
    print_error "Usage: $0 <SPLUNK_INDEXER_IP> [INDEXER_PORT] [DEPLOYMENT_SERVER]"
    print_info "Example: $0 192.168.1.100 9997"
    exit 1
fi

print_info "=== Splunk Universal Forwarder Installation Script ==="
print_info "Indexer: $SPLUNK_INDEXER:$INDEXER_PORT"
print_info "Hostname: $(hostname -f)"

# Detect OS
if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    OS=$ID
    VERSION=$VERSION_ID
else
    print_error "Cannot detect OS"
    exit 1
fi

print_info "Detected OS: $OS $VERSION"

# Determine package type and download URL
case $OS in
    ubuntu|debian)
        PKG_TYPE="deb"
        INSTALLER="splunkforwarder-${SPLUNK_VERSION}-${SPLUNK_BUILD}-linux-2.6-amd64.deb"
        DOWNLOAD_URL="https://download.splunk.com/products/universalforwarder/releases/${SPLUNK_VERSION}/linux/${INSTALLER}"
        ;;
    fedora|rhel|centos|ol)
        PKG_TYPE="rpm"
        INSTALLER="splunkforwarder-${SPLUNK_VERSION}-${SPLUNK_BUILD}-linux-2.6-x86_64.rpm"
        DOWNLOAD_URL="https://download.splunk.com/products/universalforwarder/releases/${SPLUNK_VERSION}/linux/${INSTALLER}"
        ;;
    *)
        print_error "Unsupported OS: $OS"
        exit 1
        ;;
esac

# Function to find local installer
find_local_installer() {
    local search_paths=(
        "./${INSTALLER}"
        "../${INSTALLER}"
        "./installers/${INSTALLER}"
        "/tmp/${INSTALLER}"
        "/opt/installers/${INSTALLER}"
        "$(dirname $0)/${INSTALLER}"
        "$(dirname $0)/installers/${INSTALLER}"
    )
    
    print_info "Checking for local installer..."
    
    for path in "${search_paths[@]}"; do
        if [[ -f "$path" ]]; then
            print_success "Found local installer: $path"
            echo "$path"
            return 0
        fi
    done
    
    # Search for any matching installer in current directory
    local found=$(find . -maxdepth 2 -name "splunkforwarder-*.${PKG_TYPE}" 2>/dev/null | head -n 1)
    if [[ -n "$found" ]]; then
        print_success "Found installer: $found"
        echo "$found"
        return 0
    fi
    
    return 1
}

# Check if Splunk is already installed
if [[ -d "$SPLUNK_HOME" ]]; then
    print_warning "Splunk Universal Forwarder already installed at $SPLUNK_HOME"
    read -p "Do you want to reinstall? (y/n): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        print_info "Installation cancelled"
        exit 0
    fi
    
    print_info "Stopping Splunk..."
    $SPLUNK_HOME/bin/splunk stop || true
    
    print_info "Removing existing installation..."
    case $PKG_TYPE in
        deb)
            dpkg --purge splunkforwarder || true
            ;;
        rpm)
            rpm -e splunkforwarder || true
            ;;
    esac
    
    rm -rf $SPLUNK_HOME
fi

# Check for local installer first
LOCAL_INSTALLER=$(find_local_installer)
INSTALLER_PATH=""

if [[ -n "$LOCAL_INSTALLER" ]]; then
    print_success "Using local installer"
    INSTALLER_PATH="$LOCAL_INSTALLER"
else
    # No local installer, need to download
    print_info "No local installer found. Attempting download..."
    TEMP_DIR=$(mktemp -d)
    cd $TEMP_DIR
    
    if command -v wget &> /dev/null; then
        if ! wget -O $INSTALLER $DOWNLOAD_URL; then
            print_error "Failed to download installer"
            print_warning "Please download manually from: $DOWNLOAD_URL"
            print_info "Or place the installer in one of these locations:"
            print_info "  - ./installers/${INSTALLER}"
            print_info "  - /tmp/${INSTALLER}"
            print_info "  - /opt/installers/${INSTALLER}"
            rm -rf $TEMP_DIR
            exit 1
        fi
    elif command -v curl &> /dev/null; then
        if ! curl -L -o $INSTALLER $DOWNLOAD_URL; then
            print_error "Failed to download installer"
            print_warning "Please download manually from: $DOWNLOAD_URL"
            print_info "Or place the installer in one of these locations:"
            print_info "  - ./installers/${INSTALLER}"
            print_info "  - /tmp/${INSTALLER}"
            print_info "  - /opt/installers/${INSTALLER}"
            rm -rf $TEMP_DIR
            exit 1
        fi
    else
        print_error "Neither wget nor curl is available"
        print_warning "Please install wget or curl, or download manually from: $DOWNLOAD_URL"
        print_info "Then place the installer in one of these locations:"
        print_info "  - ./installers/${INSTALLER}"
        print_info "  - /tmp/${INSTALLER}"
        print_info "  - /opt/installers/${INSTALLER}"
        exit 1
    fi
    
    INSTALLER_PATH="${TEMP_DIR}/${INSTALLER}"
fi

if [[ ! -f "$INSTALLER_PATH" ]]; then
    print_error "Installer not found: $INSTALLER_PATH"
    exit 1
fi

print_success "Installer ready: $INSTALLER_PATH"

# Install Splunk Universal Forwarder
print_info "Installing Splunk Universal Forwarder..."

case $PKG_TYPE in
    deb)
        dpkg -i "$INSTALLER_PATH"
        ;;
    rpm)
        rpm -ivh "$INSTALLER_PATH"
        ;;
esac

print_success "Installation completed"

# Start Splunk and accept license
print_info "Starting Splunk and accepting license..."
$SPLUNK_HOME/bin/splunk start --accept-license --answer-yes --no-prompt --seed-passwd "$SPLUNK_PASSWORD"

# Enable boot start
print_info "Enabling Splunk to start at boot..."
$SPLUNK_HOME/bin/splunk enable boot-start

# Configure forwarding
print_info "Configuring forwarding to indexer..."
$SPLUNK_HOME/bin/splunk add forward-server $SPLUNK_INDEXER:$INDEXER_PORT -auth admin:$SPLUNK_PASSWORD

# Configure deployment server if provided
if [[ -n "$DEPLOYMENT_SERVER" ]]; then
    print_info "Configuring deployment server..."
    $SPLUNK_HOME/bin/splunk set deploy-poll $DEPLOYMENT_SERVER:8089 -auth admin:$SPLUNK_PASSWORD
fi

# Create inputs.conf for Linux monitoring
print_info "Configuring inputs for Linux logs..."

mkdir -p $SPLUNK_HOME/etc/system/local

cat > $SPLUNK_HOME/etc/system/local/inputs.conf << 'EOF'
[default]
host = $decideOnStartup

# Monitor /var/log/messages (RHEL/Fedora/Oracle Linux)
[monitor:///var/log/messages]
disabled = false
index = linux
sourcetype = linux_messages_syslog

# Monitor /var/log/syslog (Ubuntu/Debian)
[monitor:///var/log/syslog]
disabled = false
index = linux
sourcetype = syslog

# Monitor auth.log (Ubuntu/Debian)
[monitor:///var/log/auth.log]
disabled = false
index = linux
sourcetype = linux_secure

# Monitor secure log (RHEL/Fedora/Oracle Linux)
[monitor:///var/log/secure]
disabled = false
index = linux
sourcetype = linux_secure

# Monitor auditd logs
[monitor:///var/log/audit/audit.log]
disabled = false
index = linux
sourcetype = linux_audit

# Monitor cron logs
[monitor:///var/log/cron]
disabled = false
index = linux
sourcetype = syslog

# Monitor system daemon logs
[monitor:///var/log/daemon.log]
disabled = false
index = linux
sourcetype = syslog

# Monitor kernel logs
[monitor:///var/log/kern.log]
disabled = false
index = linux
sourcetype = syslog

# Monitor boot logs
[monitor:///var/log/boot.log]
disabled = false
index = linux
sourcetype = syslog

# Monitor DNF/YUM logs (RHEL/Fedora/Oracle Linux)
[monitor:///var/log/dnf.log]
disabled = false
index = linux
sourcetype = linux_package_manager

[monitor:///var/log/yum.log]
disabled = false
index = linux
sourcetype = linux_package_manager

# Monitor APT logs (Ubuntu/Debian)
[monitor:///var/log/apt/history.log]
disabled = false
index = linux
sourcetype = linux_package_manager

[monitor:///var/log/apt/term.log]
disabled = false
index = linux
sourcetype = linux_package_manager

# Monitor SSH logs
[monitor:///var/log/ssh*.log]
disabled = false
index = linux
sourcetype = linux_secure

# Monitor firewalld/iptables logs
[monitor:///var/log/firewalld]
disabled = false
index = linux
sourcetype = firewalld

# Monitor PAM logs (captured in secure/auth.log)
# PAM events are logged to secure/auth.log by default

# Monitor systemd journal
[script://./bin/journalctl_monitor.sh]
disabled = true
index = linux
sourcetype = journald
interval = 60

# Monitor Apache logs if present
[monitor:///var/log/httpd/access_log]
disabled = false
index = web
sourcetype = access_combined

[monitor:///var/log/httpd/error_log]
disabled = false
index = web
sourcetype = apache_error

[monitor:///var/log/apache2/access.log]
disabled = false
index = web
sourcetype = access_combined

[monitor:///var/log/apache2/error.log]
disabled = false
index = web
sourcetype = apache_error

# Monitor Nginx logs if present
[monitor:///var/log/nginx/access.log]
disabled = false
index = web
sourcetype = nginx_access

[monitor:///var/log/nginx/error.log]
disabled = false
index = web
sourcetype = nginx_error

# Monitor mail logs
[monitor:///var/log/maillog]
disabled = false
index = linux
sourcetype = syslog

[monitor:///var/log/mail.log]
disabled = false
index = linux
sourcetype = syslog

# Monitor last login information
[monitor:///var/log/lastlog]
disabled = false
index = linux
sourcetype = lastlog

[monitor:///var/log/wtmp]
disabled = false
index = linux
sourcetype = wtmp
EOF

# Configure outputs.conf
print_info "Configuring outputs..."

cat > $SPLUNK_HOME/etc/system/local/outputs.conf << EOF
[tcpout]
defaultGroup = primary_indexers

[tcpout:primary_indexers]
server = $SPLUNK_INDEXER:$INDEXER_PORT
compressed = true

[tcpout-server://$SPLUNK_INDEXER:$INDEXER_PORT]
EOF

# Configure server.conf
print_info "Configuring server settings..."

cat > $SPLUNK_HOME/etc/system/local/server.conf << EOF
[general]
serverName = $(hostname -f)

[diskUsage]
minFreeSpace = 5000
EOF

# Install and configure auditd if not present
print_info "Checking auditd installation..."

if ! command -v auditctl &> /dev/null; then
    print_warning "auditd not installed. Installing..."
    case $OS in
        ubuntu|debian)
            apt-get update
            apt-get install -y auditd audispd-plugins
            ;;
        fedora|rhel|centos|ol)
            dnf install -y audit || yum install -y audit
            ;;
    esac
    
    # Start and enable auditd
    systemctl enable auditd
    systemctl start auditd
    
    print_success "auditd installed and started"
else
    print_success "auditd is already installed"
fi

# Configure basic auditd rules
print_info "Configuring auditd rules..."

AUDIT_RULES_FILE="/etc/audit/rules.d/splunk-monitoring.rules"

cat > $AUDIT_RULES_FILE << 'AUDITEOF'
# Splunk monitoring - Basic security rules

# Monitor sudo usage
-w /usr/bin/sudo -p x -k sudo_usage
-w /etc/sudoers -p wa -k sudoers_changes
-w /etc/sudoers.d/ -p wa -k sudoers_changes

# Monitor user/group modifications
-w /etc/group -p wa -k group_modification
-w /etc/passwd -p wa -k passwd_modification
-w /etc/shadow -p wa -k shadow_modification
-w /etc/gshadow -p wa -k gshadow_modification

# Monitor SSH activity
-w /etc/ssh/sshd_config -p wa -k sshd_config
-w /var/log/ssh*.log -p wa -k ssh_logs

# Monitor login/logout events
-w /var/log/faillog -p wa -k login
-w /var/log/lastlog -p wa -k login
-w /var/run/utmp -p wa -k session
-w /var/log/wtmp -p wa -k session
-w /var/log/btmp -p wa -k session

# Monitor PAM configuration
-w /etc/pam.d/ -p wa -k pam_modification
-w /etc/security/ -p wa -k security_modification

# Monitor system calls
-a always,exit -F arch=b64 -S execve -k exec
-a always,exit -F arch=b32 -S execve -k exec

# Monitor file deletions
-a always,exit -F arch=b64 -S unlink -S unlinkat -S rename -S renameat -k delete
-a always,exit -F arch=b32 -S unlink -S unlinkat -S rename -S renameat -k delete

# Monitor kernel module loading
-w /sbin/insmod -p x -k modules
-w /sbin/rmmod -p x -k modules
-w /sbin/modprobe -p x -k modules

# Monitor cron jobs
-w /etc/cron.allow -p wa -k cron
-w /etc/cron.deny -p wa -k cron
-w /etc/cron.d/ -p wa -k cron
-w /etc/cron.daily/ -p wa -k cron
-w /etc/cron.hourly/ -p wa -k cron
-w /etc/cron.monthly/ -p wa -k cron
-w /etc/cron.weekly/ -p wa -k cron
-w /etc/crontab -p wa -k cron
AUDITEOF

# Load audit rules
augenrules --load

print_success "auditd rules configured"

# Configure rsyslog to forward to Splunk (optional backup method)
print_info "Checking rsyslog configuration..."

if command -v rsyslogd &> /dev/null; then
    RSYSLOG_CONF="/etc/rsyslog.d/99-splunk-forward.conf"
    
    cat > $RSYSLOG_CONF << 'RSYSLOGEOF'
# Forward all logs to Splunk via file monitoring
# Splunk will monitor the log files directly
# This is a backup/alternative method

# Ensure all logs are written to standard locations
*.info;mail.none;authpriv.none;cron.none    /var/log/messages
authpriv.*                                   /var/log/secure
mail.*                                       /var/log/maillog
cron.*                                       /var/log/cron
RSYSLOGEOF

    systemctl restart rsyslog
    print_success "rsyslog configured"
fi

# Set proper permissions
print_info "Setting Splunk permissions..."
chown -R splunk:splunk $SPLUNK_HOME

# Restart Splunk to apply configuration
print_info "Restarting Splunk to apply configuration..."
$SPLUNK_HOME/bin/splunk restart

sleep 5

# Verify Splunk is running
if $SPLUNK_HOME/bin/splunk status | grep -q "splunkd is running"; then
    print_success "Splunk Universal Forwarder is running"
else
    print_error "Splunk service may not be running properly"
fi

# Configure firewall if firewalld is present
if command -v firewall-cmd &> /dev/null && systemctl is-active --quiet firewalld; then
    print_info "Configuring firewalld..."
    firewall-cmd --permanent --add-port=8089/tcp
    firewall-cmd --reload
    print_success "Firewall configured"
fi

# Configure UFW if present (Ubuntu)
if command -v ufw &> /dev/null && ufw status | grep -q "active"; then
    print_info "Configuring UFW..."
    ufw allow 8089/tcp
    print_success "Firewall configured"
fi

# Cleanup (only if we downloaded)
if [[ -n "$TEMP_DIR" ]] && [[ -d "$TEMP_DIR" ]]; then
    cd /
    rm -rf $TEMP_DIR
fi

# Print summary
print_info ""
print_info "=== Installation Summary ==="
print_success "Installation Path: $SPLUNK_HOME"
print_success "Indexer: $SPLUNK_INDEXER:$INDEXER_PORT"
print_success "Hostname: $(hostname -f)"
print_success "OS: $OS $VERSION"
print_info ""
print_info "Monitored Sources:"
print_info "  - System logs (syslog/messages)"
print_info "  - Authentication logs (secure/auth.log)"
print_info "  - Auditd logs"
print_info "  - Cron logs"
print_info "  - Package manager logs"
print_info "  - Boot logs"
print_info "  - Kernel logs"
print_info "  - Web server logs (if present)"
print_info ""
print_info "Configuration Files:"
print_info "  - $SPLUNK_HOME/etc/system/local/inputs.conf"
print_info "  - $SPLUNK_HOME/etc/system/local/outputs.conf"
print_info "  - $SPLUNK_HOME/etc/system/local/server.conf"
print_info "  - $AUDIT_RULES_FILE"
print_info ""
print_warning "Next Steps:"
print_info "  1. Verify data forwarding: index=linux host=$(hostname -f)"
print_info "  2. Check auditd status: systemctl status auditd"
print_info "  3. View audit rules: auditctl -l"
print_info "  4. Test log generation: logger 'Test message from $(hostname)'"
print_info "  5. Check Splunk status: $SPLUNK_HOME/bin/splunk status"
print_info ""
print_success "Installation completed successfully!"
