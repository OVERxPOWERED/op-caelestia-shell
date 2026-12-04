pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Power & idle")

    function matchesAction(idleAction: var, actions: list<string>): bool {
        if (typeof idleAction === "string")
            return actions.includes(idleAction);
        if (Array.isArray(idleAction))
            return idleAction.some(a => actions.includes(a));
        return false;
    }

    function getTimeout(actions: list<string>, defaultSec: int): int {
        const vals = GlobalConfig.general.idle.timeouts.values;
        for (let i = 0; i < vals.length; i++) {
            const item = vals[i];
            if (matchesAction(item.idleAction, actions))
                return item.timeout;
        }
        return defaultSec;
    }

    function updateTimeout(actions: list<string>, seconds: int, fallbackAction: var, returnAct: string): void {
        const timeouts = GlobalConfig.general.idle.timeouts;
        const vals = timeouts.values;
        for (let i = 0; i < vals.length; i++) {
            if (matchesAction(vals[i].idleAction, actions)) {
                vals[i].timeout = seconds;
                return;
            }
        }
        const entry = {
            idleAction: fallbackAction,
            timeout: seconds
        };
        if (returnAct)
            entry.returnAction = returnAct;
        timeouts.insert(entry);
    }

    ColumnLayout {
        anchors.horizontalCenter: parent?.horizontalCenter
        anchors.top: parent?.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Battery
        SectionHeader {
            first: true
            text: qsTr("Battery management")
        }

        StepperRow {
            first: true
            last: true
            label: qsTr("Critical hibernate level")
            subtext: qsTr("Battery percentage that triggers automatic hibernation (%)")
            value: GlobalConfig.general.battery.criticalLevel
            from: 1
            to: 15
            stepSize: 1
            onMoved: v => GlobalConfig.general.battery.criticalLevel = v
        }

        // Idle & Sleep
        SectionHeader {
            text: qsTr("Idle & Sleep")
        }

        ToggleRow {
            first: true
            text: qsTr("Inhibit sleep during audio")
            subtext: qsTr("Keep system awake while media or music is playing")
            checked: GlobalConfig.general.idle.inhibitWhenAudio
            onToggled: GlobalConfig.general.idle.inhibitWhenAudio = checked
        }

        ToggleRow {
            text: qsTr("Inhibit sleep when plugged in")
            subtext: qsTr("Keep system awake while charging on AC power")
            checked: GlobalConfig.general.idle.inhibitWhenCharging
            onToggled: GlobalConfig.general.idle.inhibitWhenCharging = checked
        }

        ToggleRow {
            last: true
            text: qsTr("Lock before sleep")
            subtext: qsTr("Automatically lock the session before system suspends")
            checked: GlobalConfig.general.idle.lockBeforeSleep
            onToggled: GlobalConfig.general.idle.lockBeforeSleep = checked
        }

        // Timeouts
        SectionHeader {
            text: qsTr("Inactivity timeouts")
        }

        StepperRow {
            first: true
            label: qsTr("Lock screen timeout")
            subtext: qsTr("Minutes of inactivity before locking the screen")
            value: Math.round(root.getTimeout(["lock"], 180) / 60)
            from: 1
            to: 60
            stepSize: 1
            onMoved: v => root.updateTimeout(["lock"], Math.round(v) * 60, "lock", "")
        }

        StepperRow {
            label: qsTr("Display turn-off (DPMS)")
            subtext: qsTr("Minutes of inactivity before turning displays off")
            value: Math.round(root.getTimeout(["dpms off"], 300) / 60)
            from: 1
            to: 120
            stepSize: 1
            onMoved: v => root.updateTimeout(["dpms off"], Math.round(v) * 60, "dpms off", "dpms on")
        }

        StepperRow {
            last: true
            label: qsTr("Suspend / Hibernate timeout")
            subtext: qsTr("Minutes of inactivity before putting system to sleep")
            value: Math.round(root.getTimeout(["suspendThenHibernate", "suspend-then-hibernate", "suspend", "hibernate"], 600) / 60)
            from: 2
            to: 240
            stepSize: 2
            onMoved: v => root.updateTimeout(["suspendThenHibernate", "suspend-then-hibernate", "suspend", "hibernate"], Math.round(v) * 60, ["suspendThenHibernate"], "")
        }
    }
}
