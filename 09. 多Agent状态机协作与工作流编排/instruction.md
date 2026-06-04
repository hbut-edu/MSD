# 09. 多 Agent 状态机协作与工作流编排 - 实验手册

## 实验主题

本实验从单 Agent 进入多 Agent 协作。系统不再让一个模型一次性完成全部任务，而是将任务拆分为 Planner、Programmer、Reviewer、Tester 和 Checkpoint 等节点，通过状态机控制流转、失败反馈、人工确认和终止条件。

第08章已经解决“请求如何运行”的问题：并发、超时、重试、预算和日志。本章不重复实现这些底层运行时能力，而是关注更高一层的问题：当一个目标需要多个角色协作时，系统如何决定下一步该由哪个 Agent 执行，什么时候回到上一步，什么时候等待人工确认，什么时候失败退出。

## 前后课程关系

本章承接第08章的运行时治理，并为第10章 API 化交付做准备：

```text
Goal Contract 定义目标
    ↓
Planner 拆解步骤
    ↓
Programmer / Reviewer / Tester 分工执行
    ↓
Checkpoint 等待确认或自动批准
    ↓
Workflow 输出结构化结果
    ↓
第10章把该能力封装为 API
```

真实 Codex、Claude Code 或其他 Agent 产品中常见的 Goal/Plan/Verify 模式，本质上也是这种工程结构：先明确目标和验收标准，再形成计划，执行后用测试或审查验证，最后决定继续、修正、暂停或结束。本实验使用规则函数模拟 Agent，是为了让同学们先看清楚状态机本身，而不是被模型输出的不确定性干扰。

## 实验目标

完成本实验后，同学们应能够：

1. 理解多 Agent 协作与普通多轮对话的区别。
2. 使用 Goal Contract 描述目标、成功标准、约束和停止条件。
3. 使用状态机表达节点、边、失败反馈和终止条件。
4. 编写一个不依赖复杂框架的内存级多 Agent 工作流原型。
5. 实现 Planner、Programmer、Reviewer、Tester 和 Checkpoint 节点。
6. 记录每一步状态转移日志，并保存为 JSON 文件。
7. 使用 pytest 验证成功路径、失败路径和人工确认路径。
8. 理解为什么多 Agent 系统必须有最大重试次数和失败出口。
9. 区分“多 Agent 编排”和“运行时并发/预算控制”的职责边界。

## 课程概览

本实验建议安排 300 分钟。如果课堂时间压缩为 240 分钟，可将真实模型接入和可视化作为课后扩展。

| 时间段 | 教学环节 | 核心目标 | 关键技术栈 |
| :-- | :-- | :-- | :-- |
| 0-25' | 多 Agent 与目标契约导入 | 理解角色拆分和 Goal Contract | Agent Workflow |
| 25-60' | 状态对象与日志 | 建立共享状态和历史记录 | dataclass, JSON |
| 60-95' | Planner 与 Programmer | 形成计划并生成候选实现 | Python Function |
| 95-135' | Reviewer 与 Tester | 产生反馈并验证结果 | Rule-based Review |
| 135-175' | 状态机调度器 | 实现路由、重试和失败出口 | Workflow Engine |
| 175-210' | Checkpoint 与人工确认 | 理解暂停、批准和拒绝 | Human-in-the-loop |
| 210-245' | 自动化测试 | 验证成功、失败和等待确认 | pytest |
| 245-275' | Docker 与跨平台复现 | 验证流程可移植 | Docker |
| 275-300' | 扩展与复盘 | 讨论真实模型、Subagent、LangGraph | AgentOps |

## 实验安全注意事项

1. 本实验默认使用规则函数模拟 Agent，不需要真实模型。
2. 如果接入大模型，模型生成的代码不要自动执行，必须经过审查和测试。
3. 本文中的 `exec` 只用于可控教学字符串；真实系统应放入沙箱或容器。
4. 状态机必须设置最大尝试次数，不能无限自我修正。
5. Checkpoint 节点用于模拟人工确认，不应把高风险操作完全交给模型自动决定。
6. 日志中不要写入真实密钥、个人隐私或内部系统地址。

## 环境准备与验证

### 1. 创建实验目录

macOS / Linux：

```bash
mkdir multi_agent_workflow_lab
cd multi_agent_workflow_lab
conda create -n multi-agent-workflow-lab python=3.11 -y
conda activate multi-agent-workflow-lab
python --version
```

Windows PowerShell：

```powershell
mkdir multi_agent_workflow_lab
cd multi_agent_workflow_lab
conda create -n multi-agent-workflow-lab python=3.11 -y
conda activate multi-agent-workflow-lab
python --version
```

如果 Windows 已安装 Miniconda，但 PowerShell 提示无法识别 `conda`，可以改用 Anaconda Prompt；也可以执行 `& "$env:USERPROFILE\miniconda3\Scripts\conda.exe" init powershell` 后重新打开 PowerShell。实际安装目录不同的同学需要相应调整路径。

如果不用 conda，可以使用 `venv`。Windows 激活命令为 `.\.venv\Scripts\Activate.ps1`，macOS/Linux 激活命令为 `source .venv/bin/activate`。

安装测试依赖：

```bash
pip install pytest
```

### 2. 建议文件结构

```text
multi_agent_workflow_lab/
├── state.py
├── agents.py
├── workflow.py
├── main.py
├── requirements.txt
├── Dockerfile
├── outputs/
└── tests/
    └── test_workflow.py
```

## 第一阶段：定义目标契约与工作流状态

### 目标

多 Agent 工作流不能只传一句“帮我做完”。它需要一个目标契约，说明目标是什么、怎么判定成功、有哪些约束、什么时候停止。状态对象则是所有节点共享的黑板。

创建 `state.py`：

```python
from dataclasses import dataclass, field
from typing import Literal


WorkflowStatus = Literal["created", "planning", "coding", "reviewing", "testing", "waiting_for_human", "done", "failed"]


@dataclass
class GoalContract:
    """目标契约说明本轮 Agent 工作到底要完成什么。"""

    objective: str
    success_criteria: list[str]
    constraints: list[str]
    stop_conditions: list[str]


@dataclass
class WorkflowState:
    """多 Agent 共享状态，调度器只根据这个对象决定下一步。"""

    goal: GoalContract
    status: WorkflowStatus = "created"
    plan: list[str] = field(default_factory=list)
    draft: str = ""
    review_passed: bool = False
    review_feedback: str = ""
    tests_passed: bool = False
    checkpoint_required: bool = False
    human_approved: bool = False
    attempts: int = 0
    max_attempts: int = 3
    history: list[dict] = field(default_factory=list)

    def log(self, node: str, message: str) -> None:
        """记录每一步状态变化，便于审计和复盘。"""

        self.history.append({
            "step": len(self.history) + 1,
            "node": node,
            "status": self.status,
            "message": message,
        })
```

### 观察要点

`GoalContract` 是本章的入口。它不依赖具体模型，哪怕课堂只使用 Qwen 或规则函数，也可以通过目标、验收标准和停止条件来约束 Agent 行为。

## 第二阶段：实现 Agent 节点

### 目标

这一阶段创建 `agents.py`。每个函数模拟一个 Agent 节点，只读写自己负责的字段。第一轮 Programmer 会故意生成错误代码，便于观察 Reviewer 的反馈闭环。

创建 `agents.py`：

```python
from state import WorkflowState


def planner_agent(state: WorkflowState) -> WorkflowState:
    """Planner 将目标拆成可检查的执行步骤。"""

    state.status = "planning"
    state.plan = [
        "实现 add(a, b) 函数",
        "审查函数是否真正执行加法",
        "运行最小测试 add(2, 3) == 5",
        "通过检查点后结束工作流",
    ]
    state.log("planner", "形成四步执行计划")
    return state


def programmer_agent(state: WorkflowState) -> WorkflowState:
    """Programmer 根据反馈生成候选代码。"""

    state.status = "coding"
    state.attempts += 1
    if state.attempts == 1:
        state.draft = "def add(a, b):\n    return a - b\n"
    else:
        state.draft = "def add(a, b):\n    return a + b\n"
    state.log("programmer", f"生成第 {state.attempts} 版代码")
    return state


def reviewer_agent(state: WorkflowState) -> WorkflowState:
    """Reviewer 只给反馈，不直接修改 Programmer 的代码。"""

    state.status = "reviewing"
    if "return a + b" in state.draft:
        state.review_passed = True
        state.review_feedback = "代码逻辑符合加法需求。"
    else:
        state.review_passed = False
        state.review_feedback = "当前代码使用了减法，不符合 add 函数需求。"
    state.log("reviewer", state.review_feedback)
    return state


def tester_agent(state: WorkflowState) -> WorkflowState:
    """Tester 执行受控教学代码，验证结果是否符合成功标准。"""

    state.status = "testing"
    namespace: dict = {"__builtins__": {}}
    try:
        exec(state.draft, namespace)
        result = namespace["add"](2, 3)
        state.tests_passed = result == 5
        message = "测试通过" if state.tests_passed else f"测试失败：add(2, 3)={result}"
    except Exception as exc:
        state.tests_passed = False
        message = f"测试异常：{type(exc).__name__}"
    state.log("tester", message)
    return state


def checkpoint_agent(state: WorkflowState, auto_approve: bool) -> WorkflowState:
    """Checkpoint 模拟人工确认；真实项目中这里可能暂停等待用户。"""

    state.checkpoint_required = True
    if auto_approve:
        state.human_approved = True
        state.status = "done"
        state.log("checkpoint", "检查点自动批准，工作流结束")
    else:
        state.human_approved = False
        state.status = "waiting_for_human"
        state.log("checkpoint", "等待人工确认")
    return state
```

## 第三阶段：实现状态机调度器

### 目标

状态机调度器决定节点顺序和失败出口。注意：调度器不需要知道模型怎么调用，也不负责 Token 预算；这些属于第08章运行时控制器的职责。

创建 `workflow.py`：

```python
import json
from pathlib import Path

from agents import checkpoint_agent, planner_agent, programmer_agent, reviewer_agent, tester_agent
from state import GoalContract, WorkflowState


def write_history(state: WorkflowState, path: str | Path) -> None:
    """保存状态转移历史，便于报告分析和故障复盘。"""

    output_path = Path(path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(state.history, ensure_ascii=False, indent=2), encoding="utf-8")


def run_workflow(
    goal: GoalContract,
    auto_approve: bool = True,
    log_path: str | Path | None = None,
    max_attempts: int = 3,
) -> WorkflowState:
    """执行多 Agent 状态机，直到成功、失败或等待人工确认。"""

    state = WorkflowState(goal=goal, max_attempts=max_attempts)
    state.log("start", goal.objective)

    state = planner_agent(state)

    while state.attempts < state.max_attempts:
        state = programmer_agent(state)
        state = reviewer_agent(state)

        if not state.review_passed:
            state.log("router", "审查未通过，返回 Programmer")
            continue

        state = tester_agent(state)
        if not state.tests_passed:
            state.log("router", "测试未通过，返回 Programmer")
            continue

        state = checkpoint_agent(state, auto_approve=auto_approve)
        if log_path is not None:
            write_history(state, log_path)
        return state

    state.status = "failed"
    state.log("router", "达到最大尝试次数，工作流失败")
    if log_path is not None:
        write_history(state, log_path)
    return state
```

## 第四阶段：运行成功路径

### 目标

这一阶段创建 `main.py`，观察一次完整的“失败反馈 -> 修正 -> 测试通过 -> 检查点批准”闭环。

创建 `main.py`：

```python
import json

from state import GoalContract
from workflow import run_workflow


goal = GoalContract(
    objective="实现一个 add(a, b) 函数，返回两个数字之和。",
    success_criteria=["add(2, 3) == 5", "代码中使用加法而不是减法"],
    constraints=["不访问文件系统", "不调用网络", "最多尝试 3 次"],
    stop_conditions=["测试通过并经过检查点", "达到最大尝试次数"],
)

state = run_workflow(goal, auto_approve=True, log_path="outputs/history.json")

print("status:", state.status)
print("attempts:", state.attempts)
print("tests_passed:", state.tests_passed)
print("human_approved:", state.human_approved)
print("=" * 80)
print(json.dumps(state.history, ensure_ascii=False, indent=2))
```

运行：

```bash
python main.py
```

预期现象：

1. 第一轮 Programmer 生成减法代码。
2. Reviewer 驳回并给出反馈。
3. 第二轮 Programmer 改成加法。
4. Tester 测试通过。
5. Checkpoint 批准后 `status` 变成 `done`。
6. `outputs/history.json` 保存完整状态转移。

## 第五阶段：观察人工确认路径

### 目标

真实 Agent 系统中，某些步骤不能自动结束，需要等待用户或授课老师确认。本阶段模拟“不自动批准”的检查点。

创建 `manual_gate_demo.py`：

```python
from state import GoalContract
from workflow import run_workflow


goal = GoalContract(
    objective="实现一个 add(a, b) 函数，返回两个数字之和。",
    success_criteria=["add(2, 3) == 5"],
    constraints=["不访问文件系统", "不调用网络"],
    stop_conditions=["测试通过后等待人工确认", "达到最大尝试次数"],
)

state = run_workflow(goal, auto_approve=False, log_path="outputs/manual_gate_history.json")

print("status:", state.status)
print("checkpoint_required:", state.checkpoint_required)
print("human_approved:", state.human_approved)
```

运行：

```bash
python manual_gate_demo.py
```

预期看到 `status: waiting_for_human`。这说明工作流不是失败，而是暂停在检查点。

## 第六阶段：自动化测试

### 目标

用测试固定本章的成功路径、失败路径和人工确认路径。测试文件应验证状态机行为，而不是只看终端输出。

创建 `tests/test_workflow.py`：

```python
from state import GoalContract
from workflow import run_workflow


def make_goal() -> GoalContract:
    return GoalContract(
        objective="实现 add(a, b)",
        success_criteria=["add(2, 3) == 5"],
        constraints=["不访问文件系统", "不调用网络"],
        stop_conditions=["测试通过", "达到最大尝试次数"],
    )


def test_workflow_success_path(tmp_path):
    state = run_workflow(make_goal(), auto_approve=True, log_path=tmp_path / "history.json")

    assert state.status == "done"
    assert state.tests_passed is True
    assert state.human_approved is True
    assert state.attempts == 2
    assert any(item["node"] == "reviewer" and "减法" in item["message"] for item in state.history)
    assert (tmp_path / "history.json").exists()


def test_workflow_can_wait_for_human():
    state = run_workflow(make_goal(), auto_approve=False)

    assert state.status == "waiting_for_human"
    assert state.checkpoint_required is True
    assert state.human_approved is False


def test_workflow_has_failure_exit():
    state = run_workflow(make_goal(), auto_approve=True, max_attempts=1)

    assert state.status == "failed"
    assert state.attempts == 1
```

上面的失败路径测试把最大尝试次数设为 1，便于观察“最大尝试次数”不是口头约束，而是会进入失败状态。

运行：

```bash
python -m pytest -q
```

预期看到：

```text
3 passed
```

## 第七阶段：Docker 复现

### 目标

用 Docker 验证本章不依赖某一台电脑的 Python 环境。

创建 `requirements.txt`：

```text
pytest
```

创建 `Dockerfile`：

```dockerfile
FROM python:3.11-slim

WORKDIR /app
COPY requirements.txt .
ARG PIP_INDEX_URL=https://pypi.org/simple
RUN pip install --index-url "$PIP_INDEX_URL" --no-cache-dir -r requirements.txt

COPY state.py agents.py workflow.py main.py ./
COPY tests ./tests

CMD ["python", "-m", "pytest", "-q"]
```

构建并运行：

```bash
docker build -t multi-agent-workflow-lab .
docker run --rm multi-agent-workflow-lab
```

如果当前网络访问默认 PyPI 不稳定，可使用镜像源构建：

```bash
docker build --build-arg PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple -t multi-agent-workflow-lab .
```

Windows PowerShell 中命令相同。如果 Docker daemon 未启动，先启动 Docker Desktop；如果课堂机器没有 Docker，可保留 conda/pytest 结果，并说明 Docker 环境不可用。

## 第八阶段：扩展练习

1. 增加 `doc_agent`，为通过测试的代码生成说明文档。
2. 增加 `security_reviewer_agent`，检查代码是否包含文件、网络或系统命令。
3. 将 `GoalContract` 保存为 JSON 文件，从文件加载目标。
4. 将某个 Agent 节点替换为真实 Qwen 调用，但仍保留状态机和检查点。
5. 使用 Mermaid 或 Graphviz 根据 `history` 生成状态转移图。
6. 将第08章 `RuntimeController` 包在每个真实模型节点外，统一控制超时、重试和预算。

## 故障排除 FAQ

### Q1: 多 Agent 是否一定比单 Agent 好？

不一定。多 Agent 增加了角色边界、可解释性和检查点，但也增加了延迟、成本和调度复杂度。简单任务不需要拆成多个 Agent。

### Q2: 为什么本实验默认不用真实模型？

本章重点是状态机和工作流边界。真实模型会引入输出波动，不利于同学先理解“状态如何流转”。

### Q3: Reviewer 可以直接修改代码吗？

本实验中不建议。Reviewer 只给反馈，Programmer 负责修改，这样能保持职责边界清晰。真实项目也常用这种分工避免节点互相覆盖。

### Q4: 为什么需要 Checkpoint？

Checkpoint 用于需要人工判断的场景，例如高风险操作、最终提交、费用较高的调用或不可逆动作。它让系统能够暂停，而不是盲目继续。

### Q5: 可以使用 LangGraph、AutoGen 或其他框架吗？

可以作为扩展。本实验先手写状态机，是为了让同学们理解框架背后的节点、边、状态、检查点和终止条件。

### Q6: `pip install` 或 Docker 构建依赖时出现 SSL EOF 怎么办？

这通常是网络或镜像源问题。可以先完成 conda/venv 路径；如果 Docker 构建卡在 `pip install`，可使用 `--build-arg PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple` 指定课堂网络可访问的镜像源。

## 三平台跑通检查

文档维护者发布本章前应完成以下检查：

| 平台 | 必做检查 | 通过标准 |
| :-- | :-- | :-- |
| macOS | conda 环境、`python main.py`、`python -m pytest -q` | 出现一次驳回和修正，测试通过 |
| Linux | conda 或系统 Python、`python -m pytest -q` | JSON 历史文件正常生成 |
| Windows | PowerShell、conda、`python -m pytest -q` | 不依赖 Bash 特性，路径正常 |
| Docker | `docker build`、`docker run` | daemon 可用时测试通过 |

如果某个平台失败，应把失败原因回写到环境准备或 FAQ，而不是只写在维护日志中。

## 参考资源

- Python dataclasses: https://docs.python.org/3/library/dataclasses.html
- pytest: https://docs.pytest.org/
- LangGraph Concepts: https://langchain-ai.github.io/langgraph/concepts/
