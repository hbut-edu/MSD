# 08. 真实大模型 Token 成本控制：上下文治理、任务拆分与轻量并发 - 实验手册

## 实验主题

前面的实验已经让同学们接触了本地模型、RAG、Skill、Prompt 验证和 Harness 安全护栏。本实验继续往真实 Agent 工程推进：当同学们开始接入真实大模型时，最容易遇到的问题不只是“能不能回答”，而是“为什么这次调用这么慢、为什么 Token 用量突然变大、为什么一次失败重试后费用翻倍、为什么上下文越写越长以后模型越来越贵”。

本实验围绕真实模型调用中的 Token 成本展开。课堂中的“成本”不仅指在线收费 API 的金额，也包括本地模型的等待时间、显存/内存压力和笔记本发热。即使使用本地 Ollama，小模型也会被长上下文和过长输出拖慢；如果换成收费模型，同样的问题会直接变成费用。

本章保留轻量异步并发、超时、有限重试和预算拒绝，但它们不是孤立的运行时技巧，而是 Token 成本控制的一部分。并发可以提高吞吐，但不能降低单次 Token 价格；重试可以提升稳定性，但会放大失败调用成本；上下文裁剪、摘要和任务拆分，才是控制 Token 消耗的核心工程手段。

## 前后课程关系

第07章 Harness 关注“这个能力是否允许执行”，第08章关注“真实模型调用应消耗多少上下文、多少输出、多少预算，以及超出预算时如何停止”。第09章会进入多 Agent 状态机和 Goal/Plan/Verify 编排，不会重新实现本章的 Token 预算、超时和并发控制。

```text
第07章 Harness：守住能力边界
    ↓
第08章 Token Cost Runtime：控制真实模型调用成本
    ↓
第09章 Workflow：编排多个 Agent 状态节点
    ↓
第10章 API：把能力交付给外部调用方
```

本章会出现 Planner、Worker、Summarizer 三个名字，但它们只用于比较“全上下文一次调用”和“拆分后传递局部上下文”的 Token 差异，不展开完整状态机。完整多 Agent 工作流放在第09章。

## 实验目标

完成本实验后，同学们应能够：

1. 解释 prompt tokens、completion tokens、上下文窗口和输出长度如何影响真实模型成本。
2. 使用本地小模型或 OpenAI-compatible 在线 API 完成一次真实大模型调用。
3. 使用 `.env` 或环境变量保存模型地址、模型名和 API Key，不把敏感信息写入代码和日志。
4. 对比短上下文、长历史上下文、摘要压缩上下文的 Token 消耗差异。
5. 对比单 Agent 全上下文调用与 Planner/Worker/Summarizer 拆分调用的 Token 总量和质量差异。
6. 设计每次请求和整轮实验的 Token 预算上限，超预算时在调用模型前拒绝。
7. 使用 `asyncio.Semaphore`、超时和有限重试保护真实模型调用。
8. 写入 JSONL 成本日志，记录模型、Token、估算费用、耗时和失败类型。
9. 使用 pytest 验证预算、日志、重试和失败路径，不依赖真实模型完成单元测试。
10. 能根据真实测试中出现的问题修正文档、配置或预算，而不是只在终端里临时处理。

## 课程概览

本实验建议安排 300 分钟。真实模型调用是必做路径，但模型来源可以二选一：本地 Ollama 小模型，或 OpenAI-compatible 在线 API。普通学生笔记本优先选择 8B 级或更小的教学模型，不使用 27B、35B 等大模型作为默认路径。

| 时间段 | 教学环节 | 核心目标 | 关键技术栈 |
| :-- | :-- | :-- | :-- |
| 0-25' | Token 成本导入 | 理解上下文、输出和重试为什么会变贵 | Token, Context |
| 25-65' | 环境与真实模型接入 | 配置本地或在线 OpenAI-compatible 接口 | `.env`, Ollama/API |
| 65-105' | 成本运行时协议 | 定义请求、结果、预算和日志结构 | dataclass, JSONL |
| 105-150' | 上下文成本实验 | 比较短上下文、长上下文、摘要上下文 | Context Window |
| 150-195' | 拆分任务成本实验 | 比较单 Agent 与拆分任务的 Token 总量 | Planner/Worker/Summarizer |
| 195-235' | 预算、超时与并发 | 在调用真实模型前控制预算和失败放大 | asyncio, Timeout |
| 235-265' | pytest 验证 | 用 fake client 验证控制逻辑 | pytest |
| 265-285' | Docker 复现 | 验证单元测试路径环境一致 | Docker |
| 285-300' | 复盘 | 分析真实模型日志和成本取舍 | AgentOps |

## 实验安全注意事项

1. 本实验必须完成至少一次真实模型调用，但不要求使用大模型。优先使用本地 Qwen/Qwen3.6 8B 级模型或更小教学模型。
2. 如果使用收费 API，先确认账号余额、价格和免费额度；首次测试把输出上限设为 64 到 128 tokens。
3. 不要把 API Key、Token、账号、内部服务地址写入代码、报告、截图或 JSONL 日志。
4. 不要在日志中记录完整 prompt。长上下文可能包含隐私、作业内容或内部资料，日志只记录 Token 数、状态和耗时。
5. 并发数从 1 或 2 开始。并发不会降低 Token 单价，过高并发只会更快消耗预算。
6. 重试次数不超过 1 到 2 次。模型已经生成内容后失败再重试，可能产生重复费用。
7. 如果模型支持 thinking/推理输出开关，课堂实验默认关闭；如果不支持开关，应通过系统提示和较短 `max_tokens` 限制冗长推理输出。

## 环境准备与验证

### 1. 创建实验目录

本实验建议在独立目录中完成，避免把 API 配置和日志混入其他实验。

Windows PowerShell：

```powershell
mkdir agent_token_cost_lab
cd agent_token_cost_lab
conda create -n agent-token-cost-lab python=3.11 -y
conda activate agent-token-cost-lab
python --version
```

macOS 或 Linux：

```bash
mkdir agent_token_cost_lab
cd agent_token_cost_lab
conda create -n agent-token-cost-lab python=3.11 -y
conda activate agent-token-cost-lab
python --version
```

如果没有 conda，可以使用 Python 自带虚拟环境。Windows PowerShell：

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python --version
```

macOS 或 Linux：

```bash
python -m venv .venv
source .venv/bin/activate
python --version
```

### 2. 安装依赖

本实验真实 API 调用使用 Python 标准库完成，单元测试只需要 pytest。

创建 `requirements.txt`：

```text
pytest
```

安装依赖：

```powershell
python -m pip install -r requirements.txt
```

macOS 或 Linux 也使用同一条命令：

```bash
python -m pip install -r requirements.txt
```

如果下载依赖时出现 timeout、SSL EOF 或连接重置，可以临时使用课堂网络可访问的镜像源：

```powershell
python -m pip install -i https://pypi.tuna.tsinghua.edu.cn/simple -r requirements.txt
```

### 3. 选择真实模型路径

本实验的真实模型路径二选一完成即可。

| 路径 | 适用情况 | 验收要求 |
| :-- | :-- | :-- |
| 本地 Ollama 小模型 | 笔记本能运行本地模型，希望避免真实费用 | 至少完成一次真实模型调用，并记录模型名、Token 和耗时 |
| OpenAI-compatible 在线 API | 有可用账号或课堂分配额度，需要观察真实收费模型成本 | 至少完成一次真实模型调用，并记录 usage 或估算 Token |

如果使用本地 Ollama，先确认本机有哪些模型：

```powershell
ollama list
```

macOS 或 Linux：

```bash
ollama list
```

课堂默认建议使用 Qwen/Qwen3.6 8B 级别或更小的教学模型。模型名不要凭空填写，以 `ollama list` 实际显示为准。例如本机显示 `qwen3.6:8b`，就把 `.env` 中的 `LLM_MODEL` 写成 `qwen3.6:8b`。如果本机只有更小模型，也可以完成本章流程，但需要在报告中说明模型规模和限制。

如果 `ollama list` 能看到模型，但 API 端口不可访问，可以在一个单独终端启动：

```powershell
ollama serve
```

macOS 或 Linux：

```bash
ollama serve
```

然后在实验终端中继续后面的步骤。

如果启动时提示默认端口被占用，或本机 Ollama 被配置到了其他端口，应以实际 API 地址为准。可以尝试访问 `http://127.0.0.1:11434/api/tags` 或本机配置的其他端口，确认成功后再把 `.env` 中的 `LLM_BASE_URL` 改成对应的 `/v1` 地址。

### 4. 创建 `.env` 配置

创建 `.env.example`，先放占位值。真实值只写入本机 `.env`，不要提交到公开仓库或报告中。

```text
# 本地 Ollama 示例。LLM_MODEL 必须改成 ollama list 中实际存在的模型名。
LLM_BASE_URL=http://127.0.0.1:11434/v1
LLM_API_KEY=local
LLM_MODEL=<OLLAMA_MODEL_NAME>
LLM_MAX_OUTPUT_TOKENS=96
LLM_TIMEOUT_SECONDS=60
LLM_PRICE_INPUT_PER_1K=0
LLM_PRICE_OUTPUT_PER_1K=0

# 如果使用在线 OpenAI-compatible API，可改成供应商给出的 /v1 地址。
# LLM_BASE_URL=https://<PROVIDER_BASE_URL>/v1
# LLM_API_KEY=<YOUR_API_KEY>
# LLM_MODEL=<SMALL_MODEL_NAME>
# LLM_PRICE_INPUT_PER_1K=<INPUT_PRICE>
# LLM_PRICE_OUTPUT_PER_1K=<OUTPUT_PRICE>
```

复制为本地 `.env`。Windows PowerShell：

```powershell
Copy-Item .env.example .env
notepad .env
```

macOS 或 Linux：

```bash
cp .env.example .env
nano .env
```

如果使用在线 API，`LLM_PRICE_INPUT_PER_1K` 和 `LLM_PRICE_OUTPUT_PER_1K` 应按供应商价格填写。价格不确定时可以先写 `0`，但报告中要说明费用字段只是 Token 统计，不代表真实金额。

### 5. 建议文件结构

```text
agent_token_cost_lab/
├── .env
├── .env.example
├── real_llm_client.py
├── cost_runtime.py
├── context_cost_demo.py
├── split_agent_cost_demo.py
├── budget_guard_demo.py
├── async_cost_demo.py
├── requirements.txt
├── Dockerfile
├── logs/
└── tests/
    └── test_cost_runtime.py
```

## 第一阶段：理解 Token 成本从哪里来

### 目标

先建立成本直觉。真实模型的输入不是只包含当前问题，还可能包含系统提示、历史对话、RAG 检索片段、工具结果、错误日志和中间计划。上下文越长，prompt tokens 越高；输出越长，completion tokens 越高；如果失败后重试，新的调用还会再次消耗输入和输出预算。

| 成本来源 | 典型表现 | 控制方式 |
| :-- | :-- | :-- |
| 系统提示过长 | 每次调用都重复发送固定文本 | 精简角色说明，只保留必要约束 |
| 历史对话无限增长 | 越聊越慢，费用逐轮增加 | 摘要旧历史，只保留当前任务相关信息 |
| RAG 片段过多 | 检索命中文档太多，模型读不完 | 限制 top-k，先重排，再传摘要 |
| 工具结果原样塞回 | 日志、JSON、HTML 全量进入上下文 | 提取字段，删除无关内容 |
| 输出不设上限 | 模型生成长解释或推理过程 | 设置 `max_tokens`，要求短答案 |
| thinking 输出过长 | 推理模型输出大量思考内容 | 关闭 thinking 或明确只输出最终答案 |
| 失败后多次重试 | 同一请求重复计费 | 限制重试次数，区分可重试和不可重试错误 |
| 并发过高 | 短时间内消耗大量预算 | 限制并发，设置整轮预算 |

本章后面的代码会把这些控制点变成可执行实验：先估算，再调用，再记录，再比较。

## 第二阶段：实现真实模型客户端

### 目标

这一阶段创建 `real_llm_client.py`。它使用 OpenAI-compatible Chat Completions 协议调用真实模型，同时提供 Token 估算和费用估算。很多本地模型接口不会返回 `usage` 字段，因此代码会优先读取真实 usage；如果没有 usage，就使用估算值，并在结果中标记 `estimated=True`。

创建 `real_llm_client.py`：

```python
import json
import os
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path


class LlmError(RuntimeError):
    """把 HTTP、网络和响应格式错误统一成实验可解释的异常。"""


@dataclass
class Usage:
    """记录一次模型调用的 Token 用量。estimated 表示是否来自本地估算。"""

    prompt_tokens: int
    completion_tokens: int
    total_tokens: int
    estimated: bool


@dataclass
class LlmResponse:
    """真实模型调用的最小返回结构，供运行时控制器和实验脚本复用。"""

    content: str
    model: str
    usage: Usage
    elapsed_ms: int


def load_env_file(path: str = ".env") -> None:
    """读取简单 .env 文件；已存在的环境变量优先级更高。"""

    env_path = Path(path)
    if not env_path.exists():
        return

    for line in env_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip())


def get_env(name: str, default: str | None = None, *, required: bool = False) -> str:
    """集中读取环境变量，缺少必填配置时给出明确错误。"""

    value = os.getenv(name, default)
    if required and not value:
        raise LlmError(f"missing environment variable: {name}")
    return value or ""


def estimate_tokens(text: str) -> int:
    """教学用 Token 估算：中文约 1 字 1 token，英文约 4 字符 1 token。"""

    if not text:
        return 0
    chinese_chars = sum(1 for char in text if "\u4e00" <= char <= "\u9fff")
    other_chars = len(text) - chinese_chars
    return chinese_chars + max(1, other_chars // 4)


def estimate_messages_tokens(messages: list[dict]) -> int:
    """估算 Chat Completions messages 的输入 Token，包含少量协议开销。"""

    total = 2
    for message in messages:
        total += 4
        total += estimate_tokens(str(message.get("role", "")))
        total += estimate_tokens(str(message.get("content", "")))
    return max(1, total)


def estimate_cost(prompt_tokens: int, completion_tokens: int) -> float:
    """根据 .env 中的千 Token 单价估算费用，本地模型可把单价设为 0。"""

    input_price = float(get_env("LLM_PRICE_INPUT_PER_1K", "0"))
    output_price = float(get_env("LLM_PRICE_OUTPUT_PER_1K", "0"))
    cost = prompt_tokens / 1000 * input_price + completion_tokens / 1000 * output_price
    return round(cost, 6)


def build_chat_endpoint(base_url: str) -> str:
    """把 /v1 基础地址转换成 chat/completions 完整端点。"""

    normalized = base_url.rstrip("/")
    if normalized.endswith("/chat/completions"):
        return normalized
    return f"{normalized}/chat/completions"


def chat_completion(messages: list[dict], *, timeout: float | None = None) -> LlmResponse:
    """调用真实 OpenAI-compatible 模型，并返回内容、usage 和耗时。"""

    load_env_file()
    base_url = get_env("LLM_BASE_URL", required=True)
    api_key = get_env("LLM_API_KEY", required=True)
    model = get_env("LLM_MODEL", required=True)
    max_tokens = int(get_env("LLM_MAX_OUTPUT_TOKENS", "96"))
    request_timeout = timeout or float(get_env("LLM_TIMEOUT_SECONDS", "60"))

    body = {
        "model": model,
        "messages": messages,
        "temperature": 0.2,
        "max_tokens": max_tokens,
        "stream": False,
    }
    data = json.dumps(body).encode("utf-8")
    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {api_key}",
    }
    request = urllib.request.Request(
        build_chat_endpoint(base_url),
        data=data,
        headers=headers,
        method="POST",
    )

    start = time.perf_counter()
    try:
        with urllib.request.urlopen(request, timeout=request_timeout) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        error_body = exc.read().decode("utf-8", errors="ignore")[:300]
        raise LlmError(f"http_{exc.code}: {error_body}") from exc
    except urllib.error.URLError as exc:
        raise LlmError(f"network_error: {exc.reason}") from exc

    elapsed_ms = int((time.perf_counter() - start) * 1000)
    try:
        content = payload["choices"][0]["message"]["content"]
    except (KeyError, IndexError, TypeError) as exc:
        raise LlmError("invalid_chat_completion_response") from exc

    usage_payload = payload.get("usage") or {}
    if "prompt_tokens" in usage_payload and "completion_tokens" in usage_payload:
        usage = Usage(
            prompt_tokens=int(usage_payload["prompt_tokens"]),
            completion_tokens=int(usage_payload["completion_tokens"]),
            total_tokens=int(usage_payload.get("total_tokens", 0))
            or int(usage_payload["prompt_tokens"]) + int(usage_payload["completion_tokens"]),
            estimated=False,
        )
    else:
        prompt_tokens = estimate_messages_tokens(messages)
        completion_tokens = estimate_tokens(content)
        usage = Usage(
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            total_tokens=prompt_tokens + completion_tokens,
            estimated=True,
        )

    return LlmResponse(
        content=content,
        model=str(payload.get("model") or model),
        usage=usage,
        elapsed_ms=elapsed_ms,
    )
```

### 真实模型 smoke test

创建一个最小脚本，先确认 `.env` 能成功调用真实模型。这个脚本是本章必做项。

创建 `real_smoke_test.py`：

```python
from real_llm_client import chat_completion, estimate_cost


def main() -> None:
    messages = [
        {
            "role": "system",
            "content": "关闭 thinking，只输出最终答案。回答不超过 80 个中文字。",
        },
        {
            "role": "user",
            "content": "用两句话说明为什么长上下文会增加大模型调用成本。",
        },
    ]

    response = chat_completion(messages)
    print("model:", response.model)
    print("content:", response.content.strip())
    print("prompt_tokens:", response.usage.prompt_tokens)
    print("completion_tokens:", response.usage.completion_tokens)
    print("total_tokens:", response.usage.total_tokens)
    print("usage_estimated:", response.usage.estimated)
    print("estimated_cost:", estimate_cost(response.usage.prompt_tokens, response.usage.completion_tokens))
    print("elapsed_ms:", response.elapsed_ms)


if __name__ == "__main__":
    main()
```

运行：

```powershell
python real_smoke_test.py
```

macOS 或 Linux：

```bash
python real_smoke_test.py
```

如果这里失败，先不要继续后面的实验。常见原因包括：Ollama 服务没有启动、`.env` 中模型名和 `ollama list` 不一致、在线 API Key 无效、`LLM_BASE_URL` 少写 `/v1`、网络无法访问供应商端点。

## 第三阶段：实现成本感知运行时

### 目标

这一阶段创建 `cost_runtime.py`。它负责四件事：调用前估算输入 Token，超出单次上限时直接拒绝；控制整轮实验预算；限制并发和超时；把每次结果写入 JSONL 成本日志。

创建 `cost_runtime.py`：

```python
import asyncio
import inspect
import json
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable

from real_llm_client import (
    LlmResponse,
    chat_completion,
    estimate_cost,
    estimate_messages_tokens,
)


@dataclass
class CostPolicy:
    """集中保存成本、超时和并发策略，便于实验中调整观察。"""

    max_concurrency: int = 2
    request_timeout: float = 60.0
    retries: int = 1
    retry_base_delay: float = 0.5
    max_prompt_tokens: int = 1200
    run_token_budget: int = 3000
    max_output_tokens: int = 96


@dataclass
class LlmRequest:
    """进入成本运行时的请求协议。messages 遵循 Chat Completions 格式。"""

    request_id: str
    scenario: str
    messages: list[dict]
    metadata: dict = field(default_factory=dict)


@dataclass
class LlmResult:
    """运行时返回给脚本的结果。answer 不写入日志，只供后续步骤串联。"""

    request_id: str
    scenario: str
    ok: bool
    status: str
    model: str
    answer: str
    attempts: int
    elapsed_ms: int
    prompt_tokens: int
    completion_tokens: int
    total_tokens: int
    estimated_usage: bool
    estimated_cost: float
    error_type: str | None = None

    def to_log_event(self) -> dict:
        """日志只写成本和状态，不写完整 prompt 或完整回答。"""

        event = asdict(self)
        event.pop("answer", None)
        event["answer_chars"] = len(self.answer)
        return event


class JsonlLogger:
    """把每次请求的成本事件写入 JSONL，便于后续统计和排障。"""

    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = asyncio.Lock()

    async def write(self, event: dict) -> None:
        async with self._lock:
            with self.path.open("a", encoding="utf-8") as file:
                file.write(json.dumps(event, ensure_ascii=False) + "\n")


class BudgetLedger:
    """整轮实验预算账本，使用预留 Token 避免并发请求同时冲破预算。"""

    def __init__(self, run_token_budget: int):
        self.run_token_budget = run_token_budget
        self.reserved_tokens = 0
        self._lock = asyncio.Lock()

    async def reserve(self, tokens: int) -> tuple[bool, str | None]:
        async with self._lock:
            if self.reserved_tokens + tokens > self.run_token_budget:
                return False, "run_token_budget_exceeded"
            self.reserved_tokens += tokens
            return True, None


class CostAwareController:
    """统一处理预算预检查、并发、超时、重试和成本日志。"""

    def __init__(
        self,
        policy: CostPolicy,
        log_path: str | Path,
        call_func: Callable[[list[dict]], LlmResponse] | None = None,
    ):
        self.policy = policy
        self.semaphore = asyncio.Semaphore(policy.max_concurrency)
        self.ledger = BudgetLedger(policy.run_token_budget)
        self.logger = JsonlLogger(log_path)
        self.call_func = call_func or self._real_call

    def _real_call(self, messages: list[dict]) -> LlmResponse:
        return chat_completion(messages, timeout=self.policy.request_timeout)

    async def _call_model(self, messages: list[dict]) -> LlmResponse:
        if inspect.iscoroutinefunction(self.call_func):
            return await self.call_func(messages)
        return await asyncio.to_thread(self.call_func, messages)

    async def _reject(self, request: LlmRequest, reason: str, prompt_tokens: int) -> LlmResult:
        result = LlmResult(
            request_id=request.request_id,
            scenario=request.scenario,
            ok=False,
            status="rejected",
            model="",
            answer="",
            attempts=0,
            elapsed_ms=0,
            prompt_tokens=prompt_tokens,
            completion_tokens=0,
            total_tokens=prompt_tokens,
            estimated_usage=True,
            estimated_cost=0.0,
            error_type=reason,
        )
        await self.logger.write({"type": "llm_cost_event", **result.to_log_event()})
        return result

    async def handle(self, request: LlmRequest) -> LlmResult:
        start = time.perf_counter()
        prompt_tokens = estimate_messages_tokens(request.messages)
        if prompt_tokens > self.policy.max_prompt_tokens:
            return await self._reject(request, "prompt_token_limit_exceeded", prompt_tokens)

        reserved_tokens = prompt_tokens + self.policy.max_output_tokens
        reserved, reason = await self.ledger.reserve(reserved_tokens)
        if not reserved:
            return await self._reject(request, reason or "run_budget_exceeded", prompt_tokens)

        last_error: str | None = None
        async with self.semaphore:
            for attempt in range(1, self.policy.retries + 2):
                try:
                    response = await asyncio.wait_for(
                        self._call_model(request.messages),
                        timeout=self.policy.request_timeout + 1,
                    )
                    usage = response.usage
                    result = LlmResult(
                        request_id=request.request_id,
                        scenario=request.scenario,
                        ok=True,
                        status="completed",
                        model=response.model,
                        answer=response.content,
                        attempts=attempt,
                        elapsed_ms=int((time.perf_counter() - start) * 1000),
                        prompt_tokens=usage.prompt_tokens,
                        completion_tokens=usage.completion_tokens,
                        total_tokens=usage.total_tokens,
                        estimated_usage=usage.estimated,
                        estimated_cost=estimate_cost(usage.prompt_tokens, usage.completion_tokens),
                    )
                    await self.logger.write({"type": "llm_cost_event", **result.to_log_event()})
                    return result
                except Exception as exc:
                    last_error = type(exc).__name__
                    if attempt <= self.policy.retries:
                        await asyncio.sleep(self.policy.retry_base_delay * attempt)

        result = LlmResult(
            request_id=request.request_id,
            scenario=request.scenario,
            ok=False,
            status="failed",
            model="",
            answer="",
            attempts=self.policy.retries + 1,
            elapsed_ms=int((time.perf_counter() - start) * 1000),
            prompt_tokens=prompt_tokens,
            completion_tokens=0,
            total_tokens=prompt_tokens,
            estimated_usage=True,
            estimated_cost=0.0,
            error_type=last_error,
        )
        await self.logger.write({"type": "llm_cost_event", **result.to_log_event()})
        return result


async def run_requests(
    requests: list[LlmRequest],
    policy: CostPolicy,
    log_path: str | Path,
) -> list[LlmResult]:
    """并发运行一组请求，供实验脚本复用。"""

    controller = CostAwareController(policy, log_path=log_path)
    return await asyncio.gather(*(controller.handle(request) for request in requests))
```

## 第四阶段：上下文成本对比实验

### 目标

这一阶段用同一个问题构造三种上下文：短上下文、长历史上下文、摘要压缩上下文。它们都调用真实模型，并写入同一个 JSONL 日志。观察重点不是哪次回答最好，而是 Token 数量如何随上下文变化。

创建 `context_cost_demo.py`：

```python
import asyncio
import json
from dataclasses import asdict

from cost_runtime import CostPolicy, LlmRequest, run_requests


QUESTION = "请给出三条降低大模型 Token 成本的工程建议。"

LONG_HISTORY = "\n".join(
    [
        f"第{i}轮历史：我们讨论了一个与当前问题关系不大的实现细节，包括日志格式、按钮颜色和临时命令。"
        for i in range(1, 21)
    ]
)

SUMMARY_HISTORY = "历史摘要：前面讨论过日志、预算和输出长度；当前只需要回答 Token 成本控制建议。"


def system_message() -> dict:
    return {
        "role": "system",
        "content": "关闭 thinking，只输出最终答案。回答不超过 120 个中文字。",
    }


async def main() -> None:
    policy = CostPolicy(
        max_concurrency=1,
        request_timeout=60,
        retries=1,
        max_prompt_tokens=1800,
        run_token_budget=2600,
        max_output_tokens=120,
    )
    requests = [
        LlmRequest(
            request_id="context-short",
            scenario="short_context",
            messages=[system_message(), {"role": "user", "content": QUESTION}],
        ),
        LlmRequest(
            request_id="context-long",
            scenario="long_history_context",
            messages=[
                system_message(),
                {"role": "user", "content": f"{LONG_HISTORY}\n\n当前问题：{QUESTION}"},
            ],
        ),
        LlmRequest(
            request_id="context-summary",
            scenario="summary_context",
            messages=[
                system_message(),
                {"role": "user", "content": f"{SUMMARY_HISTORY}\n\n当前问题：{QUESTION}"},
            ],
        ),
    ]

    results = await run_requests(requests, policy, log_path="logs/context_cost.jsonl")
    for result in results:
        printable = asdict(result)
        printable["answer"] = result.answer[:80].replace("\n", " ")
        print(json.dumps(printable, ensure_ascii=False))

    print("log_path: logs/context_cost.jsonl")


if __name__ == "__main__":
    asyncio.run(main())
```

运行：

```powershell
python context_cost_demo.py
```

macOS 或 Linux：

```bash
python context_cost_demo.py
```

观察 `prompt_tokens`：通常长历史上下文最高，摘要上下文明显低于长历史。若使用本地模型且接口未返回 usage，`estimated_usage` 会显示为 `true`，说明 Token 为估算值。

## 第五阶段：拆分任务成本对比实验

### 目标

这一阶段比较两种策略：

1. 单 Agent：把完整背景和任务一次性交给模型。
2. 拆分任务：Planner 只看任务，Worker 只提取背景中的相关事实，Summarizer 只接收任务、计划和摘要。

拆分任务不保证每次都更省 Token。它会增加调用次数，如果每一步仍然传完整上下文，反而更贵。正确拆分的关键是：每个 Agent 只接收自己完成任务所需的最小上下文。

创建 `split_agent_cost_demo.py`：

```python
import asyncio
import json
from dataclasses import asdict

from cost_runtime import CostAwareController, CostPolicy, LlmRequest


BACKGROUND = "\n".join(
    [
        "课程背景：同学们主要依靠实验文档、AI 工具排障和授课老师答疑完成实验。",
        "实验约束：真实模型必须使用小模型或低成本 API，不能默认要求大模型。",
        "工程要求：日志不能记录 API Key、完整 prompt 或内部服务地址。",
        "运行时要求：并发数从 1 或 2 开始，失败重试不超过 1 到 2 次。",
        "无关信息：这里还有一段关于界面配色、文件命名和课堂座位安排的讨论，对当前任务帮助很小。",
    ]
    * 5
)

TASK = "为第08章实验写一段 Token 成本控制建议，要求适合普通学生笔记本。"


def system_message() -> dict:
    return {
        "role": "system",
        "content": "关闭 thinking，只输出最终答案。回答保持简短、具体。",
    }


async def main() -> None:
    policy = CostPolicy(
        max_concurrency=1,
        request_timeout=60,
        retries=1,
        max_prompt_tokens=2200,
        run_token_budget=4200,
        max_output_tokens=120,
    )
    controller = CostAwareController(policy, log_path="logs/split_agent_cost.jsonl")

    monolithic = await controller.handle(
        LlmRequest(
            request_id="single-agent",
            scenario="single_agent_full_context",
            messages=[
                system_message(),
                {"role": "user", "content": f"背景资料：\n{BACKGROUND}\n\n任务：{TASK}"},
            ],
        )
    )

    planner = await controller.handle(
        LlmRequest(
            request_id="planner",
            scenario="split_planner_task_only",
            messages=[
                system_message(),
                {"role": "user", "content": f"只根据任务写一个三步计划，不要展开背景。\n任务：{TASK}"},
            ],
        )
    )

    worker = await controller.handle(
        LlmRequest(
            request_id="worker",
            scenario="split_worker_extract_facts",
            messages=[
                system_message(),
                {
                    "role": "user",
                    "content": f"从背景中提取与 Token 成本控制直接相关的 5 条事实。\n背景：\n{BACKGROUND}",
                },
            ],
        )
    )

    summarizer = await controller.handle(
        LlmRequest(
            request_id="summarizer",
            scenario="split_summarizer_small_context",
            messages=[
                system_message(),
                {
                    "role": "user",
                    "content": (
                        f"任务：{TASK}\n"
                        f"计划：{planner.answer}\n"
                        f"相关事实摘要：{worker.answer}\n"
                        "请给出最终建议。"
                    ),
                },
            ],
        )
    )

    results = [monolithic, planner, worker, summarizer]
    for result in results:
        printable = asdict(result)
        printable["answer"] = result.answer[:80].replace("\n", " ")
        print(json.dumps(printable, ensure_ascii=False))

    split_total = sum(item.total_tokens for item in [planner, worker, summarizer])
    print("=" * 80)
    print("single_agent_total_tokens:", monolithic.total_tokens)
    print("split_agents_total_tokens:", split_total)
    print("note: 拆分是否省 Token 取决于是否减少重复上下文，而不是取决于 Agent 数量。")
    print("log_path: logs/split_agent_cost.jsonl")


if __name__ == "__main__":
    asyncio.run(main())
```

运行：

```powershell
python split_agent_cost_demo.py
```

macOS 或 Linux：

```bash
python split_agent_cost_demo.py
```

如果拆分后的总 Token 高于单 Agent，也不是实验失败。同学们需要分析原因：是不是每个步骤仍然传入了太多背景；是不是任务太小，拆分调用的协议开销超过了节省的上下文；是不是输出上限太大。

## 第六阶段：预算保护、超时重试与轻量并发

### 目标

这一阶段验证两类保护：预算保护必须在真实模型调用前发生；轻量并发可以提高吞吐，但不能绕开 Token 预算。

### 1. 超预算拒绝应发生在调用前

创建 `budget_guard_demo.py`：

```python
import asyncio
import json
from dataclasses import asdict

from cost_runtime import CostAwareController, CostPolicy, LlmRequest


async def main() -> None:
    policy = CostPolicy(
        max_concurrency=1,
        request_timeout=30,
        retries=0,
        max_prompt_tokens=80,
        run_token_budget=200,
        max_output_tokens=64,
    )
    controller = CostAwareController(policy, log_path="logs/budget_guard.jsonl")
    long_context = "这是一段会超过单次 prompt token 上限的上下文。" * 60
    result = await controller.handle(
        LlmRequest(
            request_id="budget-before-call",
            scenario="reject_before_real_call",
            messages=[
                {"role": "system", "content": "关闭 thinking，只输出最终答案。"},
                {"role": "user", "content": long_context},
            ],
        )
    )
    printable = asdict(result)
    printable["answer"] = ""
    print(json.dumps(printable, ensure_ascii=False))
    print("如果 status 是 rejected，说明本次没有必要调用真实模型。")


if __name__ == "__main__":
    asyncio.run(main())
```

运行：

```powershell
python budget_guard_demo.py
```

macOS 或 Linux：

```bash
python budget_guard_demo.py
```

预期看到 `status` 为 `rejected`，`error_type` 为 `prompt_token_limit_exceeded`。这一步即使 `.env` 配错也应能运行，因为它会在真实调用前拒绝。

### 2. 轻量并发观察

创建 `async_cost_demo.py`：

```python
import asyncio
import json
import time
from dataclasses import asdict

from cost_runtime import CostPolicy, LlmRequest, run_requests


def build_request(index: int, question: str) -> LlmRequest:
    return LlmRequest(
        request_id=f"async-{index:02d}",
        scenario="small_concurrent_real_calls",
        messages=[
            {"role": "system", "content": "关闭 thinking，只输出最终答案。回答不超过 80 个中文字。"},
            {"role": "user", "content": question},
        ],
    )


async def main() -> None:
    policy = CostPolicy(
        max_concurrency=2,
        request_timeout=60,
        retries=1,
        max_prompt_tokens=500,
        run_token_budget=1200,
        max_output_tokens=96,
    )
    questions = [
        "为什么并发不能降低单次 Token 成本？",
        "为什么重试会放大收费 API 的成本？",
        "为什么长历史对话要做摘要？",
        "为什么要限制 max_tokens？",
    ]
    start = time.perf_counter()
    results = await run_requests(
        [build_request(index, question) for index, question in enumerate(questions, start=1)],
        policy,
        log_path="logs/async_cost.jsonl",
    )
    elapsed = time.perf_counter() - start
    for result in results:
        printable = asdict(result)
        printable["answer"] = result.answer[:80].replace("\n", " ")
        print(json.dumps(printable, ensure_ascii=False))
    print("=" * 80)
    print("elapsed_seconds:", round(elapsed, 3))
    print("total_tokens:", sum(item.total_tokens for item in results))
    print("estimated_cost:", round(sum(item.estimated_cost for item in results), 6))
    print("log_path: logs/async_cost.jsonl")


if __name__ == "__main__":
    asyncio.run(main())
```

运行：

```powershell
python async_cost_demo.py
```

macOS 或 Linux：

```bash
python async_cost_demo.py
```

如果本地模型较慢，可以先把 `max_concurrency` 改为 1，把 `LLM_MAX_OUTPUT_TOKENS` 改为 64，再重新测试。不要把超时无限加大；这会掩盖上下文和输出过长的问题。

## 第七阶段：自动化测试

### 目标

pytest 不应依赖真实模型，否则同学们会因为网络、余额或本地模型速度而无法验证控制逻辑。本阶段用 fake client 测试预算拒绝、重试和日志字段，真实模型验收放在前面的 smoke test 与两个成本对比脚本中。

创建 `tests/test_cost_runtime.py`：

```python
import asyncio
import json

from cost_runtime import CostAwareController, CostPolicy, LlmRequest
from real_llm_client import LlmResponse, Usage, estimate_messages_tokens


def make_request(content: str, request_id: str = "test") -> LlmRequest:
    return LlmRequest(
        request_id=request_id,
        scenario="unit_test",
        messages=[
            {"role": "system", "content": "只输出最终答案。"},
            {"role": "user", "content": content},
        ],
    )


async def fake_success(messages: list[dict]) -> LlmResponse:
    prompt_tokens = estimate_messages_tokens(messages)
    completion_tokens = 8
    return LlmResponse(
        content="fake answer",
        model="fake-model",
        usage=Usage(
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            total_tokens=prompt_tokens + completion_tokens,
            estimated=True,
        ),
        elapsed_ms=1,
    )


def test_prompt_budget_rejects_before_call(tmp_path):
    calls = 0

    async def should_not_call(messages: list[dict]) -> LlmResponse:
        nonlocal calls
        calls += 1
        return await fake_success(messages)

    policy = CostPolicy(max_prompt_tokens=40, run_token_budget=200, max_output_tokens=32)
    controller = CostAwareController(policy, tmp_path / "budget.jsonl", call_func=should_not_call)
    result = asyncio.run(controller.handle(make_request("超长上下文" * 80)))

    assert result.status == "rejected"
    assert result.error_type == "prompt_token_limit_exceeded"
    assert calls == 0


def test_retry_then_success(tmp_path):
    attempts = 0

    async def flaky(messages: list[dict]) -> LlmResponse:
        nonlocal attempts
        attempts += 1
        if attempts == 1:
            raise RuntimeError("temporary failure")
        return await fake_success(messages)

    policy = CostPolicy(retries=1, max_prompt_tokens=200, run_token_budget=400)
    controller = CostAwareController(policy, tmp_path / "retry.jsonl", call_func=flaky)
    result = asyncio.run(controller.handle(make_request("请简短回答。")))

    assert result.ok is True
    assert result.attempts == 2
    assert attempts == 2


def test_jsonl_log_excludes_prompt_and_answer(tmp_path):
    log_path = tmp_path / "cost.jsonl"
    policy = CostPolicy(max_prompt_tokens=200, run_token_budget=400)
    controller = CostAwareController(policy, log_path, call_func=fake_success)
    result = asyncio.run(controller.handle(make_request("SECRET_PROMPT_SHOULD_NOT_BE_LOGGED")))

    assert result.ok is True
    event = json.loads(log_path.read_text(encoding="utf-8").splitlines()[0])
    serialized = json.dumps(event, ensure_ascii=False)
    assert "SECRET_PROMPT_SHOULD_NOT_BE_LOGGED" not in serialized
    assert "fake answer" not in serialized
    assert event["prompt_tokens"] > 0
    assert event["completion_tokens"] > 0
```

运行：

```powershell
python -m pytest -q
```

macOS 或 Linux：

```bash
python -m pytest -q
```

预期看到：

```text
3 passed
```

如果测试失败，不要只修改测试让它通过；应回到预算策略、日志结构或文档说明中分析失败原因。

## 第八阶段：Docker 复现

### 目标

Docker 用于验证控制逻辑和单元测试路径，不作为真实模型调用的唯一验收方式。真实模型可能运行在宿主机 Ollama 或在线 API 中，容器访问宿主机模型会涉及额外网络配置，因此本章核心验收仍以 conda/venv 加真实模型 smoke test 为准。

创建 `Dockerfile`：

```dockerfile
FROM python:3.11-slim

WORKDIR /app
COPY requirements.txt .
ARG PIP_INDEX_URL=https://pypi.org/simple
RUN pip install --index-url "$PIP_INDEX_URL" --no-cache-dir -r requirements.txt

COPY real_llm_client.py cost_runtime.py ./
COPY tests ./tests

CMD ["python", "-m", "pytest", "-q"]
```

构建镜像：

```powershell
docker build -t agent-token-cost-lab .
```

macOS 或 Linux：

```bash
docker build -t agent-token-cost-lab .
```

如果默认 PyPI 下载失败：

```powershell
docker build --build-arg PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple -t agent-token-cost-lab .
```

运行测试：

```powershell
docker run --rm agent-token-cost-lab
```

macOS 或 Linux：

```bash
docker run --rm agent-token-cost-lab
```

如果看到 `Cannot connect to the Docker daemon`，说明 Docker 客户端存在但后台服务未启动。Windows 和 macOS 需要打开 Docker Desktop；Linux 需要确认当前用户能访问 Docker 服务。Docker 不可用时，先完成 conda/venv 的真实模型路径和 pytest 路径。

## 结果分析建议

完成脚本后，重点观察 `logs/*.jsonl` 中的字段：

| 字段 | 含义 | 分析方式 |
| :-- | :-- | :-- |
| `scenario` | 实验场景 | 区分短上下文、长上下文、摘要上下文和拆分任务 |
| `prompt_tokens` | 输入 Token | 对比上下文长度和任务拆分是否减少输入 |
| `completion_tokens` | 输出 Token | 判断 `max_tokens` 和提示词是否控制住输出 |
| `estimated_usage` | 是否估算 | 本地模型常为 `true`，在线 API 可能为 `false` |
| `estimated_cost` | 估算费用 | 本地模型可为 0，收费 API 应按供应商价格估算 |
| `elapsed_ms` | 耗时 | 观察长上下文和并发对等待时间的影响 |
| `status` | completed/rejected/failed | 判断预算拒绝和失败路径是否可解释 |
| `error_type` | 失败类型 | 区分超预算、网络错误、HTTP 错误和超时 |

建议同学们至少回答三个问题：

1. 长历史上下文相比短上下文多消耗了多少 Token？
2. 摘要上下文是否降低了 prompt tokens？回答质量有没有明显变差？
3. 拆分任务总 Token 是否低于单 Agent？如果没有，原因是什么？

## 故障排除 FAQ

### Q1: 为什么本章不能只用 fake model？

本章讨论的是真实模型调用成本。fake model 可以验证预算、日志和重试逻辑，但无法体现真实模型的 usage 字段、响应延迟、输出长度和模型服务错误。因此真实模型 smoke test、上下文成本实验和拆分任务成本实验是必做路径。

### Q2: 本地 Ollama 没有 8B 模型怎么办？

先用 `ollama list` 查看本机已有模型。优先使用 Qwen/Qwen3.6 8B 级别或更小的教学模型完成流程。如果只能使用更小模型，也可以完成本章的工程验证，但需要在结果分析中说明模型名称和规模。不建议默认使用 27B、35B 等大模型。

### Q3: `ollama list` 有模型，但脚本连接失败怎么办？

确认 Ollama 服务是否启动。可以在单独终端运行 `ollama serve`，再重新执行 `python real_smoke_test.py`。如果端口不是 `11434`，需要把 `.env` 中的 `LLM_BASE_URL` 改成实际地址。例如实际 API 在 `127.0.0.1:11435`，则写成 `http://127.0.0.1:11435/v1`。

### Q4: 在线 API 没有返回 usage 字段怎么办？

脚本会自动使用估算值，并把 `estimated_usage` 标为 `true`。报告中应说明该平台没有返回真实 usage，因此 Token 和费用为估算。不要为了拿到 usage 字段而把完整 prompt 记录到日志。

### Q5: 为什么拆分成多个 Agent 以后反而更贵？

拆分会增加调用次数和协议开销。只有当拆分能减少重复上下文、让每一步只处理必要信息时，它才可能节省 Token。对于很小的任务，单 Agent 可能更便宜。

### Q6: 为什么并发不能降低成本？

并发只是让多个请求同时等待模型返回，不能减少每个请求的 prompt tokens 和 completion tokens。收费 API 按 Token 计费时，并发只会让预算消耗得更快。

### Q7: 为什么要在调用前拒绝超预算请求？

如果等模型返回后才发现超预算，费用和时间已经消耗。调用前拒绝可以保护学生的 API 额度，也能让本地模型避免处理明显过长的上下文。

### Q8: Windows PowerShell 不能运行 Bash heredoc 怎么办？

本章命令均提供 `.py` 文件方式和 PowerShell 写法，不依赖 `python - <<'PY'`。Windows 同学优先按 PowerShell 命令执行。

### Q9: Docker 无法运行怎么办？

Docker 只用于验证单元测试路径。先确认 `docker --version` 和 Docker daemon 状态。Docker 不可用时，完成 conda/venv 的真实模型调用、上下文成本实验和 pytest 测试，并记录 Docker 环境限制。

## 三平台跑通检查

文档维护者发布本章前应至少完成以下检查：

| 平台 | 必做检查 | 通过标准 |
| :-- | :-- | :-- |
| Windows | PowerShell、conda/venv、真实模型 smoke test、`python -m pytest -q` | 不依赖 Bash heredoc，真实调用和测试均可执行 |
| macOS | conda/venv、真实模型 smoke test、上下文成本脚本 | `.env`、日志路径和命令无平台差异 |
| Linux | conda/venv 或系统 Python、pytest、可选 Docker | 控制逻辑测试通过，真实路径按可用模型执行 |
| Docker | `docker build`、`docker run` | daemon 可用时 pytest 通过 |

如果某个平台失败，应把失败原因回写到本 FAQ 或环境准备部分，而不是只在维护日志里记录。

## 参考资源

- Python asyncio: https://docs.python.org/3/library/asyncio.html
- Python dataclasses: https://docs.python.org/3/library/dataclasses.html
- pytest: https://docs.pytest.org/
- Docker: https://docs.docker.com/
- Ollama OpenAI compatibility: https://github.com/ollama/ollama/blob/main/docs/openai.md
