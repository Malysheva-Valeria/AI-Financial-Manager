import abc


class IEmailSender(abc.ABC):
    """Outgoing transactional email."""

    @abc.abstractmethod
    def send(self, to: str, subject: str, body: str) -> None:
        """Raises on delivery failure."""
        raise NotImplementedError
