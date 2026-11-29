"""Architecture diagram for the SC-500 lab.

Generates docs/architecture/architecture-generated.png, an auto-layout alternative to the hand-drawn\ndemoguide/images/architecture.png (requires Graphviz and `pip install diagrams`):
    python docs/architecture/architecture.py
"""

from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.azure.aimachinelearning import AzureOpenai
from diagrams.azure.compute import VirtualMachine
from diagrams.azure.databases import SQLDatabase
from diagrams.azure.general import Usericon
from diagrams.azure.identity import AzureActiveDirectory, ManagedIdentities
from diagrams.azure.integration import APIManagement
from diagrams.azure.monitor import ApplicationInsights, LogAnalyticsWorkspaces
from diagrams.azure.network import DNSPrivateZones, PrivateEndpoint
from diagrams.azure.networking import Bastions, Nat, NetworkSecurityGroups
from diagrams.azure.security import KeyVaults, Sentinel
from diagrams.azure.storage import StorageAccounts
from diagrams.azure.web import AppServices

OUTPUT = Path(__file__).resolve().parent / "architecture-generated"

graph_attr = {"fontsize": "20", "pad": "0.4", "nodesep": "0.6", "ranksep": "0.9", "splines": "spline"}
cluster_attr = {"fontsize": "14", "margin": "16"}

with Diagram(
    "SC-500 cloud and AI security lab",
    filename=str(OUTPUT),
    outformat="png",
    show=False,
    direction="LR",
    graph_attr=graph_attr,
):
    presenter = Usericon("Presenter")
    entra = AzureActiveDirectory("Entra ID\nsign-in app + gateway API\n(created by azd hooks)")

    with Cluster("Resource group rg-<env>", graph_attr=cluster_attr):
        with Cluster("Virtual network 10.222.0.0/16", graph_attr=cluster_attr):
            with Cluster("app subnet (VNet integration)", graph_attr=cluster_attr):
                app = AppServices("Contoso Support Copilot\nApp Service + Entra sign-in")
                app_id = ManagedIdentities("App managed identity\n(Gateway.Invoke)")

            with Cluster("apim subnet + NSG", graph_attr=cluster_attr):
                apim = APIManagement("API Management\ninternal AI gateway")

            with Cluster("private-endpoints subnet", graph_attr=cluster_attr):
                pe = PrivateEndpoint("Private endpoints")
                dns = DNSPrivateZones("Private DNS zones")

            with Cluster("vm subnet + NSG", graph_attr=cluster_attr):
                vm = VirtualMachine("Analyst VM\n(powerless identity)")
                nsg = NetworkSecurityGroups("NSG")

            bastion = Bastions("Azure Bastion")
            nat = Nat("NAT Gateway\nexplicit egress")

        with Cluster("PaaS services (public network access disabled)", graph_attr=cluster_attr):
            ai = AzureOpenai("Azure OpenAI\ngpt-4.1-mini\nDataZoneStandard")
            vault = KeyVaults("Key Vault\ncanary secret")
            storage = StorageAccounts("Storage\nno shared keys")
            sql = SQLDatabase("Azure SQL\nEntra-only, audited")

        with Cluster("Monitoring", graph_attr=cluster_attr):
            logs = LogAnalyticsWorkspaces("Log Analytics")
            sentinel = Sentinel("Microsoft Sentinel\nanalytic rules")
            insights = ApplicationInsights("Application Insights")

    presenter >> Edge(label="HTTPS + sign-in", color="darkgreen") >> app
    presenter >> Edge(label="SSH via browser", color="darkgreen") >> bastion >> vm
    app - Edge(style="dotted") - entra
    app - app_id
    app_id >> Edge(label="token for gateway API", color="royalblue") >> apim
    apim >> Edge(label="APIM managed identity", color="royalblue") >> pe
    pe >> ai
    pe >> vault
    pe >> storage
    pe >> sql
    pe - Edge(style="dotted") - dns
    vm >> Edge(label="private DNS", color="gray") >> pe
    vm - Edge(style="dotted") - nsg
    vm >> Edge(color="gray") >> nat
    app >> Edge(color="gray") >> nat
    for source in (vault, storage, sql, ai, apim):
        source >> Edge(style="dashed", color="darkorange") >> logs
    app >> Edge(style="dashed", color="darkorange", label="OpenTelemetry") >> insights
    logs - sentinel
