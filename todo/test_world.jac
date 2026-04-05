"""Manual test driver for world bootstrap. Run with: jac run test_world.jac"""

import from world { BootstrapBoard, GetBoard, Tile, Path }

with entry {
    # Bootstrap
    print("=== Bootstrapping board ===");
    result = root spawn BootstrapBoard();
    print(result.reports);

    # Fetch and display
    print("\n=== Tiles ===");
    board = root spawn GetBoard();
    for tile in board.reports[0] {
        print(f"  ({tile['q']:2}, {tile['r']:2}) -> {tile['resources']}");
    }

    # Verify adjacency: center (0,0) should have 6 neighbors
    print("\n=== Adjacency check ===");
    all_tiles = [root -->][?:Tile];
    center_tiles = [t for t in all_tiles if t.q == 0 and t.r == 0];
    if center_tiles {
        center = center_tiles[0];
        neighbors = [center ->:Path:->];
        print(f"  Center (0,0) has {len(neighbors)} neighbors via Path edges");
        for n in neighbors {
            print(f"    -> ({n.q}, {n.r}): {n.resources}");
        }
    }

    # Run again to verify idempotent behavior
    print("\n=== Second bootstrap (should be idempotent) ===");
    result2 = root spawn BootstrapBoard();
    print(result2.reports);
}
