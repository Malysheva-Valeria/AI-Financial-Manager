from pydantic import BaseModel, EmailStr, field_validator
from typing import Optional

class RegisterUserDTO(BaseModel):
    """Data Transfer Object for User Registration."""
    email: EmailStr
    password: str

class LoginUserDTO(BaseModel):
    """Data Transfer Object for User Login."""
    email: EmailStr
    password: str

class TokenDTO(BaseModel):
    """Data Transfer Object for Token Response."""
    access_token: str
    token_type: str

class TrackingModeUpdateDTO(BaseModel):
    """Tracking settings update; None leaves a field unchanged."""
    tracking_mode: Optional[str] = None  # "AUTO_MONO" or "MANUAL"; omit to leave unchanged
    mono_token: Optional[str] = None
    cash_reminder_enabled: Optional[bool] = None
    advisor_tone: Optional[str] = None   # "ACCOUNTANT" or "BUDDY"
    income_mode: Optional[str] = None    # "MONTHLY" or "IRREGULAR"

    @field_validator("income_mode")
    @classmethod
    def valid_income_mode(cls, v: Optional[str]) -> Optional[str]:
        if v is not None and v.strip().upper() not in ("MONTHLY", "IRREGULAR"):
            raise ValueError("income_mode must be MONTHLY or IRREGULAR")
        return v.strip().upper() if v is not None else None

    @field_validator("advisor_tone")
    @classmethod
    def valid_tone(cls, v: Optional[str]) -> Optional[str]:
        if v is not None and v.strip().upper() not in ("ACCOUNTANT", "BUDDY"):
            raise ValueError("advisor_tone must be ACCOUNTANT or BUDDY")  # 422 like every other bad field
        return v
