import logging
import os

from azure.identity import DefaultAzureCredential, ManagedIdentityCredential

logger = logging.getLogger("contoso.support")


def configure_telemetry(app=None) -> bool:
    """Send request traces and logs to Application Insights when a connection string is configured.

    Ingestion authenticates with Entra ID because the Application Insights resource disables
    local (instrumentation-key) authentication.
    """
    connection_string = os.getenv("APPLICATIONINSIGHTS_CONNECTION_STRING")
    if not connection_string:
        return False

    from azure.monitor.opentelemetry import configure_azure_monitor
    from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor

    client_id = os.getenv("AZURE_CLIENT_ID")
    credential = ManagedIdentityCredential(client_id=client_id) if client_id else DefaultAzureCredential()
    configure_azure_monitor(
        connection_string=connection_string,
        credential=credential,
        logger_name=logger.name,
    )
    logger.setLevel(logging.INFO)
    if app is not None:
        FastAPIInstrumentor.instrument_app(app, excluded_urls="healthz,readyz")
    return True
