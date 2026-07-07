# arena-lite reference

这是跟练项目 `arena-lite` 的参考实现，用于对照运行、排查问题和理解验收边界。

同学们应先按 D01-D11 完成自己的仓库、SPEC、DESIGN、任务卡、实现和证据记录，再用本目录查漏补缺。不要把本目录直接复制为提交答案。

## 运行

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
pytest -q
uvicorn app.main:app --host 127.0.0.1 --port 8124
```

## 已覆盖

- `/health`
- `POST /login`
- `POST /battles`
- `GET /battles/{id}`
- `POST /battles/{id}/vote`
- `POST /battles/{id}/settle`
- `GET /leaderboard`
- 空 prompt、同选手自战、未授权、缺失 battle、重复投票等错误路径
