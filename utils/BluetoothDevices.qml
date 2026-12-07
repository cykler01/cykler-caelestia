pragma Singleton

import Quickshell

// How a Bluetooth device is shown: what it is called, and whether it is really unnamed. While no
// name is known BlueZ substitutes the device's own address as its alias, so "45-FC-31-E9-4B-33" is
// an address rather than a name, and is what the "hide unnamed devices" setting leaves out.
Singleton {
    id: root

    // The alias, else the name the device reports, else the address, so a row is never blank
    function nameOf(device: var): string {
        if (!device)
            return "";
        const alias = String(device.name ?? "").trim();
        if (alias && !isAddress(device, alias))
            return alias;
        return String(device.deviceName ?? "").trim() || String(device.address ?? "");
    }

    // A device has a name once it reports one, or carries an alias that is not just its address
    function isUnnamed(device: var): bool {
        if (!device)
            return true;
        if (String(device.deviceName ?? "").trim())
            return false;
        const alias = String(device.name ?? "").trim();
        return !alias || isAddress(device, alias);
    }

    // BlueZ writes the address with dashes in place of the colons while it has no name to use
    function isAddress(device: var, name: string): bool {
        const address = String(device?.address ?? "").replace(/[:\-]/g, "").toLowerCase();
        return address !== "" && name.replace(/[:\-]/g, "").toLowerCase() === address;
    }
}
