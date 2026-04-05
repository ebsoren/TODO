"""Jac Island - Entry Point.

Agentic strategy demo: agents live on a hex graph, decide via LLM each tick,
collide with consequences. Built for JacHacks 2026.
"""

sv import from world { Tile, Path, BootstrapBoard, GetBoard, GenerateBoard }
sv import from agents { Agent, At, SpawnAgent, IssueCommand, Tick, GetAgents, ResetWorld }

cl {
    import from .island { app as IslandApp }

    def:pub app -> any {
        return
            <IslandApp />;
    }
}
