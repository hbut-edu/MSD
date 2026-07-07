def update_elo(winner_elo: int, loser_elo: int, k: int = 32) -> tuple[int, int]:
    expected_winner = 1 / (1 + 10 ** ((loser_elo - winner_elo) / 400))
    expected_loser = 1 / (1 + 10 ** ((winner_elo - loser_elo) / 400))
    return (
        round(winner_elo + k * (1 - expected_winner)),
        round(loser_elo + k * (0 - expected_loser)),
    )
