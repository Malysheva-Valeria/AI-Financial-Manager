from datetime import date, timedelta
from decimal import Decimal

import pytest

from app.application.use_cases.plan.forecast import history_window
from app.shared.helpers import clip, fold, is_cyrillic, last_day_of_previous_month, shift_months
from app.shared.validators import currency_code, not_in_future, within_limit


class TestHelpers:
    def test_fold_and_clip(self):
        assert fold("  Rent  ") == "rent" and fold(None) == ""
        assert clip("  " + "x" * 150, 100) == "x" * 100 and clip(None, 5) == ""

    def test_is_cyrillic(self):
        assert is_cyrillic("Привіт, Їжак") and not is_cyrillic("hello 123") and not is_cyrillic(None)

    @pytest.mark.parametrize("day, months, expected", [
        (date(2026, 10, 24), -3, date(2026, 7, 1)),
        (date(2026, 2, 15), -3, date(2025, 11, 1)),     # crosses a year boundary
        (date(2026, 1, 31), -1, date(2025, 12, 1)),
        (date(2026, 12, 5), 1, date(2027, 1, 1)),
        (date(2026, 5, 9), 0, date(2026, 5, 1)),
    ])
    def test_shift_months(self, day, months, expected):
        assert shift_months(day, months) == expected

    def test_last_day_of_previous_month(self):
        assert last_day_of_previous_month(date(2026, 3, 1)) == date(2026, 2, 28)
        assert last_day_of_previous_month(date(2026, 1, 20)) == date(2025, 12, 31)

    def test_forecast_history_window_uses_them(self):
        assert history_window(date(2026, 10, 24)) == (date(2026, 7, 1), date(2026, 9, 30))
        assert history_window(date(2026, 1, 3)) == (date(2025, 10, 1), date(2025, 12, 31))


class TestValidators:
    def test_currency_code(self):
        assert currency_code(" uah ") == "UAH"
        for bad in ("", "UA", "UAHH", "12E", None):
            with pytest.raises(ValueError):
                currency_code(bad)

    def test_not_in_future(self):
        assert not_in_future(None) is None
        assert not_in_future(date.today()) == date.today()
        with pytest.raises(ValueError, match="transaction_date"):
            not_in_future(date.today() + timedelta(days=1), "transaction_date")

    def test_within_limit(self):
        assert within_limit(-99.5, Decimal("100")) == -99.5
        with pytest.raises(ValueError, match="must not exceed"):
            within_limit(-100.01, Decimal("100"))


def test_today_follows_the_app_timezone(monkeypatch):
    """Server clock is UTC: at 23:30 UTC on Oct 24 it is already Oct 25 in Kyiv."""
    from datetime import date, datetime, timezone
    from app.shared import helpers

    class FakeNow(datetime):
        @classmethod
        def now(cls, tz=None):
            return datetime(2026, 10, 24, 23, 30, tzinfo=timezone.utc).astimezone(tz)

    monkeypatch.setattr(helpers, "datetime", FakeNow)
    helpers.set_timezone("Europe/Kyiv")
    assert helpers.today() == date(2026, 10, 25)
    helpers.set_timezone("UTC")
    assert helpers.today() == date(2026, 10, 24)
    helpers.set_timezone("Europe/Kyiv")
