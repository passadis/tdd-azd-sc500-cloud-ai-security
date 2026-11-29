from pydantic import BaseModel, Field


class SupportCase(BaseModel):
    id: str
    title: str
    description: str
    severity: str
    status: str


class AssistanceRequest(BaseModel):
    question: str = Field(min_length=3, max_length=2000)
    case_id: str | None = None
