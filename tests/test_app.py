from types import SimpleNamespace

import pytest
import httpx
from fastapi.testclient import TestClient
from openai import AzureOpenAI

from support_app.ai import ModelResponseError, answer
from support_app.app import app


client = TestClient(app)


def test_health_and_cases():
    assert client.get("/healthz").json() == {"status": "ok"}
    response = client.get("/api/cases")
    assert response.status_code == 200
    assert response.json()[0]["id"] == "SC-1001"


def test_assist_explains_missing_model_configuration(monkeypatch):
    monkeypatch.delenv("AZURE_OPENAI_ENDPOINT", raising=False)
    monkeypatch.delenv("AZURE_OPENAI_DEPLOYMENT", raising=False)
    response = client.post("/api/assist", json={"question": "What should I check first?"})
    assert response.status_code == 503
    assert "AZURE_OPENAI_ENDPOINT" in response.json()["detail"]


def test_unknown_case_is_not_silently_ignored():
    response = client.post("/api/assist", json={"question": "What happened?", "case_id": "missing"})
    assert response.status_code == 404


def test_empty_model_response_is_an_error(monkeypatch):
    def empty_response(question, context):
        raise ModelResponseError("The model returned no response.")

    monkeypatch.setattr("support_app.app.answer", empty_response)
    response = client.post("/api/assist", json={"question": "What happened?"})
    assert response.status_code == 502
    assert response.json()["detail"] == "The model returned no response."


@pytest.mark.parametrize("choices", [[], [SimpleNamespace(message=SimpleNamespace(content=None))]])
def test_model_rejects_empty_response(monkeypatch, choices):
    monkeypatch.setenv("AZURE_OPENAI_ENDPOINT", "https://example.openai.azure.com")
    monkeypatch.setenv("AZURE_OPENAI_DEPLOYMENT", "test")
    monkeypatch.setattr("support_app.ai.DefaultAzureCredential", lambda: None)
    monkeypatch.setattr("support_app.ai.get_bearer_token_provider", lambda *_: lambda: "token")
    client_stub = SimpleNamespace(
        chat=SimpleNamespace(completions=SimpleNamespace(create=lambda **_: SimpleNamespace(choices=choices)))
    )
    monkeypatch.setattr("support_app.ai.AzureOpenAI", lambda **_: client_stub)

    with pytest.raises(ModelResponseError, match="no response"):
        answer("Question")


@pytest.mark.parametrize(
    ("configured_scope", "expected_scope"),
    [(None, "https://cognitiveservices.azure.com/.default"), ("api://gateway/.default", "api://gateway/.default")],
)
def test_model_uses_configured_token_audience(monkeypatch, configured_scope, expected_scope):
    monkeypatch.setenv("AZURE_OPENAI_ENDPOINT", "https://example.test")
    monkeypatch.setenv("AZURE_OPENAI_DEPLOYMENT", "test")
    if configured_scope is None:
        monkeypatch.delenv("AZURE_OPENAI_TOKEN_SCOPE", raising=False)
    else:
        monkeypatch.setenv("AZURE_OPENAI_TOKEN_SCOPE", configured_scope)
    scopes = []
    monkeypatch.setattr("support_app.ai.DefaultAzureCredential", lambda: None)
    monkeypatch.setattr("support_app.ai.get_bearer_token_provider", lambda _, scope: scopes.append(scope))
    client_stub = SimpleNamespace(
        chat=SimpleNamespace(
            completions=SimpleNamespace(
                create=lambda **_: SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content="answer"))])
            )
        )
    )
    monkeypatch.setattr("support_app.ai.AzureOpenAI", lambda **_: client_stub)

    assert answer("Question") == "answer"
    assert scopes == [expected_scope]


def test_gateway_rejection_reports_status_only(monkeypatch):
    monkeypatch.setenv("AZURE_OPENAI_ENDPOINT", "https://gateway.example")
    monkeypatch.setenv("AZURE_OPENAI_DEPLOYMENT", "support-assistant")
    monkeypatch.setattr("support_app.ai.DefaultAzureCredential", lambda: None)
    monkeypatch.setattr("support_app.ai.get_bearer_token_provider", lambda *_: lambda: "wrong-audience-token")
    transport = httpx.MockTransport(lambda request: httpx.Response(401, json={"message": "Invalid audience secret-detail"}))
    monkeypatch.setattr(
        "support_app.ai.AzureOpenAI",
        lambda **kwargs: AzureOpenAI(http_client=httpx.Client(transport=transport), max_retries=0, **kwargs),
    )

    response = client.post("/api/assist", json={"question": "What should I check first?"})

    assert response.status_code == 502
    assert response.json()["detail"] == "The AI gateway rejected the request (HTTP 401)."


def test_telemetry_uses_managed_identity_when_configured(monkeypatch):
    from support_app import telemetry

    calls = []
    monkeypatch.setattr("azure.monitor.opentelemetry.configure_azure_monitor", lambda **kwargs: calls.append(kwargs))
    monkeypatch.setattr(telemetry, "ManagedIdentityCredential", lambda client_id: ("mi", client_id))

    monkeypatch.delenv("APPLICATIONINSIGHTS_CONNECTION_STRING", raising=False)
    assert telemetry.configure_telemetry() is False
    assert calls == []

    monkeypatch.setenv("APPLICATIONINSIGHTS_CONNECTION_STRING", "InstrumentationKey=00000000-0000-0000-0000-000000000000")
    monkeypatch.setenv("AZURE_CLIENT_ID", "app-identity-client-id")
    assert telemetry.configure_telemetry() is True
    assert calls[0]["credential"] == ("mi", "app-identity-client-id")
    assert calls[0]["connection_string"].startswith("InstrumentationKey=")


def test_gateway_request_uses_openai_chat_route(monkeypatch):
    monkeypatch.setenv("AZURE_OPENAI_ENDPOINT", "https://gateway.example")
    monkeypatch.setenv("AZURE_OPENAI_DEPLOYMENT", "support-assistant")
    monkeypatch.setenv("AZURE_OPENAI_API_VERSION", "2024-10-21")
    monkeypatch.setenv("AZURE_OPENAI_TOKEN_SCOPE", "api://gateway/.default")
    monkeypatch.setattr("support_app.ai.DefaultAzureCredential", lambda: None)
    monkeypatch.setattr("support_app.ai.get_bearer_token_provider", lambda *_: lambda: "gateway-token")
    requests = []

    def handle(request):
        requests.append(request)
        return httpx.Response(200, json={"choices": [{"message": {"role": "assistant", "content": "answer"}}]})

    transport = httpx.MockTransport(handle)
    monkeypatch.setattr(
        "support_app.ai.AzureOpenAI",
        lambda **kwargs: AzureOpenAI(http_client=httpx.Client(transport=transport), **kwargs),
    )

    assert answer("Question") == "answer"
    assert len(requests) == 1
    assert requests[0].method == "POST"
    assert requests[0].url.path == "/openai/deployments/support-assistant/chat/completions"
    assert requests[0].url.params["api-version"] == "2024-10-21"
    assert requests[0].headers["authorization"] == "Bearer gateway-token"
