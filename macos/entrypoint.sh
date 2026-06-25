#!/bin/bash
# ============================================================
# entrypoint.sh — Docker 容器启动入口
# ============================================================
# 这个脚本是容器启动后第一个执行的程序（Dockerfile 里用 ENTRYPOINT 指定）。
# 它在 Claude Code 启动之前设置 iptables 防火墙规则，确保任何进程
# 都只能通过 Clash 7897 端口联网。
#
# 流程：
#   1. 设置 iptables OUTPUT 白名单
#   2. 验证代理连通性
#   3. exec 用户指定的命令（默认是 bash）
# ============================================================

# ----------------------------------------------------------
# set -e
# ----------------------------------------------------------
# 任意一条命令失败（返回非零退出码）就立刻终止脚本
# 防止防火墙没设好但后面的程序已经启动了
set -e

# ----------------------------------------------------------
# 配置参数
# ----------------------------------------------------------
# ${PROXY_HOST:-host.docker.internal} 的含义：
#   如果环境变量 PROXY_HOST 已设置且非空，用它的值
#   否则用默认值 host.docker.internal
# 用户可以通过 docker run -e PROXY_HOST=... 来覆盖
PROXY_HOST="${PROXY_HOST:-host.docker.internal}"
PROXY_PORT="${PROXY_PORT:-7897}"

echo "========================================"
echo "  Claude Code Proxy Sandbox"
echo "  Proxy: ${PROXY_HOST}:${PROXY_PORT}"
echo "========================================"

# ============================================================
# setup_firewall — 核心：设置 iptables OUTPUT 白名单
# ============================================================
# iptables 的内核模型：
#   每个数据包按顺序匹配规则链中的规则
#   匹配到第一条就执行对应动作（ACCEPT/DROP/...）
#   都不匹配就执行链的默认策略（policy）
#
# 我们的思路：
#   默认策略 = DROP（拒绝一切）
#   再开几个小口子（loopback、DNS、代理端口）
setup_firewall() {
    echo "[iptables] 设置防火墙规则..."

    # -------------------------------------------------------
    # iptables -F OUTPUT
    # -------------------------------------------------------
    # -F OUTPUT  = Flush（清空）OUTPUT 链的所有规则
    #              防止上次运行的残留规则干扰
    # 2>/dev/null = 忽略错误输出（比如链本来就不存在）
    # || true      = 即使命令失败也继续（exit code 不会触发 set -e）
    iptables -F OUTPUT 2>/dev/null || true

    # -------------------------------------------------------
    # iptables -P OUTPUT DROP
    # -------------------------------------------------------
    # -P OUTPUT DROP  = 设置 OUTPUT 链的默认策略（Policy）为 DROP
    #                   之后的 -A 是 Append（追加例外规则）
    #
    # DROP vs REJECT 的区别：
    #   DROP   = 静默丢包，对方不会收到任何回复，连接超时
    #   REJECT = 丢包同时回一个 ICMP 拒绝消息，对方立刻知道被拒
    # 我们用 DROP，因为不想让外部探测到防火墙的存在
    iptables -P OUTPUT DROP

    # -------------------------------------------------------
    # 规则 1：允许本机回环（loopback）
    # -------------------------------------------------------
    # -A OUTPUT    = 追加到 OUTPUT 链
    # -o lo        = 出口网卡是 lo（loopback interface）
    #                lo 是虚拟网卡，127.0.0.1 的流量走这里
    # -j ACCEPT    = 动作是接受（放行）
    #
    # 为什么需要？
    #   - Unix socket、管道等 IPC 可能底层走 TCP loopback
    #   - 某些程序需要连接本地 localhost
    #   - 堵死 loopback 会导致各种奇怪的运行时错误
    iptables -A OUTPUT -o lo -j ACCEPT

    # -------------------------------------------------------
    # 规则 2：允许已建立的连接（ESTABLISHED）和关联连接（RELATED）
    # -------------------------------------------------------
    # -m conntrack                  = 使用连接追踪（connection tracking）模块
    # --ctstate ESTABLISHED,RELATED = 匹配连接状态
    #
    # conntrack 是什么？
    #   内核维护一张"谁跟谁在通信"的状态表：
    #   源IP:端口 → 目标IP:端口 → 状态 → 超时
    #   当进程发送 SYN 建立 TCP 连接时，内核记录这个连接为 NEW
    #   对方回复 SYN-ACK 时，匹配为 ESTABLISHED
    #   FTP 数据通道等衍生连接标记为 RELATED
    #
    # 为什么必须加这一条？
    #   没有它的话：进程通过规则 4 发起了到 7897 的请求（NEW），
    #   但 Clash 返回的数据包也会经过 OUTPUT 链，这些回包的状态是
    #   ESTABLISHED，不匹配任何规则，会被默认 DROP 掉。
    #   结果：请求发出去了，但永远收不到回复。
    #
    #   加了这条后：回包命中 ESTABLISHED → ACCEPT → 进程正常收到数据
    iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

    # -------------------------------------------------------
    # 规则 2.5：Docker 内嵌 DNS
    # -------------------------------------------------------
    # -d 127.0.0.11  = 目标地址（destination）是 127.0.0.11
    # -p udp          = 协议是 UDP（DNS 查询通常用 UDP）
    # --dport 53      = 目标端口是 53（DNS 的标准端口）
    #
    # Docker 的内嵌 DNS 服务器监听在 127.0.0.11:53
    # 所有容器内的域名解析（包括 host.docker.internal）都走这个 DNS
    # 如果堵了它，连代理的域名都解析不了，后面的规则等于白设
    iptables -A OUTPUT -d 127.0.0.11 -p udp --dport 53 -j ACCEPT
    iptables -A OUTPUT -d 127.0.0.11 -p tcp --dport 53 -j ACCEPT

    # -------------------------------------------------------
    # 规则 3：唯一的出口——Clash 代理 TCP
    # -------------------------------------------------------
    # -d ${PROXY_HOST}   = 目标只能是 host.docker.internal（宿主机）
    # -p tcp             = 协议 TCP
    # --dport ${PROXY_PORT} = 端口只能是 7897（Clash mixed 端口）
    #
    # 这个规则 = 进程只能跟宿主机的 Clash 通信
    # 任何企图直接访问 api.openai.com:443 的包都会因不匹配而被 DROP
    iptables -A OUTPUT -d "${PROXY_HOST}" -p tcp --dport "${PROXY_PORT}" -j ACCEPT

    # -------------------------------------------------------
    # 规则 3.5：Clash 代理 UDP
    # -------------------------------------------------------
    # Clash 的 mixed 端口同时支持 HTTP/SOCKS5 over TCP 和 UDP（用于 DNS 等）
    # 有些工具用 UDP 走 proxy，允许它
    iptables -A OUTPUT -d "${PROXY_HOST}" -p udp --dport "${PROXY_PORT}" -j ACCEPT

    # -------------------------------------------------------
    # 打印当前规则表，方便调试
    # -------------------------------------------------------
    # -L OUTPUT         = List，列出 OUTPUT 链的规则
    # -n                = numeric，显示 IP 而不是反解域名（更快）
    # -v                = verbose，显示包计数和字节数
    # --line-numbers    = 显示规则序号
    echo "[iptables] 规则已生效:"
    iptables -L OUTPUT -n -v --line-numbers
}

# ----------------------------------------------------------
# cleanup_firewall — 退出时清理防火墙规则
# ----------------------------------------------------------
cleanup_firewall() {
    echo "[iptables] 清理防火墙规则..."
    # -F OUTPUT = Flush OUTPUT 链，删除所有规则
    iptables -F OUTPUT 2>/dev/null || true
    # -P OUTPUT ACCEPT = 恢复默认策略为 ACCEPT（放行）
    iptables -P OUTPUT ACCEPT 2>/dev/null || true
}

# ----------------------------------------------------------
# trap — 注册退出时的清理钩子
# ----------------------------------------------------------
# trap "命令" EXIT = 当脚本退出时（正常或异常），自动执行"命令"
# 确保容器退出时恢复 iptables，不留垃圾规则
# （虽然 Docker 容器退出后网络栈会销毁，但这是个好习惯）
trap cleanup_firewall EXIT

# ----------------------------------------------------------
# 执行防火墙设置
# ----------------------------------------------------------
setup_firewall

# ============================================================
# 验证代理连通性
# ============================================================
echo ""
echo "[check] 验证代理连通性..."
# curl -s              = silent，不显示进度条
# --max-time 5         = 超时 5 秒
# > /dev/null 2>&1     = 丢弃所有输出，只看退出码（0=成功）
if curl -s --max-time 5 http://ip.sb > /dev/null 2>&1; then
    # 成功：查询并显示代理出口 IP
    PROXY_IP=$(curl -s http://ip.sb)
    echo "[check] ✅ 代理连通，出口 IP: ${PROXY_IP}"
else
    # 失败：警告但继续（有可能是暂时网络抖动）
    echo "[check] ⚠️  代理连通性测试失败，但继续启动..."
fi

# ============================================================
# exec — 启动用户指定的命令
# ============================================================
echo ""
echo "[start] 防火墙已就绪，输入 claude 启动"
echo ""

# exec "$@"  = 用 $@（所有传入参数）替换当前进程
# $@ 是什么？
#   如果 docker run ... claude-proxy bash → $@ = "bash"
#   如果 docker run ... claude-proxy claude → $@ = "claude"
#
# exec 不创建子进程，效果等于 entrypoint.sh 自己变成了 bash/claude
# 好处：信号（SIGTERM/SIGINT）直接传递给目标程序，不用中间转发
exec "$@"
