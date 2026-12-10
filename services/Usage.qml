pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.utils

// NOTE(fork): reads back what daemons/UsageTracker.qml records: screen time per app and per
// website, when in the day each was used, and the estimate of battery used per app, by day.
// Ranges are "day" (today), "week" (the last 7 days) or "hour" (one hour of today, given as `hour`),
// and an hour can be broken down further into its minutes (minutesFor).
//
// Apps and websites share one id space in here: a website is "site:<domain>", so a list row, the
// detail page and the lookups below can take either without being told which
Singleton {
    id: root

    // { "yyyy-MM-dd": { screen: {app: secs}, hours: [secs x 24], appHours: {app: [secs x 24]},
    //   sites: {domain: secs}, siteHours: {domain: [secs x 24]}, power: {app: Wh},
    //   powerSecs: {app: secs}, batterySecs } }
    property var days: ({})
    // { domain: path } of each website's icon, cached by the tracker from the browser's favicons
    property var favicons: ({})
    // Read by entryFor, so names and icons are looked up again once the app list has loaded
    readonly property int appCount: DesktopEntries.applications.values.length

    // The groups apps and sites are sorted into, in the order they are listed when tied
    readonly property var categoryInfo: ({
            dev: [Tr.tr("Development"), "code"],
            web: [Tr.tr("Browsing"), "language"],
            social: [Tr.tr("Social and chat"), "forum"],
            media: [Tr.tr("Entertainment"), "smart_display"],
            games: [Tr.tr("Games"), "sports_esports"],
            work: [Tr.tr("Productivity"), "work"],
            creative: [Tr.tr("Creative"), "palette"],
            learning: [Tr.tr("Learning"), "school"],
            system: [Tr.tr("System and utilities"), "settings"],
            other: [Tr.tr("Other"), "category"]
        })

    // Sites people spend their time on, by what they are for. Matched on the domain and anything
    // under it, so music.youtube.com is still youtube.com
    readonly property var siteCategories: ({
            "github.com": "dev",
            "gitlab.com": "dev",
            "stackoverflow.com": "dev",
            "stackexchange.com": "dev",
            "developer.mozilla.org": "dev",
            "docs.rs": "dev",
            "crates.io": "dev",
            "npmjs.com": "dev",
            "pypi.org": "dev",
            "archlinux.org": "dev",
            "claude.ai": "work",
            "chatgpt.com": "work",
            "anthropic.com": "dev",
            "youtube.com": "media",
            "netflix.com": "media",
            "twitch.tv": "media",
            "spotify.com": "media",
            "primevideo.com": "media",
            "disneyplus.com": "media",
            "bbc.co.uk": "media",
            "instagram.com": "social",
            "facebook.com": "social",
            "x.com": "social",
            "twitter.com": "social",
            "reddit.com": "social",
            "discord.com": "social",
            "tiktok.com": "social",
            "whatsapp.com": "social",
            "messenger.com": "social",
            "linkedin.com": "social",
            "bsky.app": "social",
            "google.com": "web",
            "duckduckgo.com": "web",
            "bing.com": "web",
            "wikipedia.org": "learning",
            "khanacademy.org": "learning",
            "physicsandmathstutor.com": "learning",
            "senecalearning.com": "learning",
            "docs.google.com": "work",
            "drive.google.com": "work",
            "mail.google.com": "work",
            "outlook.live.com": "work",
            "office.com": "work",
            "notion.so": "work",
            "figma.com": "creative",
            "canva.com": "creative"
        })

    signal clearRequested

    function clear(): void {
        root.clearRequested();
        root.days = {};
    }

    function dayKey(back: int): string {
        const d = new Date();
        d.setDate(d.getDate() - back);
        return Qt.formatDate(d, "yyyy-MM-dd");
    }

    function keysFor(range: string): list<string> {
        const n = range === "week" ? 7 : 1;
        const out = [];
        for (let i = n - 1; i >= 0; i--)
            out.push(root.dayKey(i));
        return out;
    }

    function isSite(id: string): bool {
        return id.startsWith("site:");
    }

    function domainOf(id: string): string {
        return id.slice(5);
    }

    // [{ id, value }], largest first. field is screen, power or sites (sites come back as site: ids).
    // For the "hour" range, `hour` is which hour of today; power is not kept by the hour
    function totals(range: string, field: string, hour: int): var {
        const sums = {};
        const prefix = field === "sites" ? "site:" : "";
        if (range === "hour") {
            const day = root.days[root.dayKey(0)] ?? {};
            const byHour = field === "sites" ? day.siteHours : field === "screen" ? day.appHours : null;
            for (const app in byHour ?? {})
                sums[prefix + app] = byHour[app]?.[hour] ?? 0;
            return Object.keys(sums).map(id => ({
                        id: id,
                        value: sums[id]
                    })).filter(e => e.value > 0).sort((a, b) => b.value - a.value);
        }
        for (const k of root.keysFor(range)) {
            const part = root.days[k]?.[field] ?? {};
            for (const app in part)
                sums[prefix + app] = (sums[prefix + app] ?? 0) + part[app];
        }
        return Object.keys(sums).map(id => ({
                    id: id,
                    value: sums[id]
                })).filter(e => e.value > 0).sort((a, b) => b.value - a.value);
    }

    function total(range: string, field: string, hour: int): real {
        return root.totals(range, field, hour).reduce((a, e) => a + e.value, 0);
    }

    // Screen time by category: [{ id: category key, value }], largest first. Built from the apps,
    // with a browser's time split out into the sites it was spent on where those are known
    function categoryTotals(range: string, hour: int): var {
        const sums = {};
        const add = (cat, v) => sums[cat] = (sums[cat] ?? 0) + v;
        const siteTotals = root.totals(range, "sites", hour);
        const siteSecs = siteTotals.reduce((a, e) => a + e.value, 0);
        let browserSecs = 0;
        for (const e of root.totals(range, "screen", hour)) {
            const cat = root.categoryOf(e.id);
            if (cat === "web")
                browserSecs += e.value;
            else
                add(cat, e.value);
        }
        for (const e of siteTotals)
            add(root.categoryOf(e.id), e.value);
        // Browser time the sites don't account for (a new tab, a site from before sites were kept)
        if (browserSecs > siteSecs)
            add("web", browserSecs - siteSecs);
        return Object.keys(sums).map(id => ({
                    id: id,
                    value: sums[id]
                })).filter(e => e.value > 0).sort((a, b) => b.value - a.value);
    }

    // The bars under the total: today's 24 hours, or the week's 7 days, in seconds
    function bars(range: string): var {
        if (range === "week")
            return root.keysFor("week").map(k => {
                const s = root.days[k]?.screen ?? {};
                return Object.values(s).reduce((a, v) => a + v, 0);
            });
        return root.days[root.dayKey(0)]?.hours ?? new Array(24).fill(0);
    }

    // NOTE(fork): one hour of today minute by minute: [secs x 60], and which apps each minute went
    // on. Only recorded since the tracker started keeping minutes, so an hour from before has its
    // total (hours) but nothing here; hasMinutes says which
    function minutesFor(hour: int): var {
        const mins = root.days[root.dayKey(0)]?.minutes ?? {};
        const out = new Array(60).fill(0);
        for (let m = 0; m < 60; m++) {
            const apps = mins[hour * 60 + m];
            if (apps)
                out[m] = Object.values(apps).reduce((a, v) => a + v, 0);
        }
        return out;
    }

    function hasMinutes(hour: int): bool {
        const mins = root.days[root.dayKey(0)]?.minutes ?? {};
        for (let m = 0; m < 60; m++)
            if (mins[hour * 60 + m])
                return true;
        return false;
    }

    // [{ id, value }] for one minute of today, largest first
    function minuteApps(hour: int, minute: int): var {
        const apps = root.days[root.dayKey(0)]?.minutes?.[hour * 60 + minute] ?? {};
        return Object.keys(apps).map(id => ({
                    id: id,
                    value: apps[id]
                })).sort((a, b) => b.value - a.value);
    }

    // One app's or site's hours of the day (in seconds), for today or summed over the last week
    function hoursFor(id: string, range: string): var {
        const out = new Array(24).fill(0);
        const field = root.isSite(id) ? "siteHours" : "appHours";
        const key = root.isSite(id) ? root.domainOf(id) : id;
        for (const k of root.keysFor(range)) {
            const h = root.days[k]?.[field]?.[key];
            if (Array.isArray(h))
                for (let i = 0; i < 24; i++)
                    out[i] += h[i] ?? 0;
        }
        return out;
    }

    // One app's or site's screen time on each of the last 7 days, oldest first
    function daysFor(id: string): var {
        const field = root.isSite(id) ? "sites" : "screen";
        const key = root.isSite(id) ? root.domainOf(id) : id;
        return root.keysFor("week").map(k => root.days[k]?.[field]?.[key] ?? 0);
    }

    function screenFor(id: string, range: string): real {
        const field = root.isSite(id) ? "sites" : "screen";
        const key = root.isSite(id) ? root.domainOf(id) : id;
        return root.keysFor(range).reduce((a, k) => a + (root.days[k]?.[field]?.[key] ?? 0), 0);
    }

    function energyFor(id: string, range: string): real {
        return root.keysFor(range).reduce((a, k) => a + (root.days[k]?.power?.[id] ?? 0), 0);
    }

    // Average draw in W over the time the app was drawing anything on battery, or -1 if unknown
    function wattsFor(id: string, range: string): real {
        let wh = 0;
        let secs = 0;
        for (const k of root.keysFor(range)) {
            wh += root.days[k]?.power?.[id] ?? 0;
            secs += root.days[k]?.powerSecs?.[id] ?? 0;
        }
        return secs >= 30 ? wh * 3600 / secs : -1;
    }

    // The whole machine's average draw on battery over the range, or -1
    function averageWatts(range: string): real {
        let wh = 0;
        let secs = 0;
        for (const k of root.keysFor(range)) {
            const p = root.days[k]?.power ?? {};
            for (const app in p)
                wh += p[app];
            secs += root.days[k]?.batterySecs ?? 0;
        }
        return secs >= 30 ? wh * 3600 / secs : -1;
    }

    // The hour of the day with the most use, or -1
    function peakHour(hours: var): int {
        let best = -1;
        let max = 0;
        for (let i = 0; i < hours.length; i++) {
            if (hours[i] > max) {
                max = hours[i];
                best = i;
            }
        }
        return best;
    }

    function formatWatts(w: real): string {
        if (w < 0)
            return "";
        return w < 10 ? Tr.tr("%1 W").arg(w.toFixed(1)) : Tr.tr("%1 W").arg(Math.round(w));
    }

    function entryFor(id: string): var {
        if (!id || id.startsWith("__") || root.isSite(id) || root.appCount < 0)
            return null;
        return DesktopEntries.byId(id) ?? DesktopEntries.heuristicLookup(id);
    }

    function categoryOf(id: string): string {
        if (root.isSite(id)) {
            const dom = root.domainOf(id);
            for (const site in root.siteCategories)
                if (dom === site || dom.endsWith("." + site))
                    return root.siteCategories[site];
            return "web";
        }
        if (id === "__desktop__" || id === "__system__" || id === "__idle__")
            return "system";
        const cats = root.entryFor(id)?.categories ?? [];
        const has = c => cats.indexOf(c) >= 0;
        if (has("WebBrowser"))
            return "web";
        if (has("Game"))
            return "games";
        if (has("Development") || has("IDE") || has("TerminalEmulator"))
            return "dev";
        if (has("InstantMessaging") || has("Chat") || has("Email") || has("Network") && has("Telephony"))
            return "social";
        if (has("AudioVideo") || has("Audio") || has("Video") || has("Player"))
            return "media";
        if (has("Graphics") || has("2DGraphics") || has("3DGraphics") || has("Photography"))
            return "creative";
        if (has("Office") || has("Calendar") || has("ProjectManagement") || has("TextEditor"))
            return "work";
        if (has("Education") || has("Science"))
            return "learning";
        if (has("System") || has("Settings") || has("Utility") || has("FileManager"))
            return "system";
        // Without a desktop file there is only the name to go on
        const low = id.toLowerCase();
        if (/kitty|foot|alacritty|wezterm|ghostty|code|nvim|zed|jetbrains/.test(low))
            return "dev";
        if (/discord|vesktop|slack|telegram|signal|element/.test(low))
            return "social";
        if (/firefox|chrom|zen|brave|librewolf|floorp/.test(low))
            return "web";
        if (/steam|lutris|heroic|minecraft/.test(low))
            return "games";
        if (/quickshell|thunar|nautilus|dolphin/.test(low))
            return "system";
        return "other";
    }

    function categoryName(cat: string): string {
        return root.categoryInfo[cat]?.[0] ?? cat;
    }

    function categoryIcon(cat: string): string {
        return root.categoryInfo[cat]?.[1] ?? "category";
    }

    function nameOf(id: string): string {
        if (root.isSite(id))
            return root.domainOf(id);
        if (id === "__desktop__")
            return Tr.tr("Desktop");
        if (id === "__idle__")
            return Tr.tr("Idle and screen off");
        if (id === "__system__")
            return Tr.tr("System and background");
        return root.entryFor(id)?.name || id;
    }

    function iconOf(id: string): string {
        return root.entryFor(id)?.icon ?? "";
    }

    // What an icon image shows for an app or website: the app's themed icon, or the site's
    // favicon; "" when there is neither (the material symbol is shown instead)
    function iconSource(id: string): string {
        if (root.isSite(id)) {
            const path = root.favicons[root.domainOf(id)];
            return path ? `file://${path}` : "";
        }
        const icon = root.iconOf(id);
        return icon ? Quickshell.iconPath(icon, true) : "";
    }

    // Material icon for the ones that aren't apps
    function symbolOf(id: string): string {
        if (root.isSite(id))
            return "language";
        if (id === "__desktop__")
            return "desktop_windows";
        if (id === "__idle__")
            return "bedtime";
        if (id === "__system__")
            return "settings";
        return "apps";
    }

    function duration(secs: real): string {
        const mins = Math.floor(secs / 60);
        if (mins < 1)
            return Tr.tr("under a minute");
        if (mins < 60)
            return Tr.tr("%1 min").arg(mins);
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        return m > 0 ? Tr.tr("%1 h %2 min").arg(h).arg(m) : Tr.tr("%1 h").arg(h);
    }

    // A watch set up before the tracker has written the file for the first time never fires, so
    // this picks the record up once it exists (and is a fallback for a missed change after that)
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: usageFile.reload()
    }

    FileView {
        id: usageFile

        path: `${Paths.state}/usage.json`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text());
                root.days = data.days ?? {};
                root.favicons = data.favicons ?? {};
            } catch (e) {
                root.days = {};
            }
        }
    }
}
