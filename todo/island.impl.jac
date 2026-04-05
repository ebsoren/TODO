"""Implementations for Jac Island client app.

Each handler spawns a server walker, reads the first report, and updates
component state. Tick is the big one: it blocks on LLM decisions server-side,
so the button sits disabled while the request is in flight.
"""

impl app.bootIfNeeded -> None {
    b = root spawn BootstrapBoard();
    booted = True;
    bres = b.reports[0] if b.reports else {};
    statusMsg = f"Board: {bres['status'] or 'unknown'}";
}

impl app.refresh -> None {
    g = root spawn GetBoard();
    tiles = g.reports[0] if g.reports else [];
    a = root spawn GetAgents();
    agents = a.reports[0] if a.reports else [];
}

impl app.handleTick -> None {
    statusMsg = "Ticking...";
    try {
        t = root spawn Tick();
        lastTick = t.reports[0] if t.reports else [];
        await refresh();
        statusMsg = f"Tick complete ({lastTick.length} agents moved)";
    } except Exception as e {
        statusMsg = "Tick failed: " + String(e.message or e);
        console.error("[Tick]", e);
    }
}

impl app.handleSpawn -> None {
    if not newAgentName.trim() {
        statusMsg = "Name required";
        return;
    }
    r = root spawn SpawnAgent(
        name=newAgentName,
        personality=newAgentPersonality,
        kind=newAgentKind,
        team_id=teamId,
        team_color=teamColor,
        start_q=newAgentQ,
        start_r=newAgentR
    );
    rep = r.reports[0] if r.reports else {};
    if rep["error"] {
        statusMsg = f"Spawn failed: {rep['error']}";
    } else {
        statusMsg = f"Spawned {rep['spawned'] or newAgentName}";
        newAgentName = "";
    }
    await refresh();
}

impl app.handleIssue -> None {
    if not cmdAgentName.trim() or not cmdText.trim() {
        statusMsg = "Agent name and instruction required";
        return;
    }
    r = root spawn IssueCommand(
        agent_name=cmdAgentName,
        instruction=cmdText,
        team_id=teamId
    );
    rep = r.reports[0] if r.reports else {};
    if rep["ok"] {
        statusMsg = f"Instruction sent to {cmdAgentName}";
        cmdText = "";
    } else {
        statusMsg = f"Failed: {rep['error'] or 'unknown'}";
    }
    await refresh();
}

impl app.handleLogin -> None {
    name = teamNameInput.trim();
    if not name {
        statusMsg = "Team name required";
        return;
    }
    teamId = name;
    teamColor = teamColorInput;
    localStorage.setItem("jacIslandTeamId", name);
    localStorage.setItem("jacIslandTeamColor", teamColorInput);
    statusMsg = "";
}

impl app.handleLogout -> None {
    teamId = "";
    teamColor = "#2e7d32";
    localStorage.removeItem("jacIslandTeamId");
    localStorage.removeItem("jacIslandTeamColor");
}

impl app.handleReset -> None {
    r = root spawn ResetWorld();
    await bootIfNeeded();
    await refresh();
    statusMsg = "World reset";
}

impl app.handleAutoTick -> None {
    i = 0;
    try {
        while i < 500 {
            statusMsg = f"Auto-tick {i + 1} / 5...";
            t = root spawn Tick();
            lastTick = t.reports[0] if t.reports else [];
            await refresh();
            i = i + 1;
        }
        statusMsg = f"Auto-tick complete ({lastTick.length} agents)";
    } except Exception as e {
        statusMsg = f"Auto-tick failed at {i + 1}/5: " + String(e.message or e);
        console.error("[AutoTick]", e);
    }
}

impl app.handleGenerate -> None {
    if not boardTheme.trim() {
        statusMsg = "Theme required";
        return;
    }
    statusMsg = "Generating board...";
    try {
        r = root spawn GenerateBoard(theme=boardTheme);
        rep = r.reports[0] if r.reports else {};
        if rep["used_fallback"] {
            statusMsg = "LLM output invalid, used fallback board";
        } else {
            statusMsg = f"Board generated: {rep['tile_count']} tiles";
        }
        await refresh();
    } except Exception as e {
        statusMsg = "Generate failed: " + String(e.message or e);
        console.error("[Generate]", e);
    }
}
