pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.utils

Singleton {
    id: root

    property string provider: "nvidia" // "nvidia" | "ollama" | "openrouter" | "gemini"
    property string nvidiaModel: "nvidia/nemotron-3.5-super-vl-120b-a12b"
    property string openrouterModel: "anthropic/claude-3.5-sonnet"
    property string geminiModel: "gemini-2.5-flash"
    property string ollamaModel: "llama3.2:latest"
    property string visionModel: "nvidia/nemotron-3.5-super-vl-120b-a12b"
    property string imageGenModel: "@cf/black-forest-labs/flux-1-schnell"

    property var customNvidiaModels: [
        "nvidia/nemotron-3.5-super-vl-120b-a12b",
        "nvidia/nemotron-3.5-lightning-30b-a3b",
        "nvidia/nemotron-3-nano-omni-30b-a3b-reasoning",
        "mistralai/mistral-large-4-1t-a52b",
        "moonshotai/kimi-k3.1-pro"
    ]
    property var customImageGenModels: [
        "@cf/black-forest-labs/flux-1-schnell",
        "@cf/black-forest-labs/flux-2-dev",
        "@cf/black-forest-labs/flux-2-klein-4b",
        "@cf/leonardo/lucid-origin",
        "@cf/bytedance/stable-diffusion-xl-lightning",
        "black-forest-labs/flux.1-dev",
        "black-forest-labs/flux.1-schnell"
    ]
    property var nvidiaCatalogModels: []
    property bool fetchingNvidiaModels: false

    property bool agentMode: true
    property string safetyMode: "standard" // "strict" | "standard" | "autonomous"
    property bool enableThinking: false
    property bool showToolTrace: true

    property bool streaming: false
    property string streamingMessageId: ""
    property string streamingContent: ""
    property string _pendingDelta: ""
    property bool _warmAfterRefresh: false
    property bool ollamaOnline: false
    property var ollamaModels: ["llama3.2:latest"]
    property var capabilities: ({
        uinputAvailable: false,
        grimAvailable: false,
        slurpAvailable: false,
        sebastianPresent: false,
        panicActive: false,
        artifactsDir: `${Paths.home}/Documents/Caelestia-AI`,
        auditLogPath: ""
    })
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
        },
        cloudflare: {
            configured: false,
            hint: ""
        },
        cloudflare_account: {
            configured: false,
            hint: ""
        }
    })

    // Conversation state: [{ id, role, content, attachments, provider, model, streaming, error, toolEvents, toolCard, artifacts }]
    property var messages: []
    // Persistent multi-chat threads: [{ id, title, createdAt, updatedAt, provider, model, messages }]
    property var chats: []
    property string activeChatId: ""
    // Pending composer attachments: [{ id, kind, name, path, sizeLabel, preview }]
    property var attachments: []
    // Sent prompt history for Up/Down arrow key traversal & persistent unsent composer draft
    property var promptHistory: []
    property int historyIndex: -1
    property string draftPrompt: ""
    property string currentDraft: ""
    property string statusNotice: ""
    property bool capturing: false
    property var _captureScreenState: null
    property string _pendingCaptureMode: ""
    property var _textPasteFallback: null

    readonly property string scriptPath: `${Quickshell.shellDir}/scripts/ai-chat.py`
    readonly property string model: {
        switch (provider) {
        case "nvidia":
            return nvidiaModel;
        case "openrouter":
            return openrouterModel;
        case "gemini":
            return geminiModel;
        default:
            return ollamaModel;
        }
    }
    readonly property string activeProviderLabel: {
        switch (provider) {
        case "nvidia":
            return "NVIDIA";
        case "openrouter":
            return "OpenRouter";
        case "gemini":
            return "Gemini";
        default:
            return "Ollama";
        }
    }
    readonly property string activeModelShort: {
        const clean = (model || "").replace(/:latest$/, "");
        const parts = clean.split("/");
        return parts[parts.length - 1] || clean;
    }
    readonly property string activeImageModelShort: {
        const clean = (imageGenModel || "").trim();
        const parts = clean.split("/");
        return parts[parts.length - 1] || clean;
    }
    readonly property bool cloudflareReady: Boolean(keyStatus.cloudflare?.configured) && Boolean(keyStatus.cloudflare_account?.configured)
    readonly property var imageGenPresets: [
        {
            id: "@cf/black-forest-labs/flux-1-schnell",
            label: "CF · FLUX.1 Schnell",
            icon: "bolt",
            subtitle: "10k free Neurons/day · Fast 4-step",
            badge: cloudflareReady ? "Free" : "CF Key",
            isLive: cloudflareReady
        },
        {
            id: "@cf/black-forest-labs/flux-2-dev",
            label: "CF · FLUX.2 Dev",
            icon: "auto_awesome",
            subtitle: "10k free Neurons/day · High detail",
            badge: cloudflareReady ? "Best CF" : "CF Key",
            isLive: cloudflareReady
        },
        {
            id: "@cf/black-forest-labs/flux-2-klein-4b",
            label: "CF · FLUX.2 Klein 4B",
            icon: "flash_on",
            subtitle: "Ultra-fast distilled FLUX.2",
            badge: cloudflareReady ? "Fast" : "CF Key",
            isLive: cloudflareReady
        },
        {
            id: "@cf/leonardo/lucid-origin",
            label: "CF · Lucid Origin",
            icon: "palette",
            subtitle: "Leonardo vibrant & stylistic",
            badge: cloudflareReady ? "Style" : "CF Key",
            isLive: cloudflareReady
        },
        {
            id: "@cf/bytedance/stable-diffusion-xl-lightning",
            label: "CF · SDXL Lightning",
            icon: "brush",
            subtitle: "Lightweight 4-step SDXL",
            badge: cloudflareReady ? "Light" : "CF Key",
            isLive: cloudflareReady
        },
        {
            id: "black-forest-labs/flux.1-dev",
            label: "NVIDIA · FLUX.1 Dev",
            icon: "deployed_code",
            subtitle: "NVIDIA GenAI 30-step (may queue)",
            badge: keyStatus.nvidia?.configured ? "NVIDIA" : "No Key",
            isLive: false
        }
    ]
    readonly property var providerPresets: [
        {
            id: "nvidia",
            label: "NVIDIA NIM",
            icon: "bolt",
            defaultModel: nvidiaModel,
            badge: keyStatus.nvidia?.configured ? "Ready" : "No Key",
            isLive: Boolean(keyStatus.nvidia?.configured)
        },
        {
            id: "ollama",
            label: "Ollama (Local)",
            icon: "terminal",
            defaultModel: ollamaModel,
            badge: ollamaOnline ? "Live" : "Offline",
            isLive: ollamaOnline
        },
        {
            id: "openrouter",
            label: "OpenRouter",
            icon: "public",
            defaultModel: openrouterModel,
            badge: keyStatus.openrouter?.configured ? "Ready" : "No Key",
            isLive: Boolean(keyStatus.openrouter?.configured)
        },
        {
            id: "gemini",
            label: "Google Gemini",
            icon: "auto_awesome",
            defaultModel: geminiModel,
            badge: keyStatus.gemini?.configured ? "Ready" : "No Key",
            isLive: Boolean(keyStatus.gemini?.configured)
        }
    ]

    signal messageAppended
    signal streamUpdated

    function refreshModels(warmLocal = false): void {
        if (warmLocal)
            _warmAfterRefresh = true;
        if (!modelsProc.running)
            modelsProc.running = true;
        else if (warmLocal)
            warmOllama();
    }

    function warmOllama(): void {
        if (provider !== "ollama" || !ollamaOnline || !ollamaModel || streaming || warmOllamaProc.running)
            return;
        warmOllamaProc.command = ["python3", "-u", scriptPath, "warm-ollama", ollamaModel];
        warmOllamaProc.running = true;
    }

    function fetchNvidiaCatalog(): void {
        if (nvidiaListProc.running)
            return;
        fetchingNvidiaModels = true;
        nvidiaListProc.running = true;
    }

    function saveConfig(): void {
        saveConfigProc.pendingPayload = JSON.stringify({
            provider: provider,
            nvidiaModel: nvidiaModel,
            openrouterModel: openrouterModel,
            geminiModel: geminiModel,
            ollamaModel: ollamaModel,
            visionModel: visionModel,
            imageGenModel: imageGenModel,
            customNvidiaModels: customNvidiaModels,
            customImageGenModels: customImageGenModels,
            agentMode: agentMode,
            safetyMode: safetyMode,
            enableThinking: enableThinking,
            showToolTrace: showToolTrace
        });
        if (saveConfigProc.running) {
            saveConfigProc.resavePending = true;
            return;
        }
        saveConfigProc.running = true;
    }

    function selectProvider(providerId: string, modelOverride = ""): void {
        provider = providerId;
        if (modelOverride) {
            setModelForProvider(providerId, modelOverride);
            return;
        }
        saveConfig();
        if (providerId === "ollama")
            warmOllama();
    }

    function setModelForProvider(providerId: string, modelName: string): void {
        const clean = (modelName ?? "").trim();
        if (!clean)
            return;
        if (providerId === "nvidia") {
            nvidiaModel = clean;
            if (!customNvidiaModels.includes(clean))
                customNvidiaModels = [clean, ...customNvidiaModels];
        } else if (providerId === "openrouter") {
            openrouterModel = clean;
        } else if (providerId === "gemini") {
            geminiModel = clean;
        } else if (providerId === "ollama") {
            ollamaModel = clean;
        }
        saveConfig();
        if (providerId === "ollama")
            warmOllama();
    }

    function removeCustomNvidiaModel(modelName: string): void {
        customNvidiaModels = customNvidiaModels.filter(m => m !== modelName);
        if (nvidiaModel === modelName)
            nvidiaModel = customNvidiaModels.length > 0 ? customNvidiaModels[0] : "nvidia/nemotron-3.5-super-vl-120b-a12b";
        saveConfig();
    }

    function setImageGenModel(modelName: string): void {
        const clean = (modelName ?? "").trim();
        if (!clean)
            return;
        imageGenModel = clean;
        if (!customImageGenModels.includes(clean))
            customImageGenModels = [clean, ...customImageGenModels];
        saveConfig();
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
        if (!clipboardProc.running)
            clipboardProc.running = true;
    }

    function pasteSmart(textPasteCallback): void {
        _textPasteFallback = textPasteCallback || null;
        if (pasteCheckProc.running)
            pasteCheckProc.running = false;
        pasteCheckProc.running = true;
    }

    function startCapture(mode: string, screenState = null): void {
        if (captureProc.running)
            captureProc.running = false;
        captureDelayTimer.stop();
        _pendingCaptureMode = mode;
        _captureScreenState = screenState;
        capturing = true;
        if (screenState) {
            screenState.freezeFocus = true;
            screenState.launcher = false;
            captureDelayTimer.start();
        } else {
            captureProc.command = ["python3", "-u", scriptPath, mode === "area" ? "capture-area" : "capture-screen"];
            captureProc.running = true;
        }
    }

    function captureScreen(screenState = null): void {
        startCapture("fullscreen", screenState);
    }

    function captureArea(screenState = null): void {
        startCapture("area", screenState);
    }

    function _appendAttachment(res: var, fallbackKind: string, fallbackName: string): void {
        root.attachments = [...root.attachments, {
            id: `att-${Date.now()}-${Math.random()}`,
            kind: res.kind || fallbackKind,
            name: res.name || fallbackName,
            path: res.path || "",
            sizeLabel: res.sizeLabel || "",
            preview: res.preview || ""
        }];
        root.statusNotice = "";
    }

    function finishCapture(): void {
        const st = root._captureScreenState;
        root._captureScreenState = null;
        root.capturing = false;
        if (st) {
            st.freezeFocus = false;
            st.launcher = true;
            st.launcherAiMode = true;
        }
    }

    function removeAttachment(attId: string): void {
        attachments = attachments.filter(a => a.id !== attId);
    }

    function clearAttachments(): void {
        attachments = [];
    }

    function serializeMessages(msgs: var): var {
        if (!Array.isArray(msgs))
            return [];
        return msgs.map(m => {
            const copy = Object.assign({}, m, {
                streaming: false
            });
            if (copy.toolCard) {
                const tc = Object.assign({}, copy.toolCard);
                delete tc.resumeState;
                copy.toolCard = tc;
            }
            return copy;
        });
    }

    function saveChatsStore(): void {
        try {
            chatsFile.setText(JSON.stringify(chats, null, 2));
        } catch (e) {
            console.warn("AiChat chats save error:", e);
        }
    }

    function formatChatTime(ts: real): string {
        if (!ts)
            return "";
        const diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
        if (diffSec < 60)
            return "Just now";
        if (diffSec < 3600)
            return `${Math.floor(diffSec / 60)}m ago`;
        if (diffSec < 86400)
            return `${Math.floor(diffSec / 3600)}h ago`;
        const d = new Date(ts);
        return Qt.formatDate(d, "MMM d");
    }

    function syncActiveChat(titleHint = ""): void {
        const now = Date.now();
        const serialized = serializeMessages(messages);
        if (!activeChatId) {
            if (serialized.length === 0)
                return;
            const newId = `chat-${now}-${Math.floor(Math.random() * 10000)}`;
            const cleanTitle = (titleHint || serialized[0]?.content || "New chat").replace(/\s+/g, " ").trim().slice(0, 48) || "New chat";
            const entry = {
                id: newId,
                title: cleanTitle,
                createdAt: now,
                updatedAt: now,
                provider: provider,
                model: model,
                messages: serialized
            };
            activeChatId = newId;
            chats = [entry, ...chats].slice(0, 60);
            saveChatsStore();
            return;
        }

        const idx = chats.findIndex(c => c.id === activeChatId);
        if (idx < 0) {
            if (serialized.length === 0)
                return;
            const cleanTitle = (titleHint || serialized[0]?.content || "New chat").replace(/\s+/g, " ").trim().slice(0, 48) || "New chat";
            const entry = {
                id: activeChatId,
                title: cleanTitle,
                createdAt: now,
                updatedAt: now,
                provider: provider,
                model: model,
                messages: serialized
            };
            chats = [entry, ...chats].slice(0, 60);
            saveChatsStore();
            return;
        }

        const existing = chats[idx];
        const nextTitle = (existing.title === "New chat" || !existing.title) && (titleHint || serialized[0]?.content)
            ? (titleHint || serialized[0]?.content || "New chat").replace(/\s+/g, " ").trim().slice(0, 48)
            : existing.title;
        const updated = Object.assign({}, existing, {
            title: nextTitle || "New chat",
            updatedAt: now,
            provider: provider,
            model: model,
            messages: serialized
        });
        const rest = chats.filter((_, i) => i !== idx);
        chats = [updated, ...rest].slice(0, 60);
        saveChatsStore();
    }

    function _resetActiveSessionState(clearId: bool): void {
        deltaFlushTimer.stop();
        streamingMessageId = "";
        streamingContent = "";
        _pendingDelta = "";
        if (clearId)
            activeChatId = "";
        messages = [];
        attachments = [];
        historyIndex = -1;
        draftPrompt = "";
        currentDraft = "";
        statusNotice = "";
    }

    function newChat(): void {
        stop();
        if (messages.length > 0)
            syncActiveChat();
        _resetActiveSessionState(true);
    }

    function loadChat(chatId: string): void {
        const target = chats.find(c => c.id === chatId);
        if (!target)
            return;
        stop();
        activeChatId = target.id;
        messages = [...(target.messages || [])];
        attachments = [];
        historyIndex = -1;
        draftPrompt = "";
        statusNotice = "";
        messageAppended();
    }

    function clearChatHistory(chatId: string): void {
        if (!chatId) {
            clearChat();
            return;
        }
        const idx = chats.findIndex(c => c.id === chatId);
        if (idx >= 0) {
            const copy = Object.assign({}, chats[idx], {
                messages: [],
                updatedAt: Date.now()
            });
            const next = [...chats];
            next[idx] = copy;
            chats = next;
            saveChatsStore();
        }
        if (chatId === activeChatId) {
            stop();
            _resetActiveSessionState(false);
        }
    }

    function deleteChat(chatId: string): void {
        if (!chatId)
            return;
        chats = chats.filter(c => c.id !== chatId);
        saveChatsStore();
        if (chatId === activeChatId) {
            stop();
            _resetActiveSessionState(true);
        }
    }

    function deleteAllChats(): void {
        stop();
        chats = [];
        saveChatsStore();
        _resetActiveSessionState(true);
    }

    function clearChat(): void {
        if (activeChatId) {
            clearChatHistory(activeChatId);
            return;
        }
        stop();
        _resetActiveSessionState(false);
    }

    function resetHistoryCursor(): void {
        historyIndex = -1;
    }

    function recordPromptHistory(text: string): void {
        const clean = (text ?? "").trim();
        if (!clean)
            return;
        const next = promptHistory.length > 0 && promptHistory[promptHistory.length - 1] === clean
            ? [...promptHistory]
            : [...promptHistory, clean];
        if (next.length > 100)
            next.splice(0, next.length - 100);
        promptHistory = next;
        historyIndex = -1;
        draftPrompt = "";
        try {
            historyFile.setText(JSON.stringify(promptHistory, null, 2));
        } catch (e) {}
    }

    function navigateHistory(step: int, currentText: string): string {
        if (promptHistory.length === 0)
            return currentText;

        if (step < 0) {
            // Up: older prompt
            if (historyIndex === -1) {
                draftPrompt = currentText;
                historyIndex = promptHistory.length - 1;
            } else if (historyIndex > 0) {
                historyIndex = historyIndex - 1;
            }
            return promptHistory[historyIndex] ?? currentText;
        }

        // Down: newer prompt or restore draft
        if (historyIndex === -1)
            return currentText;
        if (historyIndex < promptHistory.length - 1) {
            historyIndex = historyIndex + 1;
            return promptHistory[historyIndex] ?? currentText;
        }
        historyIndex = -1;
        return draftPrompt;
    }

    function copyText(text: string): void {
        if (!text)
            return;
        Quickshell.execDetached(["wl-copy", "--", text]);
        Toaster.toast("Copied", "Copied to clipboard", "content_copy", Toast.Success);
    }

    function openArtifact(path: string): void {
        if (!path)
            return;
        Quickshell.execDetached(["xdg-open", path]);
    }

    function togglePanic(trigger: bool): void {
        if (panicProc.running)
            return;
        panicProc.command = ["python3", "-u", scriptPath, "panic", trigger ? "trigger" : "clear"];
        panicProc.running = true;
    }

    function clearAttachmentCache(): void {
        Quickshell.execDetached(["sh", "-c", "rm -rf ~/.cache/caelestia/ai-attachments/*"]);
        Toaster.toast("Cache Cleared", "AI attachment cache removed", "delete_sweep", Toast.Success);
    }

    function resolveToolCard(msgId: string, approved: bool): void {
        flushPendingDelta();
        let resumeState = null;
        let existingContent = "";
        const updated = messages.map(m => {
            if (m.id !== msgId || !m.toolCard)
                return m;
            resumeState = m.toolCard.resumeState || null;
            existingContent = m.content || "";
            const copy = Object.assign({}, m);
            copy.streaming = Boolean(resumeState);
            copy.toolCard = Object.assign({}, m.toolCard, {
                status: approved ? "approved" : "denied"
            });
            return copy;
        });
        messages = updated;
        if (!resumeState)
            return;

        if (streaming)
            stop();
        streamingMessageId = msgId;
        streamingContent = existingContent;
        _pendingDelta = "";
        streaming = true;
        resumeProc.pendingPayload = JSON.stringify({
            approved: approved,
            resumeState: resumeState
        });
        resumeProc.running = true;
    }

    function flushPendingDelta(): void {
        deltaFlushTimer.stop();
        if (!_pendingDelta)
            return;
        streamingContent += _pendingDelta;
        _pendingDelta = "";
        if (messages.length > 0) {
            const last = messages[messages.length - 1];
            if (last && last.role === "assistant" && last.id === streamingMessageId)
                last.content = streamingContent;
        }
        streamUpdated();
    }

    function stop(): void {
        flushPendingDelta();
        if (chatProc.running)
            chatProc.running = false;
        if (resumeProc.running)
            resumeProc.running = false;
        if (streaming) {
            streaming = false;
            finalizeStreamingMessage(false);
        }
    }

    function finalizeStreamingMessage(hadError: bool, errorMsg = ""): void {
        flushPendingDelta();
        if (messages.length === 0) {
            streamingMessageId = "";
            streamingContent = "";
            return;
        }
        const lastIdx = messages.length - 1;
        const last = messages[lastIdx];
        if (!last || last.role !== "assistant") {
            streamingMessageId = "";
            streamingContent = "";
            return;
        }
        const finalContent = last.id === streamingMessageId ? streamingContent : (last.content || "");
        streamingMessageId = "";
        streamingContent = "";
        _pendingDelta = "";
        const copy = Object.assign({}, last, {
            content: finalContent,
            streaming: false,
            error: hadError ? errorMsg : last.error
        });
        const next = [...messages];
        next[lastIdx] = copy;
        messages = next;
        syncActiveChat();
        streamUpdated();
    }

    function handleStreamLine(line: string): void {
        const trimmed = line.trim();
        if (!trimmed)
            return;
        try {
            const ev = JSON.parse(trimmed);
            if (messages.length === 0)
                return;
            const lastIdx = messages.length - 1;
            const last = messages[lastIdx];
            if (!last || last.role !== "assistant")
                return;

            if (ev.type === "delta" && ev.text) {
                if (streamingMessageId !== last.id) {
                    streamingMessageId = last.id;
                    streamingContent = last.content || "";
                }
                _pendingDelta += ev.text;
                if (streamingContent.length === 0)
                    flushPendingDelta();
                else if (!deltaFlushTimer.running)
                    deltaFlushTimer.start();
            } else if (ev.type === "tool_event" && ev.tool) {
                flushPendingDelta();
                const existing = [...(last.toolEvents || [])];
                const idx = existing.findIndex(t => t.id === ev.tool.id);
                if (idx >= 0)
                    existing[idx] = ev.tool;
                else
                    existing.push(ev.tool);
                const updated = Object.assign({}, last, {
                    content: last.id === streamingMessageId ? streamingContent : (last.content || ""),
                    toolEvents: existing
                });
                const next = [...messages];
                next[lastIdx] = updated;
                messages = next;
                streamUpdated();
            } else if (ev.type === "artifact" && ev.artifact) {
                flushPendingDelta();
                const arts = [...(last.artifacts || []), ev.artifact];
                const updated = Object.assign({}, last, {
                    content: last.id === streamingMessageId ? streamingContent : (last.content || ""),
                    artifacts: arts
                });
                const next = [...messages];
                next[lastIdx] = updated;
                messages = next;
                syncActiveChat();
                streamUpdated();
            } else if (ev.type === "tool_confirm" && ev.tool) {
                flushPendingDelta();
                const card = Object.assign({}, ev.tool, {
                    resumeState: ev.resumeState || null
                });
                const updated = Object.assign({}, last, {
                    content: last.id === streamingMessageId ? streamingContent : (last.content || ""),
                    streaming: false,
                    toolCard: card
                });
                const next = [...messages];
                next[lastIdx] = updated;
                messages = next;
                streaming = false;
                streamingMessageId = "";
                streamingContent = "";
                streamUpdated();
            } else if (ev.type === "error") {
                streaming = false;
                finalizeStreamingMessage(true, ev.message || "Unknown error");
            } else if (ev.type === "done") {
                streaming = false;
                finalizeStreamingMessage(false);
            }
        } catch (e) {
            console.warn("AiChat stream parse error:", e, trimmed);
        }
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
        if (text)
            recordPromptHistory(text);
        else {
            historyIndex = -1;
            draftPrompt = "";
        }

        const userMsg = {
            id: `u-${Date.now()}`,
            role: "user",
            content: text || "Analyze the attached asset(s).",
            attachments: userAtts,
            provider: provider,
            model: model,
            streaming: false,
            error: "",
            toolEvents: [],
            toolCard: null,
            artifacts: []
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
            toolEvents: [],
            toolCard: null,
            artifacts: []
        };

        const nextHistory = [...messages, userMsg, assistantMsg];
        deltaFlushTimer.stop();
        streamingMessageId = assistantMsg.id;
        streamingContent = "";
        _pendingDelta = "";
        messages = nextHistory;
        streaming = true;
        syncActiveChat(text || userMsg.content);
        messageAppended();

        const apiMessages = nextHistory.slice(0, -1).map(m => ({
            role: m.role,
            content: m.content,
            attachments: m.attachments || []
        }));

        chatProc.pendingPayload = JSON.stringify({
            provider: provider,
            model: model,
            imageGenModel: imageGenModel,
            agentMode: agentMode,
            safetyMode: safetyMode,
            enableThinking: enableThinking,
            messages: apiMessages
        });
        chatProc.running = true;
    }

    Component.onCompleted: refreshModels()

    FileView {
        id: historyFile

        path: `${Paths.state}/ai-prompt-history.json`
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (Array.isArray(parsed))
                    root.promptHistory = parsed.filter(x => typeof x === "string" && x.trim().length > 0).slice(-100);
            } catch (e) {}
        }
    }

    FileView {
        id: chatsFile

        path: `${Paths.state}/ai-chats.json`
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (Array.isArray(parsed)) {
                    root.chats = parsed.filter(c => c && typeof c.id === "string").map(c => Object.assign({}, c, {
                        messages: root.serializeMessages(c.messages || [])
                    }));
                }
            } catch (e) {}
        }
    }

    Process {
        id: modelsProc

        command: ["python3", "-u", root.scriptPath, "models"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim() || "{}");
                    root.ollamaOnline = Boolean(data.ollamaOnline);
                    if (Array.isArray(data.ollamaModels) && data.ollamaModels.length > 0)
                        root.ollamaModels = data.ollamaModels;
                    if (data.keys)
                        root.keyStatus = data.keys;
                    if (data.capabilities)
                        root.capabilities = data.capabilities;
                    const cfg = data.config;
                    if (cfg) {
                        if (cfg.provider) {
                            // If configured provider is nvidia without a key and ollama is online, fall back cleanly
                            if (cfg.provider === "nvidia" && !data.keys?.nvidia?.configured && data.ollamaOnline)
                                root.provider = "ollama";
                            else
                                root.provider = cfg.provider;
                        }
                        if (cfg.nvidiaModel)
                            root.nvidiaModel = cfg.nvidiaModel;
                        if (cfg.openrouterModel)
                            root.openrouterModel = cfg.openrouterModel;
                        if (cfg.geminiModel)
                            root.geminiModel = cfg.geminiModel;
                        if (cfg.ollamaModel)
                            root.ollamaModel = cfg.ollamaModel;
                        if (cfg.visionModel)
                            root.visionModel = cfg.visionModel;
                        if (cfg.imageGenModel)
                            root.imageGenModel = cfg.imageGenModel;
                        if (Array.isArray(cfg.customNvidiaModels) && cfg.customNvidiaModels.length > 0)
                            root.customNvidiaModels = cfg.customNvidiaModels;
                        if (Array.isArray(cfg.customImageGenModels) && cfg.customImageGenModels.length > 0)
                            root.customImageGenModels = cfg.customImageGenModels;
                        if (typeof cfg.agentMode === "boolean")
                            root.agentMode = cfg.agentMode;
                        if (cfg.safetyMode)
                            root.safetyMode = cfg.safetyMode;
                        if (typeof cfg.enableThinking === "boolean")
                            root.enableThinking = cfg.enableThinking;
                        if (typeof cfg.showToolTrace === "boolean")
                            root.showToolTrace = cfg.showToolTrace;
                    }
                    if (root.ollamaOnline && root.ollamaModels.length > 0 && !root.ollamaModels.includes(root.ollamaModel))
                        root.ollamaModel = root.ollamaModels[0];
                    if (root._warmAfterRefresh) {
                        root._warmAfterRefresh = false;
                        root.warmOllama();
                    }
                } catch (e) {
                    console.warn("AiChat models parse error:", e);
                }
            }
        }
    }

    Timer {
        id: deltaFlushTimer

        interval: 40
        repeat: false
        onTriggered: root.flushPendingDelta()
    }

    Process {
        id: warmOllamaProc
    }

    Process {
        id: nvidiaListProc

        command: ["python3", "-u", root.scriptPath, "list-nvidia-models"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.fetchingNvidiaModels = false;
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok && Array.isArray(res.models)) {
                        root.nvidiaCatalogModels = res.models;
                        Toaster.toast("NVIDIA NIM", `Loaded ${res.models.length} models`, "bolt", Toast.Success);
                    } else if (res.error) {
                        Toaster.toast("NVIDIA NIM", res.error, "error", Toast.Error);
                    }
                } catch (e) {
                    console.warn("AiChat nvidia catalog parse error:", e);
                }
            }
        }
    }

    Process {
        id: saveConfigProc

        property string pendingPayload: ""
        property bool resavePending: false

        stdinEnabled: true
        command: ["python3", "-u", root.scriptPath, "save-config"]
        onStarted: {
            resavePending = false;
            write(`${pendingPayload}\n`);
        }
        onExited: {
            if (resavePending) {
                resavePending = false;
                running = true;
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.ok && res.error)
                        console.warn("AiChat config save error:", res.error);
                } catch (e) {}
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
                        const cfBoth = Boolean(res.keys.cloudflare?.configured) && Boolean(res.keys.cloudflare_account?.configured);
                        if (cfBoth && !root.imageGenModel.startsWith("@cf/")) {
                            root.setImageGenModel("@cf/black-forest-labs/flux-1-schnell");
                            Toaster.toast("Cloudflare Ready", "Switched companion Image Gen to FLUX.1 Schnell", "bolt", Toast.Success);
                        } else {
                            Toaster.toast("API Key Saved", "Stored securely in ~/.config/caelestia/ai-keys.json", "key", Toast.Success);
                        }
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
        id: panicProc

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok) {
                        const updated = Object.assign({}, root.capabilities, {
                            panicActive: Boolean(res.panicActive)
                        });
                        root.capabilities = updated;
                        Toaster.toast(res.panicActive ? "Panic Activated" : "Panic Cleared", res.panicActive ? "All AI automation actions halted." : "AI automation resumed.", res.panicActive ? "emergency" : "check_circle", res.panicActive ? Toast.Warning : Toast.Success);
                    }
                } catch (e) {}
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
        id: pasteCheckProc

        command: ["python3", "-u", root.scriptPath, "clipboard-paste"]
        stdout: StdioCollector {
            onStreamFinished: {
                let handled = false;
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok && res.path) {
                        root._appendAttachment(res, "image", "clipboard.png");
                        handled = true;
                    }
                } catch (e) {
                    console.warn("AiChat pasteCheck parse error:", e);
                }
                if (!handled && root._textPasteFallback)
                    root._textPasteFallback();
                root._textPasteFallback = null;
            }
        }
    }

    Timer {
        id: captureDelayTimer

        interval: 280
        repeat: false
        onTriggered: {
            const cmd = root._pendingCaptureMode === "area" ? "capture-area" : "capture-screen";
            captureProc.command = ["python3", "-u", root.scriptPath, cmd];
            captureProc.running = true;
        }
    }

    Process {
        id: captureProc

        stdout: StdioCollector {
            onStreamFinished: {
                let attachedOk = false;
                let errMsg = "";
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok) {
                        root._appendAttachment(res, "image", "screenshot.png");
                        attachedOk = true;
                    } else if (res.error) {
                        errMsg = res.error;
                        root.statusNotice = res.error;
                    }
                } catch (e) {
                    errMsg = `Capture failed: ${e}`;
                    root.statusNotice = errMsg;
                }
                if (attachedOk)
                    Toaster.toast("Screenshot Attached", "Ready to analyze in AI chat", "screenshot_monitor", Toast.Success);
                else if (errMsg && errMsg !== "Region selection cancelled")
                    Toaster.toast("Capture Failed", errMsg, "error", Toast.Error);

                root.finishCapture();
            }
        }
    }

    Process {
        id: chatProc

        property string pendingPayload: ""
        property string stderrBuffer: ""

        stdinEnabled: true
        command: ["python3", "-u", root.scriptPath, "chat"]
        onStarted: {
            stderrBuffer = "";
            write(`${pendingPayload}\n`);
        }
        onExited: (exitCode, exitStatus) => {
            if (root.streaming) {
                root.streaming = false;
                const err = exitCode !== 0 ? (stderrBuffer.trim() || `AI backend exited with code ${exitCode}`) : "";
                root.finalizeStreamingMessage(Boolean(err), err);
            }
        }
        stdout: SplitParser {
            onRead: line => root.handleStreamLine(line)
        }
        stderr: SplitParser {
            onRead: line => {
                if (chatProc.stderrBuffer.length < 1024)
                    chatProc.stderrBuffer += (chatProc.stderrBuffer ? "\n" : "") + line;
            }
        }
    }

    Process {
        id: resumeProc

        property string pendingPayload: ""
        property string stderrBuffer: ""

        stdinEnabled: true
        command: ["python3", "-u", root.scriptPath, "resume"]
        onStarted: {
            stderrBuffer = "";
            write(`${pendingPayload}\n`);
        }
        onExited: (exitCode, exitStatus) => {
            if (root.streaming) {
                root.streaming = false;
                const err = exitCode !== 0 ? (stderrBuffer.trim() || `AI backend exited with code ${exitCode}`) : "";
                root.finalizeStreamingMessage(Boolean(err), err);
            }
        }
        stdout: SplitParser {
            onRead: line => root.handleStreamLine(line)
        }
        stderr: SplitParser {
            onRead: line => {
                if (resumeProc.stderrBuffer.length < 1024)
                    resumeProc.stderrBuffer += (resumeProc.stderrBuffer ? "\n" : "") + line;
            }
        }
    }
}
