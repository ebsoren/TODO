"""Test instruction overrides: does IssueCommand actually steer the agent?"""

import from world { BootstrapBoard, Tile, Path }
import from agents { SpawnAgent, IssueCommand, Tick, GetAgents, ResetWorld, Agent, At }

def print_agents(label: str, agents: list) -> None {
    print(f"\n=== {label} ===");
    for a in agents {
        pos = a["at"];
        print(f"  {a['name']} @ ({pos['q']},{pos['r']})  inv={a['inventory']}  instr=\"{a['instruction']}\"");
        if a.get("memory") and a["memory"] {
            print(f"    latest: {a['memory'][-1]}");
        }
    }
}

with entry {
    root() spawn ResetWorld();
    root() spawn BootstrapBoard();

    # Spawn at center. Stone is at (-1, 0) and (-1, 1). Wood is at (1, 0).
    root() spawn SpawnAgent(
        name="Grok",
        personality="cautious but determined gatherer",
        kind="worker",
        start_q=0,
        start_r=0
    );

    # Issue specific instruction: find stone
    print("=== Instruction: 'find me stone' ===");
    root() spawn IssueCommand(
        agent_name="Grok",
        instruction="find me stone as quickly as possible"
    );

    # 2 ticks to see if Grok heads toward stone
    for i in range(2) {
        t = root() spawn Tick();
        print_agents(f"After Tick {i+1}", t.reports[0]);
    }

    # Override mid-run: now find fish (at (0, -1))
    print("\n=== Override: 'forget stone, get fish' ===");
    root() spawn IssueCommand(
        agent_name="Grok",
        instruction="forget stone, head straight for fish instead"
    );

    for i in range(2) {
        t = root() spawn Tick();
        print_agents(f"After Tick {i+3}", t.reports[0]);
    }
}
