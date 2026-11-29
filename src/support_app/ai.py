import os

from azure.identity import DefaultAzureCredential, get_bearer_token_provider
from openai import APIConnectionError, APIStatusError, AzureOpenAI


class ModelConfigurationError(RuntimeError):
    """Raised when the optional Azure model integration is not configured."""


class ModelResponseError(RuntimeError):
    """Raised when the model does not return an answer."""


def configured() -> bool:
    return bool(os.getenv("AZURE_OPENAI_ENDPOINT") and os.getenv("AZURE_OPENAI_DEPLOYMENT"))


def answer(question: str, context: str = "") -> str:
    endpoint = os.getenv("AZURE_OPENAI_ENDPOINT")
    deployment = os.getenv("AZURE_OPENAI_DEPLOYMENT")
    if not endpoint or not deployment:
        raise ModelConfigurationError(
            "Set AZURE_OPENAI_ENDPOINT and AZURE_OPENAI_DEPLOYMENT to enable AI assistance."
        )

    token_provider = get_bearer_token_provider(
        DefaultAzureCredential(),
        os.getenv("AZURE_OPENAI_TOKEN_SCOPE", "https://cognitiveservices.azure.com/.default"),
    )
    client = AzureOpenAI(
        azure_endpoint=endpoint,
        api_version=os.getenv("AZURE_OPENAI_API_VERSION", "2024-10-21"),
        azure_ad_token_provider=token_provider,
    )
    try:
        response = client.chat.completions.create(
            model=deployment,
            temperature=0.2,
            messages=[
                {
                    "role": "system",
                    "content": (
                        "You are a cautious support assistant for an instructor-led SC-500 demo. "
                        "Use only the supplied fictional case context. Never claim to change tenant "
                        "settings or perform administrative actions."
                    ),
                },
                {"role": "user", "content": f"Case context:\n{context}\n\nQuestion: {question}"},
            ],
        )
    except APIStatusError as exc:
        # Status only: upstream bodies can contain token or policy details.
        raise ModelResponseError(f"The AI gateway rejected the request (HTTP {exc.status_code}).") from exc
    except APIConnectionError as exc:
        raise ModelResponseError("The AI gateway could not be reached.") from exc
    if not response.choices or not response.choices[0].message.content:
        raise ModelResponseError("The model returned no response.")
    return response.choices[0].message.content
