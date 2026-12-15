const NATIVE_APPLICATION_ID = "com.safaricapture.native";

async function sendNativeMessage(payload) {
    return new Promise((resolve) => {
        try {
            browser.runtime.sendNativeMessage(NATIVE_APPLICATION_ID, payload, (response) => {
                const error = browser.runtime.lastError;
                if (error) {
                    resolve({ ok: false, error: error.message || String(error) });
                    return;
                }
                resolve(response || { ok: false, error: "原生进程没有返回结果" });
            });
        } catch (error) {
            resolve({ ok: false, error: error && error.message ? error.message : String(error) });
        }
    });
}

async function captureTile(sender, message) {
    const windowId = sender.tab && typeof sender.tab.windowId === "number" ? sender.tab.windowId : null;

    let dataUrl;
    try {
        dataUrl = await browser.tabs.captureVisibleTab(windowId, { format: "png" });
    } catch (error) {
        return { ok: false, error: "无法截取当前标签页：" + (error && error.message ? error.message : String(error)) };
    }

    if (typeof dataUrl !== "string" || !dataUrl.startsWith("data:image/")) {
        return { ok: false, error: "截图数据格式异常" };
    }

    return sendNativeMessage({
        type: "tile",
        sessionId: message.sessionId,
        index: message.index,
        y: message.y,
        viewportHeight: message.viewportHeight,
        totalHeight: message.totalHeight,
        dataUrl: dataUrl
    });
}

async function flashBadge(tabId, text) {
    if (tabId == null) return;
    try {
        await browser.action.setBadgeText({ tabId: tabId, text: text });
    } catch (_) {
        return;
    }
    try {
        await browser.action.setBadgeBackgroundColor({ tabId: tabId, color: [217, 48, 37, 255] });
    } catch (_) {
        // Badge color is a best-effort hint only.
    }
    setTimeout(() => {
        browser.action.setBadgeText({ tabId: tabId, text: "" }).catch(() => {});
    }, 2500);
}

browser.action.onClicked.addListener(async (tab) => {
    if (!tab || tab.id == null) return;

    try {
        await browser.tabs.sendMessage(tab.id, { type: "SC_CAPTURE_START" });
    } catch (error) {
        // Content scripts are not available on browser-internal pages (Start Page,
        // extension gallery, PDF viewer, etc.). Let the user know via a badge.
        await flashBadge(tab.id, "!");
    }
});

browser.runtime.onMessage.addListener((message, sender) => {
    if (!message || typeof message.type !== "string") return;

    switch (message.type) {
        case "SC_CAPTURE_TILE":
            return captureTile(sender, message);

        case "SC_NATIVE":
            return sendNativeMessage(message.payload);

        default:
            return;
    }
});
