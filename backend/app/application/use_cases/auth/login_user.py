from typing import Optional
from app.domain.interfaces.repositories import IUserRepository
from app.domain.entities import User
from app.application.dto.auth_dto import LoginUserDTO
from app.domain.interfaces.password_hasher import IPasswordHasher

# A real bcrypt(12) hash of a random string: an unknown email still costs one bcrypt check, so the response time
# does not tell whether an account exists.
_DUMMY_HASH = "$2b$12$Rq738pmtU.gRWhiKH41YrO5vOWsTDfNGtMzfHpV9Mwkxl.SJ9TpEe"


class LoginUserUseCase:
    """Authenticate a user by email and password."""
    
    def __init__(self, user_repo: IUserRepository, password_hasher: IPasswordHasher):
        self.user_repo = user_repo
        self.password_hasher = password_hasher

    def execute(self, dto: LoginUserDTO) -> Optional[User]:
        """Return the user if the credentials are valid, else None."""
        # 1. Find user by email
        user = self.user_repo.get_by_email(dto.email)
        if not user:
            self.password_hasher.verify(dto.password, _DUMMY_HASH)
            return None
            
        # 2. Verify password
        if not self.password_hasher.verify(dto.password, user.password_hash):
            return None
            
        return user
