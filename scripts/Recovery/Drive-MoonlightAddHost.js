const fs = require("fs");
const path = require("path");
const https = require("https");
let WebSocket;
try {
  WebSocket = require("ws");
} catch {
  WebSocket = require("C:\\Users\\micha\\.codex\\tools\\tv\\node_modules\\ws");
}

const host = process.env.SAMSUNG_TV_HOST || "192.168.1.173";
const pcHost = process.env.MOONLIGHT_PC_HOST || "192.168.1.129";
const tokenPath =
  process.env.SAMSUNG_TV_TOKEN_PATH ||
  path.join(process.env.USERPROFILE || "C:\\Users\\micha", ".codex", "state", "tv", "samsung-tv-token.json");
const clientName = process.env.SAMSUNG_TV_CLIENT_NAME || "Codex Samsung Remote";
const moonlightAppId = "MoonLightS.MoonlightWasm";

function readToken() {
  if (!fs.existsSync(tokenPath)) throw new Error(`Missing token file: ${tokenPath}`);
  return JSON.parse(fs.readFileSync(tokenPath, "utf8")).token || "";
}

function websocketUrl() {
  const params = new URLSearchParams({
    name: Buffer.from(clientName).toString("base64"),
    token: readToken(),
  });
  return `wss://${host}:8002/api/v2/channels/samsung.remote.control?${params}`;
}

function delay(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function request(method, url) {
  return new Promise((resolve, reject) => {
    const req = https.request(url, { method, rejectUnauthorized: false, timeout: 5000 }, (res) => {
      res.resume();
      res.on("end", () => resolve(res.statusCode));
    });
    req.on("timeout", () => req.destroy(new Error(`Timeout: ${method} ${url}`)));
    req.on("error", reject);
    req.end();
  });
}

async function launchMoonlight() {
  for (const method of ["DELETE", "POST", "PUT"]) {
    try {
      const status = await request(method, `https://${host}:8002/api/v2/applications/${moonlightAppId}`);
      console.log(`APP_${method}_${status}`);
    } catch (err) {
      console.log(`APP_${method}_ERR ${err.message}`);
    }
    await delay(900);
  }
  await delay(5500);
}

function sendKey(ws, key, cmd = "Click") {
  ws.send(JSON.stringify({
    method: "ms.remote.control",
    params: {
      Cmd: cmd,
      DataOfCmd: key,
      Option: "false",
      TypeOfRemote: "SendRemoteKey",
    },
  }));
  console.log(`KEY_SENT ${cmd} ${key}`);
}

function sendText(ws, text) {
  ws.send(JSON.stringify({
    method: "ms.channel.emit",
    params: {
      event: "custom.remote.textReceived",
      to: "broadcast",
    },
  }));
  console.log("TEXT_RECEIVED_BROADCAST_SENT");
  ws.send(JSON.stringify({
    method: "ms.remote.control",
    params: {
      Cmd: Buffer.from(text, "utf8").toString("base64"),
      DataOfCmd: "base64",
      TypeOfRemote: "SendInputString",
    },
  }));
  console.log(`TEXT_SENT ${text}`);
}

function endText(ws) {
  ws.send(JSON.stringify({
    method: "ms.remote.control",
    params: {
      TypeOfRemote: "SendInputEnd",
    },
  }));
  console.log("TEXT_END_SENT");
}

async function sequence(ws) {
  const keys = [
    "KEY_RETURN",
    "KEY_RETURN",
    "KEY_ENTER",
    "KEY_ENTER",
  ];
  for (const key of keys) {
    sendKey(ws, key);
    await delay(650);
  }

  sendText(ws, pcHost);
  await delay(1200);
  endText(ws);
  await delay(1200);

  for (const key of ["KEY_TAB", "KEY_TAB", "KEY_ENTER", "KEY_RIGHT", "KEY_ENTER", "KEY_DOWN", "KEY_ENTER"]) {
    await delay(750);
    sendKey(ws, key);
  }

  await delay(18000);
  ws.close();
}

(async () => {
  await launchMoonlight();
  console.log(`WS_CONNECT host=${host} pcHost=${pcHost}`);
  const ws = new WebSocket(websocketUrl(), { rejectUnauthorized: false });
  const timer = setTimeout(() => {
    console.error("WS_TIMEOUT");
    ws.terminate();
    process.exit(2);
  }, 45000);

  ws.on("message", (data) => {
    const text = data.toString();
    console.log(text);
    try {
      const msg = JSON.parse(text);
      if (msg.event === "ms.channel.connect") {
        sequence(ws).catch((err) => {
          console.error(err.stack || err.message || err);
          ws.close();
        });
      }
    } catch {
      // Keep raw message already logged above.
    }
  });

  ws.on("error", (err) => {
    clearTimeout(timer);
    console.error("WS_ERROR", err.stack || err.message || err);
    process.exit(1);
  });

  ws.on("close", () => {
    clearTimeout(timer);
    console.log("WS_CLOSED");
  });
})();
