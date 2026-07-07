# arena-lite reference

这是课程开发用参考实现，用于校准学生手册中的提示词、命令和验收标准。

它不是学生答案，不应随学生手册发布。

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
