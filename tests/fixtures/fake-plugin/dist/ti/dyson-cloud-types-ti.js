// Test stand-in with the same layout as matterbridge-dyson-robot's generated checker.
import * as t from "ts-interface-checker";
export const DysonManifestCapability = t.enumtype({
    "ActiveFaults": "ActiveFaults",
    "Mapping": "Mapping",
    "SelfCleanV2": "SelfCleanV2",
});
export const DysonManifestFirmware = t.iface([], {
    "capabilities": t.union(t.array("DysonManifestCapability"), "null"),
});
