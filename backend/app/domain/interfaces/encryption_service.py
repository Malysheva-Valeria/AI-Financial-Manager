import abc


class IEncryptionService(abc.ABC):
    """Symmetric encryption for secrets stored in the database (e.g. the Monobank token)."""

    @abc.abstractmethod
    def encrypt(self, plaintext: str) -> str:
        raise NotImplementedError

    @abc.abstractmethod
    def decrypt(self, ciphertext: str) -> str:
        raise NotImplementedError
