pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// On/off switches for features this shell adds on top of upstream. Stored as state, so turning one
// off never touches shell.json.
Singleton {
    id: root

    property bool searchEverything: true
    property bool liveActivities: true
    property bool themeSpread: true

    function set(key: string, on: bool): void {
        root[key] = on;
        file.setText(JSON.stringify({
            searchEverything: searchEverything,
            liveActivities: liveActivities,
            themeSpread: themeSpread
        }, null, 4));
    }

    FileView {
        id: file

        path: `${Paths.state}/features.json`
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text());
                for (const key of ["searchEverything", "liveActivities", "themeSpread"])
                    if (typeof data[key] === "boolean")
                        root[key] = data[key];
            } catch (e) {
                console.warn(`Features: ignoring unreadable state: ${e}`);
            }
        }
    }
}
