# ============================================================
# Dockerfile
# ============================================================
# 这个文件是 macOS 版的蓝图——定义如何构建一个专门的 Docker 镜像。
# 镜像里装好了 Claude Code 需要的所有工具链 + 网络防火墙组件。
#
# 构建命令：docker build -t claude-proxy .
# ============================================================

# ----------------------------------------------------------
# FROM — 基底镜像
# ----------------------------------------------------------
# 每个 Dockerfile 的第一条指令必须是 FROM，指定以哪个已有镜像为基础
#
# docker.m.daocloud.io  = 国内 Docker Hub 镜像站（否则 GFW 拉不动）
# library               = 官方镜像的命名空间
# node:22-slim          = Node.js 22 的精简版 Debian Linux
#                         "slim" 版本裁掉了文档、编译工具等，
#                         体积小但工具不全，我们后面再手动补
FROM docker.m.daocloud.io/library/node:22-slim

# ----------------------------------------------------------
# LABEL — 元数据标签
# ----------------------------------------------------------
# 纯粹给人看的注释，docker inspect 可以看到
# 格式：key="value"
LABEL description="Claude Code with enforced proxy - zero leak"

# ----------------------------------------------------------
# RUN — 在镜像构建时执行命令
# ----------------------------------------------------------
# RUN 会在镜像层中执行，结果固化到镜像里（每次 docker build 重新执行）
#
# apt-get update            = 更新 Debian 的软件包索引
# apt-get install -y        = 安装软件包，-y 跳过确认提示
# --no-install-recommends   = 只装必需依赖，不装"推荐"的附加包（减小体积）
# \                         = 行续接符，让一个 RUN 命令写多行可读
# && rm -rf /var/lib/apt/lists/*  = 装完立刻删索引缓存，缩镜像体积
RUN apt-get update && apt-get install -y --no-install-recommends \
    # ---- 网络防火墙 ----
    iptables \
    # ---- 会话管理（像 tmux 一样分离/重连）----
    tmux \
    # ---- Claude Code 核心依赖 ----
    ripgrep \       # Claude 用于搜索代码的搜索引擎，没它 Claude 残废
    jq \            # JSON 处理工具，Claude 经常用它解析 API 返回
    # ---- C/C++ 编译工具链 ----
    build-essential \   # 包含 gcc、g++、make、libc-dev 等，编译一切的基础
    # ---- Python ----
    python3 \           # Python3 解释器
    python3-pip \       # Python 包管理器 pip3
    python3-venv \      # Python 虚拟环境创建工具
    # ---- 基础 Unix 工具 ----
    git \               # 版本控制
    curl \              # HTTP 请求客户端
    wget \              # 文件下载工具
    ca-certificates \   # HTTPS 证书根列表（否则证书验证失败）
    procps \            # ps/top/kill 等进程管理命令
    less \              # 文件分页查看器
    nano \              # 轻量级文本编辑器
    unzip \             # .zip 解压
    zip \               # .zip 压缩
    # ---- SSH ----
    openssh-client \    # ssh、scp、sftp 客户端
    # ---- 杂项 ----
    file \              # 文件类型识别（file something.bin）
    tree \              # 目录树展示（tree /path）
    xz-utils \          # .xz 压缩解压
    bash-completion \   # Tab 键自动补全增强
    # 清理 apt 缓存，减小镜像体积（apt 索引文件约 50MB+）
    && rm -rf /var/lib/apt/lists/*

# ----------------------------------------------------------
# RUN — 安装 Claude Code 本体
# ----------------------------------------------------------
# npm install -g  = 全局安装（安装到 /usr/local/lib/node_modules/）
# @anthropic-ai/claude-code  = Anthropic 官方的 Claude Code CLI 工具
# 这一步需要网络，会在 docker build 时从 npm registry 下载
RUN npm install -g @anthropic-ai/claude-code

# ----------------------------------------------------------
# ENV — 设置环境变量
# ----------------------------------------------------------
# ENV 定义的变量会固化在镜像里，容器启动时自动生效
# 写法：ENV 变量名=值
#
# 为什么大小写都要设？
# 有些工具只认小写 http_proxy（如 curl），有些只认大写 HTTP_PROXY
# （如某些 Python/Node 库），为了避免漏网之鱼，全写上
#
# host.docker.internal 是什么？
# Docker Desktop / OrbStack 提供的特殊域名，容器内访问它会自动
# 解析成宿主机的 IP 地址。不需要知道宿主机具体是 192.168.x.x，
# 永远用这个域名就行
ENV http_proxy=http://host.docker.internal:7897
ENV https_proxy=http://host.docker.internal:7897
ENV HTTP_PROXY=http://host.docker.internal:7897
ENV HTTPS_PROXY=http://host.docker.internal:7897
# all_proxy 是某些软件的兜底代理变量（如 Go 的 net/http 库）
# socks5:// 表示走 SOCKS5 协议，Clash 的 mixed 端口同时支持 HTTP 和 SOCKS5
ENV all_proxy=socks5://host.docker.internal:7897
ENV ALL_PROXY=socks5://host.docker.internal:7897
# no_proxy 指定哪些地址不走代理（本地地址不需要代理）
# .local 是 mDNS/Bonjour 域名后缀，也是本地的
ENV no_proxy=localhost,127.0.0.1,.local
ENV NO_PROXY=localhost,127.0.0.1,.local

# 自定义变量——如果用户启动容器时传 -e PROXY_PORT=1080，这里会被覆盖
# 方便以后换代理端口不用改镜像
ENV PROXY_HOST=host.docker.internal
ENV PROXY_PORT=7897

# ----------------------------------------------------------
# COPY — 把宿主机文件复制到镜像里
# ----------------------------------------------------------
# entrypoint.sh  = 宿主机当前目录下的文件（Dockerfile 所在目录）
# /entrypoint.sh = 镜像内的目标路径（根目录下）
COPY entrypoint.sh /entrypoint.sh

# ----------------------------------------------------------
# RUN — 给 entrypoint.sh 添加可执行权限
# ----------------------------------------------------------
# chmod +x  = 添加执行权限，否则容器启动时会报 permission denied
RUN chmod +x /entrypoint.sh

# ----------------------------------------------------------
# WORKDIR — 设置工作目录
# ----------------------------------------------------------
# 容器启动后的默认所在目录，等于自动执行了 cd /workspace
# 用户挂载的项目代码也在这个目录下
WORKDIR /workspace

# ----------------------------------------------------------
# ENTRYPOINT — 容器启动时执行的命令（不可被 docker run 覆盖）
# ----------------------------------------------------------
# 用 exec 格式（JSON 数组）而不是 shell 格式，避免多余 sh 进程
# 这个脚本负责在 Claude 启动之前设置 iptables 防火墙
ENTRYPOINT ["/entrypoint.sh"]

# ----------------------------------------------------------
# CMD — 容器启动时的默认参数（可被 docker run 末尾参数覆盖）
# ----------------------------------------------------------
# CMD 传给 ENTRYPOINT 作为参数，等于：/entrypoint.sh bash
# 用户可以 docker run ... claude-proxy zsh 来覆盖成 zsh
CMD ["bash"]
