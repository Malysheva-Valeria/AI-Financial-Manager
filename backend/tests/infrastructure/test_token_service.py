from datetime import timedelta

import jwt
import pytest

from app.domain.errors import InvalidTokenError
from app.infrastructure.security.jwt_handler import JwtTokenService

tokens = JwtTokenService(secret_key="unit-test-secret-of-at-least-32-bytes!", algorithm="HS256")


def test_access_token_round_trip_carries_user_id_and_version():
    claims = tokens.decode_access_token(tokens.create_access_token(7, 3))
    assert (claims.user_id, claims.version, claims.jti) == (7, 3, None)


def test_refresh_token_round_trip_and_rotation():
    first, second = tokens.create_refresh_token(7), tokens.create_refresh_token(7)
    assert first.token != second.token and first.jti != second.jti   # random jti: same second still differs
    claims = tokens.decode_refresh_token(first.token)
    assert (claims.user_id, claims.version, claims.jti) == (7, 0, first.jti)
    assert claims.expires_at == first.expires_at.replace(microsecond=0)


def test_token_kinds_are_not_interchangeable():
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(tokens.create_refresh_token(7).token)
    with pytest.raises(InvalidTokenError):
        tokens.decode_refresh_token(tokens.create_access_token(7))


@pytest.mark.parametrize("bad", ["", "garbage", "a.b.c"])
def test_malformed_tokens_are_rejected(bad):
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(bad)


def test_expired_token_is_rejected():
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(tokens.create_access_token(7, expires_delta=timedelta(seconds=-5)))


def test_token_signed_with_another_key_is_rejected():
    forged = jwt.encode({"sub": "7", "ver": 0, "iat": 1, "exp": 9999999999}, "another-secret-key-of-32-bytes!!",
                        algorithm="HS256")
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(forged)


def test_token_without_a_subject_is_rejected():
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(jwt.encode({"foo": "bar"}, "unit-test-secret-of-at-least-32-bytes!",
                                              algorithm="HS256"))


def test_legacy_email_subject_is_rejected():
    """Tokens from before the switch to ids (sub = email, no version) are refused: the app signs in again once."""
    legacy = jwt.encode({"sub": "a@b.c", "iat": 1, "exp": 9999999999}, "unit-test-secret-of-at-least-32-bytes!",
                        algorithm="HS256")
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(legacy)


def test_alg_none_is_rejected():
    unsigned = jwt.encode({"sub": "7", "ver": 0, "iat": 1, "exp": 9999999999}, None, algorithm="none")
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(unsigned)
