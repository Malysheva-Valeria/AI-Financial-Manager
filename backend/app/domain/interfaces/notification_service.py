import abc

class INotificationService(abc.ABC):
    """
    Notification Service Interface for sending push notifications.
    """

    @abc.abstractmethod
    def send_push_notification(self, user_id: str, title: str, body: str) -> None:
        """Send a push notification to the user."""
        raise NotImplementedError
