from typing import Optional
from app.domain.interfaces.repositories import IUserRepository
from app.domain.entities import User
from app.application.dto.auth_dto import LoginUserDTO
from app.domain.interfaces.password_hasher import IPasswordHasher

class LoginUserUseCase:
    """
    Use Case for logging in a user.
    """
    
    def __init__(self, user_repo: IUserRepository, password_hasher: IPasswordHasher):
        self.user_repo = user_repo
        self.password_hasher = password_hasher

    def execute(self, dto: LoginUserDTO) -> Optional[User]:
        """
        Authenticate user.
        
        Args:
            dto: Login credentials
            
        Returns:
            User: if credentials are valid
            None: if authentication fails
        """
        # 1. Find user by email
        user = self.user_repo.get_by_email(dto.email)
        if not user:
            return None
            
        # 2. Verify password
        if not self.password_hasher.verify(dto.password, user.password_hash):
            return None
            
        return user
