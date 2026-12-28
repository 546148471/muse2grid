# dsh-muse2grid（Muse2Grid 接入）

把 Muse 额度变成 DSH 的生图/生视频 MCP 工具（私有 fork，上游 `wispeldev/muse2grid`）。

## 装插件 ≠ 能用：先 bootstrap 后端

本 bundle 只是 DSH 侧的 MCP 启动声明；真正的后端（`app.py` + `.venv` + `mcp_server.py`）必须在本机有一份 checkout。新设备三步：

```bash
git clone https://github.com/546148471/muse2grid.git ~/muse2grid
cd ~/muse2grid && ./setup.sh          # Python 3.12 优先，锁定依赖 requirements-lock.txt
mkdir -p ~/.dsh && echo ~/muse2grid > ~/.dsh/muse2grid-home
```

或一键：`bootstrap.sh ~/muse2grid`（随 bundle 分发，`--dry-run` 只看计划）。然后重启 DSH，在 http://127.0.0.1:18610/admin 导入 muse.ai 账号（API Key 在 checkout 的 `.env` 里，不打印到终端）。

## 运行方式

- `run-mcp.sh` 定位 checkout（`MUSE2GRID_HOME` → 脚本上级 → `~/.dsh/muse2grid-home` 指针 → 常见位置），探活 `http://127.0.0.1:18610/healthz`（venv python 探活，不依赖 curl），不通则 detached 拉起后端（日志 `${TMPDIR:-/tmp}/muse2grid-backend.log`，5MB 轮转，pid 文件同目录），等探活通过再 exec MCP。`MUSE2GRID_NO_AUTOSTART=1` 可关。
- healthz 带身份（service/version/bundle_version/commit）；旧后端或端口被占只警告、不自动杀进程。
- 后端中途死掉时，MCP 连接拒绝会自启一次并重试（`MUSE2GRID_NO_AUTOSTART=1` 时不自启）。
- 应用内检查更新/升级源默认指向自家 fork `546148471/muse2grid`，绝不拉上游覆盖本地偏离（见 `UPSTREAM-SYNC.md`）。

## 版本

bundle 版本见 `package.json`；发版 tag 形态 `dsh-bundle-<version>`（**绝不用 `v*`**，那会触发上游 Windows tray Release）。
