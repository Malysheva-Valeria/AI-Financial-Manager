from app.domain.interfaces.repositories import IUserRepository
from app.domain.entities import User
from app.domain.value_objects.tracking_mode import TrackingMode
from app.application.dto.auth_dto import RegisterUserDTO
from app.domain.interfaces.password_hasher import IPasswordHasher
from app.domain.interfaces.unit_of_work import IUnitOfWork

class RegisterUserUseCase:
    """
    Use Case for registering a new user.
    Coordinator of business logic.
    """
    
    def __init__(self, user_repo: IUserRepository, password_hasher: IPasswordHasher, uow: IUnitOfWork):
        self.user_repo = user_repo
        self.uow = uow
        self.password_hasher = password_hasher

    def execute(self, dto: RegisterUserDTO) -> User:
        """
        Register a new user.
        
        Args:
            dto: Registration data (email, password)
            
        Returns:
            User: The creating user entity
            
        Raises:
            ValueError: If user with email already exists
        """
        # 1. Check if user already exists
        existing_user = self.user_repo.get_by_email(dto.email)
        if existing_user:
            raise ValueError(f"User with email {dto.email} already exists")

        # 2. Hash password
        hashed_password = self.password_hasher.hash(dto.password)

        # 3. Create User Entity
        new_user = User(
            email=dto.email,
            password_hash=hashed_password,
            tracking_mode=TrackingMode.MANUAL, # Default as per requirements
        )

        # 4. Save to DB
        with self.uow.transaction():
            return self.user_repo.add(new_user)
