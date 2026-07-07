from fastapi.testclient import TestClient

from app.main import app


client = TestClient(app)


def admin_headers():
    response = client.post("/login", json={"role": "admin"})
    assert response.status_code == 200
    token = response.json()["token"]
    return {"Authorization": f"Bearer {token}"}


def voter_headers():
    response = client.post("/login", json={"role": "voter"})
    assert response.status_code == 200
    token = response.json()["token"]
    return {"Authorization": f"Bearer {token}"}


def test_health_reports_ok():
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_battle_flow_hides_contestants_and_updates_leaderboard():
    battle = client.post(
        "/battles",
        json={
            "prompt": "用一句话解释TDD",
            "contestant_a": "local-qwen",
            "contestant_b": "ds-online",
        },
        headers=admin_headers(),
    )
    assert battle.status_code == 201
    battle_id = battle.json()["id"]

    anonymous_view = client.get(f"/battles/{battle_id}", headers=voter_headers())
    assert anonymous_view.status_code == 200
    payload = anonymous_view.json()
    assert payload["answer_a"]
    assert payload["answer_b"]
    assert "local-qwen" not in str(payload)
    assert "ds-online" not in str(payload)

    vote = client.post(
        f"/battles/{battle_id}/vote",
        json={"choice": "A"},
        headers=voter_headers(),
    )
    assert vote.status_code == 200

    duplicate = client.post(
        f"/battles/{battle_id}/vote",
        json={"choice": "A"},
        headers=voter_headers(),
    )
    assert duplicate.status_code == 409

    settled = client.post(f"/battles/{battle_id}/settle", headers=admin_headers())
    assert settled.status_code == 200
    assert settled.json()["winner"] == "local-qwen"

    leaderboard = client.get("/leaderboard")
    assert leaderboard.status_code == 200
    rows = {row["name"]: row for row in leaderboard.json()["contestants"]}
    assert rows["local-qwen"]["elo"] == 1516
    assert rows["ds-online"]["elo"] == 1484


def test_rejects_empty_prompt_and_self_battle():
    headers = admin_headers()

    empty_prompt = client.post(
        "/battles",
        json={"prompt": "", "contestant_a": "local-qwen", "contestant_b": "ds-online"},
        headers=headers,
    )
    assert empty_prompt.status_code == 422

    self_battle = client.post(
        "/battles",
        json={
            "prompt": "解释持续集成",
            "contestant_a": "local-qwen",
            "contestant_b": "local-qwen",
        },
        headers=headers,
    )
    assert self_battle.status_code == 422


def test_auth_and_missing_battle_errors():
    unauthorized = client.post(
        "/battles",
        json={
            "prompt": "解释测试金字塔",
            "contestant_a": "local-qwen",
            "contestant_b": "ds-online",
        },
    )
    assert unauthorized.status_code == 401

    missing = client.get("/battles/9999", headers=voter_headers())
    assert missing.status_code == 404
