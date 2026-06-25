#!/bin/bash
set -e

PROXY_HOST="${PROXY_HOST:-host.docker.internal}"
PROXY_PORT="${PROXY_PORT:-7897}"

echo "========================================"
echo "  Claude Code Proxy Sandbox"
echo "  Proxy: ${PROXY_HOST}:${PROXY_PORT}"
echo "========================================"

# ============================================================
# iptables 白名单策略
# ============================================================

setup_firewall() {
    echo "[iptables] 设置防火墙规则..."

    # 清空 OUTPUT 链
    iptables -F OUTPUT 2>/dev/null || true
    iptables -P OUTPUT DROP

    # 1. 允许 loopback
    iptables -A OUTPUT -o lo -j ACCEPT

    # 2. 允许已建立的连接
    iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

    # 3. Docker 内部 DNS (必须，否则 host.docker.internal 无法解析)
    iptables -A OUTPUT -d 127.0.0.11 -p udp --dport 53 -j ACCEPT
    iptables -A OUTPUT -d 127.0.0.11 -p tcp --dport 53 -j ACCEPT

    # 4. 唯一的出口：Clash 代理
    iptables -A OUTPUT -d "${PROXY_HOST}" -p tcp --dport "${PROXY_PORT}" -j ACCEPT

    # 5. 可选：允许 UDP 到代理（Clash mixed 端口支持 UDP over SOCKS5）
    iptables -A OUTPUT -d "${PROXY_HOST}" -p udp --dport "${PROXY_PORT}" -j ACCEPT

    # 6. 其他全部 DROP（已经在 -P OUTPUT DROP 设置）

    # 保存以便恢复
    echo "[iptables] 规则已生效:"
    iptables -L OUTPUT -n -v --line-numbers
}

cleanup_firewall() {
    echo "[iptables] 清理防火墙规则..."
    iptables -F OUTPUT 2>/dev/null || true
    iptables -P OUTPUT ACCEPT 2>/dev/null || true
}

# 注册退出清理
trap cleanup_firewall EXIT

# 应用防火墙
setup_firewall

# ============================================================
# 验证代理连通性
# ============================================================
echo ""
echo "[check] 验证代理连通性..."
if curl -s --max-time 5 http://ip.sb > /dev/null 2>&1; then
    PROXY_IP=$(curl -s http://ip.sb)
    echo "[check] ✅ 代理连通，出口 IP: ${PROXY_IP}"
else
    echo "[check] ⚠️  代理连通性测试失败，但继续启动..."
fi

# ============================================================
# 启动用户命令
# ============================================================
echo ""
echo "[start] 防火墙已就绪，输入 claude 启动"
echo ""

exec "$@"
