from sqlmodel import Session, select

from app.domain.interfaces.repositories import IDeviceTokenRepository
from app.infrastructure.persistence.device_token_model import DeviceTokenModel


class SQLAlchemyDeviceTokenRepository(IDeviceTokenRepository):
    def __init__(self, session: Session):
        self.session = session

    def upsert(self, user_id: int, token: str) -> DeviceTokenModel:
        row = self.session.exec(select(DeviceTokenModel).where(DeviceTokenModel.token == token)).first()
        if row:
            row.user_id = user_id
        else:
            row = DeviceTokenModel(user_id=user_id, token=token)
        self.session.add(row)
        self.session.commit()
        self.session.refresh(row)
        return row

    def list_tokens(self, user_id: int) -> list[str]:
        stmt = select(DeviceTokenModel.token).where(DeviceTokenModel.user_id == user_id)
        return list(self.session.exec(stmt).all())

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
