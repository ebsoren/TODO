"""Test Robber collision + theft."""

import from world { BootstrapBoard, Tile, Path }
import from agents { SpawnAgent, IssueCommand, Tick, GetAgents, ResetWorld, Agent, At }

def print_agents(label: str, agents: list) -> None {
    print(f"\n=== {label} ===");
    for a in agents {
        pos = a["at"];
        print(f"  {a['name']:12} ({a['kind']:6}) @ ({pos['q']:2},{pos['r']:2})  inv={a['inventory']}");
        if a.get("memory") and a["memory"] {
            print(f"    latest: {a['memory'][-1]}");
        }
    }
}

with entry {
    root() spawn ResetWorld();
    root() spawn BootstrapBoard();

    # Spawn worker at center, let him collect wheat
    root() spawn SpawnAgent(
        name="Grok",
        personality="cautious gatherer",
        kind="worker",
        start_q=0,
        start_r=0
    );
    root() spawn IssueCommand(
        agent_name="Grok",
        instruction="stay put and gather resources from this tile"
    );

    # Run 1 tick to let Grok grab wheat
    print("\n--- Phase 1: Grok collects ---");
    t = root() spawn Tick();
    print_agents("After Tick 1", t.reports[0]);

    # Now spawn Robber at same tile
    print("\n--- Phase 2: Sneaky Pete arrives at (0,0) ---");
    root() spawn SpawnAgent(
        name="Sneaky Pete",
        personality="opportunistic thief",
        kind="robber",
        start_q=0,
        start_r=0
    );
    root() spawn IssueCommand(
        agent_name="Sneaky Pete",
        instruction="stay here and steal from any worker on this tile"
    );

    g = root() spawn GetAgents();
    print_agents("Before collision tick", g.reports[0]);

    # Run the tick. Pete should steal from Grok.
    print("\n--- Phase 3: Tick with both present ---");
    t2 = root() spawn Tick();
    print_agents("After collision tick", t2.reports[0]);
}
