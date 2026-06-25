#!/bin/bash
# Claude Code 代理沙箱
# 用法:
#   ./run.sh             启动容器 + 进入
#   ./run.sh stop        停止容器
#   ./run.sh rm          删除容器（清干净）
#   ./run.sh build       重新构建镜像

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE="claude-proxy"
CONTAINER="claude-proxy"

# 默认工作目录：项目根目录（run.sh 的上两级）
WORKDIR="${CLAUDE_WORKDIR:-$PWD}"

case "${1:-start}" in
    build)
        echo "[build] 构建镜像..."
        docker build -t "${IMAGE}" "${SCRIPT_DIR}"
        echo "[build] ✅ 完成"
        exit 0
        ;;
    stop)
        echo "[stop] 停止容器..."
        docker stop "${CONTAINER}" 2>/dev/null || echo "容器未运行"
        exit 0
        ;;
    rm|clean)
        echo "[clean] 删除容器..."
        docker rm -f "${CONTAINER}" 2>/dev/null || echo "容器不存在"
        exit 0
        ;;
    *)
        # 容器不存在 → 创建，用 sleep infinity 保持存活
        if ! docker inspect "${CONTAINER}" &>/dev/null; then
            echo "============================================"
            echo "  Claude Proxy Sandbox"
            echo "  Workdir: ${WORKDIR}"
            echo "============================================"
            echo ""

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

        # 容器没在跑 → 启动
        if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER}"; then
            echo "[start] 启动容器..."
            docker start "${CONTAINER}"
        fi

        # 进入
        echo "[enter] 进入容器 (输入 exit 退出，容器继续运行)"
        echo ""
        docker exec -it "${CONTAINER}" bash
        ;;
esac
