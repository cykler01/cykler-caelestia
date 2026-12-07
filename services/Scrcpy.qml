pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import Caelestia.Services
import qs.services

Singleton {
    id: root

    // adb and scrcpy are optional dependencies
    property bool available

    // Keyed by KDE Connect device id: { serial, wireless }
    property var links: ({})
    // Keyed by KDE Connect device id: true while its mirroring window is open
    property var sessions: ({})
    // Keyed by KDE Connect device id: true while connecting or starting
    property var busy: ({})
    // Whether a USB device is waiting for the "Allow USB debugging" prompt
    property bool unauthorizedUsb

    // IPv4 addresses of adb devices by serial, so the phone is only asked once
    property var serialAddresses: ({})
    property bool refreshing
    // Increases with every refresh, so results of a superseded refresh are dropped
    property int refreshGeneration
    property var sessionProcesses: ({})
    // NOTE(fork): what the mirror bar (modules/mirrorbar) has turned on for a mirrored phone,
    // keyed by device id: whether it draws where it is touched, and how far it has been turned
    property var touches: ({})
    property var rotations: ({})
    // The phone's own display size, keyed by device id: what the mirror window's proportions come
    // from, since scrcpy's own choice of window shape is not the phone's
    property var screenSizes: ({})
    // The share of the screen's height a mirror window is given: a tall phone at its own size is
    // taller than the display can sit, and scrcpy's own choice fills the whole screen
    readonly property real heightFraction: 0.45
    // Action to run once a refresh started after connecting has finished
    property var pendingConnect: null

    // Connect action waiting for the phone's service to be discovered
    property var pendingService: null
    property int watchers

    // qrencode is optional, without it pairing uses the code
    property bool qrAvailable
    // The pairing in progress: { deviceId, mode, status, error }. mode is "qr" or
    // "code". status is "waiting" for the phone, "pairing", "connecting" or "failed".
    // QR pairings also hold the name and password in the code, and its modules as
    // rows of "1" (dark) and "0" (light) in qr.
    property var pairing: null
    // The phone's pairing service, once its pairing screen is open
    readonly property var pairingService: pairing ? findService(pairing.deviceId, "pairing") : null

    // The phone has been turned a quarter round, so the mirror window is the wrong shape now
    signal rotated(string deviceId)

    signal failed(string device, string error)
    // The phone has never been paired with this computer over wireless debugging
    signal pairingRequired(string device)
    signal paired(string device)

    function fail(deviceId: string, error: string): void {
        console.warn(lc, `Screen mirroring for ${deviceId} failed: ${error}`);
        failed(deviceId, error);
    }

    function ipv4Addresses(deviceId: string): list<string> {
        const device = KdeConnect.devices.find(d => d.id === deviceId);
        return (device?.addresses ?? []).filter(a => /^\d{1,3}(\.\d{1,3}){3}$/.test(a));
    }

    function hasLink(deviceId: string): bool {
        return links[deviceId] !== undefined;
    }

    function isRunning(deviceId: string): bool {
        return sessions[deviceId] !== undefined;
    }

    function isBusy(deviceId: string): bool {
        return busy[deviceId] === true;
    }

    function setBusy(deviceId: string, value: bool): void {
        const next = Object.assign({}, busy);
        if (value)
            next[deviceId] = true;
        else
            delete next[deviceId];
        busy = next;
    }

    // Runs a command and passes { exitCode, output, error, timedOut } to the callback.
    // A phone that drops off the network can leave adb waiting for a long time, so
    // the command is stopped after the timeout.
    function run(command: list<string>, callback: var, timeout = 10000): void {
        const proc = commandComp.createObject(root, {
            command,
            callback,
            timeout
        });
        proc.running = true;
    }

    // Maps adb devices to KDE Connect devices through their network addresses.
    // Wireless serials carry the address, other devices are asked for theirs.
    function refresh(): void {
        if (!available || refreshing)
            return;

        refreshing = true;
        const generation = ++refreshGeneration;

        run(["adb", "devices"], result => {
            if (generation !== refreshGeneration)
                return;

            const ready = [];
            let unauthorized = false;

            for (const line of result.output.split("\n").slice(1)) {
                const [serial, state] = line.trim().split(/\s+/);
                if (!serial)
                    continue;
                if (state === "device")
                    ready.push(serial);
                else if (state === "unauthorized" && !isWireless(serial))
                    unauthorized = true;
            }

            unauthorizedUsb = unauthorized;
            resolveAddresses(ready, 0, generation);
        });
    }

    function isWireless(serial: string): bool {
        return /^\d{1,3}(\.\d{1,3}){3}:\d+$/.test(serial) || serial.includes("._adb-tls-connect._tcp");
    }

    function resolveAddresses(serials: list<string>, index: int, generation: int): void {
        if (generation !== refreshGeneration)
            return;

        if (index >= serials.length) {
            updateLinks(serials, generation);
            return;
        }

        const serial = serials[index];
        const direct = serial.match(/^(\d{1,3}(?:\.\d{1,3}){3}):\d+$/);

        if (direct || serialAddresses[serial]) {
            if (direct)
                cacheAddresses(serial, [direct[1]]);
            resolveAddresses(serials, index + 1, generation);
            return;
        }

        run(["adb", "-s", serial, "shell", "ip", "-4", "-o", "addr"], result => {
            // Only remember a real answer, so a phone that did not respond is asked again
            if (result.exitCode === 0 && !result.timedOut) {
                // Every IPv4 address of the phone. They are only compared with the addresses
                // KDE Connect reports, so loopback and other interfaces never match anything.
                // QML's JavaScript engine has no String.matchAll, so walk the matches with exec.
                const addresses = [];
                const pattern = /inet (\d{1,3}(?:\.\d{1,3}){3})\//g;
                let match;
                while ((match = pattern.exec(result.output)) !== null)
                    addresses.push(match[1]);
                cacheAddresses(serial, addresses);
            }
            resolveAddresses(serials, index + 1, generation);
        }, 5000);
    }

    function cacheAddresses(serial: string, addresses: list<string>): void {
        const next = Object.assign({}, serialAddresses);
        next[serial] = addresses;
        serialAddresses = next;
    }

    function updateLinks(serials: list<string>, generation: int): void {
        // A newer refresh is running and will publish its own result
        if (generation !== refreshGeneration)
            return;

        const next = {};

        for (const device of KdeConnect.devices) {
            const addresses = ipv4Addresses(device.id);
            const matches = serials.filter(s => (serialAddresses[s] ?? []).some(a => addresses.includes(a)));
            // A cable is faster and more reliable than Wi-Fi when both are there
            const serial = matches.find(s => !isWireless(s)) ?? matches[0];

            if (serial)
                next[device.id] = {
                    serial,
                    wireless: isWireless(serial)
                };
        }

        // Forget serials which are gone, so a reused serial is looked up again
        const cache = {};
        for (const serial of serials)
            if (serialAddresses[serial])
                cache[serial] = serialAddresses[serial];

        serialAddresses = cache;
        links = next;
        refreshing = false;

        // Only a refresh started after connecting can include the new device
        const pending = pendingConnect;
        if (!pending || generation < pending.generation)
            return;

        pendingConnect = null;
        setBusy(pending.deviceId, false);

        if (hasLink(pending.deviceId))
            pending.onConnected?.();
        else
            fail(pending.deviceId, Tr.tr("Connected, but could not match the phone"));
    }

    function findService(deviceId: string, kind: string): var {
        const addresses = ipv4Addresses(deviceId);
        return discovery.services.find(s => s.kind === kind && addresses.includes(s.address)) ?? null;
    }

    // Connects to the phone's wireless debugging service
    // Wireless debugging could not be used. A phone plugged in over USB and still
    // waiting for "Allow USB debugging" is the more likely fix, so point to that.
    function failWireless(deviceId: string, error: string): void {
        fail(deviceId, unauthorizedUsb ? Tr.tr("Allow USB debugging on the phone, then try again") : error);
    }

    function connect(deviceId: string, onConnected: var): void {
        if (ipv4Addresses(deviceId).length === 0) {
            failWireless(deviceId, Tr.tr("The phone is not on this network, connect it over USB instead"));
            return;
        }

        setBusy(deviceId, true);

        const service = findService(deviceId, "connect");
        if (service) {
            connectTo(deviceId, service, onConnected);
            return;
        }

        // Discovery may have only just started, so give the phone a moment to answer
        pendingService = {
            deviceId,
            onConnected
        };
        discovery.query();
        serviceWait.restart();
    }

    function connectTo(deviceId: string, service: var, onConnected: var): void {
        run(["adb", "connect", `${service.address}:${service.port}`], result => {
            if (result.timedOut) {
                setBusy(deviceId, false);
                fail(deviceId, Tr.tr("The phone did not respond"));
                return;
            }

            // adb exits with 0 even when connecting fails, so read its output
            const output = result.output.trim();
            if (!/^(already )?connected to /.test(output)) {
                setBusy(deviceId, false);
                // The phone answered on the network, so this is almost always a phone
                // which has not been paired with this computer yet
                console.info(lc, `Connecting to ${deviceId} failed, pairing needed: ${output || result.error.trim()}`);
                pairingRequired(deviceId);
                return;
            }

            // Look up the new device even if a refresh is already running. That one
            // started before connecting, so its result is dropped.
            refreshing = false;
            refresh();
            pendingConnect = {
                deviceId,
                onConnected,
                generation: refreshGeneration
            };
        }, 20000);
    }

    // The phone's screen as it is held now: its display size turned on its side for the quarters
    // that are landscape
    function sizeFor(deviceId: string): var {
        const size = screenSizes[deviceId];
        if (!size)
            return null;

        return (rotations[deviceId] ?? 0) % 2 === 1 ? {
            width: size.height,
            height: size.width
        } : size;
    }

    // Asks the phone how big its screen is, and answers either way once it has been asked, so a
    // caller waiting on it cannot be left waiting
    function refreshScreenSize(deviceId: string, callback: var): void {
        const link = links[deviceId];
        if (!link) {
            callback?.();
            return;
        }

        run(["adb", "-s", link.serial, "shell", "wm", "size"], result => {
            if (result.exitCode === 0) {
                // A phone told to render at another resolution reports both
                const lines = result.output.split("\n");
                const line = lines.find(l => l.startsWith("Override size:")) ?? lines.find(l => l.startsWith("Physical size:"));
                const match = line?.match(/(\d+)x(\d+)/);
                if (match) {
                    const next = Object.assign({}, screenSizes);
                    next[deviceId] = {
                        width: Number(match[1]),
                        height: Number(match[2])
                    };
                    screenSizes = next;
                }
            }
            callback?.();
        }, 5000);
    }

    // How tall the mirror window should be on the screen it opens on. The width follows from the
    // phone's shape
    function initialHeight(): int {
        const monitor = Hypr.focusedMonitor?.lastIpcObject;
        if (!monitor?.height)
            return 0;

        // Hyprland reports what the bar and anything else reserve as top, right, bottom, left
        const reserved = monitor.reserved ?? [];
        const usable = monitor.height - (reserved[0] ?? 0) - (reserved[2] ?? 0);
        return Math.round(usable * root.heightFraction);
    }

    function start(deviceId: string): void {
        if (!available || isRunning(deviceId) || isBusy(deviceId))
            return;

        if (!hasLink(deviceId)) {
            connect(deviceId, () => start(deviceId));
            return;
        }

        // The phone's screen shape decides the window's, so it is asked for before the window
        // opens: one that has to be corrected afterwards is one that is seen at the wrong size
        // first. Only the first start of a phone has to wait, the answer is kept after that.
        if (!screenSizes[deviceId]) {
            setBusy(deviceId, true);
            refreshScreenSize(deviceId, () => {
                setBusy(deviceId, false);
                root.spawn(deviceId);
            });
            return;
        }

        root.spawn(deviceId);
    }

    // Opens the mirror window: the share of the display it is given, in the phone's proportions
    function spawn(deviceId: string): void {
        const device = KdeConnect.devices.find(d => d.id === deviceId);
        // NOTE(fork): no window decorations, so the mirror is the phone's screen and nothing else -
        // the strip in modules/mirrorbar carries the actions a title bar would otherwise hold
        const args = ["scrcpy", "--serial", links[deviceId].serial, "--window-title", device?.name ?? "scrcpy", "--keep-active", "--window-borderless"];

        // NOTE(fork): a share of the screen's height, a share it keeps when it is turned (see the
        // mirror bar's resize), and the phone's own proportions for the width - which scrcpy does
        // not work out the way it should when only the height is given
        const height = root.initialHeight();
        const size = root.sizeFor(deviceId);
        if (size && height > 0)
            args.push("--window-width", String(Math.round(height * size.width / size.height)), "--window-height", String(height));

        const proc = sessionComp.createObject(root, {
            deviceId,
            command: args
        });

        const nextProcesses = Object.assign({}, sessionProcesses);
        nextProcesses[deviceId] = proc;
        sessionProcesses = nextProcesses;

        const nextSessions = Object.assign({}, sessions);
        nextSessions[deviceId] = true;
        sessions = nextSessions;

        proc.running = true;
    }

    // Clears what a failing callback may have left half done, so a refresh, connection
    // or pairing cannot stay stuck, and the next attempt starts clean
    function recover(): void {
        refreshing = false;
        pendingConnect = null;
        pendingService = null;
        serviceWait.stop();
        busy = {};

        if (pairing?.status === "pairing" || pairing?.status === "connecting")
            setPairing({
                status: "failed",
                error: Tr.tr("Something went wrong, try again")
            });
    }

    function setPairing(changes: var): void {
        pairing = pairing ? Object.assign({}, pairing, changes) : null;
    }

    function startPairing(deviceId: string): void {
        if (!available)
            return;

        if (qrAvailable)
            useQrCode(deviceId);
        else
            usePairingCode(deviceId);
    }

    // Waits for the phone's "Pair device with pairing code" screen, whose service
    // provides the port the code is entered for
    function usePairingCode(deviceId: string): void {
        pairing = {
            deviceId,
            mode: "code",
            status: "waiting",
            error: ""
        };
        discovery.query();
    }

    // Shows a QR code for the phone's "Pair device with QR code" screen. After scanning
    // it, the phone advertises a pairing service under the name in the code, and
    // pairing uses the password in it. Both are new for every code.
    function useQrCode(deviceId: string): void {
        const name = `caelestia-${discovery.randomToken(8)}`;
        const password = discovery.randomToken(12);
        pairing = {
            deviceId,
            mode: "qr",
            status: "waiting",
            error: "",
            name,
            password,
            qr: []
        };
        discovery.query();

        run(["qrencode", "-t", "ASCII", "-m", "0", `WIFI:T:ADB;S:${name};P:${password};;`], result => {
            if (pairing?.name !== name)
                return;

            const qr = result.exitCode === 0 ? parseQr(result.output) : [];
            if (qr.length === 0) {
                console.warn(lc, "Could not create the pairing QR code, using the pairing code instead");
                usePairingCode(deviceId);
                return;
            }

            setPairing({
                qr
            });
        });
    }

    // qrencode -t ASCII draws each module as two characters, "##" for dark ones
    function parseQr(text: string): list<string> {
        const rows = text.split("\n").filter(line => line.length > 0).map(line => {
            let row = "";
            for (let i = 0; i + 1 < line.length; i += 2)
                row += line[i] === "#" ? "1" : "0";
            return row;
        });

        // A QR code is square, anything else means the output was not understood
        return rows.length > 0 && rows.every(row => row.length === rows.length) ? rows : [];
    }

    // Pairs once the phone advertises the service named in the QR code
    function checkQrPairing(): void {
        const current = pairing;
        if (current?.mode !== "qr" || current.status !== "waiting" || current.qr.length === 0)
            return;

        const service = discovery.services.find(s => s.kind === "pairing" && s.name === current.name);
        if (service)
            pairWith(current, service, current.password);
    }

    function submitPairingCode(code: string): void {
        const current = pairing;
        const service = pairingService;
        if (current?.mode !== "code" || !service || !/^\d{6}$/.test(code) || current.status === "pairing" || current.status === "connecting")
            return;

        pairWith(current, service, code);
    }

    // Pairs with the phone's pairing service using the code or the QR password, then
    // connects
    function pairWith(current: var, service: var, secret: string): void {
        setPairing({
            status: "pairing",
            error: ""
        });

        run(["adb", "pair", `${service.address}:${service.port}`, secret], result => {
            if (pairing?.deviceId !== current.deviceId)
                return;

            // Like connect, adb pair exits with 0 on failure
            if (result.timedOut || !result.output.includes("Successfully paired to")) {
                setPairing({
                    status: "failed",
                    error: result.timedOut ? Tr.tr("The phone did not respond") : (result.output.trim() || result.error.trim()).replace(/^Failed: /, "") || Tr.tr("Pairing failed")
                });
                return;
            }

            setPairing({
                status: "connecting"
            });
            paired(current.deviceId);

            connect(current.deviceId, () => {
                if (pairing?.deviceId === current.deviceId)
                    pairing = null;
            });
        }, 20000);
    }

    function cancelPairing(): void {
        pairing = null;
    }

    // Keeps discovery running while something shows mirroring controls
    function watch(): void {
        watchers++;
    }

    function unwatch(): void {
        watchers = Math.max(0, watchers - 1);
    }

    function stop(deviceId: string): void {
        const proc = sessionProcesses[deviceId];
        if (!proc)
            return;

        proc.stopped = true;
        proc.running = false;
    }

    // NOTE(fork): the pid of a session's scrcpy process, so the mirror bar can pick its window out
    // of the compositor's windows
    function sessionPid(deviceId: string): int {
        // processId is null until the process is running, and a variant rather than a number
        return Number(sessionProcesses[deviceId]?.processId ?? 0) || 0;
    }

    // The phone-side actions of the mirror bar. scrcpy has no control channel of its own, so they
    // go over the adb link the session was started on.

    // Draws where the phone is touched, on the phone's own screen as well as in the mirror
    function setTouches(deviceId: string, on: bool): void {
        const link = links[deviceId];
        if (!link)
            return;

        const next = Object.assign({}, touches);
        next[deviceId] = on;
        touches = next;

        run(["adb", "-s", link.serial, "shell", "settings", "put", "system", "show_touches", on ? "1" : "0"], result => {
            if (result.exitCode !== 0)
                console.warn(lc, `Could not ${on ? "show" : "hide"} touches on ${deviceId}: ${result.error.trim()}`);
        }, 8000);
    }

    // Turns the phone a quarter round and keeps it there, rather than leaving it to a sensor that
    // a phone lying on a desk is not going to move
    function rotate(deviceId: string): void {
        const link = links[deviceId];
        if (!link)
            return;

        const rotation = ((rotations[deviceId] ?? 0) + 1) % 4;
        const next = Object.assign({}, rotations);
        next[deviceId] = rotation;
        rotations = next;

        run(["adb", "-s", link.serial, "shell", "settings", "put", "system", "accelerometer_rotation", "0"], () => run(["adb", "-s", link.serial, "shell", "settings", "put", "system", "user_rotation", String(rotation)], () => {
            // The video turns with the phone, so the window that holds it is the wrong way round
            // now (the mirror bar turns it with it)
            root.rotated(deviceId);
        }, 8000), 8000);
    }

    // Takes the phone's own screenshot, at its own resolution, into the folder the shell's
    // screenshots go to. exec-out keeps it out of this side's memory: the PNG goes straight to the
    // file, with its own name for it passed through to the shell rather than pasted into a command
    function screenshot(deviceId: string): void {
        const link = links[deviceId];
        if (!link)
            return;

        const dir = `${Quickshell.env("XDG_PICTURES_DIR") || `${Quickshell.env("HOME")}/Pictures`}/Screenshots`;
        const name = `phone-${new Date().toISOString().slice(0, 19).replace(/[:T]/g, "-")}.png`;

        run(["sh", "-c", 'mkdir -p "$1" && adb -s "$0" exec-out screencap -p > "$1/$2"', link.serial, dir, name], result => {
            if (result.exitCode === 0 && !result.timedOut)
                Toaster.toast(Tr.tr("Screenshot saved"), name, "screenshot_monitor", Toast.Success);
            else
                Toaster.toast(Tr.tr("Couldn't take a screenshot"), result.error.trim() || result.output.trim(), "error", Toast.Error);
        }, 20000);
    }

    function endSession(deviceId: string): void {
        const nextProcesses = Object.assign({}, sessionProcesses);
        delete nextProcesses[deviceId];
        sessionProcesses = nextProcesses;

        const nextSessions = Object.assign({}, sessions);
        delete nextSessions[deviceId];
        sessions = nextSessions;
    }

    Component.onCompleted: {
        run(["sh", "-c", "command -v adb && command -v scrcpy"], result => {
            available = result.exitCode === 0;
            refresh();
        });
        run(["sh", "-c", "command -v qrencode"], result => qrAvailable = result.exitCode === 0);
    }

    onFailed: (device, error) => {
        // Connecting after pairing failed, so the pairing view shows why
        if (pairing?.deviceId === device && pairing.status === "connecting")
            setPairing({
                status: "failed",
                error
            });
    }
    onPairingRequired: device => {
        if (pairing?.deviceId === device && pairing.status === "connecting")
            setPairing({
                status: "failed",
                error: Tr.tr("Paired, but the phone refused the connection")
            });
    }

    Connections {
        function onDevicesChanged(): void {
            root.refresh();
        }

        target: KdeConnect
    }

    AdbDiscovery {
        id: discovery

        active: root.available && (root.watchers > 0 || root.pairing !== null || Object.keys(root.busy).length > 0)

        onServicesChanged: {
            root.checkQrPairing();

            const pending = root.pendingService;
            const service = pending ? root.findService(pending.deviceId, "connect") : null;
            if (!service)
                return;

            serviceWait.stop();
            root.pendingService = null;
            root.connectTo(pending.deviceId, service, pending.onConnected);
        }
    }

    // The phone advertises its pairing service only briefly after scanning, so ask
    // more often while a QR code is shown
    Timer {
        running: root.pairing?.mode === "qr" && root.pairing.status === "waiting"
        repeat: true
        interval: 1000
        onTriggered: discovery.query()
    }

    Timer {
        id: serviceWait

        interval: 4000
        onTriggered: {
            const pending = root.pendingService;
            if (!pending)
                return;

            root.pendingService = null;
            root.setBusy(pending.deviceId, false);
            root.failWireless(pending.deviceId, Tr.tr("Turn on wireless debugging, or USB debugging with a cable"));
        }
    }

    Component {
        id: commandComp

        Process {
            id: proc

            property var callback
            property int timeout
            property bool timedOut
            // Process has no default property, so the timer is held by a property
            property Timer timeoutTimer: Timer {
                interval: proc.timeout
                running: proc.running && proc.timeout > 0
                onTriggered: {
                    proc.timedOut = true;
                    proc.running = false;
                }
            }

            environment: ({
                    LC_ALL: "C"
                })

            stdout: StdioCollector {
                id: output
            }

            stderr: StdioCollector {
                id: error
            }

            onExited: code => { // qmllint disable signal-handler-parameters
                Qt.callLater(() => {
                    try {
                        proc.callback?.({
                            exitCode: code,
                            output: output.text ?? "",
                            error: error.text ?? "",
                            timedOut: proc.timedOut
                        });
                    } catch (exception) {
                        // Only the command name like "adb shell", as the arguments of adb pair
                        // hold the pairing code
                        const name = proc.command.filter((arg, i, args) => arg !== "-s" && args[i - 1] !== "-s").slice(0, 2).join(" ");
                        console.warn(lc, `Handling the result of ${name} failed: ${exception}`);
                        root.recover();
                    } finally {
                        proc.destroy();
                    }
                });
            }
        }
    }

    Component {
        id: sessionComp

        Process {
            id: session

            property string deviceId
            // Set when stopped from the shell, which ends scrcpy with a signal
            property bool stopped

            stderr: StdioCollector {
                id: sessionError
            }

            onExited: code => { // qmllint disable signal-handler-parameters
                Qt.callLater(() => {
                    root.endSession(session.deviceId);

                    // Closing the window exits cleanly. Otherwise show scrcpy's own error.
                    if (code !== 0 && !session.stopped) {
                        const errors = (sessionError.text ?? "").split("\n").filter(l => l.startsWith("ERROR: "));
                        const message = errors.length > 0 ? errors[errors.length - 1].slice(7) : Tr.tr("Screen mirroring stopped unexpectedly");
                        root.fail(session.deviceId, message);
                    }

                    session.destroy();
                });
            }
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.scrcpy"
        defaultLogLevel: LoggingCategory.Info
    }
}
