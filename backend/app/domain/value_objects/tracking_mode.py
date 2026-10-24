"""TrackingMode value object: how a user's transactions get into the app."""
from enum import Enum


class TrackingMode(str, Enum):
    AUTO_MONO = "AUTO_MONO"  # synced from Monobank via webhook
    MANUAL = "MANUAL"        # entered by the user

    @property
    def is_automatic(self) -> bool:
        return self is TrackingMode.AUTO_MONO
