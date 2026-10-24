from datetime import timedelta

import pytest
from jose import jwt

from app.domain.errors import InvalidTokenError
from app.infrastructure.security.jwt_handler import JwtTokenService

tokens = JwtTokenService(secret_key="unit-test-secret", algorithm="HS256")


def test_access_token_round_trip():
    assert tokens.decode_access_token(tokens.create_access_token("a@b.c")) == "a@b.c"


def test_refresh_token_round_trip_and_rotation():
    first, second = tokens.create_refresh_token("a@b.c"), tokens.create_refresh_token("a@b.c")
    assert first != second   # random jti: two tokens minted in the same second still differ
    assert tokens.decode_refresh_token(first) == "a@b.c"


def test_token_kinds_are_not_interchangeable():
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(tokens.create_refresh_token("a@b.c"))
    with pytest.raises(InvalidTokenError):
        tokens.decode_refresh_token(tokens.create_access_token("a@b.c"))


@pytest.mark.parametrize("bad", ["", "garbage", "a.b.c"])
def test_malformed_tokens_are_rejected(bad):
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(bad)


def test_expired_token_is_rejected():
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(tokens.create_access_token("a@b.c", expires_delta=timedelta(seconds=-5)))


def test_token_signed_with_another_key_is_rejected():
    forged = jwt.encode({"sub": "a@b.c"}, "another-secret", algorithm="HS256")
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(forged)


def test_token_without_a_subject_is_rejected():
    with pytest.raises(InvalidTokenError):
        tokens.decode_access_token(jwt.encode({"foo": "bar"}, "unit-test-secret", algorithm="HS256"))
