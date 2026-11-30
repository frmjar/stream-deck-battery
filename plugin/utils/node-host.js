"use strict";

// Host mínimo para ejecutar el plugin como plugin Node.js de Stream Deck.
// Reutiliza la misma forma de eventos que el plugin HTML original
// (`window.socket` y `plugin.<accion>.<evento>`) pero sobre la API de Node.

class Actions {
    constructor(data) {
        this.data = {};
        this.default = {};
        Object.assign(this, data);
    }

    willAppear(data) {
        const { context, payload } = data;
        this.contextList = this.contextList || [];
        if (!this.contextList.includes(context)) {
            this.contextList.push(context);
        }
        this.controllers = this.controllers || {};
        this.controllers[context] = payload?.controller || "Keypad";
        this.data[context] = Object.assign({ ...this.default }, payload?.settings);
        this._willAppear?.(data);
    }

    willDisappear(data) {
        this._willDisappear?.(data);
        if (this.contextList) {
            this.contextList = this.contextList.filter(context => context !== data.context);
        }
        if (this.controllers) {
            delete this.controllers[data.context];
        }
        delete this.data[data.context];
    }

    didReceiveSettings(data) {
        const { context, payload } = data;
        this.data[context] = Object.assign({}, this.default, this.data[context], payload?.settings);
        this._didReceiveSettings?.(data);
    }

    propertyInspectorDidAppear({ action, context }) {
        Actions.currentAction = action;
        Actions.currentContext = context;
    }
}

class Plugins {
    constructor(name) {
        this.name = name;
    }
}

class StreamDeckSocket {
    constructor(webSocket) {
        this.webSocket = webSocket;
    }

    get readyState() {
        return this.webSocket.readyState;
    }

    send(payload) {
        this.webSocket.send(typeof payload === "string" ? payload : JSON.stringify(payload));
    }

    openUrl(url) {
        this.send({ event: "openUrl", payload: { url } });
    }

    sendToPropertyInspector(payload) {
        this.send({
            payload,
            event: "sendToPropertyInspector",
            action: Actions.currentAction,
            context: Actions.currentContext
        });
    }

    setSettings(context, payload) {
        this.send({ event: "setSettings", context, payload });
    }

    getGlobalSettings() {
        this.send({ event: "getGlobalSettings", context: global.window?.pluginUUID });
    }

    setGlobalSettings(payload) {
        this.send({ event: "setGlobalSettings", context: global.window?.pluginUUID, payload });
    }

    setImageData(context, image) {
        this.send({ event: "setImage", context, payload: { target: 0, image } });
    }

    setImagePath(context, path) {
        this.send({ event: "setImage", context, payload: { target: 0, image: path } });
    }

    clearImage(context) {
        this.send({ event: "setImage", context, payload: { target: 0, image: null } });
    }

    setTitle(context, str, row = 0, num = 6) {
        let newStr = "";
        if (row) {
            let nowRow = 1;
            const strArr = str.split("");
            strArr.forEach((item, index) => {
                if (nowRow < row && index >= nowRow * num) {
                    nowRow++;
                    newStr += "\n";
                }
                if (nowRow <= row && index < nowRow * num) {
                    newStr += item;
                }
            });
            if (strArr.length > row * num) {
                newStr = newStr.substring(0, newStr.length - 1);
                newStr += "..";
            }
        }
        this.send({
            event: "setTitle",
            context,
            payload: { target: 0, title: newStr || str }
        });
    }

    setFeedbackLayout(context, layout) {
        this.send({ event: "setFeedbackLayout", payload: { layout }, context });
    }

    setFeedback(context, payload) {
        this.send({ event: "setFeedback", payload, context });
    }

    setState(context, state) {
        this.send({ event: "setState", payload: { state }, context });
    }
}

function parseRegistration() {
    const params = {};
    const argv = process.argv;
    for (let i = 0; i < argv.length - 1; i++) {
        const key = argv[i];
        const value = argv[++i];
        switch (key) {
            case "-port":
                params.port = value;
                break;
            case "-pluginUUID":
                params.pluginUUID = value;
                break;
            case "-registerEvent":
                params.registerEvent = value;
                break;
            case "-info":
                params.info = JSON.parse(value);
                break;
            default:
                i--;
                break;
        }
    }
    return params;
}

function connectStreamDeck() {
    const registration = parseRegistration();
    if (!registration.port || !registration.pluginUUID || !registration.registerEvent) {
        throw new Error("Faltan parámetros de registro de Stream Deck: " + JSON.stringify(registration));
    }

    global.window = global;
    global.window.info = registration.info;
    global.window.pluginUUID = registration.pluginUUID;

    const webSocket = new WebSocket(`ws://127.0.0.1:${registration.port}`);
    const socket = new StreamDeckSocket(webSocket);
    global.window.socket = socket;

    webSocket.onopen = () => {
        webSocket.send(JSON.stringify({
            uuid: registration.pluginUUID,
            event: registration.registerEvent
        }));
    };

    webSocket.onmessage = event => {
        try {
            const data = JSON.parse(event.data);
            const actionName = data.action?.split(".").pop();
            const action = actionName ? global.plugin?.[actionName] : undefined;
            if (action && data.event) {
                action[data.event]?.(data);
            }
            if (data.event) {
                global.plugin?.[data.event]?.(data);
            }
        } catch (error) {
            console.error("No se pudo procesar el mensaje de Stream Deck:", error);
        }
    };

    webSocket.onerror = event => {
        console.error("Error en el socket de Stream Deck:", event?.message || event?.type || "desconocido");
    };

    webSocket.onclose = () => {
        console.error("El socket de Stream Deck se ha cerrado.");
    };

    return { registration, socket, webSocket };
}

module.exports = {
    Actions,
    Plugins,
    StreamDeckSocket,
    connectStreamDeck
};
