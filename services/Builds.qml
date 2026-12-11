pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.services
import qs.utils

// NOTE(fork): the website's GitHub Actions runs, for the build watcher - the notch's build bubble
// and the desktop builds card. Read through `gh`, so it sees whatever the signed-in account can,
// private repositories included, and needs nothing set up beyond `gh auth login`.
//
// Polled: once a minute while nothing is running, every ten seconds while something is. A run in
// progress also has its jobs read, for the step it is on. Which repository is watched is kept in
// the state folder (builds.json) and can be changed with `caelestia shell builds setRepo owner/name`.
//
// A site built somewhere other than GitHub Actions (Cloudflare Pages, Vercel, Netlify and the like)
// has no runs to list: those hosts report each build back as a check on the commit instead. So a
// repository with no Actions runs is read through its commits' checks - the latest commits on the
// default branch, each with the first check run on it - and shown the same way (see applyChecks)
Singleton {
    id: root

    property string repo: "cykler01/rootweb.cykler"

    // Newest first: [{ id, number, title, branch, event, workflow, status, conclusion, url,
    // createdAt: Date, startedAt: Date, updatedAt: Date }]
    property var runs: []
    readonly property var latest: runs.length > 0 ? runs[0] : null
    readonly property bool running: root.isRunning(root.latest)
    readonly property bool loaded: root.fetchedAt > 0
    property real fetchedAt: 0
    // "", or why there is nothing fresh: "missing" (no `gh` installed), "auth", "repo", "network"
    property string error
    // NOTE(fork): where the runs came from: "actions", or "checks" for a host reporting on commits
    property string source: "actions"
    // Where to look, set in Settings > Services: "auto" reads Actions and only falls back to the
    // commits' checks for a repository with no runs at all, so a repository that builds on Actions
    // sees no change; "actions" never falls back; "checks" goes straight to the checks
    property string mode: "auto"

    // While a run is going: the job and step it is on, and how many of its steps are done
    property string currentStep
    property int stepsDone
    property int stepsTotal

    // How long a successful run usually takes, from the recent ones, in ms; 0 with none to go on.
    // What the notch's ring fills against while a run is in progress
    readonly property real typicalDuration: {
        const done = root.runs.filter(r => r.status === "completed" && r.conclusion === "success" && r.startedAt && r.updatedAt).slice(0, 5);
        if (done.length === 0)
            return 0;
        return done.reduce((a, r) => a + (r.updatedAt - r.startedAt), 0) / done.length;
    }

    // How far the running build has likely got, 0-1, or -1 with nothing to judge it by. Never
    // quite full: a slow run should not sit at 100% looking finished
    readonly property real progress: {
        if (!root.running || !root.latest?.startedAt || root.typicalDuration <= 0)
            return -1;
        return Math.min(0.97, Math.max(0, (Time.date - root.latest.startedAt) / root.typicalDuration));
    }

    // The notch's moment with a run that has just finished: a pass is shown for a little while, a
    // failure until it is dismissed (or for long enough that it has surely been seen)
    property bool flashing
    // The run whose bubble was put away, so it stays away until the next run
    property real dismissedId: -1
    readonly property bool notchWanted: root.latest !== null && root.latest.id !== root.dismissedId && (root.running || root.flashing)

    // Runs that had already finished when the shell started are not news; only a change seen
    // happen is
    property real seenRunningId: -1

    // The ring and the elapsed time count in seconds while a run is going, which the clock only
    // ticks in while somebody has asked it to
    property bool holdsSeconds

    // NOTE(fork): a refresh asked for while one is still out (the saved repository loading while
    // the default one is being read, a repository or source changed in settings) used to be dropped,
    // leaving the answer for the old one on show. It now waits for that to finish and goes again,
    // and an answer for a repository or source no longer watched is thrown away
    property bool refreshPending

    function isRunning(run: var): bool {
        return !!run && run.status !== "completed";
    }

    // NOTE(fork): `gh` with the given arguments, run through sh so that a machine without it says so.
    // Started directly, a missing program fails to launch with nothing on stderr, which left the
    // card and the notch waiting on builds that would never come, with no error anywhere
    function gh(args: list<string>): list<string> {
        return ["sh", "-c", 'command -v gh >/dev/null 2>&1 || { echo "caelestia: gh not installed" >&2; exit 127; }; exec gh "$@"', "gh", ...args];
    }

    // What went wrong, from what `gh` (or the wrapper above) said on stderr
    function errorFor(err: string): string {
        if (err.includes("caelestia: gh not installed"))
            return "missing";
        if (err.includes("auth login") || err.includes("authentication"))
            return "auth";
        if (err.includes("Could not resolve to a Repository") || err.includes("HTTP 404") || err.includes("NOT_FOUND"))
            return "repo";
        return "network";
    }

    function refresh(): void {
        if (listProc.running || checksProc.running) {
            root.refreshPending = true;
            return;
        }
        if (root.mode === "checks") {
            root.refreshChecks();
            return;
        }
        listProc.forKey = `${root.repo} ${root.mode}`;
        listProc.command = root.gh(["run", "list", "-R", root.repo, "-L", "8", "--json", "databaseId,number,status,conclusion,displayTitle,headBranch,event,workflowName,createdAt,startedAt,updatedAt,url"]);
        listProc.running = true;
    }

    function dismiss(): void {
        if (root.latest)
            root.dismissedId = root.latest.id;
        root.flashing = false;
        flashTimer.stop();
    }

    function open(run: var): void {
        const r = run ?? root.latest;
        if (r?.url)
            Qt.openUrlExternally(r.url);
        else
            Qt.openUrlExternally(`https://github.com/${root.repo}/${root.source === "checks" ? "commits" : "actions"}`);
    }

    // NOTE(fork): the latest commits on the default branch with the checks reported on them, for a
    // repository with no Actions runs (see the note at the top)
    function refreshChecks(): void {
        if (checksProc.running)
            return;
        checksProc.forKey = `${root.repo} ${root.mode}`;
        const [owner, name] = root.repo.split("/");
        checksProc.command = root.gh(["api", "graphql", "-F", `owner=${owner}`, "-F", `name=${name}`, "-f", "query=query($owner:String!,$name:String!){repository(owner:$owner,name:$name){defaultBranchRef{name target{... on Commit{history(first:8){nodes{oid messageHeadline committedDate checkSuites(first:5){nodes{app{slug} checkRuns(first:3){nodes{databaseId name status conclusion startedAt completedAt detailsUrl}}}}}}}}}}}"]);
        checksProc.running = true;
    }

    function setRepo(repo: string): void {
        if (!/^[\w.-]+\/[\w.-]+$/.test(repo))
            return;
        root.repo = repo;
        root.runs = [];
        root.fetchedAt = 0;
        root.flashing = false;
        root.seenRunningId = -1;
        root.save();
        root.refresh();
    }

    function setMode(mode: string): void {
        if (!["auto", "actions", "checks"].includes(mode) || mode === root.mode)
            return;
        root.mode = mode;
        root.runs = [];
        root.fetchedAt = 0;
        root.error = "";
        root.flashing = false;
        root.seenRunningId = -1;
        root.save();
        root.refresh();
    }

    function save(): void {
        store.setText(JSON.stringify({
            repo: root.repo,
            mode: root.mode
        }));
    }

    // A pass, a failure, a run still going: one word each, for the cards and the notch
    function statusLabel(run: var): string {
        if (!run)
            return Tr.tr("No builds yet");
        if (run.status === "queued" || run.status === "waiting" || run.status === "pending" || run.status === "requested")
            return Tr.tr("Queued");
        if (run.status !== "completed")
            return Tr.tr("Building");
        switch (run.conclusion) {
        case "success":
            return Tr.tr("Passed");
        case "failure":
            return Tr.tr("Failed");
        case "cancelled":
            return Tr.tr("Cancelled");
        case "skipped":
            return Tr.tr("Skipped");
        case "timed_out":
            return Tr.tr("Timed out");
        default:
            return run.conclusion || Tr.tr("Finished");
        }
    }

    function statusIcon(run: var): string {
        if (!run)
            return "rocket_launch";
        if (run.status !== "completed")
            return "progress_activity";
        switch (run.conclusion) {
        case "success":
            return "check_circle";
        case "failure":
        case "timed_out":
            return "cancel";
        case "cancelled":
            return "block";
        default:
            return "radio_button_unchecked";
        }
    }

    function failed(run: var): bool {
        return !!run && run.status === "completed" && (run.conclusion === "failure" || run.conclusion === "timed_out");
    }

    // "4 min 12 s", "38 s": how long a run took, or has been going
    function durationLabel(run: var): string {
        if (!run?.startedAt)
            return "";
        const end = run.status === "completed" && run.updatedAt ? run.updatedAt : Time.date;
        const secs = Math.max(0, Math.round((end - run.startedAt) / 1000));
        if (secs < 60)
            return Tr.tr("%1 s").arg(secs);
        const m = Math.floor(secs / 60);
        return secs % 60 === 0 ? Tr.tr("%1 min").arg(m) : Tr.tr("%1 min %2 s").arg(m).arg(secs % 60);
    }

    // "just now", "5 min ago", "3 h ago", "2 d ago"
    function agoLabel(run: var): string {
        const d = run?.updatedAt ?? run?.createdAt;
        if (!d)
            return "";
        const mins = Math.max(0, Math.round((Time.date - d) / 60000));
        if (mins < 1)
            return Tr.tr("just now");
        if (mins < 60)
            return Tr.tr("%1 min ago").arg(mins);
        const h = Math.floor(mins / 60);
        if (h < 24)
            return Tr.tr("%1 h ago").arg(h);
        return Tr.tr("%1 d ago").arg(Math.floor(h / 24));
    }

    function parseDate(s: var): var {
        if (!s || s.startsWith("0001"))
            return null;
        const d = new Date(s);
        return isNaN(d.getTime()) ? null : d;
    }

    // NOTE(fork): a commit's check run as a run: the commit's headline for its title, the host's check
    // for its workflow. The first check on each commit is taken, leaving out GitHub Actions' own
    // (a repository with any of those is read through its runs instead). A host that only says when it
    // finished gives the same start and end, so a finished build has no length to go on
    function applyChecks(data: var): void {
        const ref = data?.data?.repository?.defaultBranchRef;
        const runs = [];
        for (const commit of ref?.target?.history?.nodes ?? []) {
            const suite = (commit.checkSuites?.nodes ?? []).find(s => s.app?.slug !== "github-actions" && (s.checkRuns?.nodes ?? []).length > 0);
            const check = suite?.checkRuns.nodes[0];
            if (!check)
                continue;
            const started = root.parseDate(check.startedAt);
            const completed = root.parseDate(check.completedAt);
            const status = (check.status ?? "").toLowerCase();
            runs.push({
                databaseId: check.databaseId,
                number: runs.length + 1,
                displayTitle: commit.messageHeadline ?? "",
                headBranch: ref.name ?? "",
                event: "push",
                workflowName: check.name ?? "",
                status: status === "completed" ? "completed" : status === "in_progress" ? "in_progress" : "queued",
                conclusion: (check.conclusion ?? "").toLowerCase(),
                url: check.detailsUrl ?? "",
                createdAt: commit.committedDate,
                startedAt: started && completed && started.getTime() === completed.getTime() ? null : check.startedAt,
                updatedAt: check.completedAt ?? check.startedAt
            });
        }
        root.source = "checks";
        root.apply(runs);
    }

    function apply(list: var): void {
        const runs = list.map(r => ({
                    id: r.databaseId,
                    number: r.number,
                    title: r.displayTitle ?? "",
                    branch: r.headBranch ?? "",
                    event: r.event ?? "",
                    workflow: r.workflowName ?? "",
                    status: r.status ?? "",
                    conclusion: r.conclusion ?? "",
                    url: r.url ?? "",
                    createdAt: root.parseDate(r.createdAt),
                    startedAt: root.source === "checks" ? root.parseDate(r.startedAt) : root.parseDate(r.startedAt) ?? root.parseDate(r.createdAt),
                    updatedAt: root.parseDate(r.updatedAt)
                }));

        const prev = root.latest;
        const next = runs[0] ?? null;
        root.runs = runs;
        root.fetchedAt = Date.now();
        root.error = "";

        if (!next)
            return;

        if (root.isRunning(next)) {
            root.seenRunningId = next.id;
            if (prev?.id !== next.id) {
                // A new run takes over from whatever the last one was showing
                root.flashing = false;
                flashTimer.stop();
            }
            // A host's check has no jobs or steps to read
            if (root.source === "actions" && !jobsProc.running) {
                jobsProc.command = root.gh(["run", "view", String(next.id), "-R", root.repo, "--json", "jobs"]);
                jobsProc.running = true;
            }
        } else if (root.seenRunningId === next.id) {
            // Seen running, now done: the moment the notch is for
            root.seenRunningId = -1;
            root.currentStep = "";
            root.flashing = true;
            flashTimer.interval = root.failed(next) ? 10 * 60 * 1000 : 20 * 1000;
            flashTimer.restart();
        }
    }

    function applyJobs(jobs: var): void {
        let done = 0;
        let total = 0;
        let step = "";
        for (const job of jobs) {
            for (const s of job.steps ?? []) {
                total++;
                if (s.status === "completed")
                    done++;
                else if (!step && s.status === "in_progress")
                    step = s.name;
            }
            if (!step && job.status === "in_progress")
                step = job.name;
        }
        root.stepsDone = done;
        root.stepsTotal = total;
        root.currentStep = step;
    }

    onRunningChanged: {
        if (root.running !== root.holdsSeconds) {
            Time.secondsUsers += root.running ? 1 : -1;
            root.holdsSeconds = root.running;
        }
    }

    Component.onCompleted: root.refresh()

    Process {
        id: listProc

        property string forKey
        readonly property bool current: forKey === `${root.repo} ${root.mode}`

        onExited: {
            if (root.refreshPending) {
                root.refreshPending = false;
                root.refresh();
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                if (!listProc.current)
                    return;
                const out = text.trim();
                if (!out.startsWith("["))
                    return;
                try {
                    const list = JSON.parse(out);
                    // NOTE(fork): no Actions runs at all: the site is built elsewhere, and its host's
                    // checks on the commits are what there is to show
                    if (list.length === 0 && root.mode === "auto") {
                        root.refreshChecks();
                        return;
                    }
                    root.source = "actions";
                    root.apply(list);
                } catch (e) {
                    root.error = "network";
                }
            }
        }

        // `gh` says what went wrong on stderr, and says nothing there when all is well
        stderr: StdioCollector {
            onStreamFinished: {
                const err = text;
                if (!err.trim() || !listProc.current)
                    return;
                root.error = root.errorFor(err);
            }
        }
    }

    Process {
        id: checksProc

        property string forKey
        readonly property bool current: forKey === `${root.repo} ${root.mode}`

        onExited: {
            if (root.refreshPending) {
                root.refreshPending = false;
                root.refresh();
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                if (!checksProc.current)
                    return;
                try {
                    root.applyChecks(JSON.parse(text));
                } catch (e) {
                    root.error = "network";
                }
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                const err = text;
                if (!err.trim() || !checksProc.current)
                    return;
                root.error = root.errorFor(err);
            }
        }
    }

    Process {
        id: jobsProc

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.applyJobs(JSON.parse(text).jobs ?? []);
                } catch (e) {
                    // Keep whatever step was last known
                }
            }
        }
    }

    Timer {
        running: true
        repeat: true
        interval: root.running ? 10000 : 60000
        onTriggered: root.refresh()
    }

    Timer {
        id: flashTimer

        onTriggered: root.flashing = false
    }

    FileView {
        id: store

        path: `${Paths.state}/builds.json`
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                let changed = false;
                if (typeof saved.repo === "string" && /^[\w.-]+\/[\w.-]+$/.test(saved.repo) && saved.repo !== root.repo) {
                    root.repo = saved.repo;
                    changed = true;
                }
                if (["auto", "actions", "checks"].includes(saved.mode) && saved.mode !== root.mode) {
                    root.mode = saved.mode;
                    changed = true;
                }
                if (changed)
                    root.refresh();
            } catch (e) {
                // Nothing saved: the default repository it is
            }
        }
    }

    IpcHandler {
        function refresh(): void {
            root.refresh();
        }

        function setRepo(repo: string): void {
            root.setRepo(repo);
        }

        function getRepo(): string {
            return root.repo;
        }

        function setMode(mode: string): void {
            root.setMode(mode);
        }

        function dismiss(): void {
            root.dismiss();
        }

        target: "builds"
    }
}
