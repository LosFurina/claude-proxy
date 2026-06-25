# Claude Code Proxy Sandbox

零泄漏 Claude Code 运行环境。所有网络流量强制走 Clash 代理，iptables 内核级锁死——即使进程绕过代理环境变量直连，也会被内核丢包。

```
任何进程 → iptables OUTPUT
              ├─ lo            → ACCEPT（本机回环）
              ├─ 宿主机:7897   → ACCEPT（Clash，唯一出口）
              └─ 其余全部      → DROP 💀
```

## 用法

```bash
./claude-proxy              # 进入沙箱
tmux                        # 可选：会话分离（Ctrl+B D 分离）
claude                      # 开始干活
```

## 平台

| 平台 | 方案 | 原理 |
|------|------|------|
| **macOS** | Docker 容器 | 容器内 iptables 白名单 + 挂载项目/配置 |
| **Linux** | network namespace | `ip netns` + veth pair + iptables，零 Docker |

### macOS

需要 Docker（OrbStack / Docker Desktop）。

```bash
./claude-proxy build        # 构建镜像（首次）
./claude-proxy              # 进入沙箱
```

容器用 `sleep infinity` 保活，`exit` 只退出 exec 会话，容器继续运行。

### Linux

不需要任何容器运行时。需要 root 权限（`sudo`）。

```bash
./claude-proxy setup        # 一次性创建网络隔离环境
./claude-proxy              # 进入沙箱
./claude-proxy teardown     # 清理环境
```

## 命令参考

```bash
# 通用
./claude-proxy              # 进入沙箱

# macOS
./claude-proxy build        # 构建 Docker 镜像
./claude-proxy stop         # 停止容器
./claude-proxy rm           # 删除容器

# Linux
./claude-proxy setup        # 创建隔离环境
./claude-proxy teardown     # 清理隔离环境
```
