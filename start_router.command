#!/bin/bash

echo "=========================================="
echo "  Mac NAT Router (macOS Fix)              "
echo "=========================================="
echo ""

# 1. 管理者権限の事前確認
sudo -v || exit 1

# 終了処理（NATのクリア）
cleanup() {
    echo ""
    echo "停止処理を実行中..."
    sudo pfctl -d 2>/dev/null
    sudo sysctl -w net.inet.ip.forwarding=0 > /dev/null
    sudo rm -f "/etc/pf.nat.conf" 2>/dev/null
    echo "ルーターを停止しました。"
    exit 0
}
trap cleanup SIGINT SIGTERM EXIT

# 2. 利用可能なネットワークポートの抽出
echo "[1] 利用可能なネットワークポート一覧:"
echo "------------------------------------------"

ports=()
names=()
idx=1

while IFS= read -r line; do
    if [[ $line == "Hardware Port:"* ]]; then
        name="${line#Hardware Port: }"
    elif [[ $line == "Device:"* ]]; then
        dev="${line#Device: }"
        ports+=("$dev")
        names+=("$name")
        printf "  [%d] %-30s (%s)\n" "$idx" "$name" "$dev"
        ((idx++))
    fi
done < <(networksetup -listallhardwareports)

echo "------------------------------------------"
read -r -p "上流（WAN / 802.1X）の番号を選択: " wan_idx
WAN_IF="${ports[$((wan_idx-1))]}"
WAN_NAME="${names[$((wan_idx-1))]}"

read -r -p "下流（LAN / 配下側）の番号を選択: " lan_idx
LAN_IF="${ports[$((lan_idx-1))]}"
LAN_NAME="${names[$((lan_idx-1))]}"

if [ -z "$WAN_IF" ] || [ -z "$LAN_IF" ]; then
    echo "エラー: 正しい番号が選択されませんでした。"
    exit 1
fi

if [ "$WAN_IF" == "$LAN_IF" ]; then
    echo "エラー: 上流と下流に同じポートは選択できません。"
    exit 1
fi

# 3. IPサブネット自動判定
WAN_IP=$(ifconfig "$WAN_IF" | awk '/inet / {print $2}')
LAN_SUBNET="192.168.2"

if [ -n "$WAN_IP" ]; then
    WAN_SUBNET=$(echo "$WAN_IP" | cut -d. -f1-3)
    if [ "$WAN_SUBNET" == "$LAN_SUBNET" ]; then
        LAN_SUBNET="192.168.10"
    fi
fi

LAN_IP="$LAN_SUBNET.1"
# 4. NAT & IP Forwarding の有効化
echo ""
echo "ネットワーク転送とNATを設定中..."
sudo sysctl -w net.inet.ip.forwarding=1 > /dev/null
sudo ifconfig "$LAN_IF" "$LAN_IP" netmask 255.255.255.0 up
sleep 1

# natルールだけでなく「pass all (全通信許可)」を追加
cat <<EOF | sudo tee /etc/pf.nat.conf > /dev/null
nat on $WAN_IF from $LAN_SUBNET.0/24 to any -> ($WAN_IF)
pass all
EOF

sudo pfctl -d 2>/dev/null
sudo pfctl -F all > /dev/null 2>&1
sudo pfctl -f /etc/pf.nat.conf -e > /dev/null 2>&1

echo ""
echo "=========================================="
echo " ✅ ルーター機能 稼働中"
echo "=========================================="
echo "  上流 (WAN) : $WAN_NAME ($WAN_IF)"
echo "  下流 (LAN) : $LAN_NAME ($LAN_IF)"
echo "  Gateway IP : $LAN_IP"
echo "=========================================="
echo ""
read -r -p "Enterキーを押すと停止します..."
