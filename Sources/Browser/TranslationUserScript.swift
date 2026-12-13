import WebKit

// 翻译 content script：每个 frame 独立运行一份，负责 DOM 扫描、原文保存、回填、还原、
// SPA 路由监听、MutationObserver 节流和防循环标记。
enum TranslationUserScript {
    static let messageName = "localAITranslation"

    static func makeUserScript() -> WKUserScript {
        return WKUserScript(
            source: source,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
    }

    static let source = #"""
    (function () {
        if (window.LocalAITranslation) {
            return;
        }

        var state = {
            enabled: false,
            targetLang: "zh-CN",
            requestID: 0,
            originals: new WeakMap(),
            attributeOriginals: new WeakMap(),
            observer: null,
            spaPatched: false,
            scanTimer: null,
            routeTimer: null,
            applying: false
        };

        function frameInfo() {
            var element = window.frameElement;
            return {
                isMainFrame: window.top === window.self,
                url: location.href,
                name: (element && (element.name || element.id)) || ""
            };
        }

        function hashText(text) {
            var hash = 2166136261;
            for (var index = 0; index < text.length; index += 1) {
                hash = hash ^ text.charCodeAt(index);
                hash = (hash * 16777619) >>> 0;
            }
            return hash.toString(16);
        }

        function skipElement(element) {
            if (!element || !element.closest) {
                return false;
            }
            return !!element.closest(
                "script,style,textarea,input,select,code,pre,[data-localai-translation-ui]"
            );
        }

        function languageInfo() {
            var lang = (document.documentElement.lang || "").toLowerCase();
            var sample = ((document.body && document.body.innerText) || "").slice(0, 300);
            var cjk = (sample.match(/[\u4e00-\u9fff]/g) || []).length;
            var latin = (sample.match(/[a-zA-Z]/g) || []).length;
            var alreadyTarget = lang.indexOf("zh") === 0 || (cjk > 0 && cjk >= latin);
            return {
                sourceLang: lang || "unknown",
                shouldTranslate: !alreadyTarget
            };
        }

        function pushItem(items, seen, kind, original, element, attributeName) {
            var text = (original || "").trim();
            if (!text || text.length > 500) {
                return;
            }
            var hash = hashText(kind + ":" + text);
            if (seen[hash]) {
                return;
            }
            seen[hash] = true;

            if (element) {
                if (attributeName) {
                    var originals = state.attributeOriginals.get(element) || {};
                    originals[attributeName] = original;
                    state.attributeOriginals.set(element, originals);
                } else {
                    state.originals.set(element, original);
                }
            }

            var item = {
                hash: hash,
                kind: kind,
                original: text
            };
            if (attributeName) {
                item.attribute = attributeName;
            }
            items.push(item);
        }

        function collectItems() {
            var items = [];
            var seen = {};

            var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
            while (walker.nextNode()) {
                var node = walker.currentNode;
                var parent = node.parentElement;
                if (skipElement(parent)) {
                    continue;
                }
                pushItem(items, seen, "text", node.textContent || "", node, null);
            }

            var attributeNames = ["title", "aria-label"];
            var elements = Array.prototype.slice.call(document.querySelectorAll("*"));
            elements.forEach(function (element) {
                if (skipElement(element)) {
                    return;
                }
                attributeNames.forEach(function (name) {
                    var original = element.getAttribute(name);
                    pushItem(items, seen, name, original, element, name);
                });
            });

            return items;
        }

        function postMessage(message) {
            var handler = window.webkit && window.webkit.messageHandlers &&
                window.webkit.messageHandlers["localAITranslation"];
            if (handler) {
                handler.postMessage(message);
            }
        }

        function postScan() {
            var info = languageInfo();
            var message = {
                type: "scan",
                requestID: state.requestID,
                frame: frameInfo(),
                sourceLang: info.sourceLang,
                shouldTranslate: info.shouldTranslate,
                items: info.shouldTranslate ? collectItems() : []
            };
            postMessage(message);
        }

        function scheduleScan(delay) {
            if (state.scanTimer) {
                clearTimeout(state.scanTimer);
            }
            state.scanTimer = setTimeout(function () {
                state.scanTimer = null;
                if (state.enabled) {
                    postScan();
                }
            }, delay);
        }

        function installObserver() {
            if (state.observer || !document.documentElement) {
                return;
            }
            state.observer = new MutationObserver(function () {
                if (state.applying || !state.enabled) {
                    return;
                }
                scheduleScan(250);
            });
            state.observer.observe(document.documentElement, {
                childList: true,
                subtree: true,
                characterData: true,
                attributes: false
            });
        }

        function installSPAHooks() {
            if (state.spaPatched) {
                return;
            }
            state.spaPatched = true;

            function onRouteChange() {
                if (state.routeTimer) {
                    clearTimeout(state.routeTimer);
                }
                state.routeTimer = setTimeout(function () {
                    state.routeTimer = null;
                    if (state.enabled) {
                        postScan();
                    }
                }, 150);
            }

            var originalPushState = history.pushState;
            var originalReplaceState = history.replaceState;
            history.pushState = function () {
                originalPushState.apply(history, arguments);
                onRouteChange();
            };
            history.replaceState = function () {
                originalReplaceState.apply(history, arguments);
                onRouteChange();
            };
            window.addEventListener("popstate", onRouteChange);
            window.addEventListener("hashchange", onRouteChange);
        }

        function applyTranslations(payload) {
            state.applying = true;
            var map = {};
            (payload.translations || []).forEach(function (translation) {
                map[translation.hash] = translation.text;
            });

            var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
            while (walker.nextNode()) {
                var node = walker.currentNode;
                var original = state.originals.get(node);
                if (!original) {
                    continue;
                }
                var hash = hashText("text:" + (original || "").trim());
                if (map[hash]) {
                    node.textContent = map[hash];
                    node.dataset.localaiTranslated = "1";
                }
            }

            var attributeNames = ["title", "aria-label"];
            var elements = Array.prototype.slice.call(document.querySelectorAll("*"));
            elements.forEach(function (element) {
                var originals = state.attributeOriginals.get(element) || {};
                attributeNames.forEach(function (name) {
                    var original = originals[name];
                    if (!original) {
                        return;
                    }
                    var hash = hashText(name + ":" + (original || "").trim());
                    if (map[hash]) {
                        element.setAttribute(name, map[hash]);
                        element.dataset.localaiTranslated = "1";
                    }
                });
            });

            setTimeout(function () {
                state.applying = false;
            }, 0);
        }

        function restoreOriginals() {
            var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
            while (walker.nextNode()) {
                var node = walker.currentNode;
                var original = state.originals.get(node);
                if (original != null) {
                    node.textContent = original;
                    delete node.dataset.localaiTranslated;
                }
            }

            var attributeNames = ["title", "aria-label"];
            var elements = Array.prototype.slice.call(document.querySelectorAll("*"));
            elements.forEach(function (element) {
                var originals = state.attributeOriginals.get(element) || {};
                attributeNames.forEach(function (name) {
                    var original = originals[name];
                    if (original != null) {
                        element.setAttribute(name, original);
                        delete element.dataset.localaiTranslated;
                    }
                });
            });
        }

        window.LocalAITranslation = {
            configure: function (payload) {
                state.enabled = !!payload.enabled;
                state.targetLang = payload.targetLang || "zh-CN";
                state.requestID = payload.requestID || 0;
                if (state.enabled) {
                    installObserver();
                    installSPAHooks();
                }
            },
            scan: function () {
                if (state.enabled) {
                    postScan();
                }
            },
            apply: applyTranslations,
            restore: restoreOriginals
        };
    })();
    """#
}
