# SugarWatch NG — fork with JugglucoNG support and a customisable face

> **Українською (коротко).** Це форк alexwak/GARMIN-xDrip-Spike-Nightscout-Watchface.
> Додано підтримку JugglucoNG двома способами (push щосекунди сенсора — див. нижче,
> і локальний вебсервер), а також повну кастомізацію полів лицьового екрана:
> поверхи вимкнені за замовчуванням, кроки/пульс/батарею/графік/IOB-COB-TBR
> можна вмикати й вимикати в налаштуваннях застосунку в Garmin Connect.
> Налаштування й підписи на годиннику перекладені українською мовою
> (якщо мова пристрою — українська).
> Деталі англійською нижче; оригінальний README swissalpine збережено після роздільника.

This fork adds two things to the watch face described in the upstream README
(which is kept verbatim at the bottom of this file):

1. **JugglucoNG support, including a value every reading.** JugglucoNG can push
   readings to a Connect IQ app through the Garmin Connect IQ Mobile SDK (the
   Kerfstok wire protocol it inherited from Juggluco). This face implements
   that receiver, so a 1-minute sensor (for example Libre 3 via JugglucoNG)
   updates the face **every minute**, bypassing the 5-minute background polling
   limit that applies to every HTTP source. The face also polls JugglucoNG's
   xDrip-compatible web server (port 17580, field JugglucoNG web server, or as
   an automatic fallback behind the push source) and replies to the phone's
   history sync (PUTNUMS/GOTNUMS) so the graph fills in.
2. **Customisation.** Every element of the original face can now be toggled in
   the face settings (Garmin Connect app > device > Watch Faces > SugarWatch NG):
   floors climbed (**off by default**, so a vivoactive 6 does not waste space on
   them), steps with goal bar, heart rate, battery, date,
   graph, 5-minute delta, reading age, IOB/COB/TBR line, range colouring, low
   power mode, graph window (1-6 h), units (auto/mg/dL/mmol/L), low/high targets
   in either unit, fetch delay, and strict 5-minute polling without alignment.
   Hidden fields close up and the remaining ones spread out.

The upstream repository contains only a README (no source code and no licence),
so this fork's Monkey C sources under source/ are a new, original implementation
of the face described there — not the upstream author's code, which is not in
this repository. It keeps the upstream behaviour for the classic sources
(xDrip+, AndroidAPS, Spike, Nightscout, polling aligned to just after the next
reading) and adds the JugglucoNG paths above. Not a medical device: never make a
treatment decision from a watch reading; always verify with your CGM app/meter.

## JugglucoNG setup

### Push, a new value every reading (recommended)

1. Install this watch face on the watch (developer build, see Building below)
   and select it as the active watch face.
2. In JugglucoNG on the phone open the Garmin/Kerfstok settings
   (Settings > Watch > Garmin Connect IQ / Kerfstok), enable the Garmin
   integration, and enable sending glucose to the watch.
3. Set the Garmin Watch app ID in JugglucoNG to this face's id, without dashes:

   7139B45CCBE94C88A839761B8DA7D21D

   (GarminStatus > Config > ID in JugglucoNG; the field only accepts 32 hex
   characters. The default id points at the Kerfstok store app, not at this
   face, so this step is required.)
4. In the face settings (Garmin Connect app) set Data source to
   "JugglucoNG push (every reading)".
5. Keep Garmin Connect running in the background and exempt both it and
   JugglucoNG from battery optimisation (see dontkillmyapp.com for your phone).

While this face is the active watch face, each new sensor reading is pushed to
the watch as it arrives — every minute for 1-minute sensors — and queued
messages are delivered promptly. The face acknowledges every message and
answers the phone's history sync; if pushes stop for over 90 seconds it re-asks
the phone to start sending.

### Web server fallback (polling, at most every 5 minutes)

1. In JugglucoNG enable its web server (the xDrip-compatible HTTP server on
   port 17580, "active"; "local only" is fine).
2. In the face settings pick "JugglucoNG web server" — or keep the push source,
   which still polls this server roughly every 5 minutes to backfill the graph
   and to cover push interruptions. Poll errors are ignored while push data is
   fresh.

## Other data sources

Unchanged from upstream: xDrip+ (enable its web server; face polls
127.0.0.1:17580), AndroidAPS (enable the Garmin plugin; 127.0.0.1:28891, shows
IOB/COB/TBR when the plugin sends them), Spike on iOS (enable its internal HTTP
server; 127.0.0.1:1979) and Nightscout (URL without https:// plus an optional
readable access token). See the upstream README below for their setup and the
troubleshooting/error-code tables.

## Customisation settings

Settings titles and on-face labels are localised: English by default, Ukrainian
(resources-ukr) when the device language is Ukrainian.

| Setting | Default | Meaning |
| --- | --- | --- |
| Data source | JugglucoNG push | JugglucoNG push / JugglucoNG web server / Nightscout / xDrip+ / AndroidAPS / Spike |
| Units | Auto | Auto (phone/source unit), mg/dL or mmol/L |
| Low / High target | 70 / 180 | In either unit: under 30 means mmol/L |
| Delay after reading | 20 s | How long after an expected reading a poll runs |
| Strictly every 5 min | off | Disable reading-time alignment |
| Show floors climbed | **off** | e.g. keep it off on vivoactive 6 |
| Show steps / heart rate / battery | on | Bottom data row; hidden items close up |
| Show date / graph / delta / age / IOB-COB-TBR | on | Face elements |
| Colour glucose by range | on | Off = white glucose value |
| Low power mode | off | Dim face with time + glucose only (also applies in sleep/AOD) |
| Graph window | 3 h | 1-6 hours |

## Building

Needs the Connect IQ SDK (built and CI-checked with 9.1.0) with the manifest
devices installed, plus a developer key. Garmin serves SDK device files only to
a signed-in account, e.g. through the community connect-iq-sdk-manager CLI:

    connect-iq-sdk-manager agreement accept --agreement-hash=<hash>
    connect-iq-sdk-manager login
    connect-iq-sdk-manager sdk set 9.1.0
    connect-iq-sdk-manager device download --manifest=manifest.xml

Generate a key once (never commit it) and build:

    openssl genrsa -out developer_key.pem 4096
    openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key.der -nocrypt
    monkeyc -d vivoactive6 -f monkey.jungle -o bin/SugarWatchNG.prg -y developer_key.der -w
    monkeyc -e -r -f monkey.jungle -o dist/SugarWatchNG.iq -y developer_key.der -w

The GitHub Actions workflow (.github/workflows/build.yml) does the same build
for every manifest device when the GARMIN_USERNAME / GARMIN_PASSWORD /
CIQ_AGREEMENT_HASH secrets are present, and validates the XML resources either
way. A signed .iq can be copied to the watch (GARMIN/APPS over USB) or installed
from the Connect IQ app on the phone.

## Credits and licence notes

Upstream watch face and README: swissalpine (store app; this repository's
original README is reproduced below unchanged). JugglucoNG push protocol:
ctqvva/JugglucoNG (GPL-3.0), originally Juggluco by Jaap Korthals Altes — the
message kind codes and shapes in source/JugPush.mc mirror its nums/AllData
sender; the receiver here is original code written against that wire format.
CI setup adapted from AlFontal/dotscout-garmin (MIT). Garmin, Connect IQ and
device names are trademarks of Garmin Ltd.

---

# Original upstream README (swissalpine), unchanged

# **GARMIN-xDrip-Spike-Nightscout-Watchface**

xDrip-Spike-Spike-Nightscout-Watchface gets your CGM bloodglucose readings directly to your wrist! 

This watchface displays the time and date, your last blood glucose reading including a graph, the trend and age of the last reading, your daily steps including a step related progress bar, your actual heartrate (if enabled in the settings of your device), a notification count and alarm count..

Additionally if you have closed the loop with AndroidAPS it shows your loop status (IOB, TBR and COB).
Spike user can see IOB and COB, but unfortunately no basal is submitted. 

There are four phone synchronization possibilities: 
1. xDrip+ (Android only, no internet connection required)
2. AAPS (Android only, version 3.2.0.4 or newer, no internet connection required)
3. Spike (iOS only, no internet connection required) 
4. Nightscout (cross-platform, internet connection required). 

------------------------
## **PLEASE READ THIS ADVISORY FIRST**
Never make a medical decision based on a reading that you see on this app e.g. your watch. Always perform a fingerstick blood glucose check first.

## **Invite me for a coffee** :-)
<a target="_blank" href="https://paypal.me/AndMay">paypal.me/AndMay</a>

## **Contributing**
Please report bugs, errors and feature requests. Before doing so, please read the [Troubleshooting Q&A](#troubleshooting-qa).

------------------------
## **Watchface Settings**
You can change the settings in the Garmin Connect Mobile App or Garmin Express on a Windows/Mac. Available settings:

1. Choose your companion app: xDrip+, AAPS, Spike or Nightscout (optional secured with an access-token) 
1. Adjust the lower and upper target of your bloodglucose readings (standard: 70-180 mg/dl / 3,9 mmol/l - 180 mg/dl / 10,0 mmol/l).
1. Change the delay of the request (standard: 15-30 seconds after the last reading) by adding or substracting some seconds if the timing does not work. If adjusting the delay of the query does not help, you can also completely deactivate the automatic approach to the time of the measurement.
1. Low Power Mode: Displays a dark, reduced watchface with clock and CGM value when the watch is in low power mode (recommended for amoled displays).
1. Additional settings: Colorize bars and bg value, show notification count if any.

------------------------
## **Setup**
### **Install Companion App**
This watchface can receive data from either xDrip+, AAPS or Spike (which are all apps on your phone) or from a Nightscout instance.

You need to install the xDrip+, AAPS (Android only) or Spike app (iOS only):

- Android: xDrip+ https://github.com/NightscoutFoundation/xDrip/releases or https://jamorham.github.io/#xdrip-plus
- Android: AAPS https://github.com/nightscout/AndroidAPS/
- iOS: https://spike-app.com
- Nightscout: https://github.com/nightscout/cgm-remote-monitor/releases or http://www.nightscout.info/

**You can not find these apps in app stores!**

See the following section on how to setup the individual applications.
### **xDrip+**
1. In xDrip+, enable the xDrip Web-Server (Settings -> Inter-App Settings -> enable "xDrip Web-Server", but *not* the "Open Web Server")
2. in the watchface settings select "xDrip+ (Android only)"

#### *Test xDrip+*
If you'd like to see, if xDrip+ is configured correctly, query the URL `http://127.0.0.1:17580/sgv.json?count=12` in your phone's webbrowser. If there is some text output with time stamps and glucose values, xDrip is set up correctly.

### **AAPS**
1. Enable the Garmin Plugin (AAPS: Config Builder > Garmin Plugin)
2. In the watchface settings select "AAPS".
3. Do not define a request key (leave the field blank).

#### *Test AAPS*
See [Text xDrip+](#test-xdrip), but change the URL to `http://127.0.0.1:28891/sgv.json?count=12&brief_mode=true`.

### **Spike**
1. In Spike, enable the Internal HTTP Server (Settings -> Integration -> Internal HTTP Server).
1. In the watchface settings select "Spike (iOS only)".

#### *Test Spike*
See [Text xDrip+](#test-xdrip), but change the URL to `http://127.0.0.1:1979/sgv.json?count=2`.

### **Nightscout**
1. In the watchface settings select "Nightscout URL (mobile data connection required)"
1. Enter your nightscout URL, but without `https` or `/api/v1/...`, e.g. `yourapp.heroku.com`.

If your nightscout requires an api-password (i.e. is not readable to the whole internet), you need to generate an access token. If not, you can leave the `token` field empty.

**Security Advise:** For the sake of your very personal medical data, please do not expose your nightscout to the internet without a password protection!

3. To generate an access token, open your nightscout website, navigate to "Admin Tools" and click "Add new Subject". Supply a name (like `garmin`) and a role (the role must be at least `readable`!) and hit Save.
4. copy the access token (looks like `garmin-XXXXXXXXXXXX`) to the corresponding field inside the watchface settings of the Garmin Connect Mobile App or Garmin Express.

#### *Testing Nightscout*
See [Test xDrip+](#test-xdrip), but change the URL to
- `https://<YOURAPP.HEROKU.COM>/api/v1/entries/sgv.json?count=12` in case, you need no access token
- or `https://<YOURAPP.HEROKU.COM>/api/v1/entries/sgv.json?count=12&token=<ACCESS-TOKEN>` in case, you need an access token.

### **AndroidAPS**
If you like to see your loop status enable "AAPS" as data source; the previous option via xDrip+ and the AAPS status line is deprecated and will be removed soon.

------------------------
## **Troubleshooting Q/A**
*Q:* My watch does not display the glucose data instantly. What can I do? 
<br/>
*A:* Check the settings via the Garmin Connect Mobile App and wait at least 5 minutes. The Garmin SDK only allows data polling every 5 minutes, faster update rates are not possible.

*Q:* How do I get xDrip+ alarms and how can I snooze them?
<br />
*A:* Unfortunately Watchfaces cannot issue alarms automatically (sound, vibration, etc.). But it is possible to display and acknowledge/snooze the xDrip+ alarms on the watches. To do this, the xDrip+ app must be allowed to send messages in the Garmin Connect Mobile app: <br />
Settings > Notifications > App Notifications

- Notification Access: enabled <br />
- xDrip+: enabled

Another possibility is that a watch setting is working against it. Go to: <br />
Garmin Connect Mobile App > Garmin Devices > Your device > Sounds & Alerts > Smart Notifications. <br />
Check if  the notifications under "General Use" and "During an Activity" are enabled (Show: all, Privacy: off, Alert: not "none").

*Q:* The watchfaces has a delay with respect to what's shown in xDrip+ etc.. What can I do?
<br/>
*A:* If you think the synchronisation between the app and xDrip+ isn't perfect adjust the delay in the settings.<br />
If you still get values only every 10 minutes despite adjusting the delay, then you can also disable the algorithm that tries to approach the time of the measurement. Then the watch will stubbornly ask for a new value every 5 minutes:<br />
Garmin Connect Mobile App > Your Device > Appearance > Watchfaces > xDrip+/Spike/Nightscout Watch > Settings:<br />
Size of the additional delay of the query: "Query strict every 5 min. ..." (Scroll up!)

*Q:* After some time, the blood glucose values are no longer updated ...
<br />
*A:* Often, energy-saving measures of the cell phone firmware lead to the fact that apps necessary for the query of blood glucose values are closed in the background. In particular, the Garmin Connect Mobile app and both Bluetooth apps (system apps) should not be restricted.
The website https://dontkillmyapp.com/ explains what to do for various cell phone types.

*Q:* The glucose data is not updated automatically on my **Fenix 6 & Enduro**
<br/>
*A:* Unfortunately, the firmware of the Fenix 6 and Enduro series has a bug that prevents updating the blood glucose data. This is not a problem with this watchface, there is nothing I can do about it:
https://forums.garmin.com/developer/connect-iq/i/bug-reports/fenix-6-with-background-app-watchface-doesn-t-update
<br/>**Starting from the public beta 20.82, this issue seems fixed!** The new firmware can be dowloaded [here](https://forums.garmin.com/outdoor-recreation/outdoor-recreation/f/fenix-6-series/290079/fenix-6-series---20-82-public-beta). Please check, if there is even newer software meanwhile.


*Q:* I get an "Error: -400".
<br/>
*A:* There is a communication error between the companion app (xDrip+, AAPS, Nightscout or Spike) and the Garmin Connect Mobile app:
INVALID_HTTP_BODY_IN_NETWORK_RESPONSE - Response body data is invalid for the request type.

## **Documented Error Codes**
See the error code table from the [Garmin SDK Documentation](https://developer.garmin.com/connect-iq/api-docs/Toybox/Communications.html).

Some of the codes are handled explicitely:
| Error Code | Explanation | Possible Solution |
|------------|--------|-------------------|
| `Bluetooth!` | The Phone is not connected. | Reconnect your phone to the Garmin device |
| `Error: -1`<br/>`Bluetooth?` | `BLE_ERROR`: A generic BLE error has occurred. | Check the bluetooth connection settings |
| `Error: -2`<br/>`Bluetooth?` | `BLE_HOST_TIMEOUT`: We timed out waiting for a response from the host. | Check the bluetooth connection settings |
| `Error: -104`<br/>`Bluetooth?` | `BLE_CONNECTION_UNAVAILABLE`: No BLE connection is available. | Check the bluetooth connection settings |
| `Error: -300`<br/>`Settings?` | `NETWORK_REQUEST_TIMED_OUT`: Request timed out before a response was received | Check the settings of the watchface and your companion app. See [Setup](#setup) |
| `Error: -400` | `INVALID_HTTP_BODY_IN_NETWORK_RESPONSE`: Response body data is invalid for the request type. | Check the settings of the watchface and your companion app. See [Setup](#setup) |
| `Error: -401` | `UNAUTHORIZED`:  Unauthorized web access. | Most likely connected to Nightscout integration. Check the URL, the access token if the token has `readable` role. |
| `Error: -403`<br/>`Device Memory!` | `NETWORK_RESPONSE_OUT_OF_MEMORY`: Ran out of memory processing network response. | We messed something up. Please contact us! | 
| `Error: -404`<br/>`URL Settings?` | `PAGE_NOT_FOUND`: Check, if xDrip/AAPS/Spike are configured correctly, or if the nightscout URL and token are provided. | 

------------------------
## **Changelog** <br />
 <br />
v4.27 - Code changes<br />
v4.26 - Support for new devices (Instinct 3 Amoled, due to the display covers, other Instinct watches are not supported)<br />
V4.25 - Support for new devices (fenix 8)<br />
V4.24 - Support for fr165<br />
V4.23 - Prepare AAPS update<br />
V4.22 - Fix Nightscout with token request<br />
V4.21b - Fix iob and cob not shown (Spike)<br />
V4.20 - Support for direct requests to AAPS (works with dev build after 12/01/2023)<br />
V4.13 - Support for Fenix 7 pro solar<br />
V4.12 - Design optimization for very large amoled displays, prevent out of memory issues on older devices<br />
V4.11 - Support for new devices (vivoactive 5, venu 3/3s)<br />
V4.10 - Optimizations of the delay function<br />
V4.05 - Support for new devices (Epix Pro Gen2, Fenix 7 Pro etc.)<br />
V4.04 - Fix bug if timestamp is formatted as float instead of long<br />
V4.03 - Avoid redundant caching <br />
V4.02 - Fix: reactivation of the approximation to the time of the last measurement <br />
V4.01 - Try to fix a rare bug (only one bg reading was sent) <br />
V4.00 - Measurements are accumulated with each query (useful if minute-by-minute measurements are transmitted) <br />
V3.98.1 - Lighter gray in lower power mode to increase readability <br />
V3.96b/c/d/e - Support for new devices (f.e. vivoactive hr, fr 965) <br />
V3.96 - Support for Forerunner 55 <br />
V3.95 - Support for Venu 2 sq, bigger icons for high resolution displays <br />
V3.91 - New setting: Disable the approximation of the time of measurement (not recommended, but helpful if the algo can't adjust the time of the request) <br />
V3.90 - Support for new devices (Forerunner 955 series, Edge 1040 series) <br />
V3.81 - Format Spikes IOB without decimal digits <br />
V3.80 - Spike App: Show IOB and COB (TBR isn't supported afaik) <br />
V3.75 - Try to fix the problem of missing data if the watchface was not active for a while (code from Vaughanabe13)<br />
V3.70 - Swap Icons and Text for steps / stairs Up / heartrate, exchange some icons (@Trenar) and introduce icons for AAPS status (@swissalpine)<br />
V3.60 - Possibility to secure Nightscout with a readable token; alarm clock icon to show active alarms - Readme (all credits for these extensions to Trenar!))<br />
V3.56 - Fix for display error with double trend arrows (Thanks to Trenar!) <br />
V3.55 - New function and setting: Low power mode (recommended for devices with amoled display) <br />
V3.52 - Support for new devices <br />
V3.52 - Fix unhandled exception <br />
V3.51 - Try to fix crashes caused by unupdated settings file <br />
V3.50 - New Setting: Show notification count <br />
V3.48 - New Setting: Colorize progress bar <br />
V3.47 - Option to colorize BG value instead of the lines <br />
V3.46 - Small fixes <br />
V3.45 - Show actual heartrate if available, possibility to choose another color for inrange bg <br />
V3.40 - Support for new devices, small fixes <br />
V3.35 - Support for Enduro series <br />
V3.30 - Fix for Omnipod (AAPS only): Show TBR as an absolute value. <br />
V3.26 - Code clean up<br />
V3.25 - New setting: Disable data rotation and pin heartrate or steps <br />
V3.20 - Layout changes: Thanks for the critical feedback to V3.30 ... <br />
V3.14 - Fix 12 hour clock (0:00 to 12:00) <br />
V3.13 - Support for Descent MK2 <br />
V3.12 - Allow up to 120 sec delay <br />
V3.11 - Fix AAPS output if loop is deactivated in languages other than english/followers <br />
V3.10 - Bug fix: trend arrow doesn't change (mmol/l) <br />
V3.05 - Make the graph background black again! <br />
V3.01 - Fix broken Nightscout request <br />
V3.00 - Layout redesign to allow support of many new devices <br />
V2.23 - Fix division by zero if step goal is set to 0 <br />
V2.22 - Compile with SDK 3.1.8 in the hope of solving issues on individual devices (f. e. fr735xt) <br />
V2.21 - Added setting to change units (Set by app, mg/dl or mmol/l) <br />
V2.20 - Possibility to also query a Nightscout URL via the Internet <br />
V2.17 - Reduce calculations in the hope of saving energy; compiled with an older sdk (3.1.4 instead of 3.1.6) to reduce incompatibilities with non-up-to-date firmwares of some devices <br />
V2.16 - Fix NPE when xDrip+ is misconfigured <br />
V2.15 - Fix to maintain previous readings when switching screens <br />
V2.12 - Fix eco mode cannot be switched off <br />
V2.11 - Eco mode, fix loading previous values after screen change on some devices <br />
V2.04 - Code clean up <br />
V2.03 - Small bug fix <br />
V2.02 - Small bug fix <br />
V2.00 - Support for Spike app (iOS) <br />
[...] <br />
V1.00 - Initial release

## **About**
Thanks to Trenar (https://github.com/Trenar) for this Readme, the new alarm count function and some bugfixes<br />
Thanks to Vaughanabe13 (https://github.com/Vaughanabe13), who already showed me years ago how to restore a watchface with the last data

This Watchface uses the
<a target="_blank" href="https://icons8.com/icon/84881/heart">Heart</a>,
<a target="_blank" href="https://icons8.com/icon/5871/stairs-up">Stairs Up</a> (modified),
<a target="_blank" href="https://icons8.com/icon/22516/shoe-print">Shoe Print</a> (modified)
icons by <a target="_blank" href="https://icons8.com">Icons8</a>
