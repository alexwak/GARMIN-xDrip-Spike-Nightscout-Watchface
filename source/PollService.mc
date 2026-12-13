import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.PersistedContent;
import Toybox.System;
import Toybox.Time;

// Background polling for the HTTP sources. Runs at most every 5 minutes
// (Connect IQ background limit); the app aligns each run to just after the
// next expected reading. For JugglucoNG push this still polls the JugglucoNG
// web server (xDrip-compatible sgv.json when its web server is enabled) as a
// fallback and to backfill the graph.
//
// Hands the app {t, sgv, delta, dir, dirIdx, rate, cad, src, dispMmol,
// points [[t, mgdl], ...] oldest first, iob?, cob?, tbr?} or {err => [kind, code]}.
(:background)
class SugarServiceDelegate extends System.ServiceDelegate {
    const FETCH_COUNT = 30;

    private var _src as Number = 0;

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        _src = SugarConfig.pollSource();
        var url = SugarConfig.entriesUrl(_src);
        if (url == null) {
            Background.exit({"err" => [SugarConfig.ERR_NO_URL, 0]});
            return;
        }
        var params = {"count" => FETCH_COUNT};
        if (_src == SugarConfig.SRC_NIGHTSCOUT) {
            var token = SugarConfig.nightscoutToken();
            if (token.length() > 0) {
                params["token"] = token;
            }
        } else {
            params["brief_mode"] = "true";
        }
        Communications.makeWebRequest(url, params, jsonGet(), method(:onEntries));
    }

    function onEntries(code as Number, data as Dictionary or String or PersistedContent.Iterator or Null) as Void {
        if (code != 200) {
            Background.exit({"err" => [errorKind(code), code]});
            return;
        }
        var entries = data as Object?;
        if (!(entries instanceof Array) || entries.size() == 0) {
            Background.exit({"err" => [SugarConfig.ERR_NO_READINGS, 0]});
            return;
        }
        Background.exit(parseEntries(entries as Array));
    }

    private function jsonGet() as Dictionary {
        return {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
    }

    // Entries are newest first. sgv is mg/dL on every supported server here
    // (JugglucoNG's server also sends units_hint on the first entry, which we
    // keep for "Auto" display units). AAPS/Spike add iob/cob/tbr to the newest
    // entry when available; Nightscout loop data is not fetched (5-minute and
    // memory budget), glucose is the priority.
    private function parseEntries(entries as Array) as Dictionary {
        var points = [];
        var latestT = 0;
        var latestSgv = 0;
        var dispMmol = false;
        var dirIdx = 99;
        var delta = null;
        for (var i = 0; i < entries.size(); i++) {
            var e = entries[i];
            if (!(e instanceof Dictionary) || e["sgv"] == null || e["date"] == null) {
                continue;
            }
            var t = toSeconds(e["date"]);
            var sgv = toInt(e["sgv"]);
            if (t > latestT) {
                latestT = t;
                latestSgv = sgv;
            }
            points.add([t, sgv]);
            if (i == 0) {
                var hint = e["units_hint"];
                if (hint instanceof String && hint.equals("mmol")) {
                    dispMmol = true;
                }
                var dir = e["direction"];
                if (dir instanceof String) {
                    dirIdx = SugarModel.directionIndex(dir);
                }
                if (e["delta"] != null) {
                    delta = toInt(e["delta"]);
                }
            }
        }
        if (points.size() == 0) {
            return {"err" => [SugarConfig.ERR_NO_READINGS, 0]};
        }
        // Oldest first for merging.
        points.reverse();
        var r = {
            "t" => latestT,
            "sgv" => latestSgv,
            "src" => _src,
            "dispMmol" => dispMmol,
            "histNew" => points,
            "cad" => SugarModel.medianCadence(points)
        };
        if (dirIdx != 99) {
            r["dirIdx"] = dirIdx;
        }
        if (delta != null) {
            r["delta"] = delta;
        }
        var latest = entries[0] as Dictionary;
        var iob = numOrNull(latest["iob"]);
        if (iob != null) { r["iob"] = iob; }
        var cob = numOrNull(latest["cob"]);
        if (cob != null) { r["cob"] = cob; }
        var tbr = numOrNull(firstPresent(latest, ["tbr", "basal", "tempBasals"]));
        if (tbr != null) { r["tbr"] = tbr; }
        return r;
    }

    private function firstPresent(d as Dictionary, keys as Array) {
        for (var i = 0; i < keys.size(); i++) {
            var v = d[keys[i] as String];
            if (v != null) {
                return v;
            }
        }
        return null;
    }

    private function numOrNull(v) as Float? {
        if (v instanceof Number || v instanceof Float || v instanceof Double) {
            return v.toFloat();
        }
        if (v instanceof String) {
            var f = v.toFloat();
            return (f == 0 && !v.equals("0")) ? null : f;
        }
        return null;
    }

    private function toInt(v) as Number {
        if (v instanceof Number || v instanceof Float || v instanceof Double) {
            return v.toNumber();
        }
        if (v instanceof String) {
            return v.toNumber();
        }
        return 0;
    }

    // Entry dates are epoch milliseconds (overflow a 32-bit Number).
    private function toSeconds(v) as Number {
        if (v instanceof String) {
            return v.toNumber() / 1000;
        }
        return (v.toLong() / 1000l).toNumber();
    }

    private function errorKind(code as Number) as Number {
        if (code == Communications.BLE_CONNECTION_UNAVAILABLE) { return SugarConfig.ERR_PHONE; }
        if (code == Communications.NETWORK_REQUEST_TIMED_OUT || code == Communications.BLE_HOST_TIMEOUT) { return SugarConfig.ERR_TIMEOUT; }
        if (code == Communications.NETWORK_RESPONSE_TOO_LARGE) { return SugarConfig.ERR_TOO_LARGE; }
        if (code == 401 || code == 403) { return SugarConfig.ERR_TOKEN; }
        if (code == 404) { return SugarConfig.ERR_NOT_FOUND; }
        return SugarConfig.ERR_OTHER;
    }
}
