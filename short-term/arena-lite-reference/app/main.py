from typing import Literal

from fastapi import Depends, FastAPI, Header, HTTPException, status
from pydantic import BaseModel, Field, model_validator

from app.domain.elo import update_elo


app = FastAPI(title="arena-lite reference")


class LoginRequest(BaseModel):
    role: Literal["admin", "voter"]


class BattleRequest(BaseModel):
    prompt: str = Field(min_length=1, max_length=500)
    contestant_a: str
    contestant_b: str

    @model_validator(mode="after")
    def reject_self_battle(self):
        if self.contestant_a == self.contestant_b:
            raise ValueError("contestants must be different")
        return self


class VoteRequest(BaseModel):
    choice: Literal["A", "B"]


contestants = {
    "local-qwen": {"name": "local-qwen", "elo": 1500, "wins": 0, "losses": 0, "draws": 0, "battles": 0},
    "ds-online": {"name": "ds-online", "elo": 1500, "wins": 0, "losses": 0, "draws": 0, "battles": 0},
}
battles: dict[int, dict] = {}
next_battle_id = 1


def require_role(expected: Literal["admin", "voter"] | None = None):
    def dependency(authorization: str | None = Header(default=None)):
        if not authorization or not authorization.startswith("Bearer "):
            raise HTTPException(status.HTTP_401_UNAUTHORIZED, "missing bearer token")
        token = authorization.removeprefix("Bearer ")
        role = token.removesuffix("-token")
        if role not in {"admin", "voter"}:
            raise HTTPException(status.HTTP_401_UNAUTHORIZED, "invalid token")
        if expected and role != expected:
            raise HTTPException(status.HTTP_401_UNAUTHORIZED, "wrong role")
        return role

    return dependency


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/login")
def login(request: LoginRequest):
    return {"token": f"{request.role}-token"}


@app.post("/battles", status_code=status.HTTP_201_CREATED)
def create_battle(request: BattleRequest, _role: str = Depends(require_role("admin"))):
    global next_battle_id
    if request.contestant_a not in contestants or request.contestant_b not in contestants:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "unknown contestant")

    battle_id = next_battle_id
    next_battle_id += 1
    battles[battle_id] = {
        "id": battle_id,
        "prompt": request.prompt,
        "contestant_a": request.contestant_a,
        "contestant_b": request.contestant_b,
        "answer_a": f"回答A：{request.prompt}",
        "answer_b": f"回答B：{request.prompt}",
        "status": "ready",
        "winner_slot": None,
    }
    return {"id": battle_id, "status": "ready"}


@app.get("/battles/{battle_id}")
def get_battle(battle_id: int, _role: str = Depends(require_role("voter"))):
    battle = battles.get(battle_id)
    if not battle:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "battle not found")
    return {
        "id": battle["id"],
        "status": battle["status"],
        "answer_a": battle["answer_a"],
        "answer_b": battle["answer_b"],
    }


@app.post("/battles/{battle_id}/vote")
def vote(battle_id: int, request: VoteRequest, _role: str = Depends(require_role("voter"))):
    battle = battles.get(battle_id)
    if not battle:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "battle not found")
    if battle["status"] != "ready":
        raise HTTPException(status.HTTP_409_CONFLICT, "battle is not ready for voting")
    battle["status"] = "voted"
    battle["winner_slot"] = request.choice
    return {"status": "voted", "choice": request.choice}


@app.post("/battles/{battle_id}/settle")
def settle(battle_id: int, _role: str = Depends(require_role("admin"))):
    battle = battles.get(battle_id)
    if not battle:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "battle not found")
    if battle["status"] != "voted":
        raise HTTPException(status.HTTP_409_CONFLICT, "battle is not ready to settle")

    winner_key = battle["contestant_a"] if battle["winner_slot"] == "A" else battle["contestant_b"]
    loser_key = battle["contestant_b"] if battle["winner_slot"] == "A" else battle["contestant_a"]
    winner = contestants[winner_key]
    loser = contestants[loser_key]
    winner["elo"], loser["elo"] = update_elo(winner["elo"], loser["elo"])
    winner["wins"] += 1
    loser["losses"] += 1
    winner["battles"] += 1
    loser["battles"] += 1
    battle["status"] = "scored"
    return {"status": "scored", "winner": winner_key}


@app.get("/leaderboard")
def leaderboard():
    rows = sorted(contestants.values(), key=lambda row: row["elo"], reverse=True)
    return {"contestants": rows}
