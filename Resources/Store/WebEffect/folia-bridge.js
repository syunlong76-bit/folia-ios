/**
 * folia-bridge.js — Folia 原生版 WebEffect 插值协议（M2）
 *
 * 协议（native-arch.md §9，前后端统一，枚举扩展只增不删、未知值忽略）：
 *   原生 -> 网页 onNativeEvent(type, payload)：
 *     state       { playing, rate, t, trackId }      离散状态（播放/暂停/切歌）
 *     progress    { t, rate }                        200ms 周期基准
 *     seek        { t, rate }                        锚点重置（乐观 seek / 恢复补发）
 *     queue       { currentIndex, items: [{id,title,artist}] }
 *     artwork     { trackId, ref }
 *     lyrics      { trackId, lrc }
 *     theme       { backgroundMode: web | native-scene, palette }
 *     snapshot    全量状态快照（didFinish / reload 恢复唯一入口）
 *     renderState { active }                         渲染启停
 *     buffering   { buffering }                      缓冲态
 *     spectrum    预留，POC 前原生不发，只定型
 *     cue         { cueId, t }                       歌词行边界（3.6 (3)）
 *     playbackError { trackId, title, message }      点播装载失败（3.6 (3)）
 *   3.6 (3) 协议扩展（只增不改）：state / progress / seek / snapshot 的锚点
 *   载荷带 epochMs（采样时刻）与 seekSeq（锚点纪元）；state / queue /
 *   snapshot 带 seq 并要求网页经 sendNative 回 { type:'ack', seq }；
 *   queue / snapshot 带 total / offset（窗口对账，见原生 queueWindow）。
 *   网页 -> 原生 sendAction(action, data)：togglePlay / next / prev / seek /
 *     like / minimize / log（只发 warn/error，fire-and-forget，不要求回执）。
 *   网页 -> 原生 sendNative(message)：播放页自带 UI（胶囊条 / 玻璃面板）的控制
 *     通道，独立 handler foliaNative，消息形状见 sendNative 上方注释。
 *
 * 时间模型：原生下发 anchor + rate，前端用 rAF + performance.now() 本地插值，
 * 禁止 60Hz evaluateJavaScript。rate 定义域 [0, 2]，时间基准 = 听众感知时间，
 * 只保留 anchor + elapsed * rate 乘法，不留其他速率假设。
 * 初始态：renderState inactive（播放页未打开时不跑 rAF），收到 renderState(true)
 * 或 renderActive 的 snapshot 后才起循环。
 *
 * 日志纪律：内置 gated Logger；release 只放行 warn/error，info 仅 Debug 构建
 * 输出（原生以 WKUserScript 注入 window.__FOLIA_BRIDGE_DEBUG__）；200ms 同步
 * 与 rAF 路径内禁任何逐帧/逐次 console 输出；面板缓冲环形滚动上限 200 条。
 * 过桥日志禁 cookie/token/带签名参数的完整音频 URL（只许平台＋歌曲 id＋错误码）。
 */
(function () {
    'use strict';

    var DEBUG = window.__FOLIA_BRIDGE_DEBUG__ === true;

    /* ------------------------------------------------------------------ */
    /* Logger：gated + 环形缓冲（上限 200 条）+ 过桥只发 warn/error          */
    /* ------------------------------------------------------------------ */

    var LOG_BUFFER_LIMIT = 200;
    var logBuffer = [];

    function sanitizeLogMessage(message) {
        var text = String(message == null ? '' : message);
        // 剥 URL 查询串（禁带签名参数的完整音频 URL）。
        text = text.replace(/https?:\/\/[^\s"'<>`]+/g, function (url) {
            var q = url.indexOf('?');
            return q >= 0 ? url.slice(0, q) : url;
        });
        // mask token / cookie / auth / password / secret 类键值。
        text = text.replace(
            /(token|auth|cookie|password|secret|signature|sig|access_key)\s*=\s*[^&\s"',;]+/gi,
            '$1=***'
        );
        return text;
    }

    function pushToBuffer(level, module, message) {
        logBuffer.push({ t: Date.now(), level: level, module: module, message: message });
        if (logBuffer.length > LOG_BUFFER_LIMIT) {
            logBuffer.splice(0, logBuffer.length - LOG_BUFFER_LIMIT);
        }
    }

    function forwardToNative(level, module, message) {
        // fire-and-forget：只转发 warn/error，info 不过桥；不要求回执。
        if (level !== 'warn' && level !== 'error') return;
        sendAction('log', { level: level, module: module, message: sanitizeLogMessage(message) });
    }

    var Logger = {
        debug: function (module, message) {
            if (!DEBUG) return;
            var text = sanitizeLogMessage(message);
            pushToBuffer('debug', module, text);
            if (typeof console !== 'undefined' && console.debug) console.debug('[Folia][' + module + '] ' + text);
        },
        info: function (module, message) {
            if (!DEBUG) return;
            var text = sanitizeLogMessage(message);
            pushToBuffer('info', module, text);
            if (typeof console !== 'undefined' && console.info) console.info('[Folia][' + module + '] ' + text);
        },
        warn: function (module, message) {
            var text = sanitizeLogMessage(message);
            pushToBuffer('warn', module, text);
            if (typeof console !== 'undefined' && console.warn) console.warn('[Folia][' + module + '] ' + text);
            forwardToNative('warn', module, text);
        },
        error: function (module, message) {
            var text = sanitizeLogMessage(message);
            pushToBuffer('error', module, text);
            if (typeof console !== 'undefined' && console.error) console.error('[Folia][' + module + '] ' + text);
            forwardToNative('error', module, text);
        },
        // 诊断面板读缓冲（不经过桥）。
        snapshot: function () {
            return logBuffer.slice();
        }
    };

    /* ------------------------------------------------------------------ */
    /* 状态                                                                */
    /* ------------------------------------------------------------------ */

    var anchorAudioTime = 0; // 原生下发的基准音频时间（秒）
    var anchorPerfTime = 0; // 收到校准时的本地 performance.now()
    var playbackRate = 0; // 0 暂停，(0, 2] 播放（含变速预留）
    var isPlaying = false;
    var isRenderActive = false; // 初始休眠：播放页未打开时不跑 rAF
    var rafRunning = false;
    var rafId = 0;

    var currentTrack = null; // { id, title, artist, album, duration, isLiked, artworkRef }
    var currentLrc = '';
    var lyricsLines = []; // [{ time, text }]
    var currentQueue = []; // [{ id, title, artist }]
    var currentQueueIndex = -1;
    var currentTheme = { backgroundMode: 'web', palette: {} };
    var isBuffering = false;

    function clampRate(rate) {
        var r = Number(rate);
        if (!isFinite(r) || r < 0) return 0;
        if (r > 2) return 2;
        return r;
    }

    var currentSeekSeq = -1; // 锚点纪元（3.6 (3)）：更旧的锚点直接丢弃

    function setAnchor(t, rate, epochMs, seekSeq) {
        // 纪元守卫：seek/切歌后迟到的旧 progress 锚点不得把时间拉回去。
        if (typeof seekSeq === 'number') {
            if (seekSeq < currentSeekSeq) return;
            currentSeekSeq = seekSeq;
        }
        anchorAudioTime = Math.max(0, Number(t) || 0);
        // 投递延迟扣除（3.6 (3)）：原生在 payload 里带采样时刻 epochMs（与本
        // 机 Date.now() 同钟）。此前锚点一律按「收到时刻」起算，evaluateJava
        // Script 排队多久歌词就慢多久（真机慢半拍的机制）。按采样时刻回推
        // 锚点，投递延迟不再进时钟；延迟异常（时钟跳变）时夹回 [0, 1000]。
        var transitMs = 0;
        if (typeof epochMs === 'number' && isFinite(epochMs)) {
            transitMs = Date.now() - epochMs;
            if (!(transitMs >= 0)) transitMs = 0;
            if (transitMs > 1000) transitMs = 1000;
        }
        anchorPerfTime = performance.now() - transitMs;
        playbackRate = clampRate(rate);
    }

    /** 前端 60/120fps 插值获取当前精准时间：只保留 anchor + elapsed * rate。 */
    function getInterpolatedTime() {
        if (playbackRate === 0) return anchorAudioTime;
        var elapsedSec = (performance.now() - anchorPerfTime) / 1000;
        return anchorAudioTime + elapsedSec * playbackRate;
    }

    /* ------------------------------------------------------------------ */
    /* 网页 -> 原生                                                         */
    /* ------------------------------------------------------------------ */

    function sendAction(action, data) {
        var handler = window.webkit &&
            window.webkit.messageHandlers &&
            window.webkit.messageHandlers.foliaAction;
        if (!handler || typeof handler.postMessage !== 'function') return;
        var payload = { action: action };
        if (data) {
            for (var key in data) {
                if (Object.prototype.hasOwnProperty.call(data, key)) payload[key] = data[key];
            }
        }
        try {
            handler.postMessage(payload);
        } catch (e) {
            // 桥不可用时静默丢弃，不抛到页面逻辑里。
        }
    }

    /* ------------------------------------------------------------------ */
    /* 网页 -> 原生：播放页 UI 控制通道（foliaNative）                        */
    /* ------------------------------------------------------------------ */

    // 播放页自带 UI（FloatingPlayerControls 胶囊条 + UnifiedPanel 玻璃面板）的
    // 指令走这条独立通道，消息形状定版（只增不改）：
    //   { type: 'transport', action: 'play'|'pause'|'toggle'|'next'|'previous' }
    //   { type: 'seek', seconds }          { type: 'queuePlay', index }
    //   { type: 'queueRemove', index }    { type: 'playMode', mode: 'off'|'all'|'one' }
    //   { type: 'volume', value: 0..1 }   { type: 'dismissPlayer' }
    //   { type: 'visualChanged' }（外观变化通知，原生仅记录、不回改）
    // 与 sendAction（foliaAction，M2 旧通道）并存，互不影响。
    function sendNative(message) {
        var handler = window.webkit &&
            window.webkit.messageHandlers &&
            window.webkit.messageHandlers.foliaNative;
        if (!handler || typeof handler.postMessage !== 'function' || !message) return;
        try {
            handler.postMessage(message);
        } catch (e) {
            // 桥不可用时静默丢弃，不抛到页面逻辑里。
        }
    }

    /* ------------------------------------------------------------------ */
    /* rAF 插值循环                                                         */
    /* ------------------------------------------------------------------ */

    function tick() {
        if (!isRenderActive) {
            rafRunning = false;
            return;
        }
        rafRunning = true;
        // 热路径：禁任何 console 输出。
        var smoothTime = getInterpolatedTime();
        window.dispatchEvent(new CustomEvent('folia:tick', { detail: { time: smoothTime } }));
        rafId = requestAnimationFrame(tick);
    }

    function startLoop() {
        if (rafRunning || !isRenderActive) return;
        rafId = requestAnimationFrame(tick);
    }

    function stopLoop() {
        isRenderActive = false;
        if (rafId) cancelAnimationFrame(rafId);
        rafId = 0;
        rafRunning = false;
    }

    /** renderState(false) 的等价入口：停 rAF（页面退后台 / 播放页收起时原生调用）。 */
    function pauseRender() {
        applyRenderActive(false);
    }

    function resumeRender() {
        applyRenderActive(true);
    }

    function applyRenderActive(active) {
        var next = !!active;
        if (next === isRenderActive && next) {
            startLoop();
            return;
        }
        isRenderActive = next;
        if (typeof document !== 'undefined' && document.documentElement) {
            // 休眠连 CSS 一起冻结：folia-frozen 停 animation、藏 heavy-canvas。
            document.documentElement.classList.toggle('folia-frozen', !next);
        }
        if (next) {
            startLoop();
        } else if (rafId) {
            cancelAnimationFrame(rafId);
            rafId = 0;
            rafRunning = false;
        }
    }

    /* ------------------------------------------------------------------ */
    /* 歌词解析                                                             */
    /* ------------------------------------------------------------------ */

    function parseLrc(text) {
        var lines = [];
        if (!text) return lines;
        var re = /\[(\d+):(\d+(?:\.\d+)?)\](.*)/;
        String(text).split(/\r?\n/).forEach(function (raw) {
            var m = re.exec(raw);
            if (!m) return;
            var t = parseInt(m[1], 10) * 60 + parseFloat(m[2]);
            if (!isFinite(t)) return;
            lines.push({ time: t, text: m[3].trim() });
        });
        lines.sort(function (a, b) { return a.time - b.time; });
        return lines;
    }

    /** 给定插值时间，返回当前歌词行下标（无歌词返回 -1）。 */
    function lyricLineAt(time) {
        var idx = -1;
        for (var i = 0; i < lyricsLines.length; i++) {
            if (lyricsLines[i].time <= time) idx = i;
            else break;
        }
        return idx;
    }

    function setLyrics(trackId, lrc, wlines) {
        currentLrc = lrc || '';
        lyricsLines = parseLrc(currentLrc);
        // 逐字载荷（3.7 (67) A5）：原生已合并的逐行词表（词戳已 rebase 到
        // LRC 行界），原样透传给应用层；缺失时应用层回退行级 LRC 解析。
        window.dispatchEvent(new CustomEvent('folia:lyrics', {
            detail: {
                trackId: trackId, lrc: currentLrc, lines: lyricsLines,
                wlines: Array.isArray(wlines) ? wlines : undefined
            }
        }));
    }

    /* ------------------------------------------------------------------ */
    /* 主题                                                                 */
    /* ------------------------------------------------------------------ */

    function applyTheme(theme) {
        if (!theme) return;
        currentTheme = {
            backgroundMode: theme.backgroundMode || 'web',
            palette: theme.palette || {}
        };
        if (typeof document !== 'undefined' && document.documentElement) {
            var root = document.documentElement;
            root.setAttribute('data-background-mode', currentTheme.backgroundMode);
            var palette = currentTheme.palette;
            Object.keys(palette).forEach(function (key) {
                root.style.setProperty('--folia-' + key, String(palette[key]));
            });
        }
        window.dispatchEvent(new CustomEvent('folia:theme', { detail: currentTheme }));
    }

    /* ------------------------------------------------------------------ */
    /* 原生 -> 网页：事件总入口（未知 type 直接忽略，不报错、不刷日志）        */
    /* ------------------------------------------------------------------ */

    function onNativeEvent(type, payload) {
        payload = payload || {};
        // 可靠投递回执（3.6 (3)）：状态类事件带 seq，收到即回 ack；原生
        // 500ms 未收到会重发同一条（最多 2 次）。重发件按 seq 去重靠应用层
        // 幂等（state/queue/snapshot 都是全量覆盖式应用，重复无害）。
        if ((type === 'state' || type === 'queue' || type === 'snapshot')
            && typeof payload.seq === 'number') {
            sendNative({ type: 'ack', seq: payload.seq });
        }
        switch (type) {
            case 'state': {
                // 热路径：不打日志。
                isPlaying = !!payload.playing;
                setAnchor(payload.t, payload.rate, payload.epochMs, payload.seekSeq);
                window.dispatchEvent(new CustomEvent('folia:state', {
                    detail: { playing: isPlaying, rate: playbackRate, time: anchorAudioTime, trackId: payload.trackId || '' }
                }));
                break;
            }
            case 'progress': {
                // 200ms 周期基准：只更新锚点，不发事件、不打日志。
                setAnchor(payload.t, payload.rate, payload.epochMs, payload.seekSeq);
                break;
            }
            case 'seek': {
                // 锚点重置（乐观 seek / 中断恢复 / scenePhase 回前台补发）。
                setAnchor(payload.t, payload.rate, payload.epochMs, payload.seekSeq);
                window.dispatchEvent(new CustomEvent('folia:seek', {
                    detail: { time: anchorAudioTime, rate: playbackRate }
                }));
                break;
            }
            case 'queue': {
                currentQueue = Array.isArray(payload.items) ? payload.items : [];
                currentQueueIndex = typeof payload.currentIndex === 'number' ? payload.currentIndex : -1;
                window.dispatchEvent(new CustomEvent('folia:queue', {
                    detail: {
                        currentIndex: currentQueueIndex, items: currentQueue,
                        total: typeof payload.total === 'number' ? payload.total : undefined,
                        offset: typeof payload.offset === 'number' ? payload.offset : undefined
                    }
                }));
                break;
            }
            case 'cue': {
                // 歌词行边界（3.6 (3)）：原生按音频时钟跨界发来，把锚点钉到
                // 行界时刻，页面忙导致的渲染滞后不再累积成相位差。
                // epochMs 扣投递延迟，与 state/progress/seek/snapshot 四路一致。
                setAnchor(payload.t, playbackRate, payload.epochMs);
                window.dispatchEvent(new CustomEvent('folia:cue', {
                    detail: { cueId: payload.cueId || '', time: anchorAudioTime }
                }));
                break;
            }
            case 'playbackError': {
                // 点播装载失败（3.6 (3)）：原样转发，应用层用状态消息展示。
                window.dispatchEvent(new CustomEvent('folia:playbackError', { detail: payload }));
                break;
            }
            case 'artwork': {
                if (currentTrack) currentTrack.artworkRef = payload.ref || '';
                window.dispatchEvent(new CustomEvent('folia:artwork', {
                    detail: { trackId: payload.trackId || '', ref: payload.ref || '' }
                }));
                break;
            }
            case 'lyrics': {
                setLyrics(payload.trackId || '', payload.lrc || '', payload.wlines);
                break;
            }
            case 'theme': {
                applyTheme(payload);
                break;
            }
            case 'visual': {
                // 3.3 新增：原生特效面板的样式/背景切换，转发给特效面应用层。
                window.dispatchEvent(new CustomEvent('folia:visual', { detail: payload }));
                break;
            }
            case 'snapshot': {
                // 全量恢复：track / lrc / queue / theme / renderActive / time / rate 一次推齐。
                if (payload.track) {
                    currentTrack = {
                        id: payload.track.id || '',
                        title: payload.track.title || '',
                        artist: payload.track.artist || '',
                        album: payload.track.album || '',
                        duration: Number(payload.track.duration) || 0,
                        isLiked: !!payload.track.isLiked,
                        artworkRef: payload.track.artworkRef || ''
                    };
                    window.dispatchEvent(new CustomEvent('folia:track', { detail: currentTrack }));
                }
                if (typeof payload.lrc === 'string') setLyrics(currentTrack ? currentTrack.id : '', payload.lrc, payload.wlines);
                if (Array.isArray(payload.queue)) {
                    currentQueue = payload.queue;
                    currentQueueIndex = typeof payload.currentIndex === 'number' ? payload.currentIndex : -1;
                    window.dispatchEvent(new CustomEvent('folia:queue', {
                        detail: {
                            currentIndex: currentQueueIndex, items: currentQueue,
                            total: typeof payload.queueTotal === 'number' ? payload.queueTotal : undefined,
                            offset: typeof payload.queueOffset === 'number' ? payload.queueOffset : undefined
                        }
                    }));
                }
                if (payload.theme) applyTheme(payload.theme);
                if (payload.track && payload.track.artworkRef !== undefined) {
                    window.dispatchEvent(new CustomEvent('folia:artwork', {
                        detail: { trackId: currentTrack ? currentTrack.id : '', ref: payload.track.artworkRef || '' }
                    }));
                }
                setAnchor(payload.initialTime, payload.rate, payload.epochMs, payload.seekSeq);
                if (typeof payload.renderActive === 'boolean') applyRenderActive(payload.renderActive);
                // 原样再分发一份：应用层据此采纳可选字段（如 loopMode / volume /
                // isMuted，原生开始下发后才有），桥本身不解释这些字段。
                window.dispatchEvent(new CustomEvent('folia:snapshot', { detail: payload }));
                break;
            }
            case 'renderState': {
                applyRenderActive(payload.active);
                break;
            }
            case 'buffering': {
                isBuffering = !!payload.buffering;
                window.dispatchEvent(new CustomEvent('folia:buffering', { detail: { buffering: isBuffering } }));
                break;
            }
            case 'spectrum': {
                // 预留：POC 通过前原生不发；收到也只忽略。
                break;
            }
            case 'openStage': {
                // 直达播放页（3.7 (12)）：原生墙小喇叭点按，载荷带原生
                // 播放快照（队列元数据 + currentIndex + 平台 id）。
                // 先暂存再分发：应用层 hook 可能晚于本事件挂载，hook
                // 挂载时会读暂存补做，不丢（与 restoreView 同纪律）。
                window.__foliaOpenStage = payload;
                window.dispatchEvent(new CustomEvent('folia:openStage', { detail: payload }));
                break;
            }
            case 'restoreView': {
                // 视图恢复（3.6 (4)）：页面进程被杀重载后，原生把被杀前所在
                // 的集合视图描述发回。先暂存再分发：页面 App 的恢复 hook 可能
                // 晚于本事件挂载，hook 挂载时会读暂存补做，不丢。
                window.__foliaRestoreView = payload;
                window.dispatchEvent(new CustomEvent('folia:restoreView', { detail: payload }));
                break;
            }
            default:
                // 未知值忽略（枚举扩展只增不删的另一侧约定）。
                break;
        }
    }

    /* ------------------------------------------------------------------ */
    /* 网页侧进度手势：拖动只预览，松手才发 seek                              */
    /* ------------------------------------------------------------------ */

    /** 拖动中预览：只改本地锚点，不发桥。 */
    function previewSeek(time) {
        setAnchor(time, playbackRate);
        window.dispatchEvent(new CustomEvent('folia:seek-preview', { detail: { time: anchorAudioTime } }));
    }

    /** 松手提交：发 seek 动作，原生回推乐观锚点并执行 seek。 */
    function commitSeek(time) {
        sendAction('seek', { time: Math.max(0, Number(time) || 0) });
    }

    /* ------------------------------------------------------------------ */
    /* 无障碍 / 误触加固                                                      */
    /* ------------------------------------------------------------------ */

    function hardenLyricsContainer(el) {
        if (!el) return;
        // 歌词区 role=text 合并朗读；禁长按菜单与文本选择。
        el.setAttribute('role', 'text');
        el.style.webkitTouchCallout = 'none';
        el.style.webkitUserSelect = 'none';
        el.style.userSelect = 'none';
    }

    function initA11y() {
        if (typeof document === 'undefined') return;
        // 装饰层 aria-hidden，不进朗读。
        document.querySelectorAll('[data-folia-decor]').forEach(function (el) {
            el.setAttribute('aria-hidden', 'true');
        });
        // 歌词容器：role=text + 禁长按菜单/文本选择。
        document.querySelectorAll('[data-folia-lyrics]').forEach(hardenLyricsContainer);
    }

    if (typeof document !== 'undefined') {
        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', initA11y);
        } else {
            initA11y();
        }
        // 初始即冻结：播放页未打开时不跑 rAF（原生 renderState(true) 后才起）。
        document.documentElement.classList.add('folia-frozen');
        // 页面隐藏时本地停 rAF（原生仍以 renderState 为准；回前台且激活时重起）。
        document.addEventListener('visibilitychange', function () {
            if (document.hidden) {
                if (rafId) cancelAnimationFrame(rafId);
                rafId = 0;
                rafRunning = false;
            } else if (isRenderActive) {
                startLoop();
            }
        });
    }

    // 不在加载时自启 rAF：等原生 renderState(true) / snapshot(renderActive=true)。
    window.__FOLIA_BRIDGE__ = {
        onNativeEvent: onNativeEvent,
        getInterpolatedTime: getInterpolatedTime,
        sendAction: sendAction,
        sendNative: sendNative,
        previewSeek: previewSeek,
        commitSeek: commitSeek,
        pauseRender: pauseRender,
        resumeRender: resumeRender,
        lyricLineAt: lyricLineAt,
        hardenLyricsContainer: hardenLyricsContainer,
        Logger: Logger
    };
})();

/* ------------------------------------------------------------------ */
/* 商店版副本追加：perfDegraded 帧率劣化上报（内测包桥无此段）          */
/* rAF 帧时长 3 秒滑动窗统计；窗内平均帧时长 >34ms（约 <29fps）持续    */
/* 劣化时经既有 sendNative 通道上报 {type:'perfDegraded', fps,        */
/* avgFrameMs}，10 秒节流。冻结态（folia-frozen）不跑 rAF、1 秒轮询   */
/* 等解冻；>250ms 的间隔（切后台/冻结间隙）不计入统计。               */
/* ------------------------------------------------------------------ */
(function () {
    'use strict';
    var WINDOW_MS = 3000;
    var THRESHOLD_MS = 34;
    var THROTTLE_MS = 10000;
    var frames = []; // {t, d}
    var lastT = 0;
    var lastReport = -THROTTLE_MS; // rAF 时间戳以页面时原点计，初值须为负免得前 10 秒被节流误杀
    function isFrozen() {
        return document.documentElement.classList.contains('folia-frozen');
    }
    function loop(now) {
        if (isFrozen()) {
            frames = [];
            lastT = 0;
            setTimeout(function () { requestAnimationFrame(loop); }, 1000);
            return;
        }
        if (lastT && now - lastT <= 250) {
            frames.push({ t: now, d: now - lastT });
            while (frames.length && now - frames[0].t > WINDOW_MS) frames.shift();
            if (frames.length >= 30 && now - frames[0].t >= WINDOW_MS - 100
                && now - lastReport >= THROTTLE_MS) {
                var sum = 0;
                for (var i = 0; i < frames.length; i++) sum += frames[i].d;
                var avg = sum / frames.length;
                if (avg > THRESHOLD_MS && window.__FOLIA_BRIDGE__) {
                    lastReport = now;
                    window.__FOLIA_BRIDGE__.sendNative({
                        type: 'perfDegraded',
                        fps: Math.round(1000 / avg),
                        avgFrameMs: Math.round(avg * 10) / 10
                    });
                }
            }
        }
        lastT = now;
        requestAnimationFrame(loop);
    }
    requestAnimationFrame(loop);
})();
