import abc


class IPasswordHasher(abc.ABC):
    """One-way password hashing."""

    @abc.abstractmethod
    def hash(self, plain_password: str) -> str:
        raise NotImplementedError

    @abc.abstractmethod
    def verify(self, plain_password: str, hashed_password: str) -> bool:
        """False for a wrong password and for a malformed hash; never raises."""
        raise NotImplementedError
