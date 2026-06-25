# Claude Code Proxy Sandbox

零泄漏 Claude Code 运行环境 — 所有网络流量强制走 Clash 代理，iptables 内核级锁死。

```
macOS:  Docker 容器隔离
Linux:  network namespace 隔离（零 Docker 依赖）
```

## 用法

```bash
# 入口自动检测平台
./claude-proxy

# 沙箱内
tmux                  # 可选：会话分离
claude                # 开始干活
```

## 原理

```
任意进程 → iptables OUTPUT → lo → ACCEPT（本机）
                           → 宿主机:7897 → ACCEPT（唯一出口）
                           → 其余 → DROP 💀
```

软硬两层：环境变量 `http_proxy` + iptables 白名单，即使进程绕过代理变量直连也会被内核丢包。

## 平台

| 平台 | 方案 | 依赖 |
|------|------|------|
| macOS | Docker 容器 | Docker (OrbStack) |
| Linux | network namespace + veth pair | iproute2, iptables |
