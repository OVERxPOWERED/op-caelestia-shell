pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> providerItems: [
        MenuItem {
            text: "NVIDIA NIM"
            value: "nvidia"
            icon: "bolt"
        },
        MenuItem {
            text: "Ollama (Local)"
            value: "ollama"
            icon: "memory"
        },
        MenuItem {
            text: "OpenRouter"
            value: "openrouter"
            icon: "hub"
        },
        MenuItem {
            text: "Google Gemini"
            value: "gemini"
            icon: "auto_awesome"
        }
    ]

    readonly property list<MenuItem> safetyItems: [
        MenuItem {
            text: Tr.tr("Standard (Confirm Ring 3)")
            value: "standard"
            icon: "shield"
        },
        MenuItem {
            text: Tr.tr("Strict (Confirm Ring 2 & 3)")
            value: "strict"
            icon: "verified_user"
        },
        MenuItem {
            text: Tr.tr("Autonomous (No prompts)")
            value: "autonomous"
            icon: "bolt"
        }
    ]

    title: Tr.tr("AI & automation")

    Component.onCompleted: AiChat.refreshModels()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // =========================================================================
        // Provider & Custom Model Naming
        // =========================================================================
        SectionHeader {
            first: true
            text: Tr.tr("Provider & Models")
        }

        SelectRow {
            id: providerRow

            first: true
            label: Tr.tr("Default AI provider")
            subtext: Tr.tr("Backend used when opening AI chat in the launcher")
            menuItems: root.providerItems
            onSelected: item => AiChat.selectProvider(item.value)

            Binding {
                target: providerRow
                property: "active"
                value: root.providerItems.find(i => i.value === AiChat.provider) ?? root.providerItems[0]
            }
        }

        TextFieldRow {
            id: nvidiaModelRow

            label: Tr.tr("NVIDIA NIM model name")
            subtext: Tr.tr("Name any NVIDIA NIM model ID (e.g. nvidia/nemotron-3.5-super-vl-120b-a12b)")
            placeholderText: "nvidia/nemotron-3.5-super-vl-120b-a12b"
            value: AiChat.nvidiaModel
            onEditingFinished: val => {
                if (val.trim())
                    AiChat.setModelForProvider("nvidia", val);
            }
        }

        SelectRow {
            id: nvidiaPresetRow

            label: Tr.tr("Saved NVIDIA models")
            subtext: Tr.tr("Quick-switch between your saved or discovered NIM models")
            fallbackText: AiChat.nvidiaModel
            menuItems: nvidiaModelVariants.instances
            onSelected: item => AiChat.setModelForProvider("nvidia", item.value)

            Binding {
                target: nvidiaPresetRow
                property: "active"
                value: nvidiaModelVariants.instances.find(i => i.value === AiChat.nvidiaModel) ?? null
            }

            Variants {
                id: nvidiaModelVariants

                model: {
                    const merged = [...AiChat.customNvidiaModels];
                    for (const m of AiChat.nvidiaCatalogModels) {
                        if (!merged.includes(m))
                            merged.push(m);
                    }
                    return merged;
                }

                MenuItem {
                    required property string modelData

                    text: modelData
                    value: modelData
                    icon: modelData === AiChat.nvidiaModel ? "check" : ""
                }
            }
        }

        RowButton {
            icon: "cloud_sync"
            text: AiChat.fetchingNvidiaModels ? Tr.tr("Fetching NVIDIA NIM catalog…") : Tr.tr("Fetch live NVIDIA NIM models")
            subtext: AiChat.nvidiaCatalogModels.length > 0 ? Tr.tr("Loaded %1 models from integrate.api.nvidia.com").arg(AiChat.nvidiaCatalogModels.length) : Tr.tr("Query available models for your NVIDIA API key")
            disabled: !(AiChat.keyStatus.nvidia?.configured ?? false) || AiChat.fetchingNvidiaModels
            onClicked: AiChat.fetchNvidiaCatalog()
        }

        TextFieldRow {
            label: Tr.tr("OpenRouter model")
            subtext: Tr.tr("Model slug on openrouter.ai")
            placeholderText: "anthropic/claude-3.5-sonnet"
            value: AiChat.openrouterModel
            onEditingFinished: val => {
                if (val.trim())
                    AiChat.setModelForProvider("openrouter", val);
            }
        }

        TextFieldRow {
            label: Tr.tr("Gemini model")
            subtext: Tr.tr("Google Generative Language model ID")
            placeholderText: "gemini-2.5-flash"
            value: AiChat.geminiModel
            onEditingFinished: val => {
                if (val.trim())
                    AiChat.setModelForProvider("gemini", val);
            }
        }

        TextFieldRow {
            label: Tr.tr("Local Ollama model")
            subtext: AiChat.ollamaOnline ? Tr.tr("Ollama running (%1 installed)").arg(AiChat.ollamaModels.join(", ")) : Tr.tr("Ollama daemon offline")
            placeholderText: "llama3.2:latest"
            value: AiChat.ollamaModel
            onEditingFinished: val => {
                if (val.trim())
                    AiChat.setModelForProvider("ollama", val);
            }
        }

        ToggleRow {
            last: true
            text: Tr.tr("Extended reasoning (Thinking mode)")
            subtext: Tr.tr("Allow Nemotron reasoning traces before replying (slower for quick actions)")
            checked: AiChat.enableThinking
            onToggled: {
                AiChat.enableThinking = checked;
                AiChat.saveConfig();
            }
        }

        // =========================================================================
        // Cloud API Keys
        // =========================================================================
        SectionHeader {
            text: Tr.tr("API Keys (~/.config/caelestia/ai-keys.json)")
        }

        ApiKeyRow {
            first: true
            providerId: "nvidia"
            title: "NVIDIA NIM API key"
            placeholder: "nvapi-..."
            configured: AiChat.keyStatus.nvidia?.configured ?? false
            hint: AiChat.keyStatus.nvidia?.hint ?? ""
        }

        ApiKeyRow {
            providerId: "openrouter"
            title: "OpenRouter API key"
            placeholder: "sk-or-v1-..."
            configured: AiChat.keyStatus.openrouter?.configured ?? false
            hint: AiChat.keyStatus.openrouter?.hint ?? ""
        }

        ApiKeyRow {
            providerId: "gemini"
            title: "Google Gemini API key"
            placeholder: "AIza..."
            configured: AiChat.keyStatus.gemini?.configured ?? false
            hint: AiChat.keyStatus.gemini?.hint ?? ""
        }

        ApiKeyRow {
            providerId: "cloudflare_account"
            title: "Cloudflare Account ID"
            placeholder: "32-char Account ID"
            inputEchoMode: TextInput.Normal
            configured: AiChat.keyStatus.cloudflare_account?.configured ?? false
            hint: AiChat.keyStatus.cloudflare_account?.hint ?? ""
        }

        ApiKeyRow {
            last: true
            providerId: "cloudflare"
            title: "Cloudflare Workers AI Token"
            placeholder: "Workers AI API Token"
            configured: AiChat.keyStatus.cloudflare?.configured ?? false
            hint: AiChat.keyStatus.cloudflare?.hint ?? ""
        }

        // =========================================================================
        // System-Wide Automation (Sebastian Engine)
        // =========================================================================
        SectionHeader {
            text: Tr.tr("System-Wide Automation")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Enable system automation tools")
            subtext: Tr.tr("Let AI control Hyprland, apps, volume, brightness, files, and shell commands")
            checked: AiChat.agentMode
            onToggled: {
                AiChat.agentMode = checked;
                AiChat.saveConfig();
            }
        }

        SelectRow {
            id: safetyRow

            label: Tr.tr("Security & approval policy")
            subtext: Tr.tr("Controls which tool rings require Approve/Deny cards in chat")
            menuItems: root.safetyItems
            onSelected: item => {
                AiChat.safetyMode = item.value;
                AiChat.saveConfig();
            }

            Binding {
                target: safetyRow
                property: "active"
                value: root.safetyItems.find(i => i.value === AiChat.safetyMode) ?? root.safetyItems[0]
            }
        }

        ToggleRow {
            text: Tr.tr("Show tool execution trace")
            subtext: Tr.tr("Display compact action chips inside assistant messages")
            checked: AiChat.showToolTrace
            onToggled: {
                AiChat.showToolTrace = checked;
                AiChat.saveConfig();
            }
        }

        TextFieldRow {
            label: Tr.tr("Screen inspection vision model")
            subtext: Tr.tr("Multimodal VLM used when inspecting active windows or full screen")
            placeholderText: "nvidia/nemotron-3.5-super-vl-120b-a12b"
            value: AiChat.visionModel
            onEditingFinished: val => {
                if (val.trim()) {
                    AiChat.visionModel = val.trim();
                    AiChat.saveConfig();
                }
            }
        }

        TextFieldRow {
            label: Tr.tr("Companion image gen model")
            subtext: Tr.tr("Cloudflare @cf/... (10k free Neurons/day) or NVIDIA GenAI model ID")
            placeholderText: "@cf/black-forest-labs/flux-1-schnell"
            value: AiChat.imageGenModel
            onEditingFinished: val => {
                if (val.trim())
                    AiChat.setImageGenModel(val.trim());
            }
        }

        InfoRow {
            icon: "mouse"
            label: Tr.tr("Kernel input (/dev/uinput)")
            subtext: Tr.tr("Virtual mouse & keyboard driver from Sebastian")
            value: AiChat.capabilities.uinputAvailable ? Tr.tr("Ready") : Tr.tr("Unavailable")
        }

        InfoRow {
            icon: "screenshot_monitor"
            label: Tr.tr("Screen capture (grim / slurp)")
            subtext: Tr.tr("Hardware Wayland screen perception")
            value: AiChat.capabilities.grimAvailable ? Tr.tr("Ready") : Tr.tr("Missing grim")
        }

        RowButton {
            last: true
            icon: AiChat.capabilities.panicActive ? "play_arrow" : "emergency"
            text: AiChat.capabilities.panicActive ? Tr.tr("Clear emergency panic stop") : Tr.tr("Trigger emergency panic stop")
            subtext: AiChat.capabilities.panicActive ? Tr.tr("Automation is currently halted — click to resume") : Tr.tr("Immediately block all AI desktop and shell actions")
            onClicked: AiChat.togglePanic(!AiChat.capabilities.panicActive)
        }

        // =========================================================================
        // Artifacts & Storage
        // =========================================================================
        SectionHeader {
            text: Tr.tr("Artifacts & Storage")
        }

        InfoRow {
            first: true
            icon: "folder"
            label: Tr.tr("Generated documents & images")
            subtext: Tr.tr("PDFs, Markdown reports, and visuals created by AI")
            value: "~/Documents/Caelestia-AI"
        }

        RowButton {
            icon: "folder_open"
            text: Tr.tr("Open artifacts folder")
            subtext: Tr.tr("Browse generated PDFs, documents, and images")
            onClicked: AiChat.openArtifact(AiChat.capabilities.artifactsDir)
        }

        RowButton {
            icon: "history"
            text: Tr.tr("Open automation audit log")
            subtext: Tr.tr("Inspect ~/.local/state/caelestia/ai-audit.log")
            onClicked: AiChat.openArtifact(AiChat.capabilities.auditLogPath)
        }

        RowButton {
            last: true
            icon: "delete_sweep"
            text: Tr.tr("Clear AI attachment cache")
            subtext: Tr.tr("Remove cached clipboard & screenshot uploads")
            onClicked: AiChat.clearAttachmentCache()
        }

        // =========================================================================
        // Chat History Management
        // =========================================================================
        SectionHeader {
            text: Tr.tr("Chat History")
        }

        InfoRow {
            first: true
            icon: "forum"
            label: Tr.tr("Saved conversations")
            subtext: Tr.tr("Stored locally in ~/.local/state/caelestia/ai-chats.json")
            value: Tr.tr("%1 chat(s)").arg(AiChat.chats.length)
        }

        RowButton {
            last: AiChat.chats.length === 0
            icon: "delete_forever"
            text: Tr.tr("Delete all chats")
            subtext: Tr.tr("Permanently remove every saved chat conversation")
            disabled: AiChat.chats.length === 0
            onClicked: AiChat.deleteAllChats()
        }

        Repeater {
            model: AiChat.chats

            ConnectedRect {
                id: nexusChatRow

                required property int index
                required property var modelData
                readonly property int msgCount: Array.isArray(modelData.messages) ? modelData.messages.length : 0

                last: index === AiChat.chats.length - 1
                Layout.fillWidth: true
                implicitHeight: nexusChatLayout.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: nexusChatLayout

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.small

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        StyledText {
                            Layout.fillWidth: true
                            text: nexusChatRow.modelData.title || Tr.tr("New chat")
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: `${nexusChatRow.msgCount} msg(s) · ${AiChat.formatChatTime(nexusChatRow.modelData.updatedAt)} · ${(nexusChatRow.modelData.model || "").split("/").pop()}`
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                            elide: Text.ElideMiddle
                        }
                    }

                    TextButton {
                        type: ButtonBase.Tonal
                        text: Tr.tr("Clear")
                        disabled: nexusChatRow.msgCount === 0
                        onClicked: AiChat.clearChatHistory(nexusChatRow.modelData.id)
                    }

                    IconButton {
                        icon: "delete_outline"
                        type: IconButton.Text
                        font: Tokens.font.icon.small
                        onClicked: AiChat.deleteChat(nexusChatRow.modelData.id)
                    }
                }
            }
        }
    }

    component ApiKeyRow: ConnectedRect {
        id: apiRow

        required property string providerId
        required property string title
        required property string placeholder
        required property bool configured
        required property string hint
        property int inputEchoMode: TextInput.Password

        Layout.fillWidth: true
        implicitHeight: apiRowLayout.implicitHeight + Tokens.padding.medium + Math.max(0, Tokens.padding.large - apiField.verticalPadding) * 2

        RowLayout {
            id: apiRowLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.medium

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: apiRow.title
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: apiRow.configured ? Tr.tr("Configured (%1)").arg(apiRow.hint) : Tr.tr("Not configured")
                    color: apiRow.configured ? Colours.palette.m3tertiary : Colours.palette.m3outline
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            StyledTextField {
                id: apiField

                Layout.preferredWidth: Tokens.sizes.nexus.textFieldWidth
                Layout.alignment: Qt.AlignVCenter
                verticalPadding: Tokens.padding.small
                echoMode: apiRow.inputEchoMode
                placeholderText: apiRow.configured ? Tr.tr("Paste new key…") : apiRow.placeholder
                onAccepted: {
                    if (text.trim()) {
                        AiChat.saveApiKey(apiRow.providerId, text.trim());
                        text = "";
                    }
                }
            }

            TextButton {
                type: ButtonBase.Tonal
                text: apiField.text.trim() ? Tr.tr("Save") : (apiRow.configured ? Tr.tr("Clear") : Tr.tr("Save"))
                enabled: apiField.text.trim().length > 0 || apiRow.configured
                onClicked: {
                    AiChat.saveApiKey(apiRow.providerId, apiField.text.trim());
                    apiField.text = "";
                }
            }
        }
    }
}
