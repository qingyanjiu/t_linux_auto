# Tela Studio Linux 部署说明（v0.5.9 定制版）

> 本文档针对**本仓库的本地定制版本**，不是上游官方文档。
> 上游：<https://github.com/panxxpan/Tela-H3-Studio> · 引擎：<https://github.com/sfumato-ai/tela>
>
> **本地分支**：`main`（基于上游 v0.5.9，commit `a365150`）
> **最后更新**：2026-12-26
> **适用版本**：Tela Studio v0.5.9 + tela 引擎 v0.6.1

---

## 目录

1. [这是什么](#1-这是什么)
2. [当前状态总览](#2-当前状态总览)
3. [目录结构](#3-目录结构)
4. [快速启动](#4-快速启动)
5. [环境变量参考](#5-环境变量参考)
6. [本地改动说明](#6-本地改动说明)
7. [完整性校验](#7-完整性校验)
8. [模型下载](#8-模型下载)
9. [升级与维护](#9-升级与维护)
10. [故障排查](#10-故障排查)
11. [安全提示](#11-安全提示)

---

## 1. 这是什么

Tela-H3-Studio 是一个**本地 Web 工作台**，给 MiniMax-H3 视频生成模型套一层图形界面。它本身**不含推理能力**，必须配合 `tela` 引擎二进制使用。

三层结构：

```
┌─────────────────────────────────────┐
│  浏览器 UI (FastAPI + uvicorn)       │  ← studio/  Python（v0.5.9 模块化）
├─────────────────────────────────────┤
│  tela 引擎 (C++/CUDA 单二进制)        │  ← bin/tela  131MB ELF
├─────────────────────────────────────┤
│  NVIDIA GPU + CUDA 13 运行库          │  ← lib/  658MB
└─────────────────────────────────────┘
```

工作台负责：参数校验、显存预算、任务排队、提示词生成、素材管理。
引擎负责：实际的模型加载与采样推理。

**没有 `bin/tela` 也能打开界面**，只是提交任务会失败。

---

## 2. 当前状态总览

| 项目 | 状态 | 说明 |
|---|---|---|
| Studio 源码 | ✅ 就绪 | **v0.5.9**，commit `a365150` |
| 本地补丁 | ✅ 已迁移 | Linux 启动、鉴权、超时、外网访问（见第 6 节） |
| Linux 启动脚本 | ✅ 就绪 | `start_tela.sh`，已实测 HTTP 200 |
| 引擎拉取脚本 | ✅ 就绪 | `fetch_tela.sh`，自动跟随 `BEST_TELA_VERSION`（**0.6.1**） |
| CUDA 运行库 | ✅ 按需拉 | `fetch_tela.sh` 拉包时自带 `libcudart.so.13` + `libcublasLt.so.13` |
| Python 依赖 | ✅ 已装 | fastapi / uvicorn / python-multipart / requests / **pillow** |
| 访问鉴权 | ✅ 已内置 | HTTP Basic Auth，环境变量开关，实测 6/6 |
| 完整性校验 | ✅ 通过 | 实测启动无 INTEGRITY WARNING（见第 7 节） |
| **H3 模型权重** | ❌ **未下载** | 需 40GB+，首次启动后在界面内下 |
| 显卡 | ⚠️ 未验证 | 需要 NVIDIA GPU + 驱动 ≥ 580（CUDA 13） |

**下一步只差模型和引擎。** 见[第 8 节](#8-模型下载)。

---

## 3. 目录结构

```
Tela-H3-Studio/
│
├── start_tela.sh          ← 【本地新增】Linux 启动入口
├── fetch_tela.sh          ← 【本地新增】拉取 tela 引擎（bin/lib/assets/...）
├── download.sh            ← 【本地新增】H3 模型/LoRA 下载
├── run_tela.py            进程守护 + 更新应用（上游）
├── requirements.txt       Python 依赖清单（v0.5.2 新增 pillow）
│
├── bin/                   ← 引擎（.gitignore 忽略，fetch_tela.sh 拉取）
│   ├── tela               131 MB  ELF x86-64 可执行
│   └── licenses/                  引擎许可证归档
│
├── lib/                   ← 引擎依赖（.gitignore 忽略）
│   ├── libtela.so                 引擎核心
│   ├── libcublasLt.so.13          CUDA 13 cuBLAS
│   ├── libcudart.so.13            CUDA 13 runtime
│   └── libav*.so                  FFmpeg 组件
│
├── assets/ presets/ include/     ← 引擎资源（.gitignore 忽略）
│
├── studio/                ← Web 后端（Python，v0.5.2 已模块化）
│   ├── app.py                     287 行轻量入口（v0.5.1 前是 16,493 行单体）
│   │                              ← 本 fork 改了：hmac 导入、Basic Auth 中间件、TELA_HOST
│   ├── runtime.py                 运行时辅助
│   ├── core/                      配置 / 上下文 / 完整性校验 / 硬件检测
│   │   └── integrity_guard.py     RSA/SHA-256 完整性校验（v0.5.2 新增）
│   ├── routes/                    generation / workspace / system_ops 路由
│   ├── services/                  业务逻辑
│   │   └── comfy_llm.py           LLM/vision 网关 ← 本 fork 改了超时
│   ├── compilers/                 media_grid / pipelines / solver_guards / specs_features
│   ├── catalog/                   模型目录定义与扫描
│   ├── updater.py                 自更新器（含 Git 守卫）
│   ├── mcp_server.py              MCP 协议服务
│   ├── bootstrap.ps1              ← Windows 专用，Linux 不用
│   └── static/                    前端（HTML/CSS/JS/本地化）
│
├── outputs/               ← 生成结果（.gitignore 忽略）
├── models/                ← 模型权重（.gitignore 忽略；首次启动后创建，当前不存在）
├── studio_config.json     ← 运行时配置（首次启动生成）
│
└── 启动Tela创作中台.bat     ← Windows 入口，Linux 不用
```

**关键约定**：引擎可执行文件必须是 `bin/tela`。tela 解压包顶层就是 `bin/ lib/ assets/ presets/ include/`，所以 `fetch_tela.sh` **解压到仓库根**，不是解到 `bin/` 里。

---

## 4. 快速启动

### 4.1 首次运行

```bash
git clone https://github.com/qingyanjiu/t_linux_auto.git
cd t_linux_auto

chmod +x start_tela.sh fetch_tela.sh download.sh

# 1. 拉引擎（~473MB，SHA256 校验）
./fetch_tela.sh

# 2. 启动
./start_tela.sh
```

`fetch_tela.sh` 自动：读 `BEST_TELA_VERSION` 定版本 → 探测 CUDA 选 `cu134`/`cu128` → 下载 → SHA256 校验 → 解压到仓库根 → 归档许可证。详见 [9.3 节](#93-升级引擎tela-本身)。

`start_tela.sh` 自动：探测 Python 3.9+ → 检查安装依赖（含 pillow）→ 注入环境变量 → 检查引擎 → 启动服务。

看到这个就说明成功了：

```
========================================================
  Tela Studio v0.5.2 已启动 / Started: http://127.0.0.1:17860
========================================================
```

然后浏览器打开 `http://127.0.0.1:17860`。**工作期间保持终端开启，`Ctrl+C` 结束服务。**

### 4.2 常用变体

```bash
# 局域网访问 + 鉴权（务必配，见第 11 节）
TELA_HOST=0.0.0.0 TELA_AUTH_USER=admin TELA_AUTH_PASS='强密码' ./start_tela.sh

# 固定端口 + 自定义 LLM 超时
TELA_PORT=17860 TELA_LLM_TIMEOUT=900 ./start_tela.sh

# 二次启动加速（跳过依赖检查）
./start_tela.sh --skip-deps

# 手动指定解释器
TELA_PYTHON=/opt/conda/bin/python ./start_tela.sh

# 查看所有参数
./start_tela.sh --help
```

### 4.3 后台常驻（systemd）

```ini
[Unit]
Description=Tela Studio
After=network.target

[Service]
Type=simple
User=YOUR_USER
WorkingDirectory=/home/YOUR_USER/t_linux_auto
ExecStart=/home/YOUR_USER/t_linux_auto/start_tela.sh --skip-deps
Restart=on-failure
RestartSec=10
Environment=TELA_NO_BROWSER=1
Environment=TELA_AUTH_USER=admin
Environment=TELA_AUTH_PASS=你的强密码

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now tela-studio
sudo journalctl -u tela-studio -f
```

---

## 5. 环境变量参考

`start_tela.sh` 认识的变量（全部可选）：

| 变量 | 默认值 | 作用 | 备注 |
|---|---|---|---|
| `TELA_HOST` | `127.0.0.1` | 监听地址 | 设 `0.0.0.0` 开局域网，务必配鉴权 |
| `TELA_PORT` | 自动（17860 起） | 监听端口 | 低于 1024 需 root |
| `TELA_LLM_TIMEOUT` | `600` | 大模型请求超时（秒） | 覆盖**全部** LLM 调用 |
| `TELA_AUTH_USER` | 空 | Basic Auth 用户名 | 与 PASS 同时设置才生效 |
| `TELA_AUTH_PASS` | 空 | Basic Auth 密码 | 建议长随机串 |
| `TELA_AUTH_REALM` | `Tela Studio` | 登录框提示域 | 仅影响弹窗文案 |
| `TELA_NO_BROWSER` | 无图形会话时自动 `1` | 禁止自动开浏览器 | 服务器场景有用 |
| `TELA_PYTHON` | 自动探测 | 指定 Python 解释器 | 需 3.9+ |
| `TELA_MODELS` | 空 | H3 模型目录 | 优先级高于 `studio_config.json` |
| `PYTHONUTF8` | 脚本强制 `1` | UTF-8 模式 | 勿改 |

**`TELA_LLM_TIMEOUT` 是本地补丁新增的**，上游没有这个变量。

`fetch_tela.sh` 参数：`--version` / `--cuda 12|13` / `--force` / `--local <包>` / `--check` / `--dry-run`。

`app.py` 另外还认（脚本不主动设置）：

| 变量 | 作用 |
|---|---|
| `TELA_SUPERVISED` | 由 `run_tela.py` 注入，标记已被守护 |
| `TELA_ROOT_DIR` | 项目根目录，`run_tela.py` 用于路径解析 |
| `H3_MODELS` | `TELA_MODELS` 的旧别名 |
| `COMFYUI_MODELS` | 只读复用 ComfyUI 模型目录 |

---

## 6. 本地改动说明

本 fork 相对上游 v0.5.9 的改动（补丁于 2026-12-26 从 v0.5.2 重新迁移到 v0.5.9；v0.5.2 的架构重构说明见第 9.2 节）。

### 6.1 代码改动（2 个上游文件，均不在完整性校验名单）

**`studio/app.py`**
- import 区加 `hmac`、`PlainTextResponse`
- 新增 Basic Auth 中间件 `_basic_auth_guard`（在 `/outputs`、`/static` mount 之后）
- `main()` 的 `uvicorn.Config` 绑定行改为读 `TELA_HOST`

**`studio/services/comfy_llm.py`**（模块化架构，LLM 逻辑在 app.py 之外）
- 新增 `_llm_timeout_env()`，`_post_chat_completion()` 开头读 `TELA_LLM_TIMEOUT` 全局覆盖
- 8 处超时字面量：

| 调用点 | 场景 | 原值 | 新值 |
|---|---|---|---|
| 看片写词 | swap watch | 90s | **600s** |
| AI 写词（skill chat） | ai write | 90s | **600s** |
| AI 写词（直连） | ai write | 90s | **600s** |
| 提示词润色（skill chat） | polish | 90s | **600s** |
| 提示词润色（直连） | polish | 60s | **600s** |
| 看图识图 | analyze media | 60s | **600s** |
| 连接测试 | llm test | 30s | **120s** |
| 拉模型列表 | llm models | 15s | **60s** |

连接测试和模型列表**没有**设成 600s —— 否则填错地址时 UI 会假死 10 分钟。所有中文错误提示文案已同步（新版用动态 `{timeout}` 文案的地方自动适配）。

### 6.2 新增文件

- `start_tela.sh`：Linux 启动脚本（Python 探测链、PEP 668、清华源/官方 PyPI 回退、无图形会话检测、鉴权状态提示与安全警告）
- `fetch_tela.sh`：引擎拉取脚本（版本读 `BEST_TELA_VERSION`、`nvidia-smi` 探测 CUDA、SHA256 校验、解压到仓库根、许可证归档）
- `download.sh`：H3 模型与 LoRA 下载脚本
- `README.md`：fork 声明与快速开始
- 本文档

### 6.3 查看改动

```bash
git diff upstream/main..main          # 全部改动
git diff upstream/main..main --stat   # 统计
```

---

## 7. 完整性校验

v0.5.2 引入 **RSA-2048 + SHA-256 双层完整性校验**：启动和提交任务时校验核心文件，失败会 HTTP 403 暂停任务，文案是「检测到核心文件被非法修改，校验未通过，已暂停任务执行！」。

v0.5.9 的 `studio/integrity_manifest.json` 保护 **10 个固定文件**：

```
run_tela.py
启动Tela创作中台.bat
studio/STUDIO_LICENSE.txt
studio/bootstrap.sh
studio/core/integrity_guard.py
studio/updater.py
studio/static/assets/author_avatar.png
studio/static/index.html
studio/static/js/modals/anti-resale.js
studio/static/js/main.js
```

**本 fork 改的是 `studio/app.py` 和 `studio/services/comfy_llm.py`——都不在名单内。** 实测启动无 `INTEGRITY WARNING`，任务不受影响。

> ⚠️ **升级时注意**：若要改上面那 10 个文件，需用 `tools/sign_integrity.py` 重新签名，否则触发拦截。日常改 app.py/comfy_llm.py 不受影响。

---

## 8. 模型下载

**目前还没有任何模型权重，这是未完成项。** 需要 **40GB+** 磁盘。
（`models/` 目录会在首次启动或模型管家下载时自动创建，现在还不存在。）

### 8.1 通过界面下载（推荐）

1. 启动服务，浏览器打开
2. 顶部「**模型管家**」
3. 按硬件勾选：

| 显卡 | 推荐量化 | 说明 |
|---|---|---|
| RTX 50 系 (sm_120) | **NVFP4** | 原生支持，体积最小 |
| RTX 30/40 系 (sm_86/89) | **INT4** | 兼容性最好 |
| 显存 < 12GB | INT4 + 流式 | 配合 `vram_policy` |

4. 点「**一键下载所选组合**」

### 8.2 脚本下载

```bash
./download.sh
```

默认下载 VAE、diffusion model、text encoder 与 LoRA（部分行已注释，按需取消注释）。

### 8.3 复用已有 ComfyUI 模型

「模型管家」→ 填入 ComfyUI 目录 → 「关联/扫描目录」，**零额外磁盘占用**。或：

```bash
TELA_MODELS=/path/to/comfyui/models ./start_tela.sh
```

### 8.4 磁盘预留

```bash
df -h .        # 确认剩余 > 60GB
```

---

## 9. 升级与维护

### 9.0 仓库远程配置

**仓库体积只有 ~11MB，不需要 LFS。** `.gitignore` 忽略引擎目录（~800MB），只提交源码脚本。

```bash
git remote -v
# origin    → qingyanjiu/t_linux_auto.git （你的仓库）
# upstream  → panxxpan/Tela-H3-Studio.git （官方，只 fetch）
```

推送：

```bash
git push origin local-patch-v052:main
```

服务器拉取并启动：

```bash
git clone https://github.com/qingyanjiu/t_linux_auto.git
cd t_linux_auto
chmod +x start_tela.sh fetch_tela.sh download.sh
./fetch_tela.sh     # 从 sfumato 官方拉引擎，走服务器网络
./start_tela.sh
```

服务器拉 GitHub 慢可加代理：`https_proxy=http://host:port ./fetch_tela.sh`，或本地下好传上去用 `--local`。

### 9.1 自动更新已失效（这是好事）

`studio/updater.py` 有 Git 仓库守卫：

```python
if is_git_repo(root_dir):
    pending_file.unlink(missing_ok=True)
    return {"ok": False, "error": "检测到当前目录为 Git 仓库，已拒绝覆盖文件。"}
```

只要目录有 `.git`，自更新**主动拒绝覆盖任何文件**：

- ✅ 本地补丁永久有效，不会被官方更新吞掉
- ❌ 官方新版本也不会自动装进来，需手动同步

### 9.2 同步上游更新

```bash
git fetch upstream
git log --oneline HEAD..upstream/main    # 看新提交
```

⚠️ **v0.5.2 是架构重构**（app.py 从 16,493 行拆成 287 行 + 5 模块目录）。当时实测直接 `git merge` 会冲突 3 个文件（README、README.zh-CN、app.py），且即使解决冲突也会得到「缝合怪」——因为函数已被搬走。

**结论**：

- 上游小版本更新（改几行）→ 可 `git merge`，冲突少
- 上游再遇架构重构 → **不要 merge**，按第 6 节重新迁移补丁到新架构（本分支就是这么从 v0.4.14 迁到 v0.5.2 的）

### 9.3 升级引擎（tela 本身）

```bash
./fetch_tela.sh                    # 自动：版本取自 Studio 的 BEST_TELA_VERSION
./fetch_tela.sh --version 0.6.1   # 指定版本
./fetch_tela.sh --cuda 12          # 强制 CUDA 12（cu128）
./fetch_tela.sh --force            # 已有也重下
./fetch_tela.sh --check            # 只看当前安装状态
./fetch_tela.sh --dry-run          # 只打印将执行的 URL
./fetch_tela.sh --local /path/to/x.tgz   # 离线包
```

脚本做的事：读 `BEST_TELA_VERSION`（当前 **0.6.1**）→ `nvidia-smi` 探测 CUDA → 下载 → 官方 `SHA256SUMS.txt` 校验（不一致中止）→ 解压到仓库根 → 归档许可证并还原 Studio LICENSE → 幂等跳过。

### 9.4 版本兼容性

`studio/app.py` 有两道版本门禁：

```python
RECOMMENDED_TELA_VERSION = "0.5.1"    # 最低可用
BEST_TELA_VERSION = "0.6.1"          # 最佳兼容
```

当前目标装 **v0.6.1**（引擎最新版，2026-12-25 发布；`cu134` 需驱动 ≥ R580，`cu128` 需 ≥ R570）。本 fork 将 `BEST_TELA_VERSION` 提到 `0.6.1`，让 `fetch_tela.sh` 默认拉取最新版；上游 Studio v0.5.9 官方发布说明仍标注最佳兼容 `v0.5.26`，Studio 内部能力检测均为 `>=` 语义、无高版本硬拦截，但 0.6.x 的大规模重构未经本机 GPU 实测，若遇到 CLI 参数不兼容可回退：

```bash
./fetch_tela.sh --version 0.5.26 --force
```

---

## 10. 故障排查

### 启动阶段

```bash
# 快速自检
python3 --version
python3 -c "import fastapi, uvicorn, multipart, requests, PIL; print('OK')"
file bin/tela                      # 应为 ELF 64-bit x86-64
ls -l bin/tela | cut -c1-10        # 应有 x 权限
du -sh models/ 2>/dev/null || echo "models/ 不存在"
df -h . | tail -1
```

| 症状 | 原因 | 处理 |
|---|---|---|
| `未找到可用的 Python 3.9+` | 没装 Python | `sudo apt install python3 python3-venv python3-pip` |
| `ModuleNotFoundError: PIL` | 缺 pillow | 重跑 `start_tela.sh`（已自动装）或 `pip install pillow` |
| pip 报 `externally-managed-environment` | PEP 668 | 脚本已自动加 `--break-system-packages` |
| `bash fetch_tela.sh` 报 `$'\r': command not found` / `set: pipefail` / `syntax error near unexpected token $'in\r'` | 脚本被 Windows 中转或 `core.autocrlf=true` 检出成 CRLF | `sed -i 's/\r$//' fetch_tela.sh start_tela.sh download.sh`；根治：`git config --global core.autocrlf input` 后重新 clone（仓库 `.gitattributes` 已强制 `*.sh text eol=lf`） |
| `bin/tela` 未找到 | 引擎未拉 | `./fetch_tela.sh` |
| `error while loading shared libraries` | CUDA 库路径 | `LD_LIBRARY_PATH="$PWD/lib:$LD_LIBRARY_PATH" ./bin/tela --version` |
| `CUDA driver version is insufficient` | 驱动太老 | cu134 需 ≥580；或 `--cuda 12` 换 cu128 |
| 端口被占 | 旧 worker 未退 | 自动 +1 找空闲；或 `TELA_PORT=18000` |
| git push 报 `index-pack failed` | 浅克隆缺历史 | `git fetch --unshallow upstream` |

### 运行阶段

| 症状 | 原因 | 处理 |
|---|---|---|
| 界面能开但提交任务失败 | 模型没下 / 引擎没拉 | 见第 8 节 + `./fetch_tela.sh` |
| 写词超时 | 本地 LLM 太慢 | 调大 `TELA_LLM_TIMEOUT`（默认 600s） |
| 401 | 鉴权开启 | 输入 `TELA_AUTH_USER/PASS` 的凭据 |
| `INTEGRITY WARNING` / 任务 403 | 改了受保护的 10 个文件 | 撤销那些改动，或 `tools/sign_integrity.py` 重签 |
| AI 功能全灰 | 未配置 LLM | 设置页填 Base URL + Key |
| 人脸糊 | 像素预算不足 | 改构图/近景/加 Face Refine（非显存问题） |

### 快速自检脚本

```bash
cd t_linux_auto
echo "--- Python ---";  python3 --version
echo "--- 依赖 ---";    python3 -c "import fastapi, uvicorn, multipart, requests, PIL; print('OK')"
echo "--- 引擎 ---";    file bin/tela | grep -o "ELF 64-bit.*x86-64"
echo "--- 引擎权限 ---"; ls -l bin/tela | cut -c1-10
echo "--- 显卡 ---";     nvidia-smi --query-gpu=name,driver_version --format=csv,noheader
echo "--- 模型 ---";     du -sh models/ 2>/dev/null || echo "models/ 不存在（首次启动后创建）"
echo "--- 磁盘 ---";     df -h . | tail -1
echo "--- 端口 ---";     curl -s -o /dev/null -w "HTTP %{http_code}\n" http://127.0.0.1:17860/
```

---

## 11. 安全提示

### ✅ 已内置 HTTP Basic Auth（本地补丁）

上游程序完全没有鉴权。本仓库加了一层 HTTP Basic Auth 中间件，覆盖**所有**路由，包括 `/outputs/` 和 `/static/`。

**启用方式**（两个变量必须同时设置）：

```bash
TELA_HOST=0.0.0.0 \
TELA_AUTH_USER=admin \
TELA_AUTH_PASS='你的强密码' \
./start_tela.sh
```

启动后浏览器弹**原生登录框**，前端零改动。

| 变量 | 说明 |
|---|---|
| `TELA_AUTH_USER` | 用户名 |
| `TELA_AUTH_PASS` | 密码（建议长随机串） |
| `TELA_AUTH_REALM` | 登录框提示域名，默认 `Tela Studio` |

**行为**：

- 不设变量 = 完全关闭鉴权，本地默认体验与上游一致
- 只设其中一个 → 鉴权不生效，启动时打印警告
- 凭据用 `hmac.compare_digest` **常量时间比对**，防时序攻击
- `TELA_HOST=0.0.0.0` 但没开鉴权 → 脚本打印醒目安全警告

**未加鉴权时的风险**（`0.0.0.0`）：同网段任何人都能提交任务（耗 GPU）、读取 `outputs/` 历史结果、读走 `studio_config.json` 里的 **LLM API Key**。

### 可选：Nginx 反代（公网必做）

Basic Auth 是明文 base64，**公网必须套 HTTPS**：

```nginx
server {
    listen 443 ssl;
    location / {
        proxy_pass http://127.0.0.1:17860;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 1800;      # 长任务必须
        proxy_buffering off;
    }
}
```

双层意义：Nginx 提供 **TLS 加密**，程序那层防止**绕过 Nginx 直连端口**。

### 最省事：SSH 隧道

不开 `0.0.0.0`，加密交给 SSH：

```bash
ssh -L 17860:127.0.0.1:17860 user@your-server
```

本地浏览器开 `http://127.0.0.1:17860`，无需任何鉴权配置。

### 配置里的敏感信息

`studio_config.json` 明文存 `llm_api_key`，已被 `.gitignore` 忽略，**不要**提交或分享。

---

## 附录：升级实测验证记录

### tela 引擎升级到 v0.6.1（2026-12-26）

`sfumato-ai/tela` 于 2026-12-25 发布 v0.6.0 / v0.6.1（最新 `v0.6.1`），官方 `SHA256SUMS.txt` 仍提供 `tela-linux-x86_64-cu134.tar.gz` 与 `cu128` 包，资产命名不变。本 fork 将 `BEST_TELA_VERSION` 提到 `0.6.1`（`studio/app.py` 与 `studio/core/context.py` 同步），`fetch_tela.sh --dry-run` 验证默认目标为 `v0.6.1 / cu134` 且 URL 与校验源正确。Linux 机器上执行 `./fetch_tela.sh --force` 即可更新引擎。兼容性见 9.4 节。

### v0.5.2 → v0.5.9（2026-12-26，Windows 本地验证）

基线重置到上游 v0.5.9（`a365150`），重新套用全部 Linux 补丁并同步文档：

| 项目 | 结果 |
|---|---|
| `py_compile` 语法校验 | ✅ app.py / comfy_llm.py |
| 完整性清单（上游原始 blob） | ✅ 10/10 与 v0.5.9 一致，未触碰受保护文件 |
| 无鉴权启动 | ✅ 根路由 HTTP 200，版本 0.5.9 / BEST_TELA 0.5.26（当时） |
| 鉴权测试 6 项 | ✅ 6/6 |
| `TELA_LLM_TIMEOUT` 覆盖 | ✅ 全局覆盖与无 env 默认 600s 均通过 |
| 上游单元测试 | ✅ 单独运行 `test_refactor_arch.py` 16/16；组合运行 33/34（唯一失败在干净上游同样复现，属上游测试顺序污染） |

> 注：Windows 下 `core.autocrlf=true` 会使 checkout 文件变成 CRLF，本地直接按 SHA-256 校验会不通过；部署到 Linux（LF）后与上游清单一致。

### 从 v0.4.14 迁移到 v0.5.2 的历史记录（macOS）

从 v0.4.14 迁移到 v0.5.2 后在本机（macOS）验证：

| 项目 | 结果 |
|---|---|
| 全量语法校验 | ✅ app.py / comfy_llm.py / routes / integrity_guard / run_tela.py 全过 |
| 无鉴权启动 | ✅ HTTP 200 |
| 鉴权启动 | ✅ HTTP 200，**无 INTEGRITY WARNING** |
| 鉴权测试 6 项 | ✅ 6/6（无凭据401、错密码401、正确200、static拦截/放行、认证头） |
| 超时环境变量单测 | ✅ 8/8 |
| fetch_tela.sh 版本解析 | ✅ 自动读到 0.5.22 |

本地提交链：

```
c744593  ← 上游 tag v0.5.2（基点）
   ↓ 迁移补丁
local-patch-v052  ← 当前分支（Linux 启动 + 鉴权 + 超时 + 外网 + 脚本 + 文档）
```
