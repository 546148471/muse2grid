# 私有 DSH 插件（dsh-muse2grid）与上游同步说明

更新：2026-12-28（bundle 1.2.0）。

## 结构
- 上游本体：`wispeldev/muse2grid`（MIT），`git remote upstream` 挂在本 fork 上。
  **fork 点 `2e12832`**（`docs(mcp): remove outdated 5/6/8/10s duration note`）；
  2026-12-28 经 GitHub API 复核上游 `main` 仍停在该提交，**上游无新提交、无需合并**。
- 本 fork：`546148471/muse2grid`（`origin`）。GitHub 用户账户的 fork 无法设为
  private，所以仓库是 public；DSH 插件包装在 `dsh-bundle/`，本机密钥在 `.env`
  （已 gitignore，**不要提交**）。
- DSH 插件包装：`dsh-bundle/`（configuration-only bundle，只声明
  `@deepseek-ai/dsh-mcp-client` 的 stdio MCP 启动）。bundle 版本见
  `dsh-bundle/package.json`（1.2.0）；发版 tag 形态 **`dsh-bundle-<version>`**，
  **绝不用 `v*`**——上游 `release.yml` 见 `v*` tag 会自动发 Windows tray Release。
- Python 运行环境：`.venv/`（Python **3.12**，见 `.python-version`，已 gitignore）；
  依赖锁定在 `requirements-lock.txt`（由已验证的 m1 `.venv` 导出），
  `requirements.txt` + `requirements-mcp.txt` 只保留宽松下限。
- CI：`.github/workflows/ci.yml` 已提交并启用（a629e3d 起；ubuntu + macos、
  Python 3.12、锁定依赖、精选离线 unittest + fork 回归 `tests/test_fork_bundle.py`
  + 壳脚本语法/干跑检查 + CDP 参数回归 grep + 密钥扫描）。

## 安装与激活
正式分发走私有索引源「ET 的私有 DSH 插件」：索引条目登记
`git+https://github.com/546148471/muse2grid.git#<commit>` 形态（子目录
`dsh-bundle`），DSH 从索引安装/更新，不再用本机 `file:` 路径装法。

**装插件 ≠ 能用**：bundle 只是 MCP 启动声明，后端（`app.py` + `.venv` +
`mcp_server.py`）必须在本机有一份 checkout。新设备三步（或一键
`dsh-bundle/bootstrap.sh ~/muse2grid`，`--dry-run` 只看计划）：

```bash
git clone https://github.com/546148471/muse2grid.git ~/muse2grid
cd ~/muse2grid && ./setup.sh          # Python 3.12 优先，装锁定依赖；API Key 只进 .env、不打印
mkdir -p ~/.dsh && echo ~/muse2grid > ~/.dsh/muse2grid-home
```

运行方式：
- `dsh-bundle/cordis.patch.yml` 的 `command` 用 loader 的 `!!js` + `baseUrl`
  相对本文件目录解析 `run-mcp.sh`，不写死设备绝对路径。
- `run-mcp.sh` 按 `MUSE2GRID_HOME` → 脚本上级目录（checkout 内运行）→
  `~/.dsh/muse2grid-home` 指针 → 常见 checkout 位置定位仓库根；定位不到时报错
  并给出上面三步命令。定位后设 `MUSE2API_HOME`、`MUSE2API_URL`
  （默认 `http://127.0.0.1:18610`）、`MUSE2API_REPOSITORY=546148471/muse2grid`
  （应用内检查更新/升级只对自家 fork，见本地偏离）、`NO_PROXY`。
- 启动 MCP 前用 checkout 的 venv python 探活 `/healthz`（不依赖 curl，支持
  `http://[::1]:18610` 形态）；不通则 detached 拉起后端（日志
  `${TMPDIR:-/tmp}/muse2grid-backend.log`，5MB 轮转，pid 写
  `muse2grid-backend.pid`），等探活通过（约 15 秒）再 exec MCP；仍不通则把
  日志尾巴打到 stderr 后照常启 MCP。`MUSE2GRID_NO_AUTOSTART=1` 可关自启。
- `/healthz` 带身份（`service`/`version`/`bundle_version`/`commit`）：旧后端
  被复用、端口被异物占用时启动器只在 stderr 警告，**不自动杀任何进程**。
- 后端中途死掉时，MCP 侧连接拒绝会自启一次并重试（`mcp_server.py`
  `_try_autostart_backend`；`MUSE2GRID_NO_AUTOSTART=1` 时不自启，报
  `server_offline` 不可重试）。
- DSH 按需工具：`mcp__muse2grid__load_tools` 暴露 `muse_chat` / `muse_image`
  / `muse_video` / `muse_status` / `muse_task`。

## 同步上游更新（不覆盖本地偏离）
```bash
cd <checkout>
git fetch upstream            # m1 需走系统代理：HTTPS_PROXY=http://127.0.0.1:7897
git merge upstream/main       # 或 git rebase upstream/main
./setup.sh                    # 依赖变化时重装（锁定清单随之更新并提交）
```
私有改动除下节登记的本地偏离外全部集中在 `dsh-bundle/`，与上游文件重叠少；
每次 merge 后务必逐条复查本地偏离是否被上游覆盖，并跑
`python -m unittest tests.test_fork_bundle`。推回远端只推自己的 fork：
`git push origin main`（不动 upstream）。发版：升 `dsh-bundle/package.json`
版本 → 回归 + CI 绿 → 打 tag `dsh-bundle-<version>` → 推送 → 私有索引 gist
登记新 commit 并回读确认。

## 本地偏离（上游文件改动，merge 时逐条复查）
- `engine.py`（2026-12-26）：删除 Chromium 启动参数 `--remote-allow-origins=*`，
  恢复 CDP WebSocket 默认同源校验。复查：`grep -n remote-allow-origins engine.py`
  应无命中（CI 有回归 grep）。**CORS/绑定/隧道鉴权三项按 Chen 决定不收紧**
  （保手机 Safari 隧道用法），不要顺手改。
- `.gitignore`（2026-12-26）：补 `accounts.json`、`pc_bridge.json`、`*.pem`、
  `*.key`，防账号池/桥接状态与密钥误提交到 public fork。
- `.github/workflows/ci.yml`（2026-12-26 新增，a629e3d 提交启用；1.2.0 扩
  macos job + 壳测试）：上游无此文件。
- 应用内更新源指向自家 fork（1.2.0）：`app.py` `REPO_SLUG` 默认
  `546148471/muse2grid`（原上游；真点升级拉上游会覆盖全部本地偏离）、
  `version.json` 的 `repo`、`VERSION_REPORTING.md`、`admin.html` 静态仓库链接、
  `run-mcp.sh`/`mcp_server.py` 自启环境均默认 fork；`MUSE2API_REPOSITORY`
  可显式覆盖。
- `app.py` `/healthz` 身份字段（1.2.0）：`service/version/bundle_version/commit`
  （commit 取 `MUSE2API_BUILD_SHA` 或 checkout HEAD），供启动器识别旧后端/端口异物。
- `mcp_server.py` 后端自启重试（1.2.0）：连接拒绝时本地自启一次并重试，
  日志/pid 与启动器共用 `${TMPDIR}/muse2grid-backend.*`。
- `store.py` 账号文件权限（1.2.0）：`_write` 显式 `os.fchmod(fd, 0o600)`
  （含 session cookie 的 `accounts.json` 不再只靠 mkstemp 默认 mode），
  `tests/test_fork_bundle.py` 钉住。
- `setup.sh` / `setup.ps1`（1.2.0）：装 `requirements-lock.txt`、Python 3.12
  优先、新生成 API Key 只写 `.env` 不再明文打印（`.env` 另 chmod 600）。
- 新增文件（1.2.0）：`requirements-lock.txt`、`.python-version`、
  `dsh-bundle/README.md`、`dsh-bundle/bootstrap.sh`、`tests/test_fork_bundle.py`。

## 账号导入（需用户配合，外部资源）
1. 打开 http://127.0.0.1:18610/admin，API Key 在 checkout 的 `.env` 里
   （`MUSE2API_KEY`，不要贴进聊天/提交）。
2. 登录 https://muse.ai/，二选一导入会话 cookie：
   - Chrome 扩展一键读取：`chrome://extensions` 开启开发者模式 → Load unpacked
     → 选 `extension/` → 在 muse.ai 点扩展图标填 `http://127.0.0.1:18610`
     与 API Key → Read and import。
   - 手动粘贴：Account Pool → + Add Account → 粘贴 `hatch_sess=...`
     （或批量 `label | hatch_sess=...`）。
3. 导入后 `mcp__muse2grid__muse_status` 的 `total/runnable` 应 > 0。

## 边界与风险
- 非官方逆向，依赖 muse.ai 登录态，存在账号风控风险；Safe Quota Guard
  默认 80% 保护每周免费额度。
- 推理/编程/电脑操控仍由 DSH 原生强推理模型与 tool_calls/cua 承担；
  muse2grid 的定位是生图/生视频/外包内容生成，不作为 DSH 主推理模型。
