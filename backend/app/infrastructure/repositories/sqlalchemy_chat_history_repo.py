from typing import Optional

from sqlalchemy import delete
from sqlmodel import select

from app.domain.entities import ChatMessage
from app.domain.interfaces.repositories import IChatHistoryRepository
from app.infrastructure.persistence.chat_message_model import ChatMessageModel
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.repositories._base import SQLAlchemyRepository


class SQLAlchemyChatHistoryRepository(SQLAlchemyRepository, IChatHistoryRepository):
    def add(self, message: ChatMessage) -> ChatMessage:
        return self._insert(message, ChatMessageModel)

    def page(self, user_id: int, limit: int, before_id: Optional[int] = None) -> list[ChatMessage]:
        query = select(ChatMessageModel).where(ChatMessageModel.user_id == user_id)
        if before_id is not None:
            query = query.where(ChatMessageModel.id < before_id)
        rows = self.session.exec(query.order_by(ChatMessageModel.id.desc()).limit(limit)).all()
        return [to_entity(r, ChatMessage) for r in reversed(rows)]

    def clear(self, user_id: int) -> None:
        self.session.execute(delete(ChatMessageModel).where(ChatMessageModel.user_id == user_id))
        self.session.flush()

    def trim(self, user_id: int, keep: int) -> None:
        cutoff = self.session.exec(
            select(ChatMessageModel.id).where(ChatMessageModel.user_id == user_id)
            .order_by(ChatMessageModel.id.desc()).offset(keep).limit(1)
        ).first()
        if cutoff is not None:
            self.session.execute(delete(ChatMessageModel).where(
                ChatMessageModel.user_id == user_id, ChatMessageModel.id <= cutoff))
            self.session.flush()
