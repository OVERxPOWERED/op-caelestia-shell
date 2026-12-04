pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.utils

Singleton {
    id: root

    property string provider: "ollama" // "ollama" | "nvidia" | "openrouter" | "gemini" | "mock"
    property string model: "llama3.2:latest"
    property bool agentMode: false
    property bool streaming: false
    property bool ollamaOnline: false
    property var ollamaModels: ["llama3.2:latest"]
    property var keyStatus: ({
        nvidia: {
            configured: false,
            hint: ""
        },
        openrouter: {
            configured: false,
            hint: ""
        },
        gemini: {
            configured: false,
            hint: ""
        }
    })

    // Conversation state: [{ id, role, content, attachments, provider, model, streaming, error, toolCard }]
    property var messages: []
    // Pending composer attachments: [{ id, kind, name, path, sizeLabel, preview }]
    property var attachments: []
    property string statusNotice: ""

    readonly property string scriptPath: `${Quickshell.shellDir}/scripts/ai-chat.py`
    readonly property string payloadPath: `${Paths.cache}/ai-chat-payload.json`
    readonly property string activeProviderLabel: {
        switch (provider) {
        case "ollama":
            return "Ollama";
        case "nvidia":
            return "NVIDIA NIM";
        case "openrouter":
            return "OpenRouter";
        case "gemini":
            return "Gemini";
        default:
            return "Demo Mock";
        }
    }
    readonly property string activeModelShort: {
        const clean = (model || "").replace(/:latest$/, "");
        const parts = clean.split("/");
        return parts[parts.length - 1] || clean;
    }
    readonly property var providerPresets: [
        {
            id: "ollama",
            label: "Ollama (Local)",
            icon: "memory",
            defaultModel: ollamaModels.length > 0 ? ollamaModels[0] : "llama3.2:latest",
            badge: ollamaOnline ? "Live" : "Offline",
            isLive: ollamaOnline
        },
        {
            id: "nvidia",
            label: "NVIDIA NIM",
            icon: "bolt",
            defaultModel: "meta/llama-3.3-70b-instruct",
            badge: keyStatus.nvidia?.configured ? "Key saved" : "Mock UI",
            isLive: false
        },
        {
            id: "openrouter",
            label: "OpenRouter",
            icon: "hub",
            defaultModel: "anthropic/claude-3.5-sonnet",
            badge: keyStatus.openrouter?.configured ? "Key saved" : "Mock UI",
            isLive: false
        },
        {
            id: "gemini",
            label: "Google Gemini",
            icon: "auto_awesome",
            defaultModel: "gemini-2.5-flash",
            badge: keyStatus.gemini?.configured ? "Key saved" : "Mock UI",
            isLive: false
        },
        {
            id: "mock",
            label: "Demo (Mock)",
            icon: "science",
            defaultModel: "ui-preview",
            badge: "Instant",
            isLive: true
        }
    ]

    signal messageAppended
    signal streamUpdated

    function refreshModels(): void {
        if (!modelsProc.running)
            modelsProc.running = true;
    }

    function selectProvider(providerId: string, modelOverride = ""): void {
        provider = providerId;
        if (modelOverride) {
            model = modelOverride;
            return;
        }
        const preset = providerPresets.find(p => p.id === providerId);
        if (preset)
            model = preset.defaultModel;
    }

    function saveApiKey(providerId: string, keyValue: string): void {
        if (saveKeyProc.running)
            return;
        saveKeyProc.pendingPayload = JSON.stringify({
            provider: providerId,
            key: keyValue
        });
        saveKeyProc.running = true;
    }

    function attachFile(path: string): void {
        if (!path || inspectProc.running)
            return;
        inspectProc.command = ["python3", "-u", scriptPath, "inspect-file", path];
        inspectProc.running = true;
    }

    function attachFromClipboard(): void {
        if (clipboardProc.running)
            return;
        clipboardProc.running = true;
    }

    function attachSampleAsset(): void {
        const next = [...attachments, {
            id: `att-${Date.now()}-${Math.random()}`,
            kind: "text",
            name: "hyprland-context.conf",
            path: "",
            sizeLabel: "Sample",
            preview: "monitor=eDP-1,preferred,auto,1"
        }];
        attachments = next;
    }

    function removeAttachment(attId: string): void {
        attachments = attachments.filter(a => a.id !== attId);
    }

    function clearAttachments(): void {
        attachments = [];
    }

    function clearChat(): void {
        stop();
        messages = [];
        attachments = [];
        statusNotice = "";
    }

    function copyText(text: string): void {
        if (!text)
            return;
        Quickshell.execDetached(["wl-copy", "--", text]);
        Toaster.toast("Copied", "Message copied to clipboard", "content_copy", Toast.Success);
    }

    function resolveToolCard(msgId: string, approved: bool): void {
        const updated = messages.map(m => {
            if (m.id !== msgId || !m.toolCard)
                return m;
            const copy = Object.assign({}, m);
            copy.toolCard = Object.assign({}, m.toolCard, {
                status: approved ? "approved" : "denied"
            });
            return copy;
        });
        messages = updated;
        Toaster.toast(approved ? "Automation Preview" : "Action Denied", approved ? "In Phase 2 this will execute the approved tool." : "Skipped proposed action.", approved ? "check_circle" : "block", Toast.Info);
    }

    function stop(): void {
        if (chatProc.running)
            chatProc.running = false;
        if (streaming) {
            streaming = false;
            finalizeStreamingMessage(false);
        }
    }

    function finalizeStreamingMessage(hadError: bool, errorMsg = ""): void {
        if (messages.length === 0)
            return;
        const lastIdx = messages.length - 1;
        const last = messages[lastIdx];
        if (!last || last.role !== "assistant")
            return;
        const copy = Object.assign({}, last, {
            streaming: false,
            error: hadError ? errorMsg : last.error
        });
        const next = [...messages];
        next[lastIdx] = copy;
        messages = next;
        streamUpdated();
    }

    function send(rawPrompt: string): void {
        const text = (rawPrompt ?? "").trim();
        if (!text && attachments.length === 0)
            return;
        if (streaming)
            stop();

        const userAtts = [...attachments];
        attachments = [];
        statusNotice = "";

        const userMsg = {
            id: `u-${Date.now()}`,
            role: "user",
            content: text || "Analyze the attached asset(s).",
            attachments: userAtts,
            provider: provider,
            model: model,
            streaming: false,
            error: "",
            toolCard: null
        };

        const assistantMsg = {
            id: `a-${Date.now() + 1}`,
            role: "assistant",
            content: "",
            attachments: [],
            provider: provider,
            model: model,
            streaming: true,
            error: "",
            toolCard: null
        };

        const nextHistory = [...messages, userMsg, assistantMsg];
        messages = nextHistory;
        streaming = true;
        messageAppended();

        const apiMessages = nextHistory.slice(0, -1).map(m => ({
            role: m.role,
            content: m.content,
            attachments: m.attachments || []
        }));

        const payload = JSON.stringify({
            provider: provider,
            model: model,
            agentMode: agentMode,
            messages: apiMessages
        });

        chatProc.pendingPayload = payload;
        chatProc.running = true;
    }

    Component.onCompleted: refreshModels()

    Process {
        id: modelsProc

        command: ["python3", "-u", root.scriptPath, "models"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim() || "{}");
                    root.ollamaOnline = Boolean(data.ollamaOnline);
                    if (Array.isArray(data.ollamaModels) && data.ollamaModels.length > 0) {
                        root.ollamaModels = data.ollamaModels;
                        if (root.provider === "ollama" && !data.ollamaModels.includes(root.model))
                            root.model = data.ollamaModels[0];
                    }
                    if (data.keys)
                        root.keyStatus = data.keys;
                } catch (e) {
                    console.warn("AiChat models parse error:", e);
                }
            }
        }
    }

    Process {
        id: saveKeyProc

        property string pendingPayload: ""

        stdinEnabled: true
        command: ["python3", "-u", root.scriptPath, "save-key"]
        onStarted: write(`${pendingPayload}\n`)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok && res.keys) {
                        root.keyStatus = res.keys;
                        Toaster.toast("API Key Saved", "Stored securely in ~/.config/caelestia/ai-keys.json", "key", Toast.Success);
                    } else if (res.error) {
                        Toaster.toast("Key Save Failed", res.error, "error", Toast.Error);
                    }
                } catch (e) {
                    console.warn("AiChat key save parse error:", e);
                }
            }
        }
    }

    Process {
        id: inspectProc

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok) {
                        root.attachments = [...root.attachments, {
                            id: `att-${Date.now()}-${Math.random()}`,
                            kind: res.kind || "file",
                            name: res.name || "file",
                            path: res.path || "",
                            sizeLabel: res.sizeLabel || "",
                            preview: res.preview || ""
                        }];
                    } else if (res.error) {
                        root.statusNotice = res.error;
                    }
                } catch (e) {
                    console.warn("AiChat inspect parse error:", e);
                }
            }
        }
    }

    Process {
        id: clipboardProc

        command: ["python3", "-u", root.scriptPath, "clipboard-attach"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok) {
                        root.attachments = [...root.attachments, {
                            id: `att-${Date.now()}-${Math.random()}`,
                            kind: res.kind || "text",
                            name: res.name || "clipboard",
                            path: res.path || "",
                            sizeLabel: res.sizeLabel || "",
                            preview: res.preview || ""
                        }];
                        root.statusNotice = "";
                    } else {
                        root.statusNotice = res.error || "Nothing on clipboard";
                    }
                } catch (e) {
                    console.warn("AiChat clipboard parse error:", e);
                }
            }
        }
    }

    Process {
        id: chatProc

        property string pendingPayload: ""

        stdinEnabled: true
        command: ["python3", "-u", root.scriptPath, "chat"]
        onStarted: write(`${pendingPayload}\n`)
        onExited: {
            if (root.streaming) {
                root.streaming = false;
                root.finalizeStreamingMessage(false);
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const trimmed = line.trim();
                if (!trimmed)
                    return;
                try {
                    const ev = JSON.parse(trimmed);
                    if (root.messages.length === 0)
                        return;
                    const lastIdx = root.messages.length - 1;
                    const last = root.messages[lastIdx];
                    if (!last || last.role !== "assistant")
                        return;

                    if (ev.type === "delta" && ev.text) {
                        const updated = Object.assign({}, last, {
                            content: last.content + ev.text
                        });
                        const next = [...root.messages];
                        next[lastIdx] = updated;
                        root.messages = next;
                        root.streamUpdated();
                    } else if (ev.type === "tool_preview" && ev.tool) {
                        const updated = Object.assign({}, last, {
                            toolCard: ev.tool
                        });
                        const next = [...root.messages];
                        next[lastIdx] = updated;
                        root.messages = next;
                        root.streamUpdated();
                    } else if (ev.type === "error") {
                        root.streaming = false;
                        root.finalizeStreamingMessage(true, ev.message || "Unknown error");
                    } else if (ev.type === "done") {
                        root.streaming = false;
                        root.finalizeStreamingMessage(false);
                    }
                } catch (e) {
                    console.warn("AiChat stream parse error:", e, trimmed);
                }
            }
        }
    }
}
