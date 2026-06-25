#!/bin/bash
# ============================================================
# run.sh — macOS Docker 容器管理脚本
# ============================================================
# 负责创建、启动、进入、停止、删除 Docker 容器。
# 容器用 sleep infinity 保持后台存活，用户通过 docker exec 进入。
#
# 用法:
#   ./run.sh             创建/进入容器
#   ./run.sh stop        停止容器（保留，可重启）
#   ./run.sh rm          删除容器（彻底清理）
#   ./run.sh build       重新构建 Docker 镜像
# ============================================================

# ----------------------------------------------------------
# set -e
# ----------------------------------------------------------
# 任何命令失败即退出，防止半途而废的状态
set -e

# ----------------------------------------------------------
# 常量定义
# ----------------------------------------------------------
# $0                  = 脚本路径（如 ./macos/run.sh）
# dirname "$0"        = 脚本所在目录（如 ./macos）
# cd ... && pwd       = 转为绝对路径
# $(...)              = 命令替换，结果赋给变量
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"   # 如 /Users/.../claude-proxy/macos

# Docker 镜像名（docker images 看到的）
IMAGE="claude-proxy"

# Docker 容器名（docker ps 看到的）
# 固定名字方便反复操作同一个容器
CONTAINER="claude-proxy"

# ----------------------------------------------------------
# 工作目录
# ----------------------------------------------------------
# ${CLAUDE_WORKDIR:-$PWD} = 如果设置了环境变量 CLAUDE_WORKDIR 就用它
#                           否则用当前终端所在目录
# $PWD 是 bash 内置变量，等于 pwd 命令的输出
WORKDIR="${CLAUDE_WORKDIR:-$PWD}"

# ----------------------------------------------------------
# case ... esac — 命令分发
# ----------------------------------------------------------
# $1 是第一个参数（如 ./run.sh build → $1="build"）
case "${1:-}" in
    # ========================================================
    # -h / --help / help — 帮助
    # ========================================================
    -h|--help|help)
        cat << 'EOF'
用法: ./run.sh [命令]

macOS 版 Claude Code 代理沙箱 — Docker 容器管理。

命令:
  （无参数）         创建并进入容器（容器用 sleep infinity 后台保活）
  build             构建 Docker 镜像
  stop              停止容器（保留，可重启）
  rm                删除容器（彻底清理）

选项:
  -h, --help         显示此帮助信息

容器管理:
  ./run.sh                       # 第一次：创建容器 + 进入 bash
                                  # 后续：直接进入已存活的容器
  ./run.sh stop                  # 停止容器
  ./run.sh rm                    # 删除容器，下次进会重新创建
  ./run.sh build                 # 重新构建镜像（改了 Dockerfile 后）

容器内:
  exit / Ctrl+D    退出 exec 会话（容器继续运行，下次 ./run.sh 进入）
  tmux             启动 tmux 会话管理（Ctrl+B D 分离）
  claude           启动 Claude Code

环境变量:
  CLAUDE_WORKDIR    挂载到容器 /workspace 的目录（默认 $PWD）
EOF
        exit 0
        ;;

    # ========================================================
    # build — 构建 Docker 镜像
    # ========================================================
    build)
        echo "[build] 构建镜像..."
        # docker build -t 镜像名 构建目录
        # -t ${IMAGE}         = 给镜像打标签 "claude-proxy"
        # "${SCRIPT_DIR}"     = 构建上下文目录（Dockerfile 所在目录）
        docker build -t "${IMAGE}" "${SCRIPT_DIR}"
        echo "[build] ✅ 完成"
        exit 0
        ;;

    # ========================================================
    # stop — 停止容器
    # ========================================================
    stop)
        echo "[stop] 停止容器..."
        # docker stop 容器名          = 发送 SIGTERM，等 10 秒，不行再 SIGKILL
        # 2>/dev/null                  = 抑制"容器不存在"的错误信息
        # || echo "容器未运行"          = 如果 docker stop 失败就打印提示
        docker stop "${CONTAINER}" 2>/dev/null || echo "容器未运行"
        exit 0
        ;;

    # ========================================================
    # rm / clean — 删除容器
    # ========================================================
    rm|clean)
        echo "[clean] 删除容器..."
        # docker rm -f  = 强制删除（即使容器在运行）
        #                -f 先 docker stop 再 docker rm
        docker rm -f "${CONTAINER}" 2>/dev/null || echo "容器不存在"
        exit 0
        ;;

    # ========================================================
    # 默认 — 创建/进入容器
    # ========================================================
    *)
        # ----------------------------------------------------
        # docker inspect — 检查容器是否存在
        # ----------------------------------------------------
        # &>/dev/null   = 同时重定向 stdout 和 stderr 到 /dev/null
        #                 效果：不管成功失败都静默
        # ! docker inspect   = 取反，容器不存在时条件成立
        if ! docker inspect "${CONTAINER}" &>/dev/null; then
            # 容器不存在 → 创建新容器
            echo "============================================"
            echo "  Claude Proxy Sandbox"
            echo "  Workdir: ${WORKDIR}"
            echo "============================================"
            echo ""

            # ------------------------------------------------
            # docker run — 创建并启动容器
            # ------------------------------------------------
            # -d                  = detach，后台运行（不占终端）
            # --name 容器名        = 给容器命名
            # --cap-add=NET_ADMIN = 给容器添加 NET_ADMIN 能力（Capability）
            #                       Linux 把 root 权限拆成多个细粒度的 capability
            #                       NET_ADMIN = 允许修改网络配置（iptables）
            #                       不加这个 iptables 会报 Permission denied
            #
            # --add-host=host.docker.internal:host-gateway
            #                       = 在容器的 /etc/hosts 里添加一条记录
            #                         把 host.docker.internal 映射到宿主机的网关 IP
            #                         host-gateway 是 Docker 20.10+ 的特殊值
            #                         自动替换为宿主机的实际 IP
            #
            # -v 宿主机路径:容器路径  = volume mount，挂载目录
            #   :ro                  = read-only 只读挂载（.gitconfig、.ssh 只读）
            #
            # sleep infinity        = 容器的主进程，永远不退出
            #                         效果：容器一直存活，我们通过 exec 进入
            docker run -d \
                --name "${CONTAINER}" \
                --cap-add=NET_ADMIN \
                --add-host=host.docker.internal:host-gateway \
                -v "${WORKDIR}:/workspace" \
                -v ~/.claude:/root/.claude \
                -v ~/.gitconfig:/root/.gitconfig:ro \
                -v ~/.ssh:/root/.ssh:ro \
                "${IMAGE}" sleep infinity
        fi

        # ----------------------------------------------------
        # docker ps — 检查容器是否在运行
        # ----------------------------------------------------
        # --format '{{.Names}}'   = 只输出容器名，不输出表头
        # grep -qx "claude-proxy" = 精确匹配
        # -x 匹配整行，不是子串
        # -q 静默模式，不输出
        if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER}"; then
            # 容器存在但没在运行（处于 Exited 状态）→ 启动它
            echo "[start] 启动容器..."
            docker start "${CONTAINER}"
        fi

        # ----------------------------------------------------
        # docker exec — 进入容器
        # ----------------------------------------------------
        # -it                 = -i（interactive，保持 stdin 打开）
        #                       -t（tty，分配伪终端，支持颜色/交互）
        # bash                = 执行 bash shell
        # 退出时只退出 exec 会话，容器继续运行（sleep infinity 仍在）
        echo "[enter] 进入容器 (输入 exit 退出，容器继续运行)"
        echo ""
        docker exec -it "${CONTAINER}" bash
        ;;
esac
