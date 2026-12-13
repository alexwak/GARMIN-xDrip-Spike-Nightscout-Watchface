import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;

// Shared settings/storage access for the watch face and the background service.
(:background)
module SugarConfig {
    const STORAGE_KEY = "sugarState";
    const ERROR_KEY = "sugarErr";
    const JUG_KEY = "jugState";

    // DataSource property values (also the list in resources/settings/settings.xml).
    const SRC_NIGHTSCOUT = 0;
    const SRC_XDRIP = 1;
    const SRC_AAPS = 2;
    const SRC_SPIKE = 3;
    const SRC_JUG_WEB = 4;
    const SRC_JUG_PUSH = 5;

    // Units property values.
    const UNITS_AUTO = 0;
    const UNITS_MGDL = 1;
    const UNITS_MMOL = 2;

    // Error kinds sent by the background service as [kind, code].
    const ERR_NO_URL = 1;
    const ERR_NO_READINGS = 2;
    const ERR_PHONE = 3;
    const ERR_TIMEOUT = 4;
    const ERR_TOO_LARGE = 5;
    const ERR_TOKEN = 6;
    const ERR_NOT_FOUND = 7;
    const ERR_OTHER = 8;

    const MMOL = 18.0182;
    // Stored graph points: enough for 6 h at 1-minute cadence.
    const HIST_MAX_POINTS = 360;
    const HIST_KEEP_SECONDS = 6 * 3600;

    function getNumber(key as String, fallback as Number) as Number {
        var v = Application.Properties.getValue(key);
        return (v instanceof Number) ? v : fallback;
    }

    function getBool(key as String, fallback as Boolean) as Boolean {
        var v = Application.Properties.getValue(key);
        return (v instanceof Boolean) ? v : fallback;
    }

    function getString(key as String) as String {
        var v = Application.Properties.getValue(key);
        return (v instanceof String) ? v : "";
    }

    function source() as Number {
        return getNumber("DataSource", SRC_JUG_PUSH);
    }

    // Polling runs for every source: the JugglucoNG push source polls the
    // JugglucoNG web server as a fallback/graph filler.
    function pollSource() as Number {
        var s = source();
        return (s == SRC_JUG_PUSH) ? SRC_JUG_WEB : s;
    }

    function unitsMode() as Number {
        return getNumber("Units", UNITS_AUTO);
    }

    function delaySec() as Number {
        var d = getNumber("DelaySec", 20);
        if (d < 0) { return 0; }
        if (d > 120) { return 120; }
        return d;
    }

    function strictFiveMin() as Boolean {
        return getBool("StrictFiveMin", false);
    }

    function graphHours() as Number {
        var h = getNumber("GraphHours", 3);
        if (h < 1) { return 1; }
        if (h > 6) { return 6; }
        return h;
    }

    function lowMgdl() as Number {
        return threshold("Low", 70, 40, 150);
    }

    function highMgdl() as Number {
        return threshold("High", 180, 100, 400);
    }

    // A threshold typed in either unit: under 30 is read as mmol/L.
    function threshold(key as String, fallback as Number, min as Number, max as Number) as Number {
        var v = Application.Properties.getValue(key);
        if (!(v instanceof Number || v instanceof Float || v instanceof Double)) {
            return fallback;
        }
        var f = v.toFloat();
        if (f < 30) {
            f = f * MMOL;
        }
        var mgdl = Math.round(f).toNumber();
        return (mgdl < min || mgdl > max) ? fallback : mgdl;
    }

    function nightscoutBase() as String? {
        var url = getString("NightscoutUrl");
        if (url.startsWith("https://")) {
            url = url.substring(8, url.length());
        } else if (url.startsWith("http://")) {
            url = url.substring(7, url.length());
        }
        while (url.length() > 0 && url.toCharArray()[url.length() - 1] == '/') {
            url = url.substring(0, url.length() - 1) as String;
        }
        return (url.length() == 0) ? null : url;
    }

    // Full URL of the sgv entries endpoint for a source, or null if not configured.
    // The phone-side servers (xDrip+, AndroidAPS, Spike, JugglucoNG) all speak the
    // Nightscout v1 sgv.json shape on their local port; Garmin Connect relays the
    // request to the phone, so 127.0.0.1 reaches them.
    function entriesUrl(src as Number) as String? {
        if (src == SRC_XDRIP || src == SRC_JUG_WEB) {
            return "http://127.0.0.1:17580/sgv.json";
        }
        if (src == SRC_AAPS) {
            return "http://127.0.0.1:28891/sgv.json";
        }
        if (src == SRC_SPIKE) {
            return "http://127.0.0.1:1979/sgv.json";
        }
        if (src == SRC_NIGHTSCOUT) {
            var base = nightscoutBase();
            return (base == null) ? null : "https://" + base + "/api/v1/entries/sgv.json";
        }
        return null;
    }

    function nightscoutToken() as String {
        return getString("NightscoutToken");
    }
}
