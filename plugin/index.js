"use strict";

// Plugin de Stream Deck: batería de periféricos (HyperX Cloud Alpha Wireless
// y Razer Basilisk V3 Pro) leída por HID mediante un lector en PowerShell.

const path = require("path");
const { spawn } = require("child_process");
const { Actions, Plugins, connectStreamDeck } = require("./utils/node-host.js");

const BATTERY_PS = path.join(__dirname, "battery", "battery.ps1");
const DEFAULT_INTERVAL_S = 60;
const MIN_INTERVAL_S = 15;
const READ_TIMEOUT_MS = 30000;

const ICONS = {
    headset: {
        bottom: {
            green: iconDataUri("static/iconHeadset-green.png"),
            yellow: iconDataUri("static/iconHeadset-yellow.png"),
            red: iconDataUri("static/iconHeadset-red.png"),
            gray: iconDataUri("static/iconHeadset-gray.png")
        },
        top: {
            green: iconDataUri("static/iconHeadset-green-top.png"),
            yellow: iconDataUri("static/iconHeadset-yellow-top.png"),
            red: iconDataUri("static/iconHeadset-red-top.png"),
            gray: iconDataUri("static/iconHeadset-gray-top.png")
        }
    },
    mouse: {
        bottom: {
            green: iconDataUri("static/iconMouse-green.png"),
            yellow: iconDataUri("static/iconMouse-yellow.png"),
            red: iconDataUri("static/iconMouse-red.png"),
            gray: iconDataUri("static/iconMouse-gray.png")
        },
        top: {
            green: iconDataUri("static/iconMouse-green-top.png"),
            yellow: iconDataUri("static/iconMouse-yellow-top.png"),
            red: iconDataUri("static/iconMouse-red-top.png"),
            gray: iconDataUri("static/iconMouse-gray-top.png")
        }
    }
};

function iconDataUri(relPath) {
    try {
        const data = require("fs").readFileSync(path.join(__dirname, "..", relPath));
        return "data:image/png;base64," + data.toString("base64");
    } catch (error) {
        console.error("No se pudo cargar el icono " + relPath, error);
        return null;
    }
}

function colorForLevel(level) {
    if (level >= 51) return "green";
    if (level >= 26) return "yellow";
    return "red";
}

// ---------------------------------------------------------------- lectura ---

let pendingRead = null;

function readBatteries() {
    if (pendingRead) return pendingRead;
    pendingRead = new Promise(resolve => {
        let settled = false;
        let timeout = null;
        const finish = value => {
            if (settled) return;
            settled = true;
            if (timeout) clearTimeout(timeout);
            pendingRead = null;
            resolve(value);
        };

        const ps = spawn(
            "powershell.exe",
            ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", BATTERY_PS, "-Device", "all"],
            { windowsHide: true }
        );
        let out = "";
        let err = "";

        // Si el lector se queda colgado, lo matamos: la tecla muestra "—" y
        // Stream Deck sigue respondiendo (nunca bloqueamos el plugin).
        timeout = setTimeout(() => {
            try { ps.kill(); } catch (error) { /* ya terminó */ }
            finish({ error: "el lector HID no respondió a tiempo" });
        }, READ_TIMEOUT_MS);

        ps.stdout.on("data", chunk => { out += chunk.toString(); });
        ps.stderr.on("data", chunk => { err += chunk.toString(); });
        ps.on("error", error => {
            finish({ error: "no se pudo lanzar el lector: " + error.message });
        });
        ps.on("close", code => {
            if (code !== 0 && !out.trim()) {
                finish({ error: "el lector salió con código " + code + (err ? ": " + err.trim() : "") });
                return;
            }
            // Solo importa la última línea con contenido (el JSON).
            const lines = out.trim().split(/\r?\n/).filter(l => l.trim());
            const last = lines[lines.length - 1];
            try {
                finish(JSON.parse(last));
            } catch (error) {
                finish({ error: "JSON inválido del lector: " + error.message });
            }
        });
    });
    return pendingRead;
}

// ---------------------------------------------------------------- pintado ---

// Último título/icono enviado por contexto, para reaplicarlo sin parpadeo
// cuando Stream Deck cambia de estado (posición del texto).
const lastRender = new Map();

// Último nivel leído de verdad por contexto: cuando el dispositivo deja de
// responder (ratón dormido, headset apagado) se muestra ese valor con "*".
// Si no hay lectura en esta sesión se usa el último guardado en los ajustes
// globales, que persiste entre reinicios del plugin.
const lastLevel = new Map();
const persistentLevels = { headset: null, mouse: null };

function lastKnown(kind, context) {
    const own = lastLevel.get(context);
    if (own != null) return own;
    const stored = persistentLevels[kind];
    return typeof stored === "number" ? stored : null;
}

function saveLevel(kind, level) {
    if (persistentLevels[kind] === level) return;
    persistentLevels[kind] = level;
    try {
        global.window.socket.setGlobalSettings({
            headset: persistentLevels.headset,
            mouse: persistentLevels.mouse
        });
    } catch (error) { /* socket cerrado */ }
}

function paintStale(kind, context) {
    const last = lastKnown(kind, context);
    if (last == null) return;
    const icons = ICONS[kind][stateOf(kind, context) === 1 ? "top" : "bottom"];
    const title = last + "%*";
    const icon = icons[colorForLevel(last)];
    global.window.socket.setTitle(context, title);
    if (icon) global.window.socket.setImageData(context, icon);
    lastRender.set(context, { title, icon });
}

function render(kind, context, dev) {
    let title;
    let icon;
    // Layout de icono según la posición del texto: la variante "top" lleva la
    // pila bajo el título y el glifo bajado (generada por tools/make-icons.ps1).
    const icons = ICONS[kind][stateOf(kind, context) === 1 ? "top" : "bottom"];

    // Sin lectura actual: último valor conocido con "*" ("72%*"), o el marcador
    // de estado si aún no se ha leído nada.
    const unreadable = fallback => {
        const last = lastKnown(kind, context);
        if (last == null) {
            title = fallback;
            icon = icons.gray;
        } else {
            title = last + "%*";
            icon = icons[colorForLevel(last)];
        }
    };

    if (!dev || dev.error || !dev.ok) {
        // Dongle mudo/error: si conocemos un valor previo, se marca con "*".
        unreadable("—");
    } else if (kind === "headset") {
        if (!dev.connected) {
            // Apagado/desemparejado: no inventamos porcentaje, se muestra "off"
            // con el icono gris de pila vacia.
            title = "off";
            icon = icons.gray;
        } else if (dev.level == null) {
            unreadable("—");
        } else {
            title = dev.level + "%" + (dev.charging ? "⚡" : "");
            icon = icons[colorForLevel(dev.level)];
            lastLevel.set(context, dev.level);
            saveLevel(kind, dev.level);
        }
    } else {
        if (dev.asleep) {
            unreadable("—");
        } else if (dev.level == null) {
            unreadable("—");
        } else {
            title = dev.level + "%" + (dev.charging ? "⚡" : "");
            icon = icons[colorForLevel(dev.level)];
            lastLevel.set(context, dev.level);
            saveLevel(kind, dev.level);
        }
    }

    global.window.socket.setTitle(context, title);
    if (icon) global.window.socket.setImageData(context, icon);
    lastRender.set(context, { title, icon });
}

// ---------------------------------------------------------------- polling ---

const timers = new Map();

function intervalOfMs(kind, context) {
    const action = kind === "headset" ? plugin.headset : plugin.mouse;
    const settings = (action.data && action.data[context]) || {};
    const n = parseInt(settings.interval, 10);
    if (Number.isFinite(n) && n >= MIN_INTERVAL_S) return n * 1000;
    return DEFAULT_INTERVAL_S * 1000;
}

function stopPolling(context, clearCache = false) {
    if (timers.has(context)) {
        clearInterval(timers.get(context));
        timers.delete(context);
    }
    if (clearCache) {
        lastRender.delete(context);
        lastLevel.delete(context);
    }
}

// Posición del texto elegida en la PI: estado 0 = abajo (por defecto),
// estado 1 = arriba (definidos en el manifest con TitleAlignment).
function stateOf(kind, context) {
    const action = kind === "headset" ? plugin.headset : plugin.mouse;
    const settings = (action.data && action.data[context]) || {};
    return settings.titlePosition === "top" ? 1 : 0;
}

function refresh(kind, context) {
    return readBatteries().then(result => {
        // El lector devuelve ambos; cada tecla pinta solo lo suyo.
        if (result && result[kind]) render(kind, context, result[kind]);
        else render(kind, context, result);
    });
}

let askedGlobalSettings = false;

function startPolling(kind, context) {
    stopPolling(context);
    // Aplica la posición del texto y repinta al instante con el último valor
    // conocido (marcado con *) y el layout de icono correspondiente.
    global.window.socket.setState(context, stateOf(kind, context));
    if (!askedGlobalSettings) {
        askedGlobalSettings = true;
        try { global.window.socket.getGlobalSettings(); } catch (error) { /* sin socket */ }
    }
    if (lastKnown(kind, context) != null) {
        paintStale(kind, context);
    } else {
        const cached = lastRender.get(context);
        if (cached) {
            global.window.socket.setTitle(context, cached.title);
            if (cached.icon) global.window.socket.setImageData(context, cached.icon);
        }
    }
    refresh(kind, context);
    timers.set(context, setInterval(() => refresh(kind, context), intervalOfMs(kind, context)));
}

// ---------------------------------------------------------------- acciones ---

function makeBatteryAction(kind) {
    return new Actions({
        _willAppear(data) {
            startPolling(kind, data.context);
        },
        _willDisappear(data) {
            stopPolling(data.context, true);
        },
        _didReceiveSettings(data) {
            // Cambio de intervalo en la PI: reprograma.
            startPolling(kind, data.context);
        },
        keyUp(data) {
            // Clic en la tecla: refresco inmediato.
            refresh(kind, data.context);
        },
        sendToPlugin(data) {
            // Botón "Actualizar ahora" del Property Inspector.
            if (data.payload && data.payload.event === "refresh") {
                const contexts = this.contextList && this.contextList.length
                    ? this.contextList
                    : [data.context];
                contexts.forEach(context => refresh(kind, context));
            }
        }
    });
}

const plugin = global.plugin = new Plugins("Device Battery");
plugin.headset = makeBatteryAction("headset");
plugin.mouse = makeBatteryAction("mouse");

// Últimos niveles guardados en los ajustes globales: se aplican al arrancar
// (antes de la primera lectura) para que las teclas nunca aparezcan vacías.
plugin.didReceiveGlobalSettings = data => {
    const settings = (data && data.payload && data.payload.settings) || {};
    let changed = false;
    for (const kind of ["headset", "mouse"]) {
        const value = settings[kind];
        if (typeof value === "number" && value >= 0 && value <= 100 && persistentLevels[kind] !== value) {
            persistentLevels[kind] = value;
            changed = true;
        }
    }
    if (!changed) return;
    for (const kind of ["headset", "mouse"]) {
        const action = plugin[kind];
        for (const context of (action.contextList || [])) {
            if (lastLevel.get(context) == null) paintStale(kind, context);
        }
    }
};

// ---------------------------------------------------------------- test ------

async function runTest() {
    const t0 = Date.now();
    const r1 = await readBatteries();
    console.log("lectura 1 (" + (Date.now() - t0) + " ms):", JSON.stringify(r1));
    const r2 = await readBatteries();
    console.log("lectura 2:", JSON.stringify(r2));
}

if (process.argv.includes("--test")) {
    runTest().then(() => process.exit(0));
} else {
    connectStreamDeck();
}
