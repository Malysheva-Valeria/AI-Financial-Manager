"""bcrypt password hashing.

bcrypt is used directly: passlib 1.7.4 relies on `bcrypt.__about__.__version__`, which bcrypt>=4.1 no
longer provides, and that breaks every hash/verify call.
"""
import bcrypt

from app.domain.interfaces.password_hasher import IPasswordHasher

BCRYPT_ROUNDS = 12
# bcrypt silently ignores any bytes beyond the 72nd, so passwords are truncated up front
# to keep hashing and verification consistent.
BCRYPT_MAX_BYTES = 72


class BcryptPasswordHasher(IPasswordHasher):
    def hash(self, plain_password: str) -> str:
        """Each call yields a different hash (random salt); format `$2b$12$<22 salt><31 hash>`."""
        truncated = plain_password.encode("utf-8")[:BCRYPT_MAX_BYTES]
        return bcrypt.hashpw(truncated, bcrypt.gensalt(rounds=BCRYPT_ROUNDS)).decode("utf-8")

    def verify(self, plain_password: str, hashed_password: str) -> bool:
        try:
            truncated = plain_password.encode("utf-8")[:BCRYPT_MAX_BYTES]
            return bcrypt.checkpw(truncated, hashed_password.encode("utf-8"))
        except (ValueError, TypeError):
            return False
