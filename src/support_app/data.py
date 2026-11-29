from .models import SupportCase


CASES: list[SupportCase] = [
    SupportCase(
        id="SC-1001",
        title="Conditional Access policy blocks payroll app",
        description="A fictional finance user is blocked after a device compliance change.",
        severity="High",
        status="Investigating",
    ),
    SupportCase(
        id="SC-1002",
        title="MFA registration prompt repeats",
        description="A fictional employee sees the registration prompt on every sign-in.",
        severity="Medium",
        status="New",
    ),
    SupportCase(
        id="SC-1003",
        title="Guest access review is overdue",
        description="A fictional project guest needs an access review before the deadline.",
        severity="Low",
        status="Pending review",
    ),
]


def get_case(case_id: str) -> SupportCase | None:
    return next((case for case in CASES if case.id == case_id), None)
