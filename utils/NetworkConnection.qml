pragma Singleton

import QtQuick
import Caelestia
import Caelestia.I18n
import qs.services

/**
 * NetworkConnection
 *
 * Centralized utility for network connection logic. Provides a single source of truth
 * for connecting to wireless networks, eliminating code duplication across
 * controlcenter components and bar popouts.
 *
 * Usage:
 * ```qml
 * import qs.utils
 *
 * // With Session object (controlcenter)
 * NetworkConnection.handleConnect(network, session);
 *
 * // Without Session object (bar popouts) - provide password dialog callback
 * NetworkConnection.handleConnect(network, null, (network) => {
 *     // Show password dialog
 *     root.passwordNetwork = network;
 *     root.showPasswordDialog = true;
 * });
 * ```
 */
QtObject {
    id: root

    /**
     * Handle network connection with automatic disconnection if needed.
     * If there's an active network different from the target, disconnects first,
     * then connects to the target network.
     *
     * @param network The network object to connect to (must have ssid property)
     * @param session Optional Session object (for controlcenter - must have network property with showPasswordDialog and pendingNetwork)
     * @param onPasswordNeeded Optional callback function(network) called when password is needed (for bar popouts)
     */
    function handleConnect(network, session, onPasswordNeeded): void {
        if (!network) {
            return;
        }

        // Enterprise (802.1X) or password-protected networks with no saved profile
        // need credentials up front; stay connected to the current network while
        // the user fills them in.
        if (Nmcli.needsNewPassword(network) || (Nmcli.isEnterpriseSecurity(network.security) && !Nmcli.hasSavedProfile(network.ssid))) {
            root.askForPassword(network, session, onPasswordNeeded);
            return;
        }

        if (Nmcli.active && Nmcli.active.ssid !== network.ssid) {
            Nmcli.disconnectFromNetwork();
            Qt.callLater(() => {
                root.connectToNetwork(network, session, onPasswordNeeded);
            });
        } else {
            root.connectToNetwork(network, session, onPasswordNeeded);
        }
    }

    function askForPassword(network, session, onPasswordNeeded): void {
        if (session && session.network) {
            session.network.showPasswordDialog = true;
            session.network.pendingNetwork = network;
        } else if (onPasswordNeeded) {
            onPasswordNeeded(network);
        }
    }

    /**
     * Connect to a wireless network.
     * Handles both secured and open networks, checks for saved profiles,
     * and shows password dialog if needed.
     *
     * @param network The network object to connect to (must have ssid, isSecure, bssid properties)
     * @param session Optional Session object (for controlcenter - must have network property with showPasswordDialog and pendingNetwork)
     * @param onPasswordNeeded Optional callback function(network) called when password is needed (for bar popouts)
     */
    function connectToNetwork(network, session, onPasswordNeeded): void {
        if (!network) {
            return;
        }

        // Always listen for the outcome: a saved profile can hold a stale
        // password (e.g. a router whose password was changed), and that failure must
        // lead to the password dialog instead of silently doing nothing.
        Nmcli.connectToNetwork(network.ssid, "", network.bssid, result => {
            if (result.success) {
                return;
            }

            if (result.needsPassword) {
                root.askForPassword(network, session, onPasswordNeeded);
            } else if (result.notFound) {
                Toaster.toast(Tr.tr("Network not found"), Tr.tr("%1 is out of range or not broadcasting").arg(network.ssid), "wifi_off");
            } else {
                Toaster.toast(Tr.tr("Could not connect"), Tr.tr("Connecting to %1 failed").arg(network.ssid), "wifi_off");
            }
        });
    }

    /**
     * Connect to a wireless network with a provided password.
     * Used by password dialogs when the user has already entered a password.
     *
     * @param network The network object to connect to (must have ssid, bssid properties)
     * @param password The password to use for connection
     * @param onResult Optional callback function(result) called with connection result
     */
    function connectWithPassword(network, password, onResult): void {
        if (!network) {
            return;
        }

        Nmcli.connectToNetwork(network.ssid, password || "", network.bssid || "", onResult || null);
    }
}
