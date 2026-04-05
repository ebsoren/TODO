"""Jac Island World - Tile nodes, Path edges, hex board bootstrap."""

# ========================================
# Data Models
# ========================================
node Tile {
    has q: int;
    has r: int;
    has resources: list[str] = [];
    has is_ocean: bool = False;
}

edge Path {}

# ========================================
# LLM Board Generation
# ========================================
obj TilePlan {
    has q: int;
    has r: int;
    has resources: list[str] = [];
}

sem TilePlan = "A single hex tile at axial coords (q, r) carrying at most one resource.";
sem TilePlan.q = "Axial q coordinate (integer). Use values spread across -10..10 to make the board wide. Cover the entire range. Do not exceed the range.";
sem TilePlan.r = "Axial r coordinate (integer). Use values spread across -5..5. Cover the entire range. Do not exceed the range";
sem TilePlan.resources = "Either an empty list (bare tile) or a single-element list containing one of: 'wheat', 'wood', 'stone', 'honey', 'fish'.";

"""Generate a wide hex-island layout matching the user's theme.

Requirements:
- Output between 40 and 100 tiles total.
- Must include the origin (0,0) and all 6 neighbors at axial offsets
  (1,0), (-1,0), (0,1), (0,-1), (1,-1), (-1,1).
- The board must be WIDE: at least 12 tiles across in most rows
  (q should span roughly -8..8 or wider).
- Each of the 5 resource types (wheat, wood, stone, honey, fish) must appear
  somewhere on the board.
- Cluster same-resource tiles together in contiguous patches rather than
  scattering them, unless the theme suggests otherwise.
- Place 'fish' tiles along the outer edges of the map unless the theme
  says otherwise (e.g. a river theme can route fish inland).
- Match resource mix to the theme — e.g. 'fishing village' = heavy fish,
  'forest' = heavy wood, 'mountain pass' = heavy stone.
- Do not leave gaps between tiles.
  """
def generate_board(theme: str) -> list[TilePlan] by llm();

# ========================================
# Bootstrap Walker
# ========================================
walker:pub BootstrapBoard {
    """Create a 7-tile hex island (center + 6 ring).

    Idempotent: if tiles already exist attached to root, reports status and stops.
    """
    can build with Root entry {
        existing = [-->][?:Tile];
        if existing {
            report {"status": "already_bootstrapped", "tile_count": len(existing)};
            disengage;
        }

        layout: list[dict] = [
            {"q": 0, "r": 0, "resources": ["wheat"]},
            {"q": 1, "r": 0, "resources": ["wood"]},
            {"q": -1, "r": 0, "resources": ["stone"]},
            {"q": 0, "r": 1, "resources": ["honey"]},
            {"q": 0, "r": -1, "resources": ["fish"]},
            {"q": 1, "r": -1, "resources": ["wood"]},
            {"q": -1, "r": 1, "resources": ["stone"]}
        ];

        tiles: list[Tile] = [];
        for t in layout {
            new_tile = here ++> Tile(q=t["q"], r=t["r"], resources=t["resources"]);
            tiles.append(new_tile[0]);
        }

        # Connect adjacent tiles with bidirectional Path edges.
        # Hex adjacency: neighbors at axial offsets (1,0),(-1,0),(0,1),(0,-1),(1,-1),(-1,1)
        edge_pairs = 0;
        for i in range(len(tiles)) {
            for j in range(i + 1, len(tiles)) {
                a = tiles[i];
                b = tiles[j];
                dq = b.q - a.q;
                dr = b.r - a.r;
                if (dq, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (-1, 1)] {
                    a +>: Path() :+> b;
                    b +>: Path() :+> a;
                    edge_pairs += 1;
                }
            }
        }

        report {
            "status": "bootstrapped",
            "tile_count": len(tiles),
            "edge_pairs": edge_pairs
        };
    }
}

# ========================================
# LLM-Driven Board Generator
# ========================================
walker:pub GenerateBoard {
    """Wipe current tiles and regenerate the board from a theme description.

    Uses `by llm()` to map theme -> tile layout. Falls back to hardcoded
    7-tile template if the LLM returns something malformed.
    """
    has theme: str = "balanced island with one of each resource";

    can build with Root entry {
        # Wipe existing
        for old in [-->][?:Tile] {
            del old;
        }

        plan: list[TilePlan] = generate_board(self.theme);
        valid_resources = ["wheat", "wood", "stone", "honey", "fish"];
        fallback: bool = False;
        if not plan or len(plan) < 3 {
            fallback = True;
        }

        if fallback {
            plan = [
                TilePlan(q=0, r=0, resources=["wheat"]),
                TilePlan(q=1, r=0, resources=["wood"]),
                TilePlan(q=-1, r=0, resources=["stone"]),
                TilePlan(q=0, r=1, resources=["honey"]),
                TilePlan(q=0, r=-1, resources=["fish"]),
                TilePlan(q=1, r=-1, resources=["wood"]),
                TilePlan(q=-1, r=1, resources=["stone"])
            ];
        }

        tiles: list[Tile] = [];
        for p in plan {
            clean_res: list[str] = [
                r
                for r in p.resources
                if r in valid_resources
            ];
            # Enforce at-most-one-resource-per-tile invariant.
            if len(clean_res) > 1 {
                clean_res = [clean_res[0]];
            }
            new_tile = here ++> Tile(q=p.q, r=p.r, resources=clean_res);
            tiles.append(new_tile[0]);
        }

        # Wire up adjacency
        edge_pairs = 0;
        for i in range(len(tiles)) {
            for j in range(i + 1, len(tiles)) {
                a = tiles[i];
                b = tiles[j];
                dq = b.q - a.q;
                dr = b.r - a.r;
                if (dq, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (-1, 1)] {
                    a +>: Path() :+> b;
                    b +>: Path() :+> a;
                    edge_pairs += 1;
                }
            }
        }

        report {
            "status": "generated",
            "theme": self.theme,
            "tile_count": len(tiles),
            "edge_pairs": edge_pairs,
            "used_fallback": fallback
        };
    }
}

# ========================================
# Read Walker (for frontend polling)
# ========================================
walker:pub GetBoard {
    """Return all tiles with their resources and coords."""
    has tiles_out: list[dict] = [];

    can collect with Root entry {
        visit [-->];
    }

    can gather with Tile entry {
        self.tiles_out.append(
            {
                "q": here.q,
                "r": here.r,
                "resources": here.resources,
                "is_ocean": here.is_ocean
            }
        );
    }

    can finish with Root exit {
        report self.tiles_out;
    }
}
