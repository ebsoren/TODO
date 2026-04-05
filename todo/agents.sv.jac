"""Jac Island Agents - Agent nodes, At edge, Think walker, Tick scheduler.

Architecture (OSP-idiomatic):
- Agent = node (persistent state only, no coords)
- At edge = Agent -> Tile (rewired on movement)
- Think = walker spawned fresh per-agent per-tick
- Tick = walker:pub scheduler polled by frontend every ~5s
"""

import from world { Tile, Path }

# ========================================
# Data Models
# ========================================
node Agent {
    has name: str;
    has personality: str;
    has kind: str;  # "worker" | "robber"
    has team_id: str = "";  # "" = unowned (legacy/NPC)
    has team_color: str = "#2e7d32";  # hex color for UI
    has instruction: str = "";
    has inventory: dict[str, int] = {};
    has memory: list[str] = [];
    has status: str = "idle";  # "working" | "idle" | "done"
}

edge At {}

# Axial hex offsets map to visual compass directions like so:
#   (+q → right, +r → down). Hex adjacency gives 6 directions; NW/SE
#   don't exist as single-step moves in this axial convention.
def direction_label(dq: int, dr: int) -> str {
    if dq == 1 and dr == 0 { return "E"; }
    if dq == -1 and dr == 0 { return "W"; }
    if dq == 0 and dr == 1 { return "S"; }
    if dq == 0 and dr == -1 { return "N"; }
    if dq == 1 and dr == -1 { return "NE"; }
    if dq == -1 and dr == 1 { return "SW"; }
    return "?";
}

# ========================================
# LLM Decision Type
# ========================================
obj Decision {
    has action: str;  # "collect" | "move" | "stay"
    has reason: str;  # one short first-person sentence in the agent's voice
    has target_index: int = 0;  # index into the neighbors list (if action == "move")
}

sem Decision = "A single decision an agent makes on its turn.";
sem Decision.action = "One of: 'collect' (pick up a resource from the CURRENT tile), 'move' (walk to a neighboring tile — set target_index), or 'stay' (do nothing this turn).";
sem Decision.target_index = "0-based index into the provided neighbors list. Each neighbor has a 'direction' field (N/S/E/W/NE/SW) — use it to satisfy instructions like 'move north'. Must be in range [0, len(neighbors) - 1]. Only used if action is 'move'.";
sem Decision.reason = "One short first-person sentence (max 12 words) explaining the choice, in the agent's voice and persona. Example: 'I see wood east, heading there.'";

"""Pick the next action for an agent on the island, given its state and surroundings."""
def decide_action(
    agent_name: str,
    personality: str,
    instruction: str,
    inventory: dict[str, int],
    current_q: int,
    current_r: int,
    current_tile_resources: list[str],
    neighbors: list[dict]
) -> Decision by llm();

# ========================================
# Think Walker (per-agent decision turn)
# ========================================
walker Think {
    """One decision turn for one agent. Traverses from root to the agent's
    current tile via the At edge, then decides via simple heuristic (LLM comes next).
    """
    has agent: Agent;

    can start with Root entry {
        ag = self.agent;
        current_tiles = [ag->:At:->];
        if current_tiles {
            visit current_tiles[0];
        }
    }

    can decide with Tile entry {
        # Build context for the LLM: current tile + adjacent tiles.
        # Include the index and a cardinal-direction label (N/S/E/W/NE/SW) so the
        # LLM can map user instructions like "move north" to a concrete index.
        neighbor_nodes = [here->:Path:->];
        neighbors_info: list[dict] = [];
        for (i, n) in enumerate(neighbor_nodes) {
            dq = n.q - here.q;
            dr = n.r - here.r;
            neighbors_info.append({
                "index": i,
                "direction": direction_label(dq, dr),
                "q": n.q, "r": n.r,
                "resources": n.resources
            });
        }

        instr = self.agent.instruction;
        if not instr {
            instr = "explore and gather any resources you can find";
        }

        # LLM-driven decision
        decision = decide_action(
            agent_name=self.agent.name,
            personality=self.agent.personality,
            instruction=instr,
            inventory=self.agent.inventory,
            current_q=here.q,
            current_r=here.r,
            current_tile_resources=here.resources,
            neighbors=neighbors_info
        );

        # Validate + apply
        if decision.action == "collect" and here.resources {
            resource = here.resources[0];
            self.agent.inventory[resource] = self.agent.inventory.get(resource, 0) + 1;
            here.resources = [
                r
                for r in here.resources
                if r != resource
            ];
            self.log_memory(f"{decision.reason} [collected {resource}]");
        } elif decision.action == "move" and neighbor_nodes {
            # Clamp into [0, len(neighbor_nodes)-1] — graph guarantees at least one neighbor.
            idx = decision.target_index;
            if idx < 0 {
                idx = 0;
            } elif idx >= len(neighbor_nodes) {
                idx = len(neighbor_nodes) - 1;
            }
            target = neighbor_nodes[idx];
            self.agent del --> here;
            self.agent +>: At() :+> target;
            self.log_memory(f"{decision.reason} [moved to ({target.q},{target.r})]");
        } else {
            # "stay" or anything unrecognized
            self.log_memory(f"{decision.reason} [stayed]");
        }

        # ===== Collision / Theft =====
        # Only robbers trigger theft (avoids double-processing each encounter).
        # After the action, find where this agent now is and check for workers sharing the tile.
        if self.agent.kind == "robber" {
            ag = self.agent;
            post_tiles: list[Tile] = [ag->:At:->];
            if post_tiles {
                post_tile = post_tiles[0];
                occupants: list[Agent] = [post_tile<-:At:<-];
                for other in occupants {
                    if other.name == self.agent.name {
                        continue;
                    }
                    if other.kind == "worker" {
                        self.steal_from(other);
                    }
                }
            }
        }
    }

    """Transfer one unit of the first available resource from victim to self.agent."""
    def steal_from(victim: Agent) -> None {
        stolen: str = "";
        for res in list(victim.inventory.keys()) {
            have: int = victim.inventory.get(res, 0);
            if have > 0 {
                victim.inventory[res] = have - 1;
                mine: int = self.agent.inventory.get(res, 0);
                self.agent.inventory[res] = mine + 1;
                stolen = res;
                break;
            }
        }
        if stolen {
            self.log_memory(f"stole {stolen} from {victim.name}!");
            note: str = f"ROBBED by {self.agent.name}, lost {stolen}";
            victim.memory = (victim.memory + [note])[-5:];
        }
    }

    def log_memory(note: str) -> None {
        self.agent.memory = (self.agent.memory + [note])[-5:];
    }
}

# ========================================
# Spawn / Control Walkers
# ========================================
walker:pub SpawnAgent {
    """Place a new agent at a specific tile."""
    has name: str;

    has personality: str;
    has kind: str = "worker";
    has team_id: str = "";
    has team_color: str = "#2e7d32";
    has start_q: int = 0;
    has start_r: int = 0;

    can create with Root entry {
        tiles = [-->][?:Tile];
        start_tile: Tile | None = None;
        for t in tiles {
            if t.q == self.start_q and t.r == self.start_r {
                start_tile = t;
            }
        }
        if start_tile is None {
            report {"error": f"no tile at ({self.start_q},{self.start_r})"};
            disengage;
        }

        new_agent = here ++> Agent(
            name=self.name,
            personality=self.personality,
            kind=self.kind,
            team_id=self.team_id,
            team_color=self.team_color
        );
        agent = new_agent[0];
        agent +>: At() :+> start_tile;

        report {
            "spawned": agent.name,
            "kind": agent.kind,
            "team_id": agent.team_id,
            "at": {"q": start_tile.q, "r": start_tile.r}
        };
    }
}

walker:pub IssueCommand {
    """Set an agent's current instruction. Next Tick picks it up.

    If team_id is provided and the target agent has a team_id, reject mismatches
    (you can't command another team's agents). Empty team_id on agent = NPC/legacy
    and commandable by anyone.
    """
    has agent_name: str;

    has instruction: str;
    has team_id: str = "";

    can find with Root entry {
        for agent in [-->][?:Agent] {
            if agent.name == self.agent_name {
                if agent.team_id and self.team_id and agent.team_id != self.team_id {
                    report {
                        "ok": False,
                        "error": f"agent {agent.name} belongs to team {agent.team_id}, not {self.team_id}"
                    };
                    disengage;
                }
                agent.instruction = self.instruction;
                agent.status = "working";
                report {
                    "ok": True,
                    "agent": agent.name,
                    "instruction": agent.instruction
                };
                disengage;
            }
        }
        report {"ok": False, "error": f"no agent named {self.agent_name}"};
    }
}

# ========================================
# Reset (dev convenience)
# ========================================
walker:pub ResetWorld {
    """Delete all Agents and Tiles. Use between test runs."""
    has deleted: dict[str, int] = {"agents": 0, "tiles": 0};

    can wipe with Root entry {
        for agent in [-->][?:Agent] {
            self.deleted["agents"] = self.deleted["agents"] + 1;
            del agent;
        }
        for tile in [-->][?:Tile] {
            self.deleted["tiles"] = self.deleted["tiles"] + 1;
            del tile;
        }
        report self.deleted;
    }
}

# ========================================
# Tick (scheduler)
# ========================================
walker:pub Tick {
    """Run one decision turn for every agent. Called by frontend every ~5s."""
    has turns: list[dict] = [];

    can fire with Root entry {
        agents_list: list[Agent] = [-->][?:Agent];

        # Phase 1: run all Think walkers (decisions, moves, thefts all fire here)
        for agent in agents_list {
            root() spawn Think(agent=agent);
        }

        # Phase 2: snapshot post-tick state (so theft effects on victim.memory are captured)
        for agent in agents_list {
            ag = agent;
            current_tiles = [ag->:At:->];
            pos = {"q": -99, "r": -99};
            if current_tiles {
                pos = {"q": current_tiles[0].q, "r": current_tiles[0].r};
            }
            self.turns.append(
                {
                    "name": agent.name,
                    "kind": agent.kind,
                    "team_id": agent.team_id,
                    "team_color": agent.team_color,
                    "at": pos,
                    "inventory": agent.inventory,
                    "memory": agent.memory,
                    "instruction": agent.instruction,
                    "status": agent.status
                }
            );
        }
        report self.turns;
    }
}

# ========================================
# Read walker (frontend polling)
# ========================================
walker:pub GetAgents {
    """Return all agents with positions and state."""
    has agents_out: list[dict] = [];

    can collect with Root entry {
        for agent in [-->][?:Agent] {
            ag = agent;
            current_tiles = [ag->:At:->];
            pos = {"q": -99, "r": -99};
            if current_tiles {
                pos = {"q": current_tiles[0].q, "r": current_tiles[0].r};
            }
            self.agents_out.append(
                {
                    "name": agent.name,
                    "personality": agent.personality,
                    "kind": agent.kind,
                    "team_id": agent.team_id,
                    "team_color": agent.team_color,
                    "at": pos,
                    "inventory": agent.inventory,
                    "memory": agent.memory,
                    "instruction": agent.instruction,
                    "status": agent.status
                }
            );
        }
        report self.agents_out;
    }
}
