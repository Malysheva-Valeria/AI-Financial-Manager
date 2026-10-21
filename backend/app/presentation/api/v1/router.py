from fastapi import APIRouter
from app.presentation.api.v1.endpoints import auth, users, transactions, budgets, webhooks, advisor, plan

api_router = APIRouter()

api_router.include_router(auth.router, prefix="/auth", tags=["Auth"])
api_router.include_router(users.router, prefix="/users", tags=["Users"])
api_router.include_router(transactions.router, prefix="/transactions", tags=["Transactions"])
api_router.include_router(budgets.router, prefix="/budgets", tags=["Budgets"])
api_router.include_router(webhooks.router, prefix="/webhooks", tags=["Webhooks"])
api_router.include_router(advisor.router, prefix="/advisor", tags=["Advisor"])
api_router.include_router(plan.router, prefix="/plan", tags=["Plan"])
