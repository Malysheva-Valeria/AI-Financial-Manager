from typing import Optional
from app.domain.interfaces.repositories import IUserRepository
from app.infrastructure.persistence.user_model import UserModel, TrackingModeEnum
from app.application.dto.auth_dto import RegisterUserDTO
from app.core import security

class RegisterUserUseCase:
    """
    Use Case for registering a new user.
    Coordinator of business logic.
    """
    
    def __init__(self, user_repo: IUserRepository):
        self.user_repo = user_repo

    def execute(self, dto: RegisterUserDTO) -> UserModel:
        """
        Register a new user.
        
        Args:
            dto: Registration data (email, password)
            
        Returns:
            UserModel: The creating user entity
            
        Raises:
            ValueError: If user with email already exists
        """
        # 1. Check if user already exists
        existing_user = self.user_repo.get_by_email(dto.email)
        if existing_user:
            raise ValueError(f"User with email {dto.email} already exists")

        # 2. Hash password
        hashed_password = security.hash_password(dto.password)

        # 3. Create User Entity
        new_user = UserModel(
            email=dto.email,
            password_hash=hashed_password,
            tracking_mode=TrackingModeEnum.MANUAL, # Default as per requirements
        )

        # 4. Save to DB
        return self.user_repo.add(new_user)
