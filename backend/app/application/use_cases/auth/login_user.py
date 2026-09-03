from typing import Optional
from app.domain.interfaces.repositories import IUserRepository
from app.infrastructure.persistence.user_model import UserModel
from app.application.dto.auth_dto import LoginUserDTO
from app.core import security

class LoginUserUseCase:
    """
    Use Case for logging in a user.
    """
    
    def __init__(self, user_repo: IUserRepository):
        self.user_repo = user_repo

    def execute(self, dto: LoginUserDTO) -> Optional[UserModel]:
        """
        Authenticate user.
        
        Args:
            dto: Login credentials
            
        Returns:
            UserModel: if credentials are valid
            None: if authentication fails
        """
        # 1. Find user by email
        user = self.user_repo.get_by_email(dto.email)
        if not user:
            return None
            
        # 2. Verify password
        if not security.verify_password(dto.password, user.password_hash):
            return None
            
        return user
