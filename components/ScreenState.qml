import Quickshell

PersistentProperties {
    required property ShellScreen modelData

    // Drawer visibilities
    property bool bar
    property bool osd
    property bool session
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar
    property bool dock
    property bool overview
    property bool quicknote
    property bool clipboard

    // The bar is always in view here: not hidden, set to appear on hover or behind a full screen window
    property bool barFixed

    property var launcherPickCallback: undefined
    property string launcherInitialSearch: ""
    property bool launcherAiMode: false
    property bool _bulkUpdating: false

    // Overview swipe: how open the overview is while fingers drag it (0 to 1), or -1 when they do not
    property bool overviewDragging: false
    property real overviewDrag: -1

    // Dashboard state
    property int dashboardTab
    property date dashboardDate: new Date()
    property bool freezeFocus

    function toggleAll(): void {
        const open = !(launcher || dashboard || osd || utilities);
        _bulkUpdating = true;
        if (open) {
            dock = false;
            overview = false;
            quicknote = false;
            session = false;
            clipboard = false;
        }
        utilities = open;
        osd = open;
        dashboard = open;
        launcher = open;
        _bulkUpdating = false;
    }

    onClipboardChanged: {
        if (clipboard) {
            dock = false;
            overview = false;
            launcher = false;
            dashboard = false;
            session = false;
            quicknote = false;
        }
    }

    onQuicknoteChanged: {
        if (quicknote) {
            dock = false;
            overview = false;
            launcher = false;
            dashboard = false;
            session = false;
            clipboard = false;
        }
    }

    onLauncherChanged: {
        if (!launcher)
            launcherPickCallback = undefined;
        else if (!_bulkUpdating) {
            dock = false;
            overview = false;
            quicknote = false;
            dashboard = false;
            session = false;
            clipboard = false;
        }
    }

    onOverviewChanged: {
        if (overview) {
            launcher = false;
            quicknote = false;
            clipboard = false;
            dashboard = false;
            session = false;
        }
    }

    onDashboardChanged: {
        if (dashboard && !_bulkUpdating) {
            launcher = false;
            overview = false;
            session = false;
        }
    }

    onSessionChanged: {
        if (session) {
            launcher = false;
            overview = false;
            dashboard = false;
        }
    }
}
