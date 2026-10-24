from cryptography.fernet import Fernet
from app.core.config import settings
from app.domain.interfaces.encryption_service import IEncryptionService

class EncryptionHandler(IEncryptionService):
    """
    Handles symmetric encryption using Fernet (AES-128 via CBC).
    Used for securing sensitive tokens in the database.
    """
    
    def __init__(self):
        # Fernet requires a 32-byte url-safe base64-encoded key
        try:
            self.cipher_suite = Fernet(settings.encryption_key)
        except Exception as e:
            raise ValueError(f"Invalid encryption key: {e}")

    def encrypt(self, plaintext: str) -> str:
        """Encrypts a plaintext string."""
        if not plaintext:
            return ""
        encrypted_bytes = self.cipher_suite.encrypt(plaintext.encode())
        return encrypted_bytes.decode()

    def decrypt(self, ciphertext: str) -> str:
        """Decrypts a ciphertext string."""
        if not ciphertext:
            return ""
        decrypted_bytes = self.cipher_suite.decrypt(ciphertext.encode())
        return decrypted_bytes.decode()
