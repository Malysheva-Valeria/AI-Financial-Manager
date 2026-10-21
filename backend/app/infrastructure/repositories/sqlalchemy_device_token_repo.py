from sqlmodel import Session, select

from app.domain.interfaces.repositories import IDeviceTokenRepository
from app.infrastructure.persistence.device_token_model import DeviceTokenModel


class SQLAlchemyDeviceTokenRepository(IDeviceTokenRepository):
    def __init__(self, session: Session):
        self.session = session

    def upsert(self, user_id: int, token: str, language: str = "uk") -> DeviceTokenModel:
        row = self.session.exec(select(DeviceTokenModel).where(DeviceTokenModel.token == token)).first()
        if row:
            row.user_id = user_id
            row.language = language
        else:
            row = DeviceTokenModel(user_id=user_id, token=token, language=language)
        self.session.add(row)
        self.session.commit()
        self.session.refresh(row)
        return row

    def list_tokens(self, user_id: int) -> list[str]:
        stmt = select(DeviceTokenModel.token).where(DeviceTokenModel.user_id == user_id)
        return list(self.session.exec(stmt).all())

    def language_for(self, user_id: int) -> str | None:
        stmt = (
            select(DeviceTokenModel.language)
            .where(DeviceTokenModel.user_id == user_id)
            .order_by(DeviceTokenModel.id.desc())
        )
        return self.session.exec(stmt).first()

    def delete(self, token: str, user_id: int | None = None) -> bool:
        stmt = select(DeviceTokenModel).where(DeviceTokenModel.token == token)
        if user_id is not None:
            stmt = stmt.where(DeviceTokenModel.user_id == user_id)
        row = self.session.exec(stmt).first()
        if not row:
            return False
        self.session.delete(row)
        self.session.commit()
        return True
