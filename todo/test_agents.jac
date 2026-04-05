"""Test driver for Agent + Think + Tick. Run with: jac run test_agents.jac"""

import from world { BootstrapBoard, GetBoard, Tile, Path }
import from agents { SpawnAgent, IssueCommand, Tick, GetAgents, ResetWorld, Agent, At }

def print_agents(label: str, agent_reports: list) -> None {
    print(f"\n=== {label} ===");
    for a in agent_reports {
        pos = a["at"];
        print(f"  {a['name']} ({a['kind']}) @ ({pos['q']},{pos['r']})  inv={a['inventory']}  status={a['status']}");
        if a.get("memory") {
            for m in a["memory"] {
                print(f"    · {m}");
            }
        }
    }
}

with entry {
    print("=== Reset ===");
    r = root() spawn ResetWorld();
    print(r.reports);

    print("\n=== Bootstrap board ===");
    b = root() spawn BootstrapBoard();
    print(b.reports);

    print("\n=== Spawn Grok @ (0,0) ===");
    s = root() spawn SpawnAgent(
        name="Grok",
        personality="cautious gatherer",
        kind="worker",
        start_q=0,
        start_r=0
    );
    print(s.reports);

    # Initial state
    g0 = root() spawn GetAgents();
    print_agents("Tick 0 (initial)", g0.reports[0]);

    # Run 3 ticks
    for i in range(3) {
        t = root() spawn Tick();
        print_agents(f"After Tick {i+1}", t.reports[0]);
    }
}
