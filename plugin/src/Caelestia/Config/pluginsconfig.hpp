#pragma once

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

// NOTE(fork): plugins that only make sense on some hardware. Each one is off unless it is switched
// on in Nexus -> Plugins, so a feature like the GPU switcher is not offered to machines that have
// no supergfxctl to talk to
class PluginsSupergfxctl : public settings::ObjectNode {
    CONFIG_NODE(PluginsSupergfxctl, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
};

class PluginsConfig : public settings::ObjectNode {
    CONFIG_NODE(PluginsConfig, settings::ObjectNode)

    CONFIG_GLOBAL_SUBOBJECT(PluginsSupergfxctl, supergfxctl)
};

} // namespace caelestia::shell::config
