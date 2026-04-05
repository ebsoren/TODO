"""Jac Island - Client UI.

Renders the island board (tiles + agents) and control panel. All game state
lives server-side; this component is read-mostly + a few imperative walker
calls for spawn/command/tick.
"""

sv import from agents { SpawnAgent, IssueCommand, Tick, GetAgents, ResetWorld }
sv import from world { BootstrapBoard, GetBoard, GenerateBoard }

def:pub app -> any {
    has tiles: list = [],
        agents: list = [],
        lastTick: list = [],
        booted: bool = False,
        statusMsg: str = "",
        teamId: str = "",
        teamColor: str = "#2e7d32",
        teamNameInput: str = "Explorers",
        teamColorInput: str = "#c62828",
        newAgentName: str = "Grok",
        newAgentPersonality: str = "cautious gatherer",
        newAgentKind: str = "worker",
        newAgentQ: int = 0,
        newAgentR: int = 0,
        cmdAgentName: str = "Grok",
        cmdText: str = "",
        boardTheme: str = "rugged volcanic island with geothermal honey";

    async def bootIfNeeded -> None;
    async def refresh -> None;
    async def handleTick -> None;
    async def handleSpawn -> None;
    async def handleIssue -> None;
    async def handleReset -> None;
    async def handleGenerate -> None;
    async def handleAutoTick -> None;
    def handleLogin -> None;
    def handleLogout -> None;

    async can with entry {
        if not booted {
            tid = localStorage.getItem("jacIslandTeamId") or "";
            tcolor = localStorage.getItem("jacIslandTeamColor") or "#2e7d32";
            teamId = tid;
            teamColor = tcolor;
            await bootIfNeeded();
            await refresh();
        }
    }

    # Board geometry: axial hex layout, tiles drawn as circles
    tileSpacing = 90;
    cx = 400;
    cy = 400;

    # Login gate: if no team picked yet, show the login screen.
    if not teamId {
        swatches = ["#c62828", "#1565c0", "#2e7d32", "#6a1b9a", "#ef6c00"];
        return
            <div style={{
                "fontFamily": "system-ui, -apple-system, sans-serif",
                "maxWidth": "480px",
                "margin": "4rem auto",
                "padding": "2rem",
                "background": "#f5f5f0",
                "borderRadius": "16px",
                "border": "1px solid #ddd",
                "color": "#1a1a2e"
            }}>
                <h1 style={{"margin": "0 0 0.5rem 0"}}>Jac Island</h1>
                <p style={{"color": "#666", "marginTop": "0", "marginBottom": "1.5rem"}}>
                    Claim a team to enter. Your agents are yours to command. Steal from rival teams.
                </p>
                <label style={{"display": "block", "fontSize": "0.85rem", "color": "#444", "marginBottom": "0.25rem", "fontWeight": "600"}}>
                    Team name
                </label>
                <input
                    placeholder="e.g. Red Foxes"
                    value={teamNameInput}
                    onChange={lambda e: ChangeEvent { teamNameInput = e.target.value; }}
                    style={{"width": "100%", "padding": "0.6rem", "border": "1px solid #ddd", "borderRadius": "6px", "fontSize": "1rem", "boxSizing": "border-box", "marginBottom": "1rem"}}
                />
                <label style={{"display": "block", "fontSize": "0.85rem", "color": "#444", "marginBottom": "0.25rem", "fontWeight": "600"}}>
                    Team color
                </label>
                <div style={{"display": "flex", "gap": "0.5rem", "marginBottom": "1.5rem"}}>
                    {[<div
                        key={c}
                        onClick={lambda -> None { teamColorInput = c; }}
                        style={{
                            "width": "44px",
                            "height": "44px",
                            "borderRadius": "50%",
                            "background": c,
                            "cursor": "pointer",
                            "border": ("4px solid #1a1a2e" if c == teamColorInput else "4px solid transparent"),
                            "boxSizing": "border-box"
                        }}
                    /> for c in swatches]}
                </div>
                <button
                    onClick={lambda -> None { handleLogin(); }}
                    style={{
                        "width": "100%",
                        "padding": "0.75rem",
                        "fontSize": "1rem",
                        "fontWeight": "600",
                        "background": teamColorInput,
                        "color": "white",
                        "border": "none",
                        "borderRadius": "8px",
                        "cursor": "pointer"
                    }}
                >
                    Enter Island
                </button>
                {(<p style={{"color": "#c62828", "fontSize": "0.85rem", "marginTop": "0.75rem"}}>{statusMsg}</p>) if statusMsg else None}
            </div>;
    }

    # Compute team totals for scoreboard + win check
    team_totals = team_totals_by_team(agents);
    winner = find_winner(team_totals);

    # Ownership check for Issue-command form: is the selected target owned by a rival?
    is_rival_target: bool = False;
    ai: int = 0;
    while ai < len(agents) {
        candidate = agents[ai];
        if candidate["name"] == cmdAgentName {
            cand_team = candidate["team_id"] or "";
            if cand_team and cand_team != teamId {
                is_rival_target = True;
            }
        }
        ai = ai + 1;
    }

    return
        <div style={{
            "fontFamily": "system-ui, -apple-system, sans-serif",
            "maxWidth": "1100px",
            "margin": "1rem auto",
            "padding": "1rem",
            "color": "#1a1a2e"
        }}>
            <div style={{"display": "flex", "alignItems": "center", "gap": "0.75rem", "marginBottom": "0.5rem"}}>
                <h1 style={{"margin": "0"}}>Jac Island</h1>
                <span style={{
                    "background": teamColor,
                    "color": "white",
                    "padding": "0.25rem 0.7rem",
                    "borderRadius": "12px",
                    "fontSize": "0.8rem",
                    "fontWeight": "700",
                    "textTransform": "uppercase"
                }}>{teamId}</span>
                <button
                    onClick={lambda -> None { handleLogout(); }}
                    style={{
                        "marginLeft": "auto",
                        "padding": "0.35rem 0.75rem",
                        "fontSize": "0.8rem",
                        "background": "transparent",
                        "color": "#666",
                        "border": "1px solid #ddd",
                        "borderRadius": "6px",
                        "cursor": "pointer"
                    }}
                >
                    Logout
                </button>
            </div>
            <p style={{"color": "#666", "margin": "0 0 1rem 0"}}>
                Agents live on the graph. Tick advances every agent's turn. Instructions steer them.
            </p>
            {(<div style={{
                "padding": "0.8rem 1rem",
                "background": "#ffd54f",
                "border": "2px solid #f57f17",
                "borderRadius": "8px",
                "marginBottom": "1rem",
                "fontWeight": "700",
                "fontSize": "1.1rem",
                "textAlign": "center"
            }}>
                🏆 TEAM {winner.toUpperCase()} WINS — 3+ of every resource!
            </div>) if winner else None}
            <div style={{"display": "flex", "gap": "2rem", "alignItems": "flex-start"}}>

                <div style={{
                    "background": "#f5f5f0",
                    "borderRadius": "12px",
                    "padding": "0.5rem",
                    "border": "1px solid #ddd"
                }}>
                    <svg width="800" height="800" viewBox="0 0 800 800">
                        {[<TileView
                            key={f"t-{t['q']}-{t['r']}"}
                            q={t["q"]}
                            r={t["r"]}
                            resources={t["resources"]}
                            size={tileSpacing}
                            cx={cx}
                            cy={cy}
                        /> for t in tiles]}
                        {[<AgentDotView
                            key={f"a-{a['name']}"}
                            agent={a}
                            size={tileSpacing}
                            cx={cx}
                            cy={cy}
                        /> for a in agents]}
                    </svg>
                </div>

                <div style={{"flex": "1", "minWidth": "350px"}}>
                    <div style={{"marginBottom": "1rem"}}>
                        <button
                            onClick={lambda -> None { handleTick(); }}
                            style={{
                                "padding": "0.75rem 1.5rem",
                                "fontSize": "1rem",
                                "background": "#1a1a2e",
                                "color": "white",
                                "border": "none",
                                "borderRadius": "8px",
                                "cursor": "pointer",
                                "marginRight": "0.5rem"
                            }}
                        >
                            Tick
                        </button>
                        <button
                            onClick={lambda -> None { handleAutoTick(); }}
                            style={{
                                "padding": "0.75rem 1rem",
                                "fontSize": "0.9rem",
                                "background": "#4a148c",
                                "color": "white",
                                "border": "none",
                                "borderRadius": "8px",
                                "cursor": "pointer",
                                "marginRight": "0.5rem"
                            }}
                        >
                            Auto x5
                        </button>
                        <button
                            onClick={lambda -> None { handleReset(); }}
                            style={{
                                "padding": "0.75rem 1rem",
                                "fontSize": "0.9rem",
                                "background": "#f5f5f5",
                                "color": "#666",
                                "border": "1px solid #ddd",
                                "borderRadius": "8px",
                                "cursor": "pointer"
                            }}
                        >
                            Reset
                        </button>
                    </div>

                    <div style={{
                        "padding": "1rem",
                        "background": "#fafafa",
                        "borderRadius": "8px",
                        "border": "1px solid #eee",
                        "marginBottom": "1rem"
                    }}>
                        <h3 style={{"margin": "0 0 0.5rem 0", "fontSize": "0.9rem"}}>Generate board (LLM)</h3>
                        <input
                            placeholder="describe an island..."
                            value={boardTheme}
                            onChange={lambda e: ChangeEvent { boardTheme = e.target.value; }}
                            style={{"width": "100%", "padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px", "boxSizing": "border-box"}}
                        />
                        <button
                            onClick={lambda -> None { handleGenerate(); }}
                            style={{"marginTop": "0.5rem", "padding": "0.4rem 1rem", "background": "#9C27B0", "color": "white", "border": "none", "borderRadius": "4px", "cursor": "pointer"}}
                        >
                            Generate
                        </button>
                    </div>

                    <div style={{
                        "padding": "1rem",
                        "background": "#fafafa",
                        "borderRadius": "8px",
                        "border": "1px solid #eee",
                        "marginBottom": "1rem"
                    }}>
                        <h3 style={{"margin": "0 0 0.5rem 0", "fontSize": "0.9rem"}}>Spawn agent</h3>
                        <div style={{"display": "grid", "gridTemplateColumns": "1fr 1fr", "gap": "0.5rem"}}>
                            <input
                                placeholder="name"
                                value={newAgentName}
                                onChange={lambda e: ChangeEvent { newAgentName = e.target.value; }}
                                style={{"padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px"}}
                            />
                            <select
                                value={newAgentKind}
                                onChange={lambda e: ChangeEvent { newAgentKind = e.target.value; }}
                                style={{"padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px"}}
                            >
                                <option value="worker">worker</option>
                                <option value="robber">robber</option>
                            </select>
                        </div>
                        <input
                            placeholder="personality"
                            value={newAgentPersonality}
                            onChange={lambda e: ChangeEvent { newAgentPersonality = e.target.value; }}
                            style={{"width": "100%", "padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px", "marginTop": "0.5rem", "boxSizing": "border-box"}}
                        />
                        <div style={{"display": "flex", "gap": "0.5rem", "marginTop": "0.5rem", "alignItems": "center"}}>
                            <label style={{"fontSize": "0.85rem"}}>q:</label>
                            <input
                                type="number"
                                value={newAgentQ}
                                onChange={lambda e: ChangeEvent { newAgentQ = int(e.target.value); }}
                                style={{"width": "60px", "padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px"}}
                            />
                            <label style={{"fontSize": "0.85rem"}}>r:</label>
                            <input
                                type="number"
                                value={newAgentR}
                                onChange={lambda e: ChangeEvent { newAgentR = int(e.target.value); }}
                                style={{"width": "60px", "padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px"}}
                            />
                            <button
                                onClick={lambda -> None { handleSpawn(); }}
                                style={{"marginLeft": "auto", "padding": "0.4rem 1rem", "background": "#4CAF50", "color": "white", "border": "none", "borderRadius": "4px", "cursor": "pointer"}}
                            >
                                Spawn
                            </button>
                        </div>
                    </div>

                    <div style={{
                        "padding": "1rem",
                        "background": "#fafafa",
                        "borderRadius": "8px",
                        "border": "1px solid #eee",
                        "marginBottom": "1rem"
                    }}>
                        <h3 style={{"margin": "0 0 0.5rem 0", "fontSize": "0.9rem"}}>Issue instruction</h3>
                        <input
                            placeholder="agent name"
                            value={cmdAgentName}
                            onChange={lambda e: ChangeEvent { cmdAgentName = e.target.value; }}
                            style={{"width": "100%", "padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px", "marginBottom": "0.5rem", "boxSizing": "border-box"}}
                        />
                        <textarea
                            placeholder="what should they do?"
                            value={cmdText}
                            onChange={lambda e: ChangeEvent { cmdText = e.target.value; }}
                            rows={2}
                            style={{"width": "100%", "padding": "0.4rem", "border": "1px solid #ddd", "borderRadius": "4px", "fontFamily": "inherit", "boxSizing": "border-box"}}
                        />
                        <button
                            onClick={lambda -> None { handleIssue(); }}
                            disabled={is_rival_target}
                            style={{
                                "marginTop": "0.5rem",
                                "padding": "0.4rem 1rem",
                                "background": "#ccc" if is_rival_target else "#2196F3",
                                "color": "white",
                                "border": "none",
                                "borderRadius": "4px",
                                "cursor": "not-allowed" if is_rival_target else "pointer"
                            }}
                        >
                            Send
                        </button>
                        {(<div style={{"fontSize": "0.75rem", "color": "#c62828", "marginTop": "0.35rem"}}>
                            This agent belongs to another team — they won't listen to you.
                        </div>) if is_rival_target else None}
                    </div>

                    {(<p style={{"color": "#888", "fontSize": "0.85rem"}}>{statusMsg}</p>) if statusMsg else None}

                    <div style={{
                        "padding": "1rem",
                        "background": "#fafafa",
                        "borderRadius": "8px",
                        "border": "1px solid #eee",
                        "marginBottom": "1rem"
                    }}>
                        <h3 style={{"margin": "0 0 0.25rem 0", "fontSize": "0.9rem"}}>Teams</h3>
                        <TeamScoreboardView totals={team_totals} myTeamId={teamId} winner={winner} />
                    </div>

                    <div style={{
                        "padding": "1rem",
                        "background": "#fafafa",
                        "borderRadius": "8px",
                        "border": "1px solid #eee"
                    }}>
                        <h3 style={{"margin": "0 0 0.5rem 0", "fontSize": "0.9rem"}}>Agents</h3>
                        {(<p style={{"color": "#888", "fontSize": "0.85rem", "margin": "0"}}>None yet. Spawn one above.</p>) if not agents else None}
                        {[<AgentCardView key={a["name"]} agent={a} myTeamId={teamId} /> for a in agents]}
                    </div>
                </div>
            </div>
        </div>;
}

def:pub TileView(q: int, r: int, resources: list, size: int, cx: int, cy: int) -> any {
    # Triangular grid: (q, r) = (column, row). Parity (q+r)%2 flips orientation
    # so every triangle shares its three edges with three neighbors.
    # Up-triangle centroid sits 2h/3 below the row line; down-triangle at h/3.
    side = size * 1.0;                # triangle side length
    h = side * 0.8660254;             # triangle height = side * sqrt(3)/2
    pointing_up = (q + r) % 2 == 0;

    px = cx + (side * 0.5) * q;
    py_row = cy + h * r;
    py = py_row + (2.0 * h / 3.0) if pointing_up else py_row + (h / 3.0);

    # Vertices relative to centroid (px, py). Apex flips based on orientation.
    apex_dy = (-2.0 * h / 3.0) if pointing_up else (2.0 * h / 3.0);
    base_dy = (h / 3.0) if pointing_up else (-h / 3.0);
    x1 = px;
    y1 = py + apex_dy;
    x2 = px + side * 0.5;
    y2 = py + base_dy;
    x3 = px - side * 0.5;
    y3 = py + base_dy;
    points = f"{x1},{y1} {x2},{y2} {x3},{y3}";

    n = len(resources);
    fill_color = resource_color(resources[0]) if n >= 1 else "#ece8d8";
    stroke_color = "#fff" if n >= 1 else "#c0bca8";

    # Emojis stacked vertically at the triangle's centroid.
    emojis: list = [];
    emoji_y_offset = 4 if pointing_up else -4;
    i: int = 0;
    while i < n {
        ey = py + (float(i) - (float(n) - 1.0) / 2.0) * 18.0 + emoji_y_offset;
        emojis.append(
            <text key={f"e-{i}"} x={px} y={ey} textAnchor="middle" style={{"fontSize": "18px", "pointerEvents": "none"}}>
                {resource_emoji(resources[i])}
            </text>
        );
        i = i + 1;
    }

    # Coord label above or below depending on orientation, outside the triangle.
    label_y = (py - (h * 2.0 / 3.0) - 4) if pointing_up else (py + (h * 2.0 / 3.0) + 12);

    return
        <g>
            <polygon points={points} fill={fill_color} stroke={stroke_color} strokeWidth="2" />
            {emojis}
            <text x={px} y={label_y} textAnchor="middle" style={{"fontSize": "10px", "fill": "#888"}}>
            </text>
        </g>;
}

def resource_color(res: str) -> str {
    palette = {
        "wheat": "#f2c744",
        "wood":  "#1d4016",
        "stone": "#888888",
        "honey": "#d68a00",
        "fish":  "#4aa8d8"
    };
    return palette[res] or "#cccccc";
}

def resource_emoji(res: str) -> str {
    m = {
        "wheat": "🌾",
        "wood":  "🌳",
        "stone": "🪨",
        "honey": "🍯",
        "fish":  "🐟"
    };
    return m[res] or "·";
}

def pie_slice_path(cx: float, cy: float, r: float, sa: float, ea: float) -> str {
    x1 = cx + r * cos_val(sa);
    y1 = cy + r * sin_val(sa);
    x2 = cx + r * cos_val(ea);
    y2 = cy + r * sin_val(ea);
    la = 1 if (ea - sa) > 3.14159265 else 0;
    return f"M {cx} {cy} L {x1} {y1} A {r} {r} 0 {la} 1 {x2} {y2} Z";
}

def:pub TeamScoreboardView(totals: dict, myTeamId: str, winner: str) -> any {
    teams: list = Object.keys(totals);
    needed = ["wheat", "wood", "stone", "honey", "fish"];
    return
        <div style={{"marginTop": "0.5rem"}}>
            {[<div
                key={tid}
                style={{
                    "padding": "0.5rem 0.6rem",
                    "marginBottom": "0.4rem",
                    "borderRadius": "6px",
                    "background": "#ffd54f" if tid == winner else ("white" if tid == myTeamId else "#fafafa"),
                    "border": f"2px solid {totals[tid]['color']}" if tid == myTeamId else "1px solid #eee",
                    "display": "flex",
                    "alignItems": "center",
                    "gap": "0.6rem",
                    "flexWrap": "wrap"
                }}
            >
                <span style={{
                    "width": "14px",
                    "height": "14px",
                    "borderRadius": "50%",
                    "background": totals[tid]["color"],
                    "flexShrink": "0"
                }} />
                <span style={{"fontWeight": "700", "fontSize": "0.85rem"}}>{tid}</span>
                <span style={{"fontSize": "0.75rem", "color": "#888"}}>· {totals[tid]["agent_count"]} agents</span>
                <span style={{"flex": "1", "textAlign": "right", "fontSize": "0.75rem", "color": "#666"}}>
                    {[<span key={res} style={{
                        "marginLeft": "0.4rem",
                        "fontWeight": "600",
                        "color": "#2e7d32" if (totals[tid]["inv"][res] or 0) >= 3 else "#666"
                    }}>
                        {res}:{totals[tid]["inv"][res] or 0}
                    </span> for res in needed]}
                </span>
            </div> for tid in teams]}
            {(<p style={{"fontSize": "0.75rem", "color": "#888", "margin": "0.3rem 0 0 0"}}>
                No teams yet. Spawn an agent to claim the island.
            </p>) if teams.length == 0 else None}
        </div>;
}

def:pub AgentDotView(agent: dict, size: int, cx: int, cy: int) -> any {
    # Match TileView's triangular centroid math so agents sit inside their tile.
    q = agent["at"]["q"];
    r = agent["at"]["r"];
    side = size * 1.0;
    h = side * 0.8660254;
    pointing_up = (q + r) % 2 == 0;
    px = cx + (side * 0.5) * q;
    py_row = cy + h * r;
    py = py_row + (2.0 * h / 3.0) if pointing_up else py_row + (h / 3.0);
    color = agent["team_color"] or ("#c62828" if agent["kind"] == "robber" else "#2e7d32");
    emoji = "🦹" if agent["kind"] == "robber" else "🧑";
    # Offset agents slightly so multiple at one tile don't overlap
    name_hash = string_hash(agent["name"]);
    dx = (name_hash % 5) - 2;
    dy = ((name_hash // 5) % 5) - 2;
    return
        <g>
            <circle
                cx={px + dx * 6}
                cy={py + dy * 6 - 15}
                r="12"
                fill={color}
                stroke="white"
                strokeWidth="2"
            />
            <text
                x={px + dx * 6}
                y={py + dy * 6 - 11}
                textAnchor="middle"
                style={{"fontSize": "14px"}}
            >
                {emoji}
            </text>
            <text
                x={px + dx * 6}
                y={py + dy * 6 - 30}
                textAnchor="middle"
                style={{"fontSize": "10px", "fill": "#222", "fontWeight": "600"}}
            >
                {agent["name"]}
            </text>
        </g>;
}

def:pub AgentCardView(agent: dict, myTeamId: str) -> any {
    bar_color = agent["team_color"] or ("#c62828" if agent["kind"] == "robber" else "#2e7d32");
    mem = agent["memory"] or [];
    inv_items = agent["inventory"] or {};
    inv_str = format_inventory(inv_items);
    last_mem = mem[mem.length - 1] if mem.length > 0 else "";
    is_clash = last_mem.indexOf("stole") >= 0 or last_mem.indexOf("ROBBED") >= 0;
    emoji = "🦹" if agent["kind"] == "robber" else "🧑";
    bg = "#ffebee" if is_clash else "white";
    agent_team = agent["team_id"] or "";
    is_mine = agent_team and agent_team == myTeamId;
    is_rival = agent_team and myTeamId and agent_team != myTeamId;
    team_label = "you" if is_mine else (agent_team or "unowned");
    badge_bg = bar_color if (is_mine or is_rival) else "#888";
    return
        <div style={{
            "padding": "0.6rem",
            "marginBottom": "0.5rem",
            "borderLeft": f"4px solid {bar_color}",
            "background": bg,
            "borderRadius": "4px",
            "transition": "background 0.3s"
        }}>
            <div style={{"fontWeight": "600", "fontSize": "0.9rem", "display": "flex", "alignItems": "center", "gap": "0.4rem"}}>
                <span>{emoji} {agent["name"]} ({agent["kind"]})</span>
                <span style={{
                    "fontSize": "0.65rem",
                    "background": badge_bg,
                    "color": "white",
                    "padding": "0.1rem 0.4rem",
                    "borderRadius": "10px",
                    "fontWeight": "600",
                    "textTransform": "uppercase"
                }}>{team_label}</span>
            </div>
            <div style={{"fontSize": "0.8rem", "color": "#666", "marginTop": "0.2rem"}}>
                at ({agent["at"]["q"]},{agent["at"]["r"]}) · inv: {inv_str}
            </div>
            {(<div style={{"fontSize": "0.8rem", "color": "#888", "marginTop": "0.3rem", "fontStyle": "italic"}}>
                "{last_mem}"
            </div>) if mem.length > 0 else None}
        </div>;
}

def format_inventory(inv: dict) -> str {
    parts: list[str] = [];
    keys: list[str] = Object.keys(inv);
    i: int = 0;
    while i < keys.length {
        k = keys[i];
        v = inv[k];
        if v > 0 {
            parts.append(f"{k}={v}");
        }
        i = i + 1;
    }
    return ", ".join(parts) or "empty";
}

def team_totals_by_team(agents: list) -> dict {
    # Return {team_id: {"color": str, "inv": {res: count}, "total": int, "agent_count": int}}
    totals: dict = {};
    i: int = 0;
    while i < agents.length {
        a = agents[i];
        tid = a["team_id"] or "";
        if not tid {
            i = i + 1;
            continue;
        }
        entry = totals[tid];
        if not entry {
            entry = {
                "color": a["team_color"] or "#888",
                "inv": {"wheat": 0, "wood": 0, "stone": 0, "honey": 0, "fish": 0},
                "total": 0,
                "agent_count": 0
            };
            totals[tid] = entry;
        }
        entry["agent_count"] = entry["agent_count"] + 1;
        inv = a["inventory"] or {};
        keys: list = Object.keys(inv);
        j: int = 0;
        while j < keys.length {
            k = keys[j];
            v = inv[k];
            if entry["inv"][k] == undefined {
                entry["inv"][k] = 0;
            }
            entry["inv"][k] = entry["inv"][k] + v;
            entry["total"] = entry["total"] + v;
            j = j + 1;
        }
        i = i + 1;
    }
    return totals;
}

def find_winner(totals: dict) -> str {
    # Win = ≥3 of every resource type (wheat, wood, stone, honey, fish)
    needed = ["wheat", "wood", "stone", "honey", "fish"];
    teams: list = Object.keys(totals);
    i: int = 0;
    while i < teams.length {
        tid = teams[i];
        inv = totals[tid]["inv"];
        won: bool = True;
        j: int = 0;
        while j < needed.length {
            if (inv[needed[j]] or 0) < 3 {
                won = False;
            }
            j = j + 1;
        }
        if won {
            return tid;
        }
        i = i + 1;
    }
    return "";
}

def string_hash(s: str) -> int {
    h: int = 0;
    i: int = 0;
    while i < s.length {
        h = h + s.charCodeAt(i);
        i = i + 1;
    }
    return h;
}

# Pure-python-ish trig — client doesn't import Python's math module, so we
# compute sin/cos ourselves for SVG arc math.
def cos_val(rad: float) -> float {
    # Taylor series, accurate enough for tile layout and emoji positioning.
    x = rad;
    while x > 3.14159265 {
        x = x - 2.0 * 3.14159265;
    }
    while x < -3.14159265 {
        x = x + 2.0 * 3.14159265;
    }
    x2 = x * x;
    return 1.0 - x2 / 2.0 + x2 * x2 / 24.0 - x2 * x2 * x2 / 720.0;
}

def sin_val(rad: float) -> float {
    return cos_val(rad - 1.5707963);
}
