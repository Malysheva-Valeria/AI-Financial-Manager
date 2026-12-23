"""Email delivery: SMTP when configured, otherwise the message is only logged (local development)."""
import smtplib
from email.message import EmailMessage

import structlog

from app.domain.interfaces.email_sender import IEmailSender

logger = structlog.get_logger()


class SmtpEmailSender(IEmailSender):
    def __init__(self, host: str, port: int, username: str | None, password: str | None, sender: str,
                 timeout: float = 15.0):
        self.host, self.port, self.username, self.password = host, port, username, password
        self.sender, self.timeout = sender, timeout

    def send(self, to: str, subject: str, body: str) -> None:
        message = EmailMessage()
        message["From"], message["To"], message["Subject"] = self.sender, to, subject
        message.set_content(body)
        if self.port == 465:
            server = smtplib.SMTP_SSL(self.host, self.port, timeout=self.timeout)
        else:
            server = smtplib.SMTP(self.host, self.port, timeout=self.timeout)
        with server:
            if self.port != 465:
                server.starttls()
            if self.username:
                server.login(self.username, self.password or "")
            server.send_message(message)


class LogEmailSender(IEmailSender):
    """No SMTP configured. With show_body the text (and any code in it) goes to the log: development only."""

    def __init__(self, show_body: bool):
        self.show_body = show_body

    def send(self, to: str, subject: str, body: str) -> None:
        if self.show_body:
            logger.warning("email_not_sent_logged_instead", to=to, subject=subject, body=body)
        else:
            logger.error("email_not_sent_smtp_not_configured", subject=subject)
