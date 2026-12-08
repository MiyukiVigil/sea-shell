.pragma library

// `nmcli dev wifi connect … password` only speaks WPA-PSK; an 802.1X network (eduroam, campus
// Wi-Fi) needs a profile that carries an EAP identity. PEAP + MSCHAPv2 is what eduroam and most
// university networks expect. A failed join deletes the profile so the next try asks again
// instead of NetworkManager replaying the bad credentials.
// Values travel as positional args ($1 ssid, $2 identity, $3 password), never spliced into the script.
var script =
    'nmcli con delete id "$1" >/dev/null 2>&1; '
  + 'nmcli con add type wifi con-name "$1" ssid "$1" '
  + 'wifi-sec.key-mgmt wpa-eap 802-1x.eap peap 802-1x.phase2-auth mschapv2 '
  + '802-1x.identity "$2" 802-1x.password "$3" >/dev/null || exit 1; '
  + 'nmcli --wait 25 con up id "$1" 2>&1 && exit 0; '
  + 'nmcli con delete id "$1" >/dev/null 2>&1; exit 1';

function isEnterprise(security) { return ("" + (security || "")).indexOf("802.1X") >= 0 }

function joinCmd(ssid, identity, password) {
    return ["sh", "-c", script, "sea-wifi-eap", ssid, identity, password];
}

// Saved Wi-Fi profiles may have a connection.id different from their actual SSID (for example,
// geteduroam saves "eduroam (from geteduroam)" with 802-11-wireless.ssid = "eduroam" and EAP-TLS).
// Enumerate by UUID and query 802-11-wireless.ssid + 802-1x.eap so matching, connecting,
// disconnecting, and forgetting work by real SSID rather than assuming connection.id === SSID.
var savedScanScript =
    'nmcli -t -f UUID,TYPE,NAME con show 2>/dev/null | while IFS=: read -r u t n; do '
  + '[ "$t" = "802-11-wireless" ] || continue; '
  + 'nmcli -g 802-11-wireless.ssid,802-1x.eap con show uuid "$u" 2>/dev/null | { '
  + 'IFS= read -r s; IFS= read -r e; printf \'%s\\t%s\\t%s\\t%s\\n\' "$u" "$s" "$e" "$n"; }; done';

function savedScanCmd() {
    return ["sh", "-c", savedScanScript];
}

function emptySaved() {
    return { ssids: [], bySsid: {}, eapBySsid: {}, connToSsid: {} };
}

function parseSaved(text) {
    var out = emptySaved();
    if (!text) return out;
    var lines = text.trim().split("\n");
    for (var i = 0; i < lines.length; i++) {
        if (!lines[i]) continue;
        var p = lines[i].split("\t");
        var uuid = (p[0] || "").trim();
        var conn = (p[3] || "").replace(/\\:/g, ":");
        var ssid = (p[1] || "") || conn;
        var eap = (p[2] || "").trim().toLowerCase();
        if (!uuid || !ssid) continue;
        if (!(ssid in out.bySsid)) {
            out.bySsid[ssid] = [];
            out.ssids.push(ssid);
        }
        out.bySsid[ssid].push(uuid);
        if (eap && !out.eapBySsid[ssid]) out.eapBySsid[ssid] = eap;
        if (conn) out.connToSsid[conn] = ssid;
    }
    return out;
}

function uuidsFor(saved, ssid) {
    return (saved && saved.bySsid && saved.bySsid[ssid]) ? saved.bySsid[ssid] : [];
}

function resolveSsid(saved, connName) {
    if (!connName) return "";
    return (saved && saved.connToSsid && saved.connToSsid[connName]) ? saved.connToSsid[connName] : connName;
}

// Certificate-based 802.1X profiles (e.g. geteduroam EAP-TLS) don't authenticate with a
// username+password form; if bringing one up fails, surface the error instead of prompting.
function isCertProfile(saved, ssid) {
    var eap = (saved && saved.eapBySsid && saved.eapBySsid[ssid]) ? saved.eapBySsid[ssid] : "";
    return eap.split(/[,\s]+/).indexOf("tls") >= 0;
}

function upCmd(uuid, mergeStderr) {
    return mergeStderr
        ? ["sh", "-c", 'nmcli --wait 25 con up uuid "$1" 2>&1', "sea-wifi-up", uuid]
        : ["nmcli", "--wait", "25", "con", "up", "uuid", uuid];
}

function downCmd(uuids, ssid) {
    if (uuids && uuids.length > 0)
        return ["sh", "-c", 'for u in "$@"; do nmcli con down uuid "$u" >/dev/null 2>&1; done', "sea-wifi-down"].concat(uuids);
    return ["sh", "-c", 'nmcli con down id "$1" >/dev/null 2>&1', "sea-wifi-down", ssid];
}

function forgetCmd(uuids, ssid, notify) {
    var tail = notify ? '; notify-send "sea-shell" "Forgot $1"' : "";
    if (uuids && uuids.length > 0)
        return ["sh", "-c", 's=$1; shift; for u in "$@"; do nmcli con delete uuid "$u" >/dev/null 2>&1; done' + (notify ? '; notify-send "sea-shell" "Forgot $s"' : ""), "sea-wifi-forget", ssid].concat(uuids);
    return ["sh", "-c", 'nmcli con delete id "$1" >/dev/null 2>&1' + tail, "sea-wifi-forget", ssid];
}
