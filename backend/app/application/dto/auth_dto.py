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
    """
    DTO for updating tracking settings.
    Enum validation for mode is handled by SQLModel or Pydantic if defined explicitly.
    Here we use string to match the request, validation happens in UseCase or Schema.
    """
    tracking_mode: Optional[str] = None  # "AUTO_MONO" or "MANUAL"; omit to leave unchanged
    mono_token: Optional[str] = None
    cash_reminder_enabled: Optional[bool] = None
    advisor_tone: Optional[str] = None   # "ACCOUNTANT" or "BUDDY"

    @field_validator("advisor_tone")
    @classmethod
    def valid_tone(cls, v: Optional[str]) -> Optional[str]:
        if v is not None and v.strip().upper() not in ("ACCOUNTANT", "BUDDY"):
            raise ValueError("advisor_tone must be ACCOUNTANT or BUDDY")  # 422 like every other bad field
        return v
