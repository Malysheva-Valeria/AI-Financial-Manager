from pydantic import BaseModel, EmailStr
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
