# 私有 DSH 插件（dsh-muse2grid）与上游同步说明

## 结构
- 上游本体：`wispeldev/muse2grid`（MIT）通过 `git remote upstream` 挂在本 fork 上。
- 本 fork：`546148471/muse2grid`（`origin`）；GitHub 用户账户的 fork 无法设为 private，所以仓库是 public，但 DSH 私有插件代码仅在本目录 `dsh-bundle/` 与本机 `.env`（已 gitignore）中。
- DSH 插件包装：`dsh-bundle/`（configuration-only bundle，只声明 `@deepseek-ai/dsh-mcp-client` 的 stdio MCP 启动）。
- Python 运行环境：`.venv/`（uv 安装的 Python 3.12，已 gitignore）。
- 本机密钥：`.env`（`MUSE2API_KEY` 随机生成，已 gitignore，**不要提交**）。

## 安装与激活（本机已完成）
1. `pnpm --dir /Users/mac/.dsh/profiles/desktop add file:/Users/mac/Desktop/dsh/release/muse2grid/dsh-bundle`
2. `/Users/mac/.dsh/profiles/desktop/package.json` 的 `dsh.profile.bundles` 末尾含 `dsh-muse2grid`。
3. `dsh-bundle/cordis.patch.yml` 的 `command` 用 loader 的 `!!js` + `baseUrl` 相对本文件目录解析 `run-mcp.sh`，不写死任何设备绝对路径；`run-mcp.sh` 按 `MUSE2GRID_HOME` → 脚本上级目录（checkout 内运行）→ `~/.dsh/muse2grid-home` 指针文件 → 常见 checkout 位置的顺序定位仓库根，并设 `MUSE2API_HOME`、`MUSE2API_URL=http://127.0.0.1:18610`、`NO_PROXY`。换设备时若 checkout 不在常见位置，写一行路径到 `~/.dsh/muse2grid-home` 即可。
4. 本体后端由 `run-mcp.sh` 探活自动拉起：启动 MCP 前先探 `http://127.0.0.1:18610/healthz`，不通则在仓库根 detached 启动 `uvicorn app:app --host 127.0.0.1 --port 18610`（日志 `${TMPDIR:-/tmp}/muse2grid-backend.log`），等探活通过（最多约 15 秒）再 exec MCP；`MUSE2GRID_NO_AUTOSTART=1` 可关。手动启动命令同上。
5. DSH 按需工具：`mcp__muse2grid__load_tools` 暴露 `muse_chat` / `muse_image` / `muse_video` / `muse_status` / `muse_task`。

## 同步上游更新（不覆盖私有改动）
```bash
cd /Users/mac/Desktop/dsh/release/muse2grid
git fetch upstream
git merge upstream/main        # 或 git rebase upstream/main
uv pip install -r requirements.txt -r requirements-mcp.txt   # 仅当依赖变化时
```
私有改动除下节登记的本地偏离外全部集中在 `dsh-bundle/`，与上游文件基本无重叠，merge 一般不会冲突；`run-mcp.sh` 相对路径解析，上游拉取后无需改 DSH 配置。每次 merge 后务必复查本地偏离是否被上游覆盖（见下）。
如需推回远端：`git push origin main`（只推自己的 fork，不动 upstream）。

## 本地偏离（上游文件改动，merge 时复查）
- `engine.py`（2026-12-26，审查清单第 1 项）：删除 Chromium 启动参数 `--remote-allow-origins=*`。该参数放开 CDP WebSocket 的 Origin 校验，任意网页可连本机 CDP 端口接管已登录的 Muse 浏览器上下文；删除后恢复 Chromium 默认的同源校验，本机 CDP 客户端（websocket-client 直连、无 Origin 或本机 Origin）不受影响。merge/rebase 上游后执行 `grep -n remote-allow-origins engine.py`，若上游又带回该参数，重新删除。
- `.gitignore`（2026-12-26，审查清单第 13 项）：补 `accounts.json`、`pc_bridge.json`、`*.pem`、`*.key`，防账号池/桥接状态与密钥误提交到 public fork。
- `.github/workflows/ci.yml`（2026-12-26，审查清单第 18 项）：本 fork 新增的最小 CI（语法检查 + 精选离线 unittest + CDP 参数回归 grep + 密钥扫描），上游无此文件。因推送 PAT 缺 `workflow` scope，该文件暂仅保留在 m1 本地未提交，PAT 补 scope 后 `git add .github/workflows/ci.yml && git commit && git push` 即可。

## 账号导入（需用户配合，外部资源）
1. 打开 http://127.0.0.1:18610/admin，填入 `.env` 中的 `MUSE2API_KEY`（`grep '^MUSE2API_KEY=' .env`）。
2. 登录 https://muse.ai/，二选一导入会话 cookie：
   - Chrome 扩展一键读取：`chrome://extensions` 开启开发者模式 → Load unpacked → 选 `extension/` → 在 muse.ai 点扩展图标填 `http://127.0.0.1:18610` 与 `m2a_...` API Key → Read and import。
   - 手动粘贴：Account Pool → + Add Account → 粘贴 `hatch_sess=...`（或批量 `label | hatch_sess=...`）。
3. 导入后 `mcp__muse2grid__muse_status` 的 `total/runnable` 应 > 0。

## 边界与风险
- 非官方逆向，依赖 muse.ai 登录态，存在账号风控风险；Safe Quota Guard 默认 80% 保护每周免费额度。
- 推理/编程/电脑操控仍由 DSH 原生强推理模型与 tool_calls/cua 承担；muse2grid 的定位是生图/生视频/外包内容生成，不作为 DSH 主推理模型。
