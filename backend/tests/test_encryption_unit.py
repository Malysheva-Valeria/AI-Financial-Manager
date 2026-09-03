import pytest
from cryptography.fernet import Fernet, InvalidToken
from app.infrastructure.security.encryption_handler import EncryptionHandler
from app.core.config import settings
import unittest.mock

@pytest.fixture
def mock_settings_key():
    # Use a valid key for testing
    key = Fernet.generate_key().decode()
    original_key = settings.encryption_key
    settings.encryption_key = key
    yield key
    settings.encryption_key = original_key

def test_encryption_decryption_cycle(mock_settings_key):
    handler = EncryptionHandler()
    plaintext = "super_secret_token_123"
    
    # Encrypt
    ciphertext = handler.encrypt(plaintext)
    assert ciphertext != plaintext
    assert len(ciphertext) > len(plaintext)
    
    # Decrypt
    decrypted = handler.decrypt(ciphertext)
    assert decrypted == plaintext

def test_decrypt_corrupted_token(mock_settings_key):
    handler = EncryptionHandler()
    plaintext = "data"
    ciphertext = handler.encrypt(plaintext)
    
    # Corrupt the token (change last char)
    corrupted_ciphertext = ciphertext[:-1] + ("A" if ciphertext[-1] != "A" else "B")
    
    # Expect InvalidToken exception
    with pytest.raises(InvalidToken):
        handler.decrypt(corrupted_ciphertext)

def test_decrypt_with_wrong_key(mock_settings_key):
    # Encrypt with one handler (key A)
    handler_a = EncryptionHandler()
    ciphertext = handler_a.encrypt("secret")
    
    # Create new handler with different key (key B)
    new_key = Fernet.generate_key().decode()
    with unittest.mock.patch.object(settings, 'encryption_key', new_key):
        # We need to re-init handler to pick up new key from settings? 
        # Actually EncryptionHandler reads settings in __init__.
        # So providing a different key setting usually requires careful patching or just new instance if settings global is patched.
        # But here we verify behavior across two handlers with different keys.
        
        # Manually create a handler with a different cipher suite to simulate "Wrong Key"
        handler_b = EncryptionHandler()
        # Force a different key into handler_b for this test logic
        handler_b.cipher_suite = Fernet(Fernet.generate_key())
        
        with pytest.raises(InvalidToken):
            handler_b.decrypt(ciphertext)

def test_invalid_key_initialization():
    # Patch settings to return an invalid key
    with unittest.mock.patch.object(settings, 'encryption_key', "not_a_valid_base64_key"):
        with pytest.raises(ValueError, match="Invalid encryption key"):
            EncryptionHandler()
