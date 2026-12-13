pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// NOTE(fork): who can sign in, what they can start, and which of each was picked last time.
//
// Accounts are read from /etc/passwd (the same uid range login.defs gives ordinary users, with a
// login shell), sessions from the wayland-sessions .desktop files. The picks are kept as two plain
// files in the greeter's own state directory, which greetd-greeter.sh also reads: it starts the
// greeter as whoever was picked last, so the login screen wears that account's colours, layout
// and wallpaper (see greetd/README.md).
//
// Changing account therefore means starting over as the new one: pickUser() writes the choice and
// leaves a "restart" marker, and the script brings the greeter back up in that account's look
Scope {
    id: root

    // Where the picks are kept. Writable by the greeter, unlike the account's synced look
    readonly property string stateDir: Quickshell.env("CAELESTIA_GREETER_STATE") || `${Quickshell.env("XDG_CACHE_HOME") || `${Quickshell.env("HOME")}/.cache`}/caelestia-greeter`

    // Whoever the greeter was started as, which is the account it looks like
    readonly property string user: Quickshell.env("USER")

    // [{name, realName}], in /etc/passwd order
    property var users: []
    // [{id, name, command, env}], by name
    property var sessions: []
    property string sessionId

    // The remembered one, or Hyprland when nothing is remembered yet (as the SDDM theme does), or
    // whatever comes first
    readonly property var session: root.sessions.find(s => s.id === root.sessionId) ?? root.sessions.find(s => s.id === "hyprland") ?? root.sessions.find(s => s.id.startsWith("hyprland")) ?? root.sessions[0] ?? null
    readonly property int userIndex: root.users.findIndex(u => u.name === root.user)

    function pickUser(name: string): void {
        if (!name || name === root.user)
            return;

        userFile.setText(name);
        restartFile.setText("1");
        Qt.quit();
    }

    function cycleUser(step: int): void {
        if (root.users.length < 2)
            return;
        const i = Math.max(0, root.userIndex);
        root.pickUser(root.users[(i + step + root.users.length) % root.users.length].name);
    }

    function cycleSession(step: int): void {
        if (root.sessions.length < 2)
            return;
        const i = Math.max(0, root.sessions.findIndex(s => s.id === root.session?.id));
        root.sessionId = root.sessions[(i + step + root.sessions.length) % root.sessions.length].id;
    }

    // Called as the password is accepted, so the next login starts on the same account and session
    function remember(): void {
        userFile.setText(root.user);
        if (root.session)
            sessionFile.setText(root.session.id);
    }

    function parsePasswd(text: string): void {
        const lo = Number(Quickshell.env("CAELESTIA_GREETER_UID_MIN") || 1000);
        const hi = Number(Quickshell.env("CAELESTIA_GREETER_UID_MAX") || 60000);
        root.users = text.split("\n").map(l => l.split(":")).filter(f => {
            if (f.length < 7)
                return false;
            const uid = Number(f[2]);
            return uid >= lo && uid <= hi && !/(nologin|\/false)$/.test(f[6]);
        }).map(f => ({
                    name: f[0],
                    realName: (f[4] ?? "").split(",")[0].trim()
                }));
    }

    // An Exec line as the arguments it stands for, quoted the desktop entry way. Sent to greetd as
    // they are: it joins them with spaces and runs that through its own `sh -c "... exec <cmd>"`
    // (so /etc/profile is read first), which is why wrapping them in another sh -c broke every
    // session: that became `sh -c exec <program>`, which runs nothing and exits at once.
    // Field codes (%f and the like) mean nothing to a session, so they're dropped
    function splitExec(exec: string): var {
        const args = [];
        let cur = "";
        let quoted = false;
        let inArg = false;
        for (let i = 0; i < exec.length; i++) {
            const c = exec[i];
            if (quoted) {
                if (c === "\\" && i + 1 < exec.length)
                    cur += exec[++i];
                else if (c === "\"")
                    quoted = false;
                else
                    cur += c;
            } else if (c === "\"") {
                quoted = true;
                inArg = true;
            } else if (c === " " || c === "\t") {
                if (inArg)
                    args.push(cur);
                cur = "";
                inArg = false;
            } else if (c === "%" && i + 1 < exec.length) {
                if (exec[++i] === "%") {
                    cur += "%";
                    inArg = true;
                }
            } else {
                cur += c;
                inArg = true;
            }
        }
        if (inArg)
            args.push(cur);
        return args;
    }

    // grep's "file:Key=value" lines, one session per file. Only the first of each key counts, since
    // a desktop file's later [Desktop Action] sections have names of their own
    function parseSessions(text: string): void {
        const byFile = {};
        for (const line of text.split("\n")) {
            const m = line.match(/^(.*\/([^/]+)\.desktop):([A-Za-z]+)=(.*)$/);
            if (!m)
                continue;
            const s = byFile[m[1]] ?? (byFile[m[1]] = {
                    id: m[2]
                });
            if (!(m[3] in s))
                s[m[3]] = m[4].trim();
        }

        const seen = new Set();
        const list = [];
        for (const s of Object.values(byFile)) {
            // The first directory searched wins, like XDG_DATA_DIRS
            if (seen.has(s.id) || !s.Exec || s.Hidden === "true" || s.NoDisplay === "true")
                continue;
            seen.add(s.id);

            const command = root.splitExec(s.Exec);
            if (command.length === 0)
                continue;
            const desktops = (s.DesktopNames ?? "").split(";").filter(d => d).join(":");
            list.push({
                id: s.id,
                name: s.Name || s.id,
                command,
                env: ["XDG_SESSION_TYPE=wayland", `XDG_SESSION_DESKTOP=${s.id}`, ...(desktops ? [`XDG_CURRENT_DESKTOP=${desktops}`] : [])]
            });
        }
        list.sort((a, b) => a.name.localeCompare(b.name));
        root.sessions = list;
    }

    FileView {
        path: "/etc/passwd"
        printErrors: false
        onLoaded: root.parsePasswd(text())
    }

    Process {
        running: true
        // /usr/local first, so a session installed there wins over the packaged one of the same name
        command: ["sh", "-c", "grep -sH -E '^(Name|Exec|DesktopNames|Hidden|NoDisplay)=' /usr/local/share/wayland-sessions/*.desktop /usr/share/wayland-sessions/*.desktop; true"]
        stdout: StdioCollector {
            onStreamFinished: root.parseSessions(text)
        }
    }

    FileView {
        id: userFile

        path: `${root.stateDir}/user`
        printErrors: false
        atomicWrites: true
        // Written just before quitting, so the write has to be done by the time it returns
        blockWrites: true
    }

    FileView {
        id: sessionFile

        path: `${root.stateDir}/session`
        printErrors: false
        atomicWrites: true
        blockWrites: true
        onLoaded: {
            if (!root.sessionId)
                root.sessionId = text().trim();
        }
    }

    FileView {
        id: restartFile

        path: `${root.stateDir}/restart`
        printErrors: false
        blockWrites: true
    }
}
