"""byllm smoke test - verify Haiku 4.5 is reachable via by llm."""

def describe_island(name: str) -> str by llm;

with entry {
    result = describe_island("Jac Island");
    print(result);
}
