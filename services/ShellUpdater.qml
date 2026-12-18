pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.utils

// Drives the Update page: checks the repo this shell is built from for new commits on the tracked branch, and can
// pull, rebuild, install (through pkexec) and restart the shell, using scripts/shell-update.sh in that checkout.
Singleton {
    id: root

    // Where a checkout is looked for when the config does not say: the folder bootstrap.sh clones
    // into when run from home first, then the old default. The first that holds the update script
    // wins, and the first is used when none does.
    readonly property list<string> repoCandidates: [`${Paths.home}/cykler-caelestia`, `${Paths.home}/Documents/Github/cykler-caelestia`]
    readonly property string repoPath: GlobalConfig.services.repoPath || root.repoCandidates.find(p => CUtils.exists(`${p}/scripts/shell-update.sh`)) || root.repoCandidates[0]
    readonly property string branch: GlobalConfig.services.updateBranch || "main"
    readonly property string script: `${repoPath}/scripts/shell-update.sh`

    // "idle" | "checking" | "installing" | "done" | "error"
    property string state: "idle"
    property string errorText
    property string currentStep
    property string head
    property string localBranch
    // Commit dates as ISO strings: the commit this checkout is on, and the newest one on the tracked
    // branch. Shown by the Update page as the age of this build against the newest one available.
    property string currentDate
    property string latestDate
    property bool dirty
    // NOTE(fork): what the check found out about the local changes - which files they are, whether
    // they would come back cleanly once the update has been pulled over the top of them, and which
    // ones would not. Worked out before the update runs rather than discovered part way through.
    property list<string> dirtyFiles: []
    property list<string> riskFiles: []
    property bool stashSafe: true
    property int behind
    property list<string> commits: []
    property list<string> log: []
    property list<string> warnings: []
    property bool checked

    // Branches available on origin, offered by the Update page's branch picker
    property list<string> branches: []
    property bool branchesLoading

    readonly property bool busy: state === "checking" || state === "installing"

    // NOTE(fork): stopping and starting go straight through `qs` rather than the caelestia CLI. Older
    // caelestia-cli releases have no `shell -r`, or relaunch with `-n` before the old instance has gone (which
    // silently skips the relaunch), and ~/.local/bin is often missing from the PATH the shell was started with -
    // any of which left the Update page stuck on "Restarting the shell" for good.
    // Asks every instance to quit, one at a time, for up to five seconds, then force kills whatever is left
    readonly property string stopScript: `pids() { qs -c caelestia list -j 2>/dev/null | grep -o '"pid": *[0-9]*' | grep -o '[0-9]*$'; }
i=0; while [ "$i" -lt 50 ] && [ -n "$(pids)" ]; do qs -c caelestia kill >/dev/null 2>&1; sleep 0.1; i=$((i + 1)); done
for p in $(pids); do kill -9 "$p" 2>/dev/null; done`
    readonly property string startScript: "qs -c caelestia -n -d >/dev/null 2>&1"

    function reset(): void {
        errorText = "";
        commits = [];
        log = [];
        warnings = [];
    }

    // NOTE(fork): mode says what to do about uncommitted changes - "no" refuses to update while
    // any are present, "stash" puts them back once the update is in, and "overwrite" leaves them
    // in the stash so the update wins. None of them throws anything away.
    function install(mode: string): void {
        if (busy)
            return;

        reset();
        state = "installing";
        currentStep = "";
        installProc.command = ["bash", script, "install", repoPath, branch, mode];
        installProc.running = true;
    }

    function check(): void {
        if (busy)
            return;

        reset();
        state = "checking";
        const found = [];
        checkProc.found = found;
        checkProc.dirtyFound = [];
        checkProc.riskFound = [];
        root.stashSafe = true;
        checkProc.command = ["bash", script, "check", repoPath, branch];
        checkProc.running = true;
        fetchBranches();
    }

    // Refresh the list of branches offered by the Update page's picker
    function fetchBranches(): void {
        if (branchesProc.running)
            return;

        branchesLoading = true;
        const found = [];
        branchesProc.found = found;
        branchesProc.command = ["bash", script, "branches", repoPath];
        branchesProc.running = true;
    }

    // Restart the shell so it loads what was just installed; detached so it survives the shell it is restarting
    function restart(): void {
        Quickshell.execDetached(["sh", "-c", `${stopScript}\n${startScript}`]);
        restartWatchdog.start();
    }

    // Unload the shell; detached so it survives the shell it is stopping
    function kill(): void {
        Quickshell.execDetached(["sh", "-c", stopScript]);
    }

    // Unload the shell, start it again and open Nexus back on `page` (a PageRegistry key). The reopen is
    // retried because a fresh instance registers its IPC handlers a moment after it starts.
    function restartAndReopen(page: string): void {
        Quickshell.execDetached([
            "sh",
            "-c",
            `${stopScript}\n${startScript} && { i=0; while [ "$i" -lt 30 ]; do qs -c caelestia ipc call nexus openPage ${page} >/dev/null 2>&1 && break; i=$((i + 1)); sleep 0.5; done; }`
        ]);
        restartWatchdog.start();
    }

    Process {
        id: checkProc

        property var found: []
        property var dirtyFound: []
        property var riskFound: []

        stdout: SplitParser {
            onRead: line => {
                const i = line.indexOf(":");
                const key = line.slice(0, i);
                const value = line.slice(i + 1);
                if (key === "DIRTYFILE")
                    checkProc.dirtyFound.push(value);
                else if (key === "RISKFILE")
                    checkProc.riskFound.push(value);
                else if (key === "STASHSAFE")
                    root.stashSafe = value === "1";
                else if (key === "HEAD")
                    root.head = value;
                else if (key === "BRANCH")
                    root.localBranch = value;
                else if (key === "CURRENT")
                    root.currentDate = value;
                else if (key === "LATEST")
                    root.latestDate = value;
                else if (key === "DIRTY")
                    root.dirty = value === "1";
                else if (key === "BEHIND")
                    root.behind = parseInt(value) || 0;
                else if (key === "LOG")
                    checkProc.found.push(value);
                else if (key === "ERROR")
                    root.errorText = value;
            }
        }

        onExited: (code, status) => {
            if (code !== 0) {
                root.state = "error";
                if (!root.errorText)
                    root.errorText = Tr.tr("The check failed. Is the repository path right?");
                return;
            }
            root.commits = found;
            root.dirtyFiles = checkProc.dirtyFound;
            root.riskFiles = checkProc.riskFound;
            root.checked = true;
            root.state = "idle";
        }
    }

    Process {
        id: branchesProc

        property var found: []

        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("BRANCH:"))
                    branchesProc.found.push(line.slice(7));
            }
        }

        onExited: (code, status) => {
            root.branches = branchesProc.found;
            root.branchesLoading = false;
        }
    }

    Process {
        id: installProc

        stdout: SplitParser {
            onRead: line => {
                const i = line.indexOf(":");
                const key = line.slice(0, i);
                const value = line.slice(i + 1);
                if (key === "STEP")
                    root.currentStep = value;
                else if (key === "LOG")
                    root.log = [...root.log, value].slice(-12);
                else if (key === "WARN")
                    root.warnings = [...root.warnings, value];
                else if (key === "ERROR")
                    root.errorText = value;
                else if (line === "DONE")
                    root.currentStep = "done";
            }
        }

        onExited: (code, status) => {
            if (code === 0 && root.currentStep === "done") {
                root.state = "done";
                // Give the page a moment to say so before the shell goes away
                restartTimer.start();
            } else {
                root.state = "error";
                if (!root.errorText)
                    root.errorText = Tr.tr("The update did not finish.");
            }
        }
    }

    Timer {
        id: restartTimer

        interval: 2500
        onTriggered: root.restart()
    }

    // Still here well after a restart was asked for, so it didn't happen: say so rather than claim to be restarting
    Timer {
        id: restartWatchdog

        interval: 15000
        onTriggered: {
            root.state = "error";
            root.errorText = Tr.tr("Installed, but the shell didn't restart. Run 'caelestia shell -r' to load the update.");
        }
    }
}
