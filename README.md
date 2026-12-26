# Tela Studio（Linux 定制版）

> **本仓库 fork 自 [panxxpan/Tela-H3-Studio](https://github.com/panxxpan/Tela-H3-Studio)**（上游 v0.5.9），在此基础上做了 Linux 适配与本地化改造。原项目版权归原作者所有，本 fork 仅保留改造所需的最小改动。

这是一个 [MiniMax H3](https://github.com/MiniMax-AI) 视频生成模型的本地创作工作台，提供 Web UI 管理提示词、任务队列、模型下载与生成流程。推理引擎使用 [sfumato-ai/tela](https://github.com/sfumato-ai/tela)。

---

## 与上游的差异

本 fork 在官方 v0.5.9 基础上增加了以下改动：

| 改动 | 说明 |
|---|---|
| **Linux 启动脚本** | 新增 `start_tela.sh`，Linux 下可直接启动（上游 v0.5.4 起也提供 Linux 支持，本脚本额外集成环境变量与鉴权配置） |
| **引擎拉取脚本** | 新增 `fetch_tela.sh`，从 tela 官方 Releases 自动下载并校验引擎，仓库本身不含 800MB 二进制 |
| **HTTP Basic Auth** | 可选鉴权，通过 `TELA_AUTH_USER` / `TELA_AUTH_PASS` 启用，保护局域网访问 |
| **大模型超时可调** | 写词/看图超时从 90s/60s 放宽到 600s，可用 `TELA_LLM_TIMEOUT` 全局覆盖（位于 `studio/services/comfy_llm.py`） |
| **外网访问可配** | `TELA_HOST=0.0.0.0` 允许局域网访问（默认仍为 `127.0.0.1`） |
| **与上游同步** | 已同步至上游 v0.5.9（模块化架构，引擎目标 `sfumato-ai/tela v0.6.1`），全部本地补丁重新迁移 |
| **部署文档** | 新增 `LINUX-部署说明.md`，含环境、配置、升级、故障排查 |

**功能主体与原版一致**，未改动生成逻辑、模型或任务流程。

> v0.5.9 的 RSA/SHA-256 完整性校验保护 10 个核心文件（`run_tela.py`、`integrity_guard.py`、`updater.py`、前端静态资源等）。本 fork 的改动只落在 `studio/app.py` 与 `studio/services/comfy_llm.py`——**均不在校验名单内**，因此不会触发"篡改"拦截，任务正常执行。

---

## 快速开始（Linux）

```bash
git clone https://github.com/qingyanjiu/t_linux_auto.git
cd t_linux_auto

chmod +x start_tela.sh fetch_tela.sh
# 若脚本经 Windows 中转后出现 $'\r': command not found，先执行：
# sed -i 's/\r$//' fetch_tela.sh start_tela.sh download.sh

# 1. 拉取 tela 推理引擎（约 481MB，从官方 Releases 下载并校验 SHA256）
./fetch_tela.sh

# 2. 启动 Web UI
./start_tela.sh
```

浏览器打开 `http://127.0.0.1:17860`（端口以启动输出为准）。首次启动后进「模型管家」下载 H3 模型权重（需 40GB+ 磁盘）。

> ⚠️ 本仓库**不包含** tela 引擎二进制和模型权重，均由脚本按需从官方源拉取。这是为了保持仓库轻量（约 11MB），便于快速 clone 和同步。

### 局域网访问（建议加鉴权）

```bash
TELA_HOST=0.0.0.0 TELA_AUTH_USER=admin TELA_AUTH_PASS='你的强密码' ./start_tela.sh
```

不设 `TELA_AUTH_*` 时不鉴权；设了 `TELA_HOST=0.0.0.0` 又不设鉴权，启动脚本会打印安全警告。

---

## 常用环境变量

| 变量 | 默认值 | 作用 |
|---|---|---|
| `TELA_HOST` | `127.0.0.1` | 监听地址，设 `0.0.0.0` 允许局域网访问 |
| `TELA_PORT` | 自动 | 固定端口 |
| `TELA_LLM_TIMEOUT` | `600` | 大模型请求超时（秒），覆盖全部 LLM 调用 |
| `TELA_AUTH_USER` / `TELA_AUTH_PASS` | 空 | 同时设置时启用 HTTP Basic Auth |
| `TELA_AUTH_REALM` | `Tela Studio` | 登录框提示文字 |
| `TELA_PYTHON` | 自动 | 指定 Python 解释器 |
| `TELA_NO_BROWSER` | 自动 | 设 `1` 时不自动打开浏览器 |

完整说明见 **[LINUX-部署说明.md](LINUX-部署说明.md)**。

---

## 同步上游更新

本仓库的 `upstream` 指向官方 `panxxpan/Tela-H3-Studio`。需要跟进官方更新时：

```bash
git fetch upstream
git merge upstream/main
```

冲突只可能出现在 `studio/app.py` 与 `studio/services/comfy_llm.py`（本 fork 改动的仅有的两个上游文件）；`start_tela.sh`、`fetch_tela.sh`、文档等新增文件不受影响。详见部署文档第 9 节。

---

## 许可证

- 原项目与 Tela Studio 相关代码：版权归上游作者，遵循原仓库 [LICENSE](LICENSE)。
- tela 推理引擎：独立的第三方二进制，由 `fetch_tela.sh` 从官方 Releases 获取，其许可证归档在引擎包内（`bin/licenses/`）。
- 本 fork 的改动：按原项目许可证条款提供。
