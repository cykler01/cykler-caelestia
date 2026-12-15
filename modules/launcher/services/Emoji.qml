pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils

// NOTE(fork): the launcher's emoji picker (">emoji"), in place of the CLI's fuzzel one. It reads the
// same list the CLI keeps (`caelestia emoji` prints it: emojis with their names and tags, a few
// symbols and kaomoji, and the nerd font glyphs), once, the first time the picker is opened.
//
// The list is about 12k entries, so it isn't handed to the fzf/fuzzysort Searcher the other modes
// use: building their index over all of it is what made the picker slow. A search is one pass of
// plain substring matches instead, ranked into a few buckets and cut off at maxResults, so a
// keystroke costs a few milliseconds and the list view never gets more rows than it can show
Singleton {
    id: root

    readonly property int maxResults: 60
    readonly property int maxRecents: 24

    // [{ glyph, text, lower, symbol, onClicked }]: text is the names and tags as the list has them,
    // lower the same in lower case with a space either side, for matching whole words. symbol marks
    // the nerd font glyphs, which rank after emojis. Made once, and the rows are these themselves
    property var entries: []
    property var byGlyph: ({})
    property list<string> recents: []
    property bool loaded
    property int revision
    // What the launcher has typed, prefix and all, and the rows it gets for it. The launcher shows
    // these as its model directly, as a plain list it lays out afresh each time: its usual model
    // works out which rows to keep between searches, and with every row changing on each keystroke
    // it kept some it should have taken out, drawn over the new ones
    property string query
    readonly property var results: {
        root.revision;
        root.recents;
        return root.search(root.query);
    }

    function reload(): void {
        if (root.loaded || readList.running)
            return;
        readList.running = true;
    }

    function parse(data: string): void {
        const entries = [];
        const byGlyph = {};

        for (const line of data.split("\n")) {
            const split = line.indexOf(" ");
            if (split <= 0)
                continue;

            const glyph = line.slice(0, split);
            const text = line.slice(split + 1).trim();
            const entry = {
                glyph,
                text,
                lower: ` ${text.toLowerCase()} `,
                symbol: text.startsWith("nf-"),
                onClicked: list => root.pick(glyph, list)
            };
            entries.push(entry);
            if (!(glyph in byGlyph))
                byGlyph[glyph] = entry;
        }

        root.entries = entries;
        root.byGlyph = byGlyph;
        root.loaded = true;
        root.revision++;
    }

    function search(searchText: string): var {
        if (!root.loaded)
            return [];

        const prefix = `${GlobalConfig.launcher.actionPrefix}emoji`;
        const query = searchText.startsWith(`${prefix} `) ? searchText.slice(prefix.length + 1).trim().toLowerCase() : "";

        // Nothing typed yet: the ones picked lately, then the list from the top
        if (!query) {
            const results = [];
            const seen = new Set();
            for (const glyph of root.recents) {
                const entry = root.byGlyph[glyph];
                if (entry && !seen.has(glyph)) {
                    seen.add(glyph);
                    results.push(entry);
                }
            }
            for (const entry of root.entries) {
                if (results.length >= root.maxResults)
                    break;
                if (!seen.has(entry.glyph)) {
                    seen.add(entry.glyph);
                    results.push(entry);
                }
            }
            return results;
        }

        // Every word typed has to be in the entry somewhere. Ranked by how the first one matches: as
        // the whole first word of the name, the start of it, a whole word anywhere, the start of any
        // word, or inside one ("fire" puts 🔥 before 🧑‍🚒). The nerd font glyphs go after emojis and
        // symbols in each case, as their names match almost anything
        const words = query.split(/\s+/);
        const first = words[0];
        const buckets = [[], [], [], [], [], [], [], [], [], []];

        for (const entry of root.entries) {
            const lower = entry.lower;
            const at = lower.indexOf(first);
            if (at < 0 || entry.glyph === first)
                continue;

            let matches = true;
            for (let i = 1; i < words.length; i++) {
                if (!lower.includes(words[i])) {
                    matches = false;
                    break;
                }
            }
            if (!matches)
                continue;

            const word = ` ${first} `;
            const rank = lower.startsWith(word) ? 0 : at === 1 ? 1 : lower.includes(word) ? 2 : lower.includes(` ${first}`) ? 3 : 4;
            buckets[rank + (entry.symbol ? 5 : 0)].push(entry);
        }

        const results = [];
        for (const bucket of buckets) {
            for (const entry of bucket) {
                if (results.length >= root.maxResults)
                    return results;
                results.push(entry);
            }
        }
        return results;
    }

    function pick(glyph: string, list: var): void {
        if (list?.screenState)
            list.screenState.launcher = false;
        Quickshell.execDetached(["wl-copy", "--", glyph]);

        root.recents = [glyph, ...root.recents.filter(g => g !== glyph)].slice(0, root.maxRecents);
        store.setText(JSON.stringify(root.recents));
    }

    Process {
        id: readList

        command: ["caelestia", "emoji"]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
        onExited: exitCode => {
            if (exitCode !== 0)
                console.warn("Emoji: couldn't read the emoji list from `caelestia emoji`");
        }
    }

    FileView {
        id: store

        path: `${Paths.state}/emoji-recents.json`
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                root.recents = Array.isArray(saved) ? saved.filter(g => typeof g === "string") : [];
            } catch (e) {
                root.recents = [];
            }
        }
    }
}
