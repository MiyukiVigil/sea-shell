const NATIVE_HOST = "tech.miyukivigil.seaguard";
const api = typeof browser !== "undefined" ? browser : chrome;

let port = null;
let cachedPolicy = null;

function ensurePort() {
  if (port) return port;
  try {
    port = api.runtime.connectNative(NATIVE_HOST);
    port.onDisconnect.addListener(() => {
      port = null;
    });
    port.onMessage.addListener((resp) => {
      if (resp && resp.policy) {
        cachedPolicy = resp.policy;
      }
      if (resp && resp.status && resp.status.locked) {
        enforceActiveTab(resp.status);
      }
    });
    port.postMessage({ cmd: "status" });
  } catch (_) {
    port = null;
  }
  return port;
}

function normHost(urlStr) {
  try {
    return new URL(urlStr).hostname.toLowerCase().replace(/^www\./, "");
  } catch (_) {
    return "";
  }
}

function matchesBlocked(urlStr) {
  if (!cachedPolicy || !cachedPolicy.enabled) return false;
  const host = normHost(urlStr);
  if (!host) return false;
  for (const d of cachedPolicy.domains || []) {
    const dom = d.toLowerCase().replace(/^www\./, "");
    if (host === dom || host.endsWith("." + dom)) return true;
  }
  const clean = urlStr.toLowerCase().replace(/^https?:\/\//, "").replace(/^www\./, "").split("?")[0];
  for (const p of cachedPolicy.url_paths || []) {
    const pp = p.toLowerCase().replace(/\/+$/, "");
    if (clean === pp || clean.startsWith(pp + "/")) return true;
  }
  return false;
}

async function enforceActiveTab(status) {
  const tabs = await api.tabs.query({ active: true, lastFocusedWindow: true });
  const tab = tabs && tabs[0];
  if (!tab || !tab.url || !tab.id) return;
  if (matchesBlocked(tab.url)) {
    const reason = encodeURIComponent(status.reason || "Blocked by Sea Guard");
    const target = api.runtime.getURL(`blocked.html?reason=${reason}&end=${encodeURIComponent(status.curfew_end || "07:00")}`);
    api.tabs.update(tab.id, { url: target });
  }
}

async function tick() {
  const p = ensurePort();
  if (!p) return;
  const tabs = await api.tabs.query({ active: true, lastFocusedWindow: true });
  const tab = tabs && tabs[0];
  if (!tab || !tab.url || !tab.url.startsWith("http")) return;
  const domain = normHost(tab.url);
  p.postMessage({
    cmd: "browser_heartbeat",
    domain,
    url: tab.url,
    delta_secs: 2
  });
}

api.alarms.create("sea-guard-tick", { periodInMinutes: 1 / 30 });
api.alarms.onAlarm.addListener((a) => {
  if (a.name === "sea-guard-tick") tick();
});
api.tabs.onUpdated.addListener((tabId, info, tab) => {
  if (info.url && info.url.startsWith("http")) {
    const p = ensurePort();
    if (p) {
      p.postMessage({
        cmd: "browser_heartbeat",
        domain: normHost(info.url),
        url: info.url,
        delta_secs: 0
      });
    }
  }
});
