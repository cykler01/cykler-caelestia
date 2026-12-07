#pragma once

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

class NexusConfig : public settings::ObjectNode {
    CONFIG_NODE(NexusConfig, settings::ObjectNode)

    CONFIG_PROPERTY(int, wallpapersPerRow, 4)
    CONFIG_PROPERTY(int, maxNetworksShown, 5)
    CONFIG_GLOBAL_PROPERTY(int, networkRescanInterval, 15000)
    // Leave Bluetooth devices that have not reported a name out of the pairing list and the nearby
    // map. Global, so both agree on it wherever they are open
    CONFIG_GLOBAL_PROPERTY(bool, hideUnnamedBluetoothDevices, false)
};

} // namespace caelestia::shell::config
