import abc

class INotificationService(abc.ABC):
    """Push notification port."""

    @abc.abstractmethod
    def send_push_notification(self, user_id: str, title: str, body: str) -> None:
        """Send a push notification to the user."""
        raise NotImplementedError
