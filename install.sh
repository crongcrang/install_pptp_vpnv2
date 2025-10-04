#!/bin/bash
# Auto Install PPTP VPN Server for Ubuntu 22.04
# Dynamic detection of /29 block

clear
echo "======================================="
echo " PPTP VPN Auto Installer - Ubuntu 22.04 "
echo "   Auto-detect /29 Public IP block      "
echo "======================================="

# 1. Install required packages
apt update && apt upgrade -y
apt install pptpd ipcalc -y

# 2. Detect public interface and IP
PUB_IF=$(ip route get 1.1.1.1 | awk '{print $5; exit}')
PUB_IP=$(ip -4 addr show $PUB_IF | grep -oP '(?<=inet\s)\d+(\.\d+){3}' | head -n1)

if [ -z "$PUB_IP" ]; then
  echo "❌ ไม่พบ Public IP, กรุณาเช็คการเชื่อมต่อ"
  exit 1
fi

# 3. Assume /29 block
BLOCK="/29"
NETWORK_INFO=$(ipcalc $PUB_IP$BLOCK)

NETWORK=$(echo "$NETWORK_INFO" | grep "Network:" | awk '{print $2}')
NETADDR=$(echo $NETWORK | cut -d'/' -f1)
NETMASK=$(echo "$NETWORK_INFO" | grep "Netmask:" | awk '{print $2}')
HOSTMIN=$(echo "$NETWORK_INFO" | grep "HostMin:" | awk '{print $2}')
HOSTMAX=$(echo "$NETWORK_INFO" | grep "HostMax:" | awk '{print $2}')

# คำนวณ IP block usable
GATEWAY=$(ipcalc $NETWORK | grep "HostMin:" | awk '{print $2}')
SERVER_IP=$PUB_IP

# หาชุด usable IPs (เว้น gateway และ server)
USABLE_IPS=($(nmap -n -sL $NETWORK | awk '/Nmap scan report/{print $NF}' | sed '1d;$d'))

# Filter เอา client IP ที่ไม่ใช่ server
CLIENT_IPS=""
for ip in "${USABLE_IPS[@]}"; do
  if [[ "$ip" != "$SERVER_IP" && "$ip" != "$GATEWAY" ]]; then
    CLIENT_IPS+="$ip,"
  fi
done
CLIENT_IPS=${CLIENT_IPS%,} # ลบ comma ท้าย

echo "✅ ตรวจพบ block /29:"
echo " Network : $NETWORK"
echo " Gateway : $GATEWAY"
echo " Server  : $SERVER_IP"
echo " Clients : $CLIENT_IPS"

# 4. Configure pptpd
cat > /etc/pptpd.conf <<EOF
option /etc/ppp/pptpd-options
logwtmp
localip $SERVER_IP
remoteip $CLIENT_IPS
EOF

# 5. Configure DNS for clients
cat > /etc/ppp/pptpd-options <<EOF
name pptpd
refuse-pap
refuse-chap
refuse-mschap
require-mschap-v2
require-mppe-128
ms-dns 8.8.8.8
ms-dns 1.1.1.1
proxyarp
lock
nobsdcomp
novj
novjccomp
nologfd
EOF

# 6. Create VPN user
read -p "Enter VPN Username: " VPN_USER
read -p "Enter VPN Password: " VPN_PASS

cat > /etc/ppp/chap-secrets <<EOF
$VPN_USER pptpd $VPN_PASS *
EOF

# 7. Enable IP Forwarding
sed -i '/net.ipv4.ip_forward/d' /etc/sysctl.conf
echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf
sysctl -p

# 8. Configure iptables (no NAT, only forward)
iptables -F
iptables -t nat -F
iptables -A FORWARD -i ppp+ -j ACCEPT
iptables -A FORWARD -o ppp+ -j ACCEPT
iptables -P FORWARD ACCEPT

apt install iptables-persistent -y
netfilter-persistent save
netfilter-persistent reload

# 9. Restart pptpd
systemctl restart pptpd
systemctl enable pptpd

echo "======================================="
echo " PPTP VPN Installation Completed "
echo " Block    : $NETWORK"
echo " Gateway  : $GATEWAY"
echo " ServerIP : $SERVER_IP"
echo " Clients  : $CLIENT_IPS"
echo " Username : $VPN_USER"
echo " Password : $VPN_PASS"
echo "======================================="
