#!/usr/bin/env bash
# Tela Studio — tela 引擎拉取脚本（Linux）
#
# 作用：从 sfumato-ai/tela 官方 Releases 下载对应平台的引擎包，
#       校验 SHA256 后解压到本仓库根目录（bin/ lib/ assets/ presets/ include/）。
#
# 背景：.gitignore 已忽略 bin/ lib/ assets/ presets/ include/，
#       仓库本身只存源码（~1.5MB），引擎按需现拉。
#
# 用法：
#   ./fetch_tela.sh                   自动选版本/架构/CUDA，下载并解压
#   ./fetch_tela.sh --version 0.5.22  指定版本
#   ./fetch_tela.sh --cuda 13         强制 CUDA 13（cu134 包）
#   ./fetch_tela.sh --cuda 12         强制 CUDA 12（cu128 包）
#   ./fetch_tela.sh --force           已有文件也重新下载
#   ./fetch_tela.sh --local <路径>    用本地已下载的 tar.gz（不联网）
#   ./fetch_tela.sh --check           只检查当前已装版本，不下载
#   ./fetch_tela.sh --dry-run         只打印将执行的 URL / 目标，不下载

set -uo pipefail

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

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$SCRIPT_DIR"
cd "$ROOT_DIR" || die "无法进入目录：$ROOT_DIR"

# ---------- 参数 ----------
VERSION=""
FORCE_CUDA=""
FORCE=0
CHECK_ONLY=0
DRY_RUN=0
LOCAL_FILE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --version)  VERSION="${2:-}"; shift 2 ;;
    --cuda)     FORCE_CUDA="${2:-}"; shift 2 ;;
    --force)    FORCE=1; shift ;;
    --check)    CHECK_ONLY=1; shift ;;
    --dry-run)  DRY_RUN=1; shift ;;
    --local)    LOCAL_FILE="${2:-}"; shift 2 ;;
    -h|--help)
      sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) die "未知参数: $1（用 --help 查看用法）" ;;
  esac
done

# ---------- 平台检测 ----------
OS_NAME="$(uname -s)"
ARCH="$(uname -m)"
[ "$OS_NAME" = "Linux" ] || warn "当前系统是 ${OS_NAME}，非 Linux；脚本按 Linux 包处理，可能要手动调整。"
[ "$ARCH" = "x86_64" ] || warn "当前架构是 ${ARCH}；官方包仅提供 x86_64。"
PLATFORM="linux-x86_64"

# ---------- 读取 Studio 期望的引擎版本 ----------
read_studio_best_version() {
  local f="$ROOT_DIR/studio/app.py"
  [ -f "$f" ] || return 1
  grep -oE 'BEST_TELA_VERSION = "[0-9]+\.[0-9]+\.[0-9]+"' "$f" 2>/dev/null \
    | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'
}

STUDIO_BEST="$(read_studio_best_version || true)"

# ---------- 版本解析 ----------
API_LATEST="https://api.github.com/repos/sfumato-ai/tela/releases/latest"
api_get_latest_version() {
  curl -fsSL --max-time 30 -H "Accept: application/vnd.github+json" "$API_LATEST" 2>/dev/null \
    | grep -oE '"tag_name" *: *"[^"]+"' | head -1 | sed -E 's/.*"([^"]+)"$/\1/' | sed 's/^v//'
}

if [ -z "$VERSION" ]; then
  if [ -n "$STUDIO_BEST" ]; then
    VERSION="$STUDIO_BEST"
    info "默认使用 Studio 标注的最佳兼容版本：tela v$VERSION"
  else
    VERSION="$(api_get_latest_version || true)"
    [ -n "$VERSION" ] || die "无法解析 tela 最新版本，请用 --version 手动指定（如 --version 0.5.20）"
    info "未读到 BEST_TELA_VERSION，改用 GitHub 最新版：v$VERSION"
  fi
fi
TAG="v${VERSION#v}"
VERSION="${VERSION#v}"

# ---------- CUDA 变体选择 ----------
detect_cuda_variant() {
  if [ -n "$FORCE_CUDA" ]; then
    case "$FORCE_CUDA" in
      13|13.*|cu13|cu134) printf 'cu134'; return 0 ;;
      12|12.*|cu12|cu128) printf 'cu128'; return 0 ;;
      *) die "--cuda 只接受 12 或 13（收到：${FORCE_CUDA}）" ;;
    esac
  fi
  local cv
  if command -v nvidia-smi >/dev/null 2>&1; then
    cv="$(nvidia-smi 2>/dev/null | grep -oE 'CUDA Version: *[0-9]+' | head -1 | grep -oE '[0-9]+')"
    if [ -n "$cv" ]; then
      if [ "$cv" -ge 13 ]; then printf 'cu134'; else printf 'cu128'; fi
      return 0
    fi
  fi
  # 探测失败：检查已装包里的 libcudart 版本
  if [ -f "$ROOT_DIR/lib/libcudart.so.13" ]; then printf 'cu134'; return 0; fi
  if [ -f "$ROOT_DIR/lib/libcudart.so.12" ]; then printf 'cu128'; return 0; fi
  printf 'cu134'
  warn "未能探测到 CUDA 版本，默认选 cu134（CUDA 13+）。如驱动较旧请用 --cuda 12" >&2
}

VARIANT="$(detect_cuda_variant)"
ARCHIVE="tela-${PLATFORM}-${VARIANT}.tar.gz"

# ---------- 已装版本检查 ----------
installed_version() {
  local f="$ROOT_DIR/bin/tela"
  [ -x "$f" ] || return 1
  # 直接从 strings 读版本号，避免执行二进制
  strings -a "$f" 2>/dev/null | grep -oE '^v?[0-9]+\.[0-9]+\.[0-9]+$' | head -1 | sed 's/^v//'
}

if [ "$CHECK_ONLY" -eq 1 ]; then
  say "=== 当前安装状态 ==="
  say "Studio 期望最佳版本 : ${STUDIO_BEST:-未知}"
  say "已安装 tela 版本     : $(installed_version || echo '未安装')"
  say "已安装 CUDA 变体     : $( [ -f "$ROOT_DIR/lib/libcudart.so.13" ] && echo 'cu134' || ([ -f "$ROOT_DIR/lib/libcudart.so.12" ] && echo 'cu128' || echo '无') )"
  say "目标下载版本         : $TAG ($VARIANT)"
  say "bin/tela 存在        : $([ -x "$ROOT_DIR/bin/tela" ] && echo 是 || echo 否)"
  exit 0
fi

# ---------- 是否需要下载 ----------
if [ "$FORCE" -eq 0 ] && [ -x "$ROOT_DIR/bin/tela" ] && [ -d "$ROOT_DIR/lib" ] && [ -d "$ROOT_DIR/assets" ]; then
  CUR="$(installed_version || true)"
  if [ -n "$CUR" ] && [ "$CUR" = "$VERSION" ]; then
    ok "tela v$CUR ($VARIANT) 已安装且版本匹配，跳过下载（用 --force 强制重下）"
    exit 0
  fi
  info "已安装 tela ${CUR:-未知}，目标 v$VERSION → 将重新下载"
fi

# ---------- 下载 ----------
URL="https://github.com/sfumato-ai/tela/releases/download/${TAG}/${ARCHIVE}"
SHA_URL="https://github.com/sfumato-ai/tela/releases/download/${TAG}/SHA256SUMS.txt"

if [ "$DRY_RUN" -eq 1 ]; then
  say "=== 将执行（dry-run） ==="
  say "版本   : $TAG"
  say "变体   : $VARIANT"
  say "包 URL : $URL"
  say "校验源 : $SHA_URL"
  say "解压到 : $ROOT_DIR/"
  [ -n "$LOCAL_FILE" ] && say "本地包 : ${LOCAL_FILE}（不联网）"
  exit 0
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tela-fetch.XXXXXX")"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

if [ -n "$LOCAL_FILE" ]; then
  [ -f "$LOCAL_FILE" ] || die "本地包不存在：$LOCAL_FILE"
  info "使用本地包 $LOCAL_FILE"
  cp "$LOCAL_FILE" "$TMP_DIR/$ARCHIVE" || die "复制本地包失败"
  SKIP_SHA=1
else
  info "下载 $ARCHIVE (v$VERSION)..."
  if ! curl -fL --progress-bar --retry 5 --retry-delay 3 --retry-all-errors \
        -o "$TMP_DIR/$ARCHIVE" "$URL"; then
    die "下载失败：$URL
  可尝试：
    - 启用代理后重试（export https_proxy=http://host:port）
    - 手动下载后用本地包：./fetch_tela.sh --local /path/to/$ARCHIVE
    - 或直接从 https://github.com/sfumato-ai/tela/releases 下载"
  fi
  SKIP_SHA=0
fi

# ---------- SHA256 校验（必须有官方清单才做） ----------
if [ "$SKIP_SHA" -eq 0 ]; then
  EXPECTED="$(curl -fsSL --max-time 30 "$SHA_URL" 2>/dev/null \
    | grep -E "[[:space:]]+${ARCHIVE}$" | awk '{print $1}' | head -1)"
  if [ -n "$EXPECTED" ]; then
    if command -v sha256sum >/dev/null 2>&1; then
      ACTUAL="$(sha256sum "$TMP_DIR/$ARCHIVE" | awk '{print $1}')"
    else
      ACTUAL="$(shasum -a 256 "$TMP_DIR/$ARCHIVE" | awk '{print $1}')"
    fi
    if [ "$ACTUAL" != "$EXPECTED" ]; then
      die "SHA256 校验失败！
    期望: $EXPECTED
    实际: $ACTUAL
  包可能损坏或被篡改，已中止。"
    fi
    ok "SHA256 校验通过"
  else
    warn "未取得官方 SHA256SUMS.txt，跳过完整性校验（仍继续解压）"
  fi
fi

# ---------- 解压 ----------
info "解压到 $ROOT_DIR/ ..."
# tela 包顶层就是 bin/ lib/ assets/ presets/ include/，直接解到仓库根即可。
# macOS 自带 tar 会打印 GNU tar 的 rollback 警告，过滤掉。
tar -xzf "$TMP_DIR/$ARCHIVE" -C "$ROOT_DIR" 2>&1 | grep -v "rollback is not tracked" || true

# ---------- 后处理：许可证归档 ----------
[ -f "$ROOT_DIR/bin/tela" ] && chmod +x "$ROOT_DIR/bin/tela" 2>/dev/null || true

# tela 包顶层自带三个许可证文件，会落到仓库根目录：
#   LICENSE                 ← 覆盖 Studio 自己的 LICENSE（BSL vs 社区许可证）
#   LICENSE.LGPL-2.1
#   THIRD_PARTY_NOTICES.txt
# 统一归档到 bin/licenses/，并把根 LICENSE 还原成 Studio 的。
mkdir -p "$ROOT_DIR/bin/licenses"
LIC_ARCHIVED=0
for lf in LICENSE.LGPL-2.1 THIRD_PARTY_NOTICES.txt; do
  if [ -f "$ROOT_DIR/$lf" ]; then
    mv -f "$ROOT_DIR/$lf" "$ROOT_DIR/bin/licenses/$lf" 2>/dev/null && LIC_ARCHIVED=1
  fi
done
if [ -d "$ROOT_DIR/.git" ] && command -v git >/dev/null 2>&1; then
  if ! git -C "$ROOT_DIR" diff --quiet -- LICENSE 2>/dev/null; then
    cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/bin/licenses/TELA_LICENSE" 2>/dev/null || true
    git -C "$ROOT_DIR" checkout -- LICENSE 2>/dev/null || true
    LIC_ARCHIVED=1
    info "tela 包覆盖了根 LICENSE，已归档到 bin/licenses/ 并还原 Studio 许可证"
  fi
else
  # 非 git 目录（如本地源码包解压）：无法 checkout，只归档不改根 LICENSE
  if [ -f "$ROOT_DIR/LICENSE" ] && grep -q "Sfumato AI" "$ROOT_DIR/LICENSE" 2>/dev/null; then
    cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/bin/licenses/TELA_LICENSE" 2>/dev/null || true
    warn "检测到根 LICENSE 已被 tela 覆盖且此目录不是 git 仓库，无法自动还原（已归档副本到 bin/licenses/TELA_LICENSE）"
  fi
fi
[ "$LIC_ARCHIVED" -eq 1 ] && info "tela 许可证已归档到 bin/licenses/"

# ---------- 结果验证 ----------
if [ ! -f "$ROOT_DIR/bin/tela" ]; then
  die "解压后未找到 bin/tela，请检查压缩包结构"
fi
ok "tela 引擎就绪：$ROOT_DIR/bin/tela"

# 尝试打印引擎版本（可能因缺少动态库失败，不算致命）
if [ -x "$ROOT_DIR/bin/tela" ]; then
  VER_OUT="$(LD_LIBRARY_PATH="$ROOT_DIR/lib:${LD_LIBRARY_PATH:-}" \
            "$ROOT_DIR/bin/tela" --version 2>/dev/null | head -1 || true)"
  [ -n "$VER_OUT" ] && ok "引擎自报版本：$VER_OUT" || warn "未能执行 bin/tela --version（可能缺少系统依赖或在非 Linux 系统，不影响文件已就位）"
fi

say ""
ok "完成。现在可以运行：./start_tela.sh"
