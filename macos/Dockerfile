FROM docker.m.daocloud.io/library/node:22-slim

LABEL description="Claude Code with enforced proxy - zero leak"

# 全家桶工具链：一次装齐，不用操心缺什么
RUN apt-get update && apt-get install -y --no-install-recommends \
    iptables tmux ripgrep jq \
    build-essential python3 python3-pip python3-venv \
    git curl wget ca-certificates procps less nano unzip zip \
    openssh-client file tree xz-utils \
    bash-completion \
    && rm -rf /var/lib/apt/lists/*

# 安装 Claude Code
RUN npm install -g @anthropic-ai/claude-code

# 环境变量全量覆盖（小写+大写防漏）
ENV http_proxy=http://host.docker.internal:7897
ENV https_proxy=http://host.docker.internal:7897
ENV HTTP_PROXY=http://host.docker.internal:7897
ENV HTTPS_PROXY=http://host.docker.internal:7897
ENV all_proxy=socks5://host.docker.internal:7897
ENV ALL_PROXY=socks5://host.docker.internal:7897
ENV no_proxy=localhost,127.0.0.1,.local
ENV NO_PROXY=localhost,127.0.0.1,.local

# 允许通过环境变量覆盖代理地址
ENV PROXY_HOST=host.docker.internal
ENV PROXY_PORT=7897

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

WORKDIR /workspace
ENTRYPOINT ["/entrypoint.sh"]
CMD ["bash"]
