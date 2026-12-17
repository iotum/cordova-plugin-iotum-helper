# cordova-plugin-iotum-helper

## iOS Audio Playback

After `deviceready`, call `cordova.plugins.iotumHelper.playAudio(url, volume,
onEvent, onError)` to stream a track natively. The source must be an HTTPS
URL (redirects are supported). The volume is a number from `0` (silent) to `1`
(full volume) and affects only this player. The plugin does not change the app's
audio session or configure background playback. Do not call this API on Android
or in a regular browser.

```javascript
const player = cordova.plugins.iotumHelper.playAudio(trackUrl, 0.5, function (event) {
    if (event === 'ended') {
        playNextTrack();
    }
}, console.error);

player.setVolume(0.25);
player.pause();
player.resume();
player.release(); // When leaving the page or no longer using the player.
```

`playing` is emitted when playback begins or resumes after a pause or buffering.
`ended`, `replaced` (another track was started), and `onError` are terminal.
There is one active track at a time; commands on an old handle cannot affect
the current track. `release()` is idempotent and ends playback without an event.
Cordova also releases playback when the web view resets or the plugin is disposed.

## iOS Focus Status

On iOS 15 and later, read the shared Focus status (including Do Not Disturb)
through Apple's public `INFocusStatusCenter` API. iOS does not reveal which Focus
is active and does not provide a separate Do Not Disturb flag.

Request permission from a user-initiated action before reading the status:

```javascript
cordova.plugins.iotumHelper.requestFocusStatusAuthorization(function (status) {
	console.log(status.authorizationStatus);
}, console.error);
```

Read the current status without prompting:

```javascript
cordova.plugins.iotumHelper.getFocusStatus(function (status) {
	if (status.isFocused === true) {
		console.log('Notifications are silenced by Focus.');
	} else if (status.isFocused === false) {
		console.log('Shared Focus status reports notifications are not silenced.');
	} else {
		console.log('Focus status is unknown or unavailable.');
	}
}, console.error);
```

Both functions take success and error callbacks and return this object through
the success callback:

| Property | Values |
| --- | --- |
| `supported` | `true` on iOS 15+, otherwise `false` |
| `authorizationStatus` | `notDetermined`, `restricted`, `denied`, `authorized`, or `unavailable` |
| `isFocused` | `true`, `false`, or `null` when unavailable or not authorized |

This is the status the user chooses to share, not an unrestricted device-wide
Focus detector. The user must allow access and enable Share Focus Status for the
active Focus. Do not interpret `null` as Focus being off, or a shared `false` as
proof that no Focus is active. Status is a snapshot; call again when needed or
when the app resumes.

The plugin weak-links `Intents.framework`, adds `NSFocusStatusUsageDescription`
and `NSUserActivityTypes` (`INStartCallIntent`) to the app's Info.plist, and adds
the Communication Notifications entitlement
(`com.apple.developer.usernotifications.communication`), which iOS requires for
reading Focus status. App Store validation rejects apps with this entitlement
unless `NSUserActivityTypes` lists `INStartCallIntent` or `INSendMessageIntent`
(ITMS-90894). Enable the Communication
Notifications capability for the host app's App ID and ensure its provisioning
profile supports the entitlement. Build with an iOS 15+ SDK. Reinstall/update the
plugin in the host Cordova app to apply the native configuration changes. On iOS
versions before 15, both functions return `supported: false` and `isFocused: null`
without requesting permission.

## Android Do Not Disturb

The same `getFocusStatus(success, error)` and
`requestFocusStatusAuthorization(success, error)` JavaScript functions work on
Android 6.0 (API 23) and later, with the same result properties. Android reads the
global DND interruption filter using `NotificationManager.getCurrentInterruptionFilter()`.

| Interruption filter | `isFocused` |
| --- | --- |
| Normal (`INTERRUPTION_FILTER_ALL`) | `false` |
| Priority only (`INTERRUPTION_FILTER_PRIORITY`) | `true` |
| Alarms only (`INTERRUPTION_FILTER_ALARMS`) | `true` |
| Total silence (`INTERRUPTION_FILTER_NONE`) | `true` |
| Unknown or unrecognized filter | `null` |

Reading this filter requires no permission, including no notification-policy
access or notification-posting permission. `requestFocusStatusAuthorization`
therefore returns the current status without opening settings or showing a
prompt. `authorizationStatus` is `authorized` when the notification service is
available, even if the filter is unknown. This does not grant permission to
change DND settings; the plugin only reads them.

Before API 23, both functions return `supported: false`,
`authorizationStatus: 'unavailable'`, and `isFocused: null`. If the notification
service is unavailable on a supported version, `supported` remains `true`,
`authorizationStatus` is `unavailable`, and `isFocused` is `null`.

An active DND mode may still allow calls or notifications through exceptions.
This does not detect silent/vibrate mode, per-app notification blocking, or
Digital Wellbeing's app-pausing Focus mode. Results are snapshots; read again
when needed or when the app resumes. Reinstall/update the plugin in the host
Cordova app and rebuild to apply the Android native and registration changes.

## Android Move to Background

Call `moveToBackground(success, error)` to simulate the native Android Back
behaviour at the app's root, for example from a `backbutton` handler when there
is no page history left:

```javascript
document.addEventListener('backbutton', function () {
	if (isAtRoot()) {
		cordova.plugins.iotumHelper.moveToBackground();
	} else {
		history.back();
	}
}, false);
```

This calls `Activity.moveTaskToBack(true)`, which hides the app without finishing
the activity, so the WebView state is preserved when the user returns. `success`
is called once the task has moved; `error` is called if Android refuses. This is
Android-only; other platforms report an invalid action through `error`.

## Android Bottom Button Navigation

Android builds require `cordova-android` 10.0.0 or later and compile SDK 30
or newer.

After `deviceready`, subscribe to whether system navigation occupies a tappable
area at the bottom of the current window:

```javascript
const unsubscribe = cordova.plugins.iotumHelper.watchBottomButtonNavigation(
    hasBottomButtons => document.body.classList.toggle('has-bottom-buttons', hasBottomButtons),
    console.error
);
// Call unsubscribe() when the consumer is disposed.
```

The callback receives a boolean once window insets are available and whenever
the result changes. It is `false` for gesture navigation, a side-mounted bar, or
a hidden bar. Android 11 (API 30) and later use public navigation and tappable
insets; older Android versions and other platforms report `false`. This is a
window layout signal, not the device-wide navigation setting.

## Tests

Run the JavaScript bridge tests with `node --test test/iotum_helpers.test.js`.

On iOS, play an HTTPS track served via a redirect. Verify distinct audible levels
at `1`, `0.5`, and `0.25`, silence at `0`, pause/resume, the end/error callbacks,
and release during loading and playback. Replace the track and reload the web
view to verify old audio stops. Test leaving the waiting room for a CallKit call
on the speaker and on Bluetooth to check that routing is unaffected.
Native behavior must be verified on an iOS device with Focus off/on (including Do
Not Disturb), Share Focus Status off/on, and permission granted/denied. On Android,
verify DND off, priority only, alarms only, and total silence where available,
including without notification-policy access. Also verify reading again after
toggling DND while the app is in the background.