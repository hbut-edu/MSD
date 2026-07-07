# Evidence Index

日期：2026-07-04

## 已采集证据

| 编号 | 类型 | 说明 |
| --- | --- | --- |
| ENV-1 | 命令输出 | Windows：Windows 10 Pro for Workstations，Build 26200 |
| ENV-2 | 命令输出 | WSL：2.6.3.0；已有 Ubuntu-22.04；新增 MSD-Ubuntu-24.04 |
| ENV-3 | 命令输出 | Ubuntu：24.04.4 LTS，默认用户 `msd` |
| ENV-4 | 命令输出 | WSL PATH 隔离：`appendWindowsPath=false` 生效 |
| REF-1 | pytest | arena-lite reference：4 passed |
| REF-2 | HTTP | `GET /health` 返回 `{"status":"ok"}` |
| OLLAMA-1 | winget | `Ollama.Ollama` 0.31.1 安装成功 |
| OLLAMA-2 | 命令输出 | `qwen3.5:0.8b` 拉取并完成一次最小推理 |
| DOCKER-1 | winget | `Docker.DockerDesktop` 安装器返回失败码；命令行不可用 |

## 截图待补

GUI 配置项需要人工截图或后续浏览器/桌面工具截图：

- Docker Desktop 首次启动与 WSL integration
- Ollama Windows 托盘或服务状态
- Hermes Dashboard
- OpenCode 桌面端或 TUI 配置
- Gitee/GitHub 远程仓库与 PR 页面
