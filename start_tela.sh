#!/usr/bin/env bash
# Tela Studio v0.4.14 — Linux 启动引导
# 本地补丁文件：不属于上游仓库，git pull / merge 不会覆盖或删除。
#
# 用法：
#   ./start_tela.sh                 正常启动（仅本机 127.0.0.1）
#   TELA_HOST=0.0.0.0 ./start_tela.sh   局域网访问（无鉴权，慎用）
#   TELA_PORT=17860 ./start_tela.sh     固定端口
#   ./start_tela.sh --skip-deps     跳过 pip 依赖检查（加快二次启动）

set -uo pipefail

# ---------- 颜色 ----------
if [ -t 1 ]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'
  C_CYN=$'\033[36m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
  C_RED=''; C_GRN=''; C_YEL=''; C_CYN=''; C_DIM=''; C_RST=''
fi

say()  { printf '%s\n' "$*"; }
info() { printf '%s[信息]%s %s\n' "$C_CYN" "$C_RST" "$*"; }
ok()   { printf '%s[就绪]%s %s\n' "$C_GRN" "$C_RST" "$*"; }
warn() { printf '%s[警告]%s %s\n' "$C_YEL" "$C_RST" "$*"; }
die()  { printf '%s[错误]%s %s\n' "$C_RED" "$C_RST" "$*" >&2; exit 1; }

# ---------- 路径 ----------
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$SCRIPT_DIR"
STUDIO_DIR="$ROOT_DIR/studio"
LAUNCHER="$ROOT_DIR/run_tela.py"

[ -f "$LAUNCHER" ] || die "未找到 run_tela.py，请确认脚本与 run_tela.py 位于同一目录：$ROOT_DIR"
[ -d "$STUDIO_DIR" ] || die "未找到 studio/ 目录：$STUDIO_DIR"

cd "$ROOT_DIR" || die "无法进入目录：$ROOT_DIR"

SKIP_DEPS=0
for arg in "$@"; do
  case "$arg" in
    --skip-deps) SKIP_DEPS=1 ;;
    -h|--help)
      say "用法: $0 [--skip-deps]"
      say ""
      say "环境变量:"
      say "  TELA_HOST          监听地址，默认 127.0.0.1；设为 0.0.0.0 开放局域网"
      say "  TELA_PORT          监听端口，默认自动从 17860 起查找空闲端口"
      say "  TELA_LLM_TIMEOUT   覆盖全部大模型请求超时秒数，默认 600（本仓库已内置）"
      say "  TELA_NO_BROWSER    设为 1 则启动时不自动打开浏览器"
      say "  TELA_MODELS        H3 模型目录（不设则用 studio_config.json 中的值）"
      say "  TELA_PYTHON        指定 Python 解释器路径，跳过自动探测"
      say "  TELA_AUTH_USER     HTTP Basic Auth 用户名（与 PASS 同时设置才生效）"
      say "  TELA_AUTH_PASS     HTTP Basic Auth 密码"
      say "  TELA_AUTH_REALM    Basic Auth 提示域，默认 Tela Studio"
      exit 0 ;;
    *) warn "忽略未知参数: $arg" ;;
  esac
done

say "============================================================"
say "  Tela Studio · MiniMax-H3 创作中台 v0.4.14 (Linux)"
say "============================================================"

# ---------- 1. 定位 Python 3.9+ ----------
PY_OK_CODE='import sys; print("PY_OK") if sys.version_info >= (3, 9) else sys.exit(1)'

probe_python() {
  local exe="$1"
  [ -n "$exe" ] || return 1
  if [ -x "$exe" ] || command -v "$exe" >/dev/null 2>&1; then
    "$exe" -c "$PY_OK_CODE" >/dev/null 2>&1 && { printf '%s' "$exe"; return 0; }
  fi
  return 1
}

find_python() {
  local c

  # 1) 用户显式指定
  if [ -n "${TELA_PYTHON:-}" ]; then
    c="$(probe_python "$TELA_PYTHON")" && { printf '%s' "$c"; return 0; }
    warn "TELA_PYTHON=$TELA_PYTHON 不可用（需 Python 3.9+），继续自动探测"
  fi

  # 2) 项目内 venv
  for v in "$ROOT_DIR/.venv/bin/python" "$ROOT_DIR/venv/bin/python"; do
    c="$(probe_python "$v")" && { printf '%s' "$c"; return 0; }
  done

  # 3) PATH 中的常见名字（覆盖发行版与 pyenv/conda）
  for n in python3 python python3.13 python3.12 python3.11 python3.10 python3.9; do
    c="$(probe_python "$n")" && { printf '%s' "$c"; return 0; }
  done

  return 1
}

info "正在探测 Python 3.9+ ..."
PYEXE="$(find_python)" || PYEXE=""
if [ -z "$PYEXE" ]; then
  warn "未找到可用的 Python 3.9+。"
  say  "  请先安装，例如："
  say  "    Ubuntu/Debian : sudo apt update && sudo apt install -y python3 python3-venv python3-pip"
  say  "    Fedora/RHEL   : sudo dnf install -y python3 python3-pip"
  say  "    Arch          : sudo pacman -S --needed python python-pip"
  say  "  或用 TELA_PYTHON=/path/to/python3 ./start_tela.sh 手动指定。"
  die "缺少 Python 环境，无法继续。"
fi
PYVER="$("$PYEXE" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"
ok "Python $PYVER -> $PYEXE"

# ---------- 2. 检查/安装 Python 依赖 ----------
if [ "$SKIP_DEPS" -eq 1 ]; then
  info "已指定 --skip-deps，跳过依赖检查"
else
  if ! "$PYEXE" -c 'import fastapi, uvicorn, multipart, requests, PIL' >/dev/null 2>&1; then
    info "缺少界面依赖（fastapi/uvicorn/python-multipart/requests/pillow），正在安装 ..."

    # PEP 668 环境下系统 Python 会拒绝 pip 安装，自动补 --user / --break-system-packages
    PIP_EXTRA=""
    if "$PYEXE" -m pip install --help >/dev/null 2>&1; then
      if ! "$PYEXE" -m pip install --dry-run --no-deps pip >/dev/null 2>&1; then
        PIP_EXTRA="--break-system-packages"
      fi
    else
      warn "当前 Python 无 pip，尝试 ensurepip ..."
      "$PYEXE" -m ensurepip --upgrade >/dev/null 2>&1 || true
    fi

    if ! "$PYEXE" -m pip install -U fastapi uvicorn python-multipart requests pillow \
          -i https://pypi.tuna.tsinghua.edu.cn/simple \
          --no-warn-script-location $PIP_EXTRA; then
      warn "清华镜像安装失败，改用官方 PyPI 源重试 ..."
      if ! "$PYEXE" -m pip install -U fastapi uvicorn python-multipart requests pillow \
            --no-warn-script-location $PIP_EXTRA; then
        die "依赖安装失败，请检查网络或代理后重试。"
      fi
    fi
    ok "界面依赖安装完成"
  else
    ok "界面依赖已就绪"
  fi
fi

# ---------- 3. 环境变量 ----------
export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8
export PYTHONPATH="$ROOT_DIR${PYTHONPATH:+:$PYTHONPATH}"
export TELA_ROOT_DIR="$ROOT_DIR"
export TELA_SUPERVISED="${TELA_SUPERVISED:-0}"

# 建议默认值：让 Linux 上也用上 10 分钟的大模型超时（不覆盖用户显式设置）
export TELA_LLM_TIMEOUT="${TELA_LLM_TIMEOUT:-600}"

if [ -z "${TELA_NO_BROWSER:-}" ] && [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
  export TELA_NO_BROWSER=1
  info "未检测到图形会话（DISPLAY/WAYLAND_DISPLAY 为空），已禁用自动打开浏览器"
fi

# ---------- 4. 可选：静默检查 tela 引擎 ----------
TELA_BIN="$ROOT_DIR/bin/tela"
if [ -f "$TELA_BIN" ]; then
  [ -x "$TELA_BIN" ] || chmod +x "$TELA_BIN" 2>/dev/null || warn "无法为 bin/tela 添加可执行权限"
else
  warn "未找到 $TELA_BIN"
  say  "  本仓库只含界面层，H3 推理引擎需单独从 tela Releases 下载 Linux 构建并解压到 bin/。"
  say  "  界面仍可启动，但提交任务会失败。"
fi

# ---------- 5. 启动 ----------
say ""
info "监听地址: ${TELA_HOST:-127.0.0.1}:${TELA_PORT:-<自动>}"
info "模型超时: ${TELA_LLM_TIMEOUT}s"

# 鉴权状态提示
if [ -n "${TELA_AUTH_USER:-}" ] && [ -n "${TELA_AUTH_PASS:-}" ]; then
  info "访问鉴权: 已启用（用户 ${TELA_AUTH_USER}，HTTP Basic）"
  case "${TELA_AUTH_PASS}" in
    ""|123456|password|admin|tela) warn "鉴权密码过于简单，建议改用长随机串" ;;
  esac
else
  if [ -n "${TELA_AUTH_USER:-}" ] || [ -n "${TELA_AUTH_PASS:-}" ]; then
    warn "TELA_AUTH_USER 与 TELA_AUTH_PASS 必须同时设置才生效，当前鉴权已禁用"
  else
    info "访问鉴权: 未启用"
  fi
  case "${TELA_HOST:-127.0.0.1}" in
    0.0.0.0|::|"")
      warn "正在监听 ${TELA_HOST}（全网可达）且未启用鉴权！"
      warn "同网段任何人都能提交任务、读取 outputs/、窃取 llm_api_key。"
      warn "建议加上：TELA_AUTH_USER=admin TELA_AUTH_PASS=<强密码>"
      ;;
  esac
fi

say  "${C_DIM}提示：工作期间请保持本终端开启；Ctrl+C 结束服务。${C_RST}"
say ""

if [ -n "${TELA_PORT:-}" ] && { [ "$TELA_PORT" -lt 1024 ] 2>/dev/null; }; then
  warn "端口 $TELA_PORT 低于 1024，Linux 下普通用户无权限绑定；请换端口或用 root 运行。"
fi

exec "$PYEXE" "$LAUNCHER"
