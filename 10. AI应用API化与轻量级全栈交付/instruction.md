# 10. AI 应用 API 化与轻量级全栈交付 - 实验手册

## 实验主题

本实验把前面实现的 Agent、RAG、Harness 或多 Agent 工作流封装成可被外部调用的软件服务。课程重点不是做复杂页面，而是理解一个 AI 能力如何从本地脚本变成 API，再被前端页面、其他系统或 Agent Skill 调用，形成最小可交付应用。

第08章解决运行时治理，第09章解决工作流编排。本章关注交付边界：调用方如何知道接口地址、请求格式、鉴权方式、错误语义和部署方式。一个 AI 能力只有被清楚地封装、验证和说明，才算真正进入软件交付环节。

## 前后课程关系

本章是前面多个实验的收束：

```text
本地函数或工作流
    ↓
FastAPI 服务
    ↓
Token 鉴权与错误处理
    ↓
命令行和前端调用验证
    ↓
Skill/API 契约说明
    ↓
Docker 本地交付
```

同学们可以把本章示例中的 `run_ai_workflow()` 替换为前序 RAG、Harness 或多 Agent 工作流，但接口边界、鉴权、测试和 Docker 交付流程应保持一致。

## 实验目标

完成本实验后，同学们应能够：

1. 使用 FastAPI 将 Python AI 工作流封装为 REST API。
2. 使用 Pydantic 定义请求体和响应体。
3. 通过环境变量读取本地测试 Token，避免把密钥写死在代码中。
4. 验证 `/health`、无 Token 401、带 Token 成功调用、空问题校验失败等场景。
5. 编写最小前端页面调用后端 API，且不在 HTML 中硬编码 Token。
6. 理解跨域、端口、环境变量和本地部署的基本问题。
7. 使用 Dockerfile 描述服务运行环境，并通过容器健康检查验证。
8. 将 API 能力整理为 Skill 契约，理解“能力包 -> 服务接口 -> 应用交付”的链路。
9. 使用 conda、Docker、macOS/Linux/Windows 命令复现实验流程。

## 课程概览

本实验建议安排 300 分钟。如果课堂时间压缩为 240 分钟，可将 Docker 和前端美化作为课后扩展。

| 时间段 | 教学环节 | 核心目标 | 关键技术栈 |
| :-- | :-- | :-- | :-- |
| 0-25' | 从脚本到服务 | 理解 API 化交付价值 | REST, HTTP |
| 25-60' | FastAPI 基础服务 | 创建健康检查和问答接口 | FastAPI |
| 60-95' | 请求/响应模型 | 用 Pydantic 约束输入输出 | Pydantic |
| 95-130' | Token 鉴权 | 使用环境变量和 Authorization Header | HTTP Auth |
| 130-165' | 命令行验证 | 验证 200、401、422 等场景 | curl |
| 165-200' | 最小前端页面 | 用 HTML/JS 调用后端 API | fetch API |
| 200-230' | Skill/API 契约 | 描述能力边界和接口约定 | SKILL.md |
| 230-270' | Docker 本地交付 | 构建镜像并运行服务 | Docker |
| 270-300' | 三平台复现与复盘 | 记录平台差异和失败反馈 | Cross-platform |

## 实验安全注意事项

1. 本实验使用本地测试 Token，不要使用真实生产 Token。
2. Token 通过环境变量传入，不写入 `app.py`、`index.html`、报告或截图。
3. 本地服务只监听 `127.0.0.1` 或容器映射端口，不要暴露到公网。
4. 如果使用 Docker，不要把包含隐私数据的目录复制进镜像。
5. 前端页面仅用于教学演示，不要收集真实用户信息。
6. 如果替换为真实 RAG 或 Agent 工作流，日志中不要写入隐私输入、密钥或内部服务地址。

## 环境准备与验证

### 1. 创建实验目录

macOS / Linux：

```bash
mkdir ai_api_delivery_lab
cd ai_api_delivery_lab
conda create -n ai-api-delivery-lab python=3.11 -y
conda activate ai-api-delivery-lab
python --version
```

Windows PowerShell：

```powershell
mkdir ai_api_delivery_lab
cd ai_api_delivery_lab
conda create -n ai-api-delivery-lab python=3.11 -y
conda activate ai-api-delivery-lab
python --version
```

如果 Windows 已安装 Miniconda，但 PowerShell 提示无法识别 `conda`，可以改用 Anaconda Prompt；也可以执行 `& "$env:USERPROFILE\miniconda3\Scripts\conda.exe" init powershell` 后重新打开 PowerShell。实际安装目录不同的同学需要相应调整路径。

如果没有 conda，也可以使用 `venv`。Windows 激活命令为 `.\.venv\Scripts\Activate.ps1`，macOS/Linux 激活命令为 `source .venv/bin/activate`。

### 2. 建议文件结构

```text
ai_api_delivery_lab/
├── workflow.py
├── app.py
├── smoke_api.py
├── index.html
├── requirements.txt
├── Dockerfile
├── skill/
│   └── SKILL.md
└── tests/
    └── test_api.py
```

### 3. 安装依赖

创建 `requirements.txt`：

```text
fastapi
uvicorn
pydantic
httpx
pytest
```

安装依赖：

```bash
pip install -r requirements.txt
```

## 第一阶段：本地工作流函数

### 目标

先把 AI 能力封装成普通 Python 函数。真实项目中这里可以换成 RAG、Agent、Harness 或第09章多 Agent 工作流。

创建 `workflow.py`：

```python
def run_ai_workflow(question: str) -> dict:
    """教学用 AI 工作流：根据问题返回结构化答案。"""

    question = question.strip()
    if not question:
        return {
            "answer": "问题不能为空。",
            "sources": [],
            "ok": False,
        }

    if "RAG" in question or "检索" in question:
        answer = "RAG 通过检索外部资料增强回答，可以降低幻觉风险。"
        sources = ["course_notes:rag"]
    elif "Harness" in question or "护栏" in question:
        answer = "Harness 工程通过代码级护栏限制 Agent 的工具调用范围。"
        sources = ["course_notes:harness"]
    elif "Agent" in question or "状态机" in question:
        answer = "Agent 工作流可以用目标契约、状态机、检查点和测试结果来约束。"
        sources = ["course_notes:agent_workflow"]
    else:
        answer = "当前示例工作流没有找到足够资料，可在后续接入真实 RAG。"
        sources = []

    return {
        "answer": answer,
        "sources": sources,
        "ok": bool(sources),
    }
```

## 第二阶段：FastAPI 服务与鉴权

### 目标

创建 `app.py`，提供 `/health` 和 `/api/ask` 两个接口。Token 从环境变量 `COURSE_API_TOKEN` 读取，避免写死在代码中。

创建 `app.py`：

```python
import os
import time
import uuid

from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from workflow import run_ai_workflow


API_TOKEN_ENV = "COURSE_API_TOKEN"

app = FastAPI(title="Modern Software AI API", version="0.2.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://127.0.0.1:8000", "http://localhost:8000", "null"],
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["Authorization", "Content-Type"],
)


class AskRequest(BaseModel):
    """请求体模型限制问题长度，避免无边界输入。"""

    question: str = Field(min_length=1, max_length=500)


class AskResponse(BaseModel):
    """响应体模型让调用方知道返回字段。"""

    answer: str
    sources: list[str]
    ok: bool
    request_id: str
    elapsed_ms: int


def expected_token() -> str:
    """从环境变量读取 Token，缺失时返回明确服务端错误。"""

    token = os.getenv(API_TOKEN_ENV)
    if not token:
        raise HTTPException(status_code=500, detail=f"{API_TOKEN_ENV} is not configured")
    return token


def check_token(authorization: str | None) -> None:
    """检查 Authorization Header 是否为 Bearer Token。"""

    expected = f"Bearer {expected_token()}"
    if authorization != expected:
        raise HTTPException(status_code=401, detail="invalid token")


@app.get("/health")
def health() -> dict:
    """健康检查不需要 Token，便于容器和脚本确认服务存活。"""

    return {"status": "ok"}


@app.post("/api/ask", response_model=AskResponse)
def ask(payload: AskRequest, request: Request, authorization: str | None = Header(default=None)) -> dict:
    """核心业务接口：鉴权后调用本地 AI 工作流。"""

    check_token(authorization)
    start = time.perf_counter()
    result = run_ai_workflow(payload.question)
    elapsed_ms = int((time.perf_counter() - start) * 1000)
    return {
        **result,
        "request_id": request.headers.get("X-Request-ID", str(uuid.uuid4())),
        "elapsed_ms": elapsed_ms,
    }
```

设置本地测试 Token。

macOS / Linux：

```bash
export COURSE_API_TOKEN="dev-local-token"
```

Windows PowerShell：

```powershell
$env:COURSE_API_TOKEN="dev-local-token"
```

启动服务：

```bash
uvicorn app:app --host 127.0.0.1 --port 8000
```

打开浏览器访问：

```text
http://127.0.0.1:8000/docs
```

## 第三阶段：命令行验证 API

### 目标

本阶段验证健康检查、无 Token、带 Token、空问题等关键场景。先保持 `uvicorn` 终端运行，再打开第二个终端执行命令。

macOS / Linux 健康检查：

```bash
curl http://127.0.0.1:8000/health
```

Windows PowerShell 健康检查：

```powershell
curl.exe http://127.0.0.1:8000/health
```

无 Token 请求应返回 401。

macOS / Linux：

```bash
curl -i -X POST http://127.0.0.1:8000/api/ask \
  -H "Content-Type: application/json" \
  -d '{"question":"RAG 是什么？"}'
```

Windows PowerShell：

```powershell
curl.exe -i -X POST http://127.0.0.1:8000/api/ask -H "Content-Type: application/json" --data-raw '{\"question\":\"RAG\"}'
```

带 Token 请求应返回 200 和 JSON 回答。

macOS / Linux：

```bash
curl -X POST http://127.0.0.1:8000/api/ask \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer dev-local-token" \
  -d '{"question":"RAG 是什么？"}'
```

Windows PowerShell：

```powershell
curl.exe -X POST http://127.0.0.1:8000/api/ask -H "Content-Type: application/json" -H "Authorization: Bearer dev-local-token" --data-raw '{\"question\":\"RAG\"}'
```

空问题会触发 Pydantic 校验。macOS / Linux：

```bash
curl -i -X POST http://127.0.0.1:8000/api/ask \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer dev-local-token" \
  -d '{"question":""}'
```

Windows PowerShell：

```powershell
curl.exe -i -X POST http://127.0.0.1:8000/api/ask -H "Content-Type: application/json" -H "Authorization: Bearer dev-local-token" --data-raw '{\"question\":\"\"}'
```

## 第四阶段：编写自动化 API 测试

### 目标

用 pytest 验证接口行为，避免只依赖手工截图。

创建 `tests/test_api.py`：

```python
import os

from fastapi.testclient import TestClient

from app import app


os.environ["COURSE_API_TOKEN"] = "test-token"
client = TestClient(app)


def test_health():
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_ask_without_token_returns_401():
    response = client.post("/api/ask", json={"question": "RAG 是什么？"})

    assert response.status_code == 401


def test_ask_with_token_returns_answer():
    response = client.post(
        "/api/ask",
        json={"question": "RAG 是什么？"},
        headers={"Authorization": "Bearer test-token"},
    )

    body = response.json()
    assert response.status_code == 200
    assert body["ok"] is True
    assert body["sources"] == ["course_notes:rag"]
    assert body["request_id"]


def test_empty_question_returns_422():
    response = client.post(
        "/api/ask",
        json={"question": ""},
        headers={"Authorization": "Bearer test-token"},
    )

    assert response.status_code == 422
```

运行：

```bash
python -m pytest -q
```

预期看到：

```text
4 passed
```

## 第五阶段：服务烟测脚本

### 目标

`smoke_api.py` 用于在本机、Linux 服务器、Windows 服务器和 Docker 容器外统一验证运行中的服务。它比手工 curl 更适合做维护者跑通测试。

创建 `smoke_api.py`：

```python
import json
import sys
import urllib.error
import urllib.request


def request_json(url: str, method: str = "GET", token: str | None = None, body: dict | None = None) -> tuple[int, str]:
    data = None if body is None else json.dumps(body).encode("utf-8")
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, response.read().decode("utf-8")
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read().decode("utf-8")


def main() -> None:
    base_url = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000"
    token = sys.argv[2] if len(sys.argv) > 2 else "dev-local-token"

    health_status, health_body = request_json(f"{base_url}/health")
    no_token_status, _ = request_json(f"{base_url}/api/ask", method="POST", body={"question": "RAG 是什么？"})
    ok_status, ok_body = request_json(
        f"{base_url}/api/ask",
        method="POST",
        token=token,
        body={"question": "RAG 是什么？"},
    )

    print("health", health_status, health_body)
    print("no_token", no_token_status)
    print("with_token", ok_status, ok_body)

    assert health_status == 200
    assert no_token_status == 401
    assert ok_status == 200


if __name__ == "__main__":
    main()
```

服务启动后运行：

```bash
python smoke_api.py http://127.0.0.1:8000 dev-local-token
```

Windows PowerShell：

```powershell
python smoke_api.py http://127.0.0.1:8000 dev-local-token
```

## 第六阶段：最小前端页面

### 目标

前端页面用于演示外部调用方如何使用 API。为了避免泄露测试 Token，页面不硬编码 Token，而是让同学在本地输入。

创建 `index.html`：

```html
<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <title>AI API Demo</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 820px; margin: 40px auto; line-height: 1.6; }
    label { display: block; margin-top: 14px; font-weight: 600; }
    input, textarea { width: 100%; box-sizing: border-box; padding: 8px; }
    textarea { min-height: 100px; }
    button { padding: 8px 16px; margin-top: 12px; }
    pre { background: #f5f5f5; padding: 16px; overflow: auto; }
  </style>
</head>
<body>
  <h1>AI API Demo</h1>

  <label for="apiBase">API 地址</label>
  <input id="apiBase" value="http://127.0.0.1:8000" />

  <label for="token">本地测试 Token</label>
  <input id="token" type="password" placeholder="输入 COURSE_API_TOKEN 的值" />

  <label for="question">问题</label>
  <textarea id="question">RAG 是什么？</textarea>

  <button onclick="ask()">发送</button>
  <pre id="result"></pre>

  <script>
    async function ask() {
      const apiBase = document.getElementById("apiBase").value.replace(/\/$/, "");
      const token = document.getElementById("token").value;
      const question = document.getElementById("question").value;
      const result = document.getElementById("result");
      result.textContent = "请求中...";
      try {
        const res = await fetch(`${apiBase}/api/ask`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Authorization": `Bearer ${token}`
          },
          body: JSON.stringify({ question })
        });
        const data = await res.json();
        result.textContent = JSON.stringify(data, null, 2);
      } catch (err) {
        result.textContent = String(err);
      }
    }
  </script>
</body>
</html>
```

打开方式：

1. 保持 FastAPI 服务运行。
2. 用浏览器打开 `index.html`。
3. 在 Token 输入框中输入本地环境变量的值，例如 `dev-local-token`。
4. 点击“发送”，观察返回 JSON。

如果浏览器出现 CORS 报错，先确认 `app.py` 中 `allow_origins` 包含本地页面来源。直接双击 HTML 文件时，部分浏览器来源为 `null`，本实验已加入教学用 `null` 来源；真实系统不应这样配置。

## 第七阶段：Skill/API 交付契约

### 目标

API 解决“外部系统如何调用能力”，Skill 解决“Agent 或开发者如何理解和复用能力”。本阶段将 `/api/ask` 的能力整理成 Skill 契约。

创建目录：

```bash
mkdir -p skill
```

Windows PowerShell：

```powershell
mkdir skill
```

创建 `skill/SKILL.md`：

````markdown
---
name: course-qa-api
description: 通过本地 FastAPI 服务回答现代软件开发技术课程相关问题。适用于查询 RAG、Harness、Agent、TDD、CI/CD 等课程概念；调用前必须确认 API 服务已启动，并通过环境变量或本地配置提供 Token。
---

# Course QA API

## 能力范围

- 接收一个课程相关问题。
- 调用 `POST /api/ask`。
- 返回 `answer`、`sources`、`ok`、`request_id`、`elapsed_ms` 字段。

## 接口约定

- URL: `http://127.0.0.1:8000/api/ask`
- Method: `POST`
- Header: `Authorization: Bearer <LOCAL_TEST_TOKEN>`
- Body:

```json
{
  "question": "RAG 是什么？"
}
```

## 失败处理

- `401`：检查 Token 是否与 `COURSE_API_TOKEN` 一致。
- `422`：检查请求体字段和问题长度。
- `500`：检查服务端是否设置 `COURSE_API_TOKEN`。
- `ok=false`：说明当前示例工作流没有足够资料回答。
````

## 第八阶段：Docker 本地交付

### 目标

Docker 用于验证服务能在独立环境中启动。容器运行时仍然通过环境变量传入 Token。

创建 `Dockerfile`：

```dockerfile
FROM python:3.11-slim

WORKDIR /app
COPY requirements.txt .
ARG PIP_INDEX_URL=https://pypi.org/simple
RUN pip install --index-url "$PIP_INDEX_URL" --no-cache-dir -r requirements.txt

COPY app.py workflow.py smoke_api.py ./

EXPOSE 8000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
```

构建镜像：

```bash
docker build -t ai-api-delivery-lab .
```

如果当前网络访问默认 PyPI 不稳定，可使用镜像源构建：

```bash
docker build --build-arg PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple -t ai-api-delivery-lab .
```

运行容器：

```bash
docker run --rm -p 8000:8000 -e COURSE_API_TOKEN=dev-local-token ai-api-delivery-lab
```

打开另一个终端执行烟测：

```bash
python smoke_api.py http://127.0.0.1:8000 dev-local-token
```

如果本机 Docker daemon 未启动，先打开 Docker Desktop 或检查 Linux Docker 服务。Docker 不可用时，仍需完成 conda/pytest/uvicorn 路径，并在报告中说明 Docker 环境限制。

## 第九阶段：交付检查清单

完成本实验后，至少检查：

1. `workflow.py` 可独立返回结构化结果。
2. `/health` 返回 `{"status":"ok"}`。
3. 未带 Token 调用 `/api/ask` 返回 401。
4. 带正确 Token 调用 `/api/ask` 返回 200。
5. 空问题返回 422。
6. `python -m pytest -q` 通过。
7. `python smoke_api.py` 能验证运行中的服务。
8. 前端页面能显示 API 返回结果，且 HTML 中没有硬编码 Token。
9. `skill/SKILL.md` 能说明能力范围、接口约定和失败处理。
10. Docker daemon 可用时，容器能启动并通过烟测。

## 故障排除 FAQ

### Q1: 启动服务时报 `COURSE_API_TOKEN is not configured` 怎么办？

说明当前终端没有设置环境变量。macOS/Linux 执行 `export COURSE_API_TOKEN="dev-local-token"`，Windows PowerShell 执行 `$env:COURSE_API_TOKEN="dev-local-token"`，然后重新启动 `uvicorn`。

### Q2: 访问 `/api/ask` 返回 401 是错误吗？

不是。无 Token 或 Token 错误时返回 401，说明鉴权生效。带正确 Token 后应返回 200。

### Q3: Windows PowerShell 里的 curl 命令为什么和 macOS/Linux 不一样？

PowerShell 中 `curl` 可能是别名，且续行、引号和脚本文件编码规则不同。本文档使用 `curl.exe` 单行命令，用单引号包住请求体、保留 JSON 双引号前的反斜杠，并在 PowerShell 烟测中使用不含空格的 ASCII 问题文本，减少跨平台差异。复杂问题可以改用 `smoke_api.py` 或前端页面验证。不要直接照搬 macOS/Linux 的 JSON 参数写法。

### Q4: 前端页面跨域报错怎么办？

先用 `/docs` 和 `smoke_api.py` 验证后端是否正常，再检查 `CORSMiddleware` 的 `allow_origins`。教学环境可包含 `null`，真实系统应限制为明确域名。

### Q5: Docker 构建很慢或失败怎么办？

先确认 Docker daemon 已启动，并检查镜像下载网络。如果失败发生在 `pip install` 且日志中出现 SSL、timeout 或 PyPI 下载失败，可使用 `--build-arg PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple` 指定镜像源。如果 Docker 不可用，保留 conda 路径验证结果，并在报告中说明原因。

### Q6: 真实项目能使用 `dev-local-token` 吗？

不能。`dev-local-token` 只用于课堂本地验证。真实系统应使用密钥管理服务、短期凭证或平台级鉴权。

### Q7: `python -m pytest -q` 出现 TestClient 相关 warning 怎么办？

如果结果显示 `4 passed`，但同时出现 FastAPI、Starlette 或 httpx 的 deprecation warning，说明测试已经通过，warning 是依赖版本提示。报告中可以如实记录；如果出现 `failed` 或 `error`，才需要回到代码和依赖版本排查。

### Q8: `pip install` 下载依赖时出现 SSL EOF 或 timeout 怎么办？

这通常是网络或镜像源问题，不是 API 代码问题。可以临时使用课堂网络可访问的镜像源，例如 `python -m pip install -i https://pypi.tuna.tsinghua.edu.cn/simple -r requirements.txt`。如果使用了镜像源，应在报告中说明。

## 三平台跑通检查

文档维护者发布本章前应完成以下检查：

| 平台 | 必做检查 | 通过标准 |
| :-- | :-- | :-- |
| macOS | conda、`python -m pytest -q`、uvicorn、`smoke_api.py` | 200/401/422 场景正常 |
| Linux | conda 或系统 Python、uvicorn、`smoke_api.py`、可选 Docker | 服务能启动并通过烟测 |
| Windows | PowerShell、conda、`python -m pytest -q`、`curl.exe` 或 `smoke_api.py` | 不依赖 Bash 续行符 |
| Docker | `docker build`、`docker run`、`smoke_api.py` | daemon 可用时容器通过烟测 |

如果某个平台失败，应把失败原因回写到环境准备、命令示例或 FAQ 中。

## 参考资源

- FastAPI: https://fastapi.tiangolo.com/
- Pydantic: https://docs.pydantic.dev/
- Docker: https://docs.docker.com/
- MDN Fetch API: https://developer.mozilla.org/docs/Web/API/Fetch_API
