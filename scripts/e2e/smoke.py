"""
End-to-end smoke test against a RUNNING backend (real DB, real HTTP).

    BASE_URL=http://localhost:8000/api/v1 python scripts/e2e/smoke.py

Creates a throw-away user, walks the whole product flow (budget -> plan -> goals ->
transactions incl. cash -> advisor chat -> stats -> edit -> account deletion) and exits
non-zero on the first broken step. Point it at a dev/test database, never production.
"""
import os
import sys
import uuid
from datetime import date, timedelta

import httpx

BASE = os.environ.get("BASE_URL", "http://localhost:8000/api/v1")
PASSWORD = "Smoke-Test1"


def check(cond, msg):
    print(("  ok  " if cond else "  FAIL"), msg)
    if not cond:
        sys.exit(1)


def main():
    c = httpx.Client(base_url=BASE, timeout=60)
    email = f"smoke-{uuid.uuid4().hex[:8]}@example.com"

    print("auth")
    r = c.post("/auth/register", json={"email": email, "password": PASSWORD})
    check(r.status_code == 201, f"register -> {r.status_code}")
    tokens = r.json()
    c.headers["Authorization"] = f"Bearer {tokens['access_token']}"
    r = c.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    check(r.status_code == 200, "refresh rotates tokens")
    c.headers["Authorization"] = f"Bearer {r.json()['access_token']}"

    print("no budget yet")
    check(c.get("/plan/").status_code == 404, "GET /plan -> 404 without a budget")
    check(c.post("/advisor/validate-purchase", json={"amount": 100}).status_code == 404, "validate-purchase -> 404")

    print("budget")
    today = date.today()
    start = today.replace(day=1)
    end = (start + timedelta(days=32)).replace(day=1) - timedelta(days=1)
    r = c.post("/budgets/", json={"monthly_income": 40000, "period_start_date": start.isoformat(),
                                  "period_end_date": end.isoformat()})
    check(r.status_code == 201, f"create budget -> {r.status_code}")
    check(len(c.get("/budgets/").json()) == 1, "budget history lists it")

    print("plan: obligations, goals")
    r = c.post("/plan/obligations", json={"name": "Rent", "amount": 12000})
    check(r.status_code == 201 and r.json()["obligations_total"] == 12000, "add obligation")
    r = c.post("/plan/goals", json={"name": "Vacation", "target_amount": 30000,
                                    "deadline": (today + timedelta(days=150)).isoformat()})
    plan = r.json()
    check(r.status_code == 201 and plan["goals"][0]["monthly_contribution"] > 0, "add goal with deadline")
    gid = plan["goals"][0]["id"]
    check(plan["daily_allowance"] > 0, f"daily allowance = {plan['daily_allowance']}")

    print("transactions (card, cash, income)")
    for body in (
        {"type": "EXPENSE", "amount": 300, "category": "WANTS", "description": "Cafe", "payment_method": "CARD"},
        {"type": "EXPENSE", "amount": 150, "category": "NEEDS", "description": "Market", "payment_method": "CASH"},
        {"type": "EXPENSE", "amount": 12000, "category": "NEEDS", "description": "Rent for month"},
        {"type": "INCOME", "amount": 40000, "category": "SAVINGS", "description": "Salary"},
    ):
        r = c.post("/transactions/", json=body)
        check(r.status_code == 201, f"create {body['description']} -> {r.status_code}")
    cash_tx = [t for t in c.get("/transactions/").json()["items"] if t["description"] == "Market"][0]
    check(cash_tx["payment_method"] == "CASH", "cash flag persisted")

    plan = c.get("/plan/").json()
    check(plan["spent_flexible"] == 450, f"rent excluded, cafe+market counted = {plan['spent_flexible']}")
    check(plan["cash"]["logged_this_period"] == 150, "cash wallet sees logged cash")

    print("advisor")
    r = c.post("/advisor/validate-purchase", json={"amount": 100})
    check(r.status_code == 200 and r.json()["verdict"] in ("OK", "CAUTION", "NOT_RECOMMENDED"), "validate-purchase")
    r = c.post("/advisor/validate-purchase", json={"amount": 10_000_000})
    check(r.status_code == 200 and r.json()["verdict"] == "NOT_RECOMMENDED", "huge purchase rejected")

    r = c.post("/plan/chat", json={"message": "Скільки я можу витрачати на день і коли накопичу на відпустку?"})
    check(r.status_code == 200 and r.json()["reply"].strip(), "plan chat replies")
    print("       reply:", r.json()["reply"][:300].replace("\n", " "))
    r = c.post("/plan/chat", json={"message": "Додай обов'язковий платіж інтернет 300 грн на місяць"})
    names = [o["name"].lower() for o in r.json()["plan"]["obligations"]]
    print("       applied:", r.json()["applied"], "| obligations now:", names)

    print("stats / edit / contribute")
    r = c.get("/transactions/summary", params={"start": start.isoformat(), "end": end.isoformat()})
    s = r.json()
    check(r.status_code == 200 and s["total_income"] == 40000 and s["total_expense"] >= 12450, "summary totals")
    r = c.put(f"/transactions/{cash_tx['id']}", json={"type": "EXPENSE", "amount": 175, "category": "WANTS",
                                                      "description": "Market (edited)"})
    check(r.status_code == 200 and r.json()["amount"] in (175, -175), f"edit transaction -> {r.json().get('amount')}")
    r = c.post(f"/plan/goals/{gid}/contribute", json={"amount": 2000})
    check(r.json()["goals"][0]["saved_amount"] == 2000, "contribute to goal")

    print("account deletion")
    check(c.delete("/users/me").status_code == 204, "DELETE /users/me")
    check(c.get("/users/me").status_code == 401, "token rejected after deletion")
    print("ALL GOOD")


if __name__ == "__main__":
    main()
