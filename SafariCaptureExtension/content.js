(() => {
    if (window.top !== window) return;
    if (window.__safariCaptureContentLoaded) return;
    window.__safariCaptureContentLoaded = true;

    const UI_HOST_ID = "safari-capture-ui-host";

    let capturing = false;
    let uiHost = null;
    let uiShadow = null;
    let uiTimer = null;

    function sleep(ms) {
        return new Promise((resolve) => setTimeout(resolve, ms));
    }

    function nextFrame() {
        return new Promise((resolve) => requestAnimationFrame(() => resolve()));
    }

    function makeSessionId() {
        if (window.crypto && typeof window.crypto.randomUUID === "function") {
            return window.crypto.randomUUID();
        }
        return "sc-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
    }

    function ensureOverlay() {
        if (uiHost && uiHost.isConnected) return;
        uiHost = document.getElementById(UI_HOST_ID);
        if (!uiHost) {
            uiHost = document.createElement("div");
            uiHost.id = UI_HOST_ID;
            (document.body || document.documentElement).appendChild(uiHost);
        }
        uiHost.setAttribute("aria-hidden", "true");
        uiShadow = uiHost.shadowRoot || uiHost.attachShadow({ mode: "open" });
        uiShadow.innerHTML = `
            <style>
                :host { all: initial; }
                .pill {
                    position: fixed;
                    right: 20px;
                    bottom: 20px;
                    z-index: 2147483647;
                    display: flex;
                    align-items: center;
                    gap: 10px;
                    padding: 10px 14px;
                    max-width: 340px;
                    border-radius: 12px;
                    background: rgba(28, 28, 32, 0.92);
                    color: #ffffff;
                    font: 500 13px/1.35 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif;
                    box-shadow: 0 8px 28px rgba(0, 0, 0, 0.28);
                    backdrop-filter: blur(12px);
                    -webkit-backdrop-filter: blur(12px);
                    pointer-events: none;
                    user-select: none;
                }
                .spinner {
                    width: 14px;
                    height: 14px;
                    flex: 0 0 14px;
                    border-radius: 50%;
                    border: 2px solid rgba(255, 255, 255, 0.28);
                    border-top-color: #ffffff;
                    animation: spin 0.8s linear infinite;
                }
                .dot {
                    width: 10px;
                    height: 10px;
                    flex: 0 0 10px;
                    border-radius: 50%;
                    background: #34c759;
                }
                .dot.error { background: #ff453a; }
                @keyframes spin { to { transform: rotate(360deg); } }
            </style>
            <div class="pill" part="pill"></div>
        `;
        uiHost.style.cssText = "all: initial;";
    }

    function showOverlay(text, kind) {
        ensureOverlay();
        if (uiTimer) {
            clearTimeout(uiTimer);
            uiTimer = null;
        }
        const pill = uiShadow.querySelector(".pill");
        pill.innerHTML = "";
        if (kind === "progress") {
            const spinner = document.createElement("span");
            spinner.className = "spinner";
            pill.appendChild(spinner);
        } else {
            const dot = document.createElement("span");
            dot.className = kind === "error" ? "dot error" : "dot";
            pill.appendChild(dot);
        }
        const label = document.createElement("span");
        label.textContent = text;
        pill.appendChild(label);
        uiHost.style.setProperty("display", "block", "important");
        uiHost.style.setProperty("visibility", "visible", "important");
    }

    function hideOverlayForCapture() {
        if (uiHost) uiHost.style.setProperty("visibility", "hidden", "important");
    }

    function revealOverlayAfterCapture() {
        if (uiHost) uiHost.style.setProperty("visibility", "visible", "important");
    }

    function dismissOverlay(delay) {
        if (uiTimer) clearTimeout(uiTimer);
        uiTimer = setTimeout(() => {
            if (!capturing) {
                if (uiHost) uiHost.style.setProperty("display", "none", "important");
                uiHost = null;
                uiShadow = null;
            }
        }, delay);
    }

    function collectFixedElements() {
        const result = [];
        const body = document.body;
        if (!body) return result;

        const skippedTags = new Set([
            "SCRIPT", "STYLE", "LINK", "META", "HEAD", "NOSCRIPT", "TEMPLATE", "BR", "SOURCE", "TRACK"
        ]);

        const all = body.getElementsByTagName("*");
        for (let i = 0; i < all.length; i += 1) {
            const el = all[i];
            if (el === uiHost) continue;
            if (skippedTags.has(el.tagName)) continue;
            if (typeof el.getClientRects !== "function" || el.getClientRects().length === 0) continue;
            const style = window.getComputedStyle(el);
            if (style.position === "fixed" || style.position === "sticky") {
                if (style.visibility === "hidden" || style.display === "none") continue;
                result.push(el);
            }
        }
        return result;
    }

    const savedVisibility = new Map();

    function hideElements(elements) {
        for (const el of elements) {
            if (savedVisibility.has(el)) continue;
            savedVisibility.set(el, {
                value: el.style.getPropertyValue("visibility"),
                priority: el.style.getPropertyPriority("visibility")
            });
            el.style.setProperty("visibility", "hidden", "important");
        }
    }

    function restoreElements(elements) {
        for (const el of elements) {
            const saved = savedVisibility.get(el);
            if (!saved) continue;
            savedVisibility.delete(el);
            if (saved.value) {
                el.style.setProperty("visibility", saved.value, saved.priority);
            } else {
                el.style.removeProperty("visibility");
            }
        }
    }

    async function waitForViewportImages(viewportHeight) {
        const images = Array.from(document.images || []).filter((img) => {
            if (img.complete) return false;
            const rect = img.getBoundingClientRect();
            return rect.width > 0 && rect.height > 0 && rect.bottom > 0 && rect.top < viewportHeight;
        });
        if (images.length === 0) return;

        const loaders = images.slice(0, 30).map((img) => new Promise((resolve) => {
            let done = false;
            const finish = () => {
                if (done) return;
                done = true;
                img.removeEventListener("load", finish);
                img.removeEventListener("error", finish);
                resolve();
            };
            img.addEventListener("load", finish);
            img.addEventListener("error", finish);
            setTimeout(finish, 1200);
        }));

        await Promise.race([Promise.all(loaders), sleep(1500)]);
    }

    async function scrollToPosition(y) {
        try {
            window.scrollTo({ left: 0, top: y, behavior: "instant" });
        } catch (_) {
            window.scrollTo(0, y);
        }
    }

    async function runCapture() {
        const sessionId = makeSessionId();
        const originalX = window.scrollX;
        const originalY = window.scrollY;

        const html = document.documentElement;
        const body = document.body;
        const previousHtmlScrollBehavior = html.style.getPropertyValue("scroll-behavior");
        const previousHtmlScrollBehaviorPriority = html.style.getPropertyPriority("scroll-behavior");
        const previousHtmlScrollSnap = html.style.getPropertyValue("scroll-snap-type");
        const previousHtmlScrollSnapPriority = html.style.getPropertyPriority("scroll-snap-type");
        const previousBodyScrollSnap = body ? body.style.getPropertyValue("scroll-snap-type") : "";
        const previousBodyScrollSnapPriority = body ? body.style.getPropertyPriority("scroll-snap-type") : "";

        let fixedElements = [];
        let scrollbarStyle = null;
        let finished = false;

        try {
            capturing = true;
            showOverlay("正在截取整页…", "progress");
            await nextFrame();

            // Disable smooth scrolling and scroll snapping so programmatic scrolls are exact.
            html.style.setProperty("scroll-behavior", "auto", "important");
            html.style.setProperty("scroll-snap-type", "none", "important");
            if (body) body.style.setProperty("scroll-snap-type", "none", "important");

            // Overlay scrollbars (the macOS default) don't take up layout width.
            // Hide them temporarily so their thumb isn't baked into every captured tile.
            if (window.innerWidth - html.clientWidth <= 0) {
                scrollbarStyle = document.createElement("style");
                scrollbarStyle.textContent = "::-webkit-scrollbar { display: none !important; width: 0 !important; height: 0 !important; }";
                (document.head || html).appendChild(scrollbarStyle);
            }

            const viewportWidth = Math.max(1, window.innerWidth);
            const viewportHeight = Math.max(1, window.innerHeight);
            const docEl = document.scrollingElement || document.documentElement;
            const scrollHeight = Math.max(
                docEl.scrollHeight,
                docEl.offsetHeight,
                html.scrollHeight,
                body ? body.scrollHeight : 0,
                body ? body.offsetHeight : 0,
                viewportHeight
            );
            const totalHeight = Math.max(scrollHeight, viewportHeight);
            const maxScroll = Math.max(0, totalHeight - viewportHeight);

            const positions = [];
            if (maxScroll <= 0) {
                positions.push(0);
            } else {
                let y = 0;
                while (y < maxScroll) {
                    positions.push(Math.round(y));
                    y += viewportHeight;
                }
                const last = positions[positions.length - 1];
                if (last !== Math.round(maxScroll)) {
                    positions.push(Math.round(maxScroll));
                }
            }

            fixedElements = collectFixedElements();
            const headers = document.querySelectorAll("header, nav, [role='banner']");
            const stickyCandidates = [];
            for (const el of headers) {
                if (el === uiHost) continue;
                if (!el.getClientRects || el.getClientRects().length === 0) continue;
                const style = window.getComputedStyle(el);
                if (style.position === "fixed" || style.position === "sticky") {
                    if (!fixedElements.includes(el) && style.visibility !== "hidden") stickyCandidates.push(el);
                }
            }
            if (stickyCandidates.length) fixedElements = fixedElements.concat(stickyCandidates);

            const total = positions.length;

            for (let i = 0; i < total; i += 1) {
                showOverlay(`正在截取整页… ${i + 1}/${total}`, "progress");

                await scrollToPosition(positions[i]);
                await nextFrame();
                await nextFrame();

                const actualY = Math.round(window.scrollY || window.pageYOffset || 0);

                // Give lazy-loaded content a moment to render after scrolling.
                await sleep(i === 0 ? 180 : 120);
                await waitForViewportImages(viewportHeight);
                await nextFrame();

                if (i > 0 && fixedElements.length > 0) {
                    hideElements(fixedElements);
                    await nextFrame();
                }

                hideOverlayForCapture();
                await nextFrame();

                let response;
                try {
                    response = await browser.runtime.sendMessage({
                        type: "SC_CAPTURE_TILE",
                        sessionId: sessionId,
                        index: i,
                        y: actualY,
                        viewportHeight: viewportHeight,
                        totalHeight: totalHeight
                    });
                } finally {
                    revealOverlayAfterCapture();
                }

                if (!response || !response.ok) {
                    throw new Error((response && response.error) || "截取页面分块失败");
                }
            }

            showOverlay("正在合成图片并复制…", "progress");
            const result = await browser.runtime.sendMessage({
                type: "SC_NATIVE",
                payload: {
                    type: "finish",
                    sessionId: sessionId,
                    viewportWidth: viewportWidth,
                    viewportHeight: viewportHeight,
                    totalHeight: totalHeight,
                    tileCount: total
                }
            });

            if (!result || !result.ok) {
                throw new Error((result && result.error) || "合成图片失败");
            }

            finished = true;
            const width = result.width || 0;
            const height = result.height || 0;
            const sizeLabel = width > 0 && height > 0 ? `（${width} × ${height}）` : "";
            const scaledLabel = result.scaled ? "，页面较长已等比缩小" : "";
            showOverlay(`已复制到剪贴板 ${sizeLabel}${scaledLabel}`, "success");
            dismissOverlay(3200);
        } catch (error) {
            showOverlay("截图失败：" + (error && error.message ? error.message : String(error)), "error");
            dismissOverlay(3600);
        } finally {
            if (!finished) {
                await browser.runtime.sendMessage({
                    type: "SC_NATIVE",
                    payload: { type: "cancel", sessionId: sessionId }
                }).catch(() => {});
            }

            restoreElements(fixedElements);

            if (scrollbarStyle) {
                if (typeof scrollbarStyle.remove === "function") scrollbarStyle.remove();
                scrollbarStyle = null;
            }

            html.style.setProperty("scroll-behavior", previousHtmlScrollBehavior, previousHtmlScrollBehaviorPriority);
            if (!previousHtmlScrollBehavior && !previousHtmlScrollBehaviorPriority) {
                html.style.removeProperty("scroll-behavior");
            }
            html.style.setProperty("scroll-snap-type", previousHtmlScrollSnap, previousHtmlScrollSnapPriority);
            if (!previousHtmlScrollSnap && !previousHtmlScrollSnapPriority) {
                html.style.removeProperty("scroll-snap-type");
            }
            if (body) {
                body.style.setProperty("scroll-snap-type", previousBodyScrollSnap, previousBodyScrollSnapPriority);
                if (!previousBodyScrollSnap && !previousBodyScrollSnapPriority) {
                    body.style.removeProperty("scroll-snap-type");
                }
            }

            try {
                window.scrollTo({ left: originalX, top: originalY, behavior: "instant" });
            } catch (_) {
                window.scrollTo(originalX, originalY);
            }
            capturing = false;
        }
    }

    browser.runtime.onMessage.addListener((message) => {
        if (!message || message.type !== "SC_CAPTURE_START") return;
        if (capturing) {
            return Promise.resolve({ ok: false, error: "正在截图中，请稍候" });
        }
        // Run the capture independently so the toolbar click handler does not
        // hold a messaging channel open for the whole (potentially long) capture.
        runCapture();
        return Promise.resolve({ ok: true });
    });
})();
