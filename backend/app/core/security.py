"""
Security utilities for password hashing, verification, and JWT token management.

Uses bcrypt directly for secure, irreversible password hashing (passlib's
CryptContext wraps bcrypt but relies on `bcrypt.__about__.__version__` for
backend detection, which bcrypt>=4.1 no longer provides — that breaks every
hash/verify call under passlib 1.7.4, the last released version).
Uses python-jose for JWT token generation and validation.
"""
import bcrypt
from jose import JWTError, jwt
from datetime import datetime, timedelta
from typing import Optional
from uuid import uuid4
from fastapi import HTTPException, status

from app.core.config import settings

BCRYPT_ROUNDS = 12
# bcrypt silently ignores any bytes beyond the 72nd, so passwords are
# truncated up front to keep hashing and verification consistent.
BCRYPT_MAX_BYTES = 72


def hash_password(plain_password: str) -> str:
    """
    Hash a plaintext password using bcrypt.

    Args:
        plain_password: The plaintext password to hash

    Returns:
        str: The bcrypt hash (includes algorithm, cost, salt, and hash)

    Note:
        - Each call produces a different hash (unique random salt)
        - Hash format: $2b$12$[22-char-salt][31-char-hash]
        - Cannot be reversed to get original password
        - Only the first 72 UTF-8 bytes of the password are significant

    Example:
        >>> hashed = hash_password("MySecurePassword123")
        >>> print(hashed)
        '$2b$12$abc...xyz'
    """
    truncated = plain_password.encode("utf-8")[:BCRYPT_MAX_BYTES]
    salt = bcrypt.gensalt(rounds=BCRYPT_ROUNDS)
    return bcrypt.hashpw(truncated, salt).decode("utf-8")


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """
    Verify a plaintext password against a bcrypt hash.

    Args:
        plain_password: The plaintext password to verify
        hashed_password: The bcrypt hash to verify against

    Returns:
        bool: True if password matches, False otherwise

    Note:
        - Timing-safe comparison (resistant to timing attacks)
        - Does NOT decrypt the hash, compares cryptographically

    Example:
        >>> hashed = hash_password("MyPassword")
        >>> verify_password("MyPassword", hashed)
        True
        >>> verify_password("WrongPassword", hashed)
        False
    """
    try:
        truncated = plain_password.encode("utf-8")[:BCRYPT_MAX_BYTES]
        return bcrypt.checkpw(truncated, hashed_password.encode("utf-8"))
    except (ValueError, TypeError):
        # Invalid hash format or other error
        return False


# ============================================================================
# JWT Token Management
# ============================================================================

def create_access_token(email: str, expires_delta: Optional[timedelta] = None) -> str:
    """
    Generate a JWT access token for a user.
    
    Args:
        email: User's email address (used as token subject)
        expires_delta: Optional custom expiration time. 
                      Defaults to ACCESS_TOKEN_EXPIRE_MINUTES from settings.
    
    Returns:
        str: Encoded JWT token string
    
    Token Payload:
        {
            "sub": "user@example.com",  # subject - user email
            "exp": 1234567890,           # expiration timestamp
            "iat": 1234567800            # issued at timestamp
        }
    
    Example:
        >>> token = create_access_token("user@example.com")
        >>> print(token)
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...'
    """
    if expires_delta is None:
        expires_delta = timedelta(minutes=settings.access_token_expire_minutes)
    
    now = datetime.utcnow()
    expire = now + expires_delta
    
    payload = {
        "sub": email,  # subject - user email
        "exp": expire,  # expiration time
        "iat": now      # issued at time
    }
    
    encoded_jwt = jwt.encode(
        payload,
        settings.secret_key,
        algorithm=settings.algorithm
    )
    
    return encoded_jwt


def create_refresh_token(email: str) -> str:
    """
    Generate a long-lived JWT refresh token for a user.

    Unlike an access token, a refresh token carries a "type": "refresh"
    claim so it can't be used directly as an access token, and is only
    ever exchanged (via /auth/refresh) for a new access/refresh pair. A
    random "jti" keeps each issued token unique, even when minted for the
    same user within the same second (e.g. back-to-back refresh calls).
    """
    now = datetime.utcnow()
    expire = now + timedelta(days=settings.refresh_token_expire_days)

    payload = {
        "sub": email,
        "type": "refresh",
        "jti": uuid4().hex,
        "exp": expire,
        "iat": now,
    }

    return jwt.encode(payload, settings.secret_key, algorithm=settings.algorithm)


def decode_refresh_token(token: str) -> str:
    """
    Decode and validate a JWT refresh token.

    Returns:
        str: The user email (subject) from the token

    Raises:
        HTTPException: 401 Unauthorized if the token is invalid, expired,
                        or not a refresh token (e.g. an access token was
                        passed here by mistake).
    """
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate refresh token",
        headers={"WWW-Authenticate": "Bearer"},
    )

    try:
        payload = jwt.decode(
            token,
            settings.secret_key,
            algorithms=[settings.algorithm]
        )

        if payload.get("type") != "refresh":
            raise credentials_exception

        email: str = payload.get("sub")

        if email is None:
            raise credentials_exception

        return email

    except JWTError:
        raise credentials_exception


def decode_access_token(token: str) -> str:
    """
    Decode and validate a JWT access token.
    
    Args:
        token: The JWT token string to decode
    
    Returns:
        str: The user email (subject) from the token
    
    Raises:
        HTTPException: 401 Unauthorized if token is invalid or expired
    
    Validation:
        - Verifies signature using SECRET_KEY
        - Checks expiration time
        - Ensures token structure is valid
    
    Example:
        >>> token = create_access_token("user@example.com")
        >>> email = decode_access_token(token)
        >>> print(email)
        'user@example.com'
        
        >>> # Expired or invalid token
        >>> decode_access_token("invalid.token.here")
        HTTPException: 401 Unauthorized
    """
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    
    try:
        payload = jwt.decode(
            token,
            settings.secret_key,
            algorithms=[settings.algorithm]
        )
        
        email: str = payload.get("sub")
        
        if email is None:
            raise credentials_exception
            
        return email
        
    except JWTError:
        raise credentials_exception
