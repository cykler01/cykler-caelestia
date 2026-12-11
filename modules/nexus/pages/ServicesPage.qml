import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    // Lyrics backends, ordered to match config::LyricsBackend (Auto, Local, LRCLIB, NetEase)
    readonly property list<MenuItem> lyricsItems: [
        MenuItem {
            text: Tr.trCtx("Auto", "lyrics backend")
        },
        MenuItem {
            text: Tr.trCtx("Local", "lyrics backend")
        },
        MenuItem {
            text: "LRCLIB"
        },
        MenuItem {
            text: "NetEase"
        }
    ]

    // GPU types, ordered to match config::GpuType (Auto, Nvidia, Generic, None)
    readonly property list<MenuItem> gpuItems: [
        MenuItem {
            text: Tr.trCtx("Auto", "gpu type")
        },
        MenuItem {
            text: "NVIDIA"
        },
        MenuItem {
            text: Tr.trCtx("Generic", "gpu type")
        },
        MenuItem {
            text: Tr.trCtx("None", "gpu type")
        }
    ]

    // NOTE(fork): where the builds card and the notch's build bubble look, ordered to match
    // root.buildModes
    readonly property list<MenuItem> buildModeItems: [
        MenuItem {
            text: Tr.trCtx("Auto", "website builds source")
        },
        MenuItem {
            text: Tr.tr("GitHub Actions")
        },
        MenuItem {
            text: Tr.tr("Commit checks")
        }
    ]
    readonly property list<string> buildModes: ["auto", "actions", "checks"]

    title: Tr.tr("Services")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Detected running players, used as default-player options
        Variants {
            id: playerVariants

            model: [...new Set(Players.list.map(p => Players.getIdentity(p)).filter(id => id))]

            MenuItem {
                required property string modelData

                text: modelData
                icon: modelData === GlobalConfig.services.defaultPlayer ? "check" : ""
                activeIcon: "music_note"
            }
        }

        // Notifications
        SectionHeader {
            first: true
            text: Tr.tr("Notifications")
        }

        NavRow {
            first: true
            last: true
            icon: "notifications"
            text: Tr.tr("Notifications")
            subtext: Tr.tr("Notifications, toasts, timeouts")
            onClicked: root.nState.openSubPage(1)
        }

        // NOTE(fork): the screen's colour temperature, through hyprsunset. Off unless the daemon is
        // installed, which the subtext says rather than the toggle silently doing nothing
        SectionHeader {
            text: Tr.tr("Display")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Night light")
            subtext: HyprSunset.available ? Tr.tr("Warm the screen's colour temperature") : Tr.tr("Needs hyprsunset installed")
            checked: HyprSunset.active
            onToggled: HyprSunset.setEnabled(checked)
        }

        SliderRow {
            last: true
            icon: "routine"
            label: Tr.tr("Temperature")
            valueLabel: `${HyprSunset.temperature}K`
            value: HyprSunset.temperature
            from: HyprSunset.minTemperature
            to: HyprSunset.maxTemperature
            stepSize: HyprSunset.step
            onMoved: v => HyprSunset.setTemperature(Math.round(v / HyprSunset.step) * HyprSunset.step)
        }

        // Polling
        SectionHeader {
            text: Tr.tr("Polling")
        }

        StepperRow {
            first: true
            label: Tr.tr("Media refresh")
            // TRANSLATORS: ms is the millisecond unit, leave it untranslated
            subtext: Tr.tr("How often the media position updates (ms)")
            value: GlobalConfig.dashboard.mediaUpdateInterval
            from: 100
            to: 2000
            stepSize: 50
            onMoved: v => GlobalConfig.dashboard.mediaUpdateInterval = v
        }

        StepperRow {
            label: Tr.tr("System stats refresh")
            // TRANSLATORS: CPU and GPU are hardware abbreviations, leave them untranslated
            subtext: Tr.tr("CPU, memory and GPU update interval (seconds)")
            value: GlobalConfig.dashboard.resourceUpdateInterval / 1000
            from: 0.5
            to: 10
            stepSize: 0.5
            onMoved: v => GlobalConfig.dashboard.resourceUpdateInterval = Math.round(v * 1000)
        }

        StepperRow {
            last: true
            label: Tr.tr("Wi-Fi rescan")
            subtext: Tr.tr("How often available networks are rescanned (seconds)")
            value: GlobalConfig.nexus.networkRescanInterval / 1000
            from: 5
            to: 120
            stepSize: 5
            onMoved: v => GlobalConfig.nexus.networkRescanInterval = Math.round(v * 1000)
        }

        // Media & lyrics
        SectionHeader {
            text: Tr.tr("Media & lyrics")
        }

        SelectRow {
            first: true
            label: Tr.tr("Lyrics backend")
            subtext: Tr.tr("Source used to fetch synced lyrics")
            menuItems: root.lyricsItems
            active: root.lyricsItems[Lyrics.preferredBackend] ?? root.lyricsItems[0]
            onSelected: item => Lyrics.preferredBackend = root.lyricsItems.indexOf(item)
        }

        // NOTE(fork): word-by-word timing from Spicy Lyrics, for Spotify tracks. Tried before the
        // source above whenever there is a key; a track it hasn't timed word by word falls back to
        // that source as usual. The key is kept in a file of its own (~/.config/caelestia/
        // spicylyrics.key), not in the config, and is never shown back here
        TextFieldRow {
            // SEARCH: spicy lyrics word by word karaoke syllable timed key
            label: Tr.tr("Spicy Lyrics key")
            subtext: {
                switch (Lyrics.spicyStatus) {
                case "noKey":
                    return Tr.tr("Add a key for word-by-word lyrics on Spotify tracks");
                case "untried":
                    return Tr.tr("Key saved. Used with the next Spotify track that plays");
                case "working":
                    return Tr.tr("Working: Spotify tracks are timed word by word where Spicy Lyrics has them");
                case "refused":
                    return Tr.tr("Key refused: %1").arg(Lyrics.spicyMessage || Tr.tr("get the current key from your Spicy Lyrics dashboard"));
                case "unreachable":
                    return Tr.tr("Couldn't reach Spicy Lyrics; using the source above for now");
                }
                return "";
            }
            placeholderText: Lyrics.spicyStatus === "noKey" ? Tr.tr("Paste your key") : Tr.tr("Paste a new key to replace it")
            Component.onCompleted: field.echoMode = TextInput.Password
            onEditingFinished: v => {
                if (v.trim() !== "") {
                    Lyrics.setSpicyKey(v);
                    field.text = "";
                }
            }
        }

        SelectRow {
            last: true
            label: Tr.tr("Default player")
            subtext: Tr.tr("Preferred media player when several are open")
            menuItems: playerVariants.instances
            active: menuItems.find(i => i.text === GlobalConfig.services.defaultPlayer) ?? null
            fallbackIcon: "music_note"
            fallbackText: GlobalConfig.services.defaultPlayer || Tr.trCtx("Auto", "default media player")
            onSelected: item => GlobalConfig.services.defaultPlayer = item.text
        }

        // Input increments
        SectionHeader {
            text: Tr.tr("Input increments")
        }

        StepperRow {
            first: true
            // SEARCH: scroll increment audio
            label: Tr.tr("Volume step")
            subtext: Tr.tr("Amount the volume changes per scroll (%)")
            value: Math.round(GlobalConfig.services.audioIncrement * 100)
            from: 1
            to: 50
            stepSize: 1
            onMoved: v => GlobalConfig.services.audioIncrement = v / 100
        }

        StepperRow {
            label: Tr.tr("Brightness step")
            subtext: Tr.tr("Amount the brightness changes per scroll (%)")
            value: Math.round(GlobalConfig.services.brightnessIncrement * 100)
            from: 1
            to: 50
            stepSize: 1
            onMoved: v => GlobalConfig.services.brightnessIncrement = v / 100
        }

        StepperRow {
            last: true
            // SEARCH: loudness limit overamplify
            label: Tr.tr("Max volume")
            subtext: Tr.tr("Upper limit for output volume (%)")
            value: Math.round(GlobalConfig.services.maxVolume * 100)
            from: 50
            to: 200
            stepSize: 5
            onMoved: v => GlobalConfig.services.maxVolume = v / 100
        }

        // Service tuning
        SectionHeader {
            text: Tr.tr("Service tuning")
        }

        StepperRow {
            first: true
            // TRANSLATORS: bars of a spectrum analyser, not the taskbar
            // SEARCH: visualizer spectrum analyser cava
            label: Tr.tr("Visualiser bars")
            subtext: Tr.tr("Number of bars in the audio visualisers")
            value: GlobalConfig.services.visualiserBars
            from: 10
            to: 120
            stepSize: 2
            onMoved: v => GlobalConfig.services.visualiserBars = v
        }

        ToggleRow {
            // SEARCH: automatic theme wallpaper
            text: Tr.tr("Smart colour scheme")
            subtext: Tr.tr("Derive theme mode and variant from the wallpaper")
            checked: GlobalConfig.services.smartScheme
            onToggled: GlobalConfig.services.smartScheme = checked
        }

        SelectRow {
            last: true
            label: Tr.tr("GPU")
            subtext: Gpu.name ? Tr.tr("Monitoring: %1").arg(Gpu.name) : Tr.tr("Override for GPU type")
            menuOnTop: true
            menuItems: root.gpuItems
            active: root.gpuItems[GlobalConfig.services.gpuType]
            onSelected: item => GlobalConfig.services.gpuType = root.gpuItems.indexOf(item)
        }

        // NOTE(fork): the website build watcher (services/Builds.qml), kept in its own state file
        // rather than the config, as it always has been
        SectionHeader {
            text: Tr.tr("Website builds")
        }

        TextFieldRow {
            first: true
            // SEARCH: github actions cloudflare pages vercel netlify deploy repository build watcher
            label: Tr.tr("Repository")
            subtext: {
                switch (Builds.error) {
                case "missing":
                    return Tr.tr("Install the GitHub CLI (`gh`) to follow builds");
                case "repo":
                    return Tr.tr("Can't find %1, or your GitHub account can't see it").arg(Builds.repo);
                case "auth":
                    return Tr.tr("Sign in with `gh auth login` first");
                case "network":
                    return Tr.tr("Couldn't reach GitHub");
                }
                if (!Builds.loaded)
                    return Tr.tr("The repository whose builds the card and the notch follow");
                if (!Builds.latest)
                    return Tr.tr("No builds found yet");
                return Tr.tr("Following %1 · last build %2, %3").arg(Builds.source === "checks" ? Builds.latest.workflow || Tr.tr("commit checks") : Tr.tr("GitHub Actions")).arg(Builds.statusLabel(Builds.latest).toLowerCase()).arg(Builds.agoLabel(Builds.latest));
            }
            value: Builds.repo
            placeholderText: "owner/name"
            onEditingFinished: v => Builds.setRepo(v.trim())
        }

        SelectRow {
            last: true
            label: Tr.tr("Builds from")
            subtext: Tr.tr("Auto reads GitHub Actions, and for a site built elsewhere (Cloudflare Pages, Vercel, Netlify) the checks those report on each commit")
            menuItems: root.buildModeItems
            active: root.buildModeItems[Math.max(0, root.buildModes.indexOf(Builds.mode))]
            onSelected: item => Builds.setMode(root.buildModes[root.buildModeItems.indexOf(item)])
        }

        // Discord rich presence
        SectionHeader {
            text: Tr.tr("Discord rich presence")
        }

        NavRow {
            first: true
            last: true
            icon: "headphones"
            text: Tr.tr("Discord rich presence")
            subtext: Tr.tr("Album art, status text, elapsed time")
            onClicked: root.nState.openSubPage(2)
        }
    }
}
